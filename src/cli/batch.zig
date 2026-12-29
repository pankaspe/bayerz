//! Many files at once (`render A B C -o DIR`): a pipeline of stages with bounded queues between
//! them, each stage as wide as the machine allows.
//!
//!     decoders (helpers) → [waiting pictures] → developer (one GPU or all cores) → [2] → encoder
//!
//! A stage that runs ahead blocks on a full queue instead of filling memory. The decoders are as
//! many as `--jobs` (by default a few on the GPU, one on the CPU, where a single picture already
//! takes every core); how many decoded pictures may wait follows the memory limit. The
//! developer keeps one GPU set up for every file. Results come back to this thread as each file
//! ends. Ctrl-C (an armed `Interrupt`) stops new files from starting; finished files are kept
//! (each is written whole or not at all) and the ones not done are listed.

const std = @import("std");
const core = @import("bz_core");
const codec = @import("bz_codec");
const kernels = @import("bz_kernels");
const modules = @import("bz_modules");
const edit = @import("bz_edit");
const isolate = @import("bz_isolate");
const cli = @import("root.zig");
const reading = @import("reading.zig");
const sidecars = @import("sidecar.zig");
const profiles = @import("profiles.zig");
const metadata = @import("bz_export").metadata;
const developing = @import("developing.zig");
const render = @import("commands/render.zig");
const Allocator = std.mem.Allocator;

pub const Sidecar = union(enum) {
    /// Each file's own (`FILE.bz`), when it has one.
    own,
    /// One for every file (`--edit`).
    path: []const u8,
    none,
};

pub const Settings = struct {
    files: []const []const u8,
    out_dir: []const u8,
    format: render.Format,
    bits: codec.Raster.Depth,
    /// Null: the format's own (WebP lossless).
    quality: ?u8,
    long_side: u32,
    /// The size an export recipe gives each picture, in place of `long_side`.
    sized: ?@import("bz_export").Recipe = null,
    /// Sharpening at the final size (`--sharpen-for`).
    output: ?kernels.unsharp.Settings = null,
    /// `--profile`: the space every picture is written in.
    profile: *const profiles.Output,
    /// `--no-metadata`, `--gps`.
    metadata: metadata.Choice = .{},
    changes: []const render.Change,
    sidecar: Sidecar,
    variant: ?[]const u8,
    backend: developing.Backend,
    device: ?usize,
    /// `--jobs`: decoders at once.
    jobs: ?u16,
    /// `--memory-limit`, in bytes.
    memory_limit: ?u64,
};

/// How the run is shaped, chosen from the machine (and the overrides): reported, so a run can be
/// reproduced and tuned.
pub const Plan = struct {
    decoders: u16,
    /// Decoded pictures that may wait for the developer.
    waiting: u16,
    encoders: u16,
    memory_limit: u64,
    /// What one picture is reckoned to need while developed, and while waiting.
    develop_bytes: u64,
    waiting_bytes: u64,

    /// Pictures of up to this many pixels are what the reckoning is for (a 24 MP camera).
    pub const pixels: u64 = 24_000_000;

    pub fn make(cpus: usize, available: u64, s: Settings) Plan {
        const on_gpu = s.backend != .cpu;
        // On the CPU one picture takes every core: one decoding ahead is enough. On the GPU the
        // cores are free for decoding the next files.
        const decoders: u16 = s.jobs orelse if (on_gpu) @intCast(std.math.clamp(cpus / 4, 1, 4)) else 1;
        const limit = s.memory_limit orelse @max(available / 2, 512 << 20);
        // Raw samples (2 bytes per site) and the result's samples (up to 6 bytes per pixel).
        const waiting_bytes = pixels * (2 + 6);
        // The CPU's demosaic and its planes; the GPU's host side is the samples and the result.
        const develop_bytes = if (on_gpu) pixels * 16 else pixels * 72;
        const room = limit -| develop_bytes;
        const fits: u64 = room / waiting_bytes;
        const waiting: u16 = @intCast(std.math.clamp(fits, 1, @as(u64, decoders) * 2));
        return .{ .decoders = decoders, .waiting = waiting, .encoders = 1, .memory_limit = limit, .develop_bytes = develop_bytes, .waiting_bytes = waiting_bytes };
    }
};

const State = enum { pending, done, failed };

/// One file: where it goes, what happened, and a context whose messages land in `message`
/// (workers never write to the command's own output).
const Job = struct {
    input: []const u8,
    output: []u8,
    ctx: cli.Context,
    message_buf: [2048]u8,
    message: std.Io.Writer,
    sink: std.Io.Writer.Discarding,
    state: State = .pending,
    code: cli.ExitCode = .ok,
    /// What the edit runs; freed once developed (or by the batch at its end).
    plan: ?modules.plan.Plan = null,
    /// What the file says about itself, as JSON (`metadata`); freed by the batch at its end.
    summary: ?[]u8 = null,
    width: u32 = 0,
    height: u32 = 0,
    bytes: u64 = 0,
    backend: developing.Backend = .cpu,

    fn init(j: *Job, parent: *const cli.Context, input: []const u8, output: []u8) void {
        j.* = .{ .input = input, .output = output, .ctx = undefined, .message_buf = undefined, .message = undefined, .sink = .init(&.{}) };
        j.message = .fixed(&j.message_buf);
        j.ctx = .{
            .gpa = parent.gpa,
            .io = parent.io,
            .decoder = parent.decoder,
            .out = &j.sink.writer,
            .err = &j.message,
            .json = false,
            .args = &.{},
        };
    }

    fn failed(j: *Job, code: cli.ExitCode) void {
        j.state = .failed;
        j.code = code;
    }

    /// An error of Bayerz's own (out of memory, a message too long to keep).
    fn broke(j: *Job, err: cli.Error) void {
        _ = j.ctx.fail(.failure, "{f}: {s}", .{ cli.text(j.input), if (err == error.OutOfMemory) "out of memory" else "cannot report" }) catch {};
        j.failed(.failure);
    }

    /// What the workers wrote for it, without the trailing newline.
    fn text(j: *const Job) []const u8 {
        return std.mem.trimEnd(u8, j.message.buffered(), "\n");
    }

    /// Writes its messages, each naming the file (most do already).
    fn report(j: *const Job, w: *std.Io.Writer) std.Io.Writer.Error!void {
        var lines = std.mem.splitScalar(u8, j.text(), '\n');
        while (lines.next()) |line| {
            const rest = if (std.mem.startsWith(u8, line, "bayerz: ")) line["bayerz: ".len..] else line;
            if (std.mem.startsWith(u8, rest, j.input)) {
                try w.print("bayerz: {s}\n", .{rest});
            } else try w.print("bayerz: {f}: {s}\n", .{ cli.text(j.input), rest });
        }
    }
};

const Decoded = struct { index: usize, decoded: reading.Decoded };
const Developed = struct { index: usize, picture: codec.Raster.Owned };

const Batch = struct {
    ctx: *const cli.Context,
    settings: Settings,
    jobs: []Job,
    /// The sidecar every file uses (`--edit`).
    shared: ?*const edit.Sidecar,
    helpers: ?*isolate.Pool,
    next: std.atomic.Value(usize) = .init(0),
    decoders_left: std.atomic.Value(u16),
    encoders_left: std.atomic.Value(u16),
    decoded: std.Io.Queue(Decoded),
    developed: std.Io.Queue(Developed),
    results: std.Io.Queue(usize),
    /// Set when the command can no longer report (a write failed): stop as Ctrl-C does.
    abort: std.atomic.Value(bool) = .init(false),

    fn stopping(b: *const Batch) bool {
        if (b.abort.load(.acquire)) return true;
        return if (b.ctx.interrupt) |i| i.isRequested() else false;
    }

    fn finished(b: *Batch, index: usize) void {
        b.results.putOneUncancelable(b.ctx.io, index) catch {};
    }

    fn decoder(b: *Batch) void {
        const io = b.ctx.io;
        while (!b.stopping()) {
            const i = b.next.fetchAdd(1, .monotonic);
            if (i >= b.jobs.len) break;
            const job = &b.jobs[i];
            const decoded = b.prepare(job) catch |err| {
                job.broke(err);
                b.finished(i);
                continue;
            } orelse {
                b.finished(i);
                continue;
            };
            b.decoded.putOne(io, .{ .index = i, .decoded = decoded }) catch {
                var d = decoded;
                d.deinit(b.ctx.gpa);
                break;
            };
        }
        if (b.decoders_left.fetchSub(1, .acq_rel) == 1) b.decoded.close(io);
    }

    /// The file read and its edit chosen: the decoded picture, or null when it failed (reported
    /// in the job).
    fn prepare(b: *Batch, job: *Job) cli.Error!?reading.Decoded {
        const ctx = &job.ctx;
        const s = b.settings;
        var e: modules.Edit = switch (s.sidecar) {
            .none => .{},
            .path => switch (try sidecars.chooseEdit(ctx, "render", b.shared, s.variant, &.{})) {
                .edit => |x| x,
                .failed => |code| {
                    job.failed(code);
                    return null;
                },
            },
            .own => blk: {
                const at = try sidecars.pathFor(ctx.gpa, job.input);
                defer ctx.gpa.free(at);
                switch (try sidecars.load(ctx, at, false)) {
                    .none => {
                        if (s.variant) |v| {
                            job.failed(try ctx.fail(.usage, "{f}: no sidecar, so no variant '{f}'", .{ cli.text(job.input), cli.text(v) }));
                            return null;
                        }
                        break :blk .{};
                    },
                    .sidecar => |loaded| {
                        var sc = loaded;
                        defer sc.deinit(ctx.gpa);
                        switch (try sidecars.chooseEdit(ctx, "render", &sc, s.variant, &.{})) {
                            .edit => |x| break :blk x,
                            .failed => |code| {
                                job.failed(code);
                                return null;
                            },
                        }
                    },
                    .failed => |code| {
                        job.failed(code);
                        return null;
                    },
                }
            },
        };
        defer e.deinit(ctx.gpa);
        if (try render.applyChanges(ctx, "render", &e, s.changes)) |code| {
            job.failed(code);
            return null;
        }
        job.plan = try modules.plan.make(ctx.gpa, &e);
        job.plan.?.options.output = s.output;
        job.plan.?.options.target = s.profile.table;
        job.plan.?.options.device = s.profile.cube;

        const handle = std.Io.Dir.cwd().openFile(ctx.io, job.input, .{}) catch |err| {
            job.failed(switch (err) {
                error.FileNotFound => try ctx.fail(.failure, "{f}: no such file", .{cli.text(job.input)}),
                else => try ctx.fail(.failure, "{f}: cannot open ({t})", .{ cli.text(job.input), err }),
            });
            return null;
        };
        defer handle.close(ctx.io);
        var why: reading.Report = .{};
        const decoded = reading.decodeWith(ctx, b.helpers, handle, &why) catch |err| {
            job.failed(try reading.fail(ctx, job.input, err, why.diagnostic));
            return null;
        };
        if (!s.metadata.none()) job.summary = reading.summaryWith(ctx, b.helpers, handle) catch |err| {
            var d = decoded;
            d.deinit(ctx.gpa);
            return err;
        };
        return decoded;
    }

    fn developer(b: *Batch) void {
        const io = b.ctx.io;
        const gpa = b.ctx.gpa;
        const s = b.settings;
        var session: ?developing.Session = null;
        defer if (session) |*x| x.deinit();
        while (true) {
            const item = b.decoded.getOneUncancelable(io) catch break; // closed and empty
            const job = &b.jobs[item.index];
            if (b.stopping()) {
                var d = item.decoded;
                d.deinit(gpa);
                continue; // left pending: not done
            }
            if (session) |*x| x.retarget(&job.ctx, job.input, item.decoded) else {
                session = developing.Session.of(&job.ctx, job.input, item.decoded, s.backend, s.device);
            }
            const x = &session.?;
            x.channels = s.profile.channels;
            const view = developing.viewOf(x.decoded.image, job.plan.?.options.crop, .{ .long_side = s.long_side, .sized = s.sized }) catch unreachable; // no region
            const developed = x.developView(view, job.plan.?.options, s.bits) catch |err| {
                job.broke(err);
                b.finished(item.index);
                continue;
            };
            switch (developed) {
                .picture => |p| {
                    job.backend = x.used;
                    b.developed.putOneUncancelable(io, .{ .index = item.index, .picture = p }) catch {
                        var q = p;
                        q.deinit(gpa);
                        break;
                    };
                },
                .failed => |code| {
                    job.failed(code);
                    b.finished(item.index);
                },
            }
        }
        b.developed.close(io);
    }

    fn encoder(b: *Batch) void {
        const io = b.ctx.io;
        const s = b.settings;
        while (true) {
            const item = b.developed.getOneUncancelable(io) catch break;
            var picture = item.picture;
            defer picture.deinit(b.ctx.gpa);
            const job = &b.jobs[item.index];
            const raster = picture.raster();
            var arena: std.heap.ArenaAllocator = .init(b.ctx.gpa);
            defer arena.deinit();
            const meta = metadata.fields(arena.allocator(), job.summary, s.metadata, s.profile.builtin == .srgb) catch |err| {
                job.broke(err);
                b.finished(item.index);
                continue;
            };
            const written = render.writePicture(&job.ctx, job.output, s.format, raster, s.quality, s.profile.color(s.format == .png), if (meta) |*m| m else null) catch |err| {
                job.broke(err);
                b.finished(item.index);
                continue;
            };
            switch (written) {
                .bytes => |n| {
                    job.state = .done;
                    job.bytes = n;
                    job.width = raster.width;
                    job.height = raster.height;
                },
                .failed => |code| job.failed(code),
            }
            b.finished(item.index);
        }
        if (b.encoders_left.fetchSub(1, .acq_rel) == 1) b.results.close(io);
    }
};

/// Runs the batch; per-file lines as files end, and a summary (or one JSON document).
pub fn run(ctx: *const cli.Context, s: Settings) cli.Error!cli.ExitCode {
    const gpa = ctx.gpa;
    const io = ctx.io;
    // Every output named before anything runs: two files must not write one picture.
    std.Io.Dir.cwd().createDirPath(io, s.out_dir) catch |err|
        return ctx.fail(.failure, "{f}: cannot create the directory ({t})", .{ cli.text(s.out_dir), err });
    const outputs = try gpa.alloc([]u8, s.files.len);
    var made: usize = 0;
    defer {
        for (outputs[0..made]) |o| gpa.free(o);
        gpa.free(outputs);
    }
    for (s.files, 0..) |file, i| {
        const base = std.Io.Dir.path.basename(file);
        const stem = base[0 .. base.len - std.Io.Dir.path.extension(base).len];
        outputs[i] = try std.mem.concat(gpa, u8, &.{ s.out_dir, "/", stem, s.format.extension() });
        made += 1;
        for (outputs[0..i], 0..) |o, j| if (std.mem.eql(u8, o, outputs[i]))
            return ctx.fail(.usage, "render: {f} and {f} would both be written to {f}", .{ cli.text(s.files[j]), cli.text(file), cli.text(o) });
    }
    // The changes are checked once, on an empty edit, so a typo stops the run before it starts.
    {
        var probe: modules.Edit = .{};
        defer probe.deinit(gpa);
        if (try render.applyChanges(ctx, "render", &probe, s.changes)) |code| return code;
    }
    var shared: ?edit.Sidecar = null;
    defer if (shared) |*x| x.deinit(gpa);
    switch (s.sidecar) {
        .path => |p| switch (try sidecars.load(ctx, p, true)) {
            .sidecar => |x| shared = x,
            .failed => |code| return code,
            .none => unreachable, // required
        },
        else => {},
    }

    const plan = Plan.make(core.parallel.cpuCount(), memAvailable(io), s);
    const jobs = try gpa.alloc(Job, s.files.len);
    defer gpa.free(jobs);
    defer for (jobs) |*j| {
        if (j.plan) |*p| p.deinit();
        if (j.summary) |m| gpa.free(m);
    };
    for (jobs, s.files, outputs) |*j, f, o| j.init(ctx, f, o);
    const waiting = try gpa.alloc(Decoded, plan.waiting);
    defer gpa.free(waiting);
    var developed_buf: [2]Developed = undefined;
    const results = try gpa.alloc(usize, s.files.len);
    defer gpa.free(results);

    var helpers = try reading.batchPool(ctx, plan.decoders);
    defer if (helpers) |*h| reading.finishPool(ctx, h);

    var b: Batch = .{
        .ctx = ctx,
        .settings = s,
        .jobs = jobs,
        .shared = if (shared) |*x| x else null,
        .helpers = if (helpers) |*h| h else null,
        .decoders_left = .init(plan.decoders),
        .encoders_left = .init(plan.encoders),
        .decoded = .init(waiting),
        .developed = .init(&developed_buf),
        .results = .init(results),
    };

    if (!ctx.json) {
        try ctx.out.print("{d} file{s} to {f}: {d} decoding at once, up to {d} waiting, {d} encoding; memory limit {f}\n", .{
            s.files.len, if (s.files.len == 1) "" else "s", cli.text(s.out_dir), plan.decoders, plan.waiting, plan.encoders, bytesText(plan.memory_limit),
        });
        try ctx.out.flush();
    }
    if (ctx.interrupt) |i| i.arm();
    defer if (ctx.interrupt) |i| i.disarm();
    const start = std.Io.Clock.awake.now(io);

    var group: std.Io.Group = .init;
    var started = true;
    for (0..plan.decoders) |_| group.concurrent(io, Batch.decoder, .{&b}) catch {
        started = false;
    };
    group.concurrent(io, Batch.developer, .{&b}) catch {
        started = false;
    };
    for (0..plan.encoders) |_| group.concurrent(io, Batch.encoder, .{&b}) catch {
        started = false;
    };
    if (!started) {
        // Without real concurrency the stages would wait on each other forever.
        if (ctx.interrupt) |i| i.requested.store(true, .release);
        b.decoded.close(io);
        group.await(io) catch {};
        return ctx.fail(.failure, "render: this system cannot run the stages of a batch side by side", .{});
    }

    var done: usize = 0;
    var failed: usize = 0;
    // A failed write (a closed pipe, a full disk) stops the batch, but the stages still run on
    // what this function owns: they are waited for before it returns.
    var write_error: ?std.Io.Writer.Error = null;
    while (b.results.getOneUncancelable(io)) |i| {
        const job = &jobs[i];
        switch (job.state) {
            .done => done += 1,
            .failed => failed += 1,
            .pending => {},
        }
        if (ctx.json or write_error != null) continue;
        reportJob(ctx, job, s) catch |err| {
            write_error = err;
            b.abort.store(true, .release);
        };
    } else |_| {}
    group.await(io) catch {};
    if (write_error) |err| return err;
    const seconds = @as(f64, @floatFromInt(start.untilNow(io, .awake).nanoseconds)) / 1e9;
    const interrupted = b.stopping();
    const not_done = s.files.len - done - failed;

    if (ctx.json) {
        var jw: std.json.Stringify = .{ .writer = ctx.out };
        try jw.beginObject();
        try jw.objectField("batch");
        try jw.write(.{
            .files = s.files.len,
            .done = done,
            .failed = failed,
            .not_done = not_done,
            .interrupted = interrupted,
            .seconds = seconds,
            .output = cli.text(s.out_dir),
            .plan = .{ .decoders = plan.decoders, .waiting = plan.waiting, .encoders = plan.encoders, .memory_limit = plan.memory_limit, .develop_bytes = plan.develop_bytes, .waiting_bytes = plan.waiting_bytes },
        });
        try jw.objectField("files");
        try jw.beginArray();
        for (jobs) |*j| {
            try jw.beginObject();
            try jw.objectField("input");
            try jw.write(cli.text(j.input));
            try jw.objectField("output");
            try jw.write(cli.text(j.output));
            try jw.objectField("status");
            try jw.write(switch (j.state) {
                .done => "done",
                .failed => "failed",
                .pending => "not_done",
            });
            switch (j.state) {
                .done => {
                    try jw.objectField("width");
                    try jw.write(j.width);
                    try jw.objectField("height");
                    try jw.write(j.height);
                    try jw.objectField("bytes");
                    try jw.write(j.bytes);
                    try jw.objectField("backend");
                    try jw.write(@tagName(j.backend));
                },
                .failed => {
                    try jw.objectField("code");
                    try jw.write(@tagName(j.code));
                    try jw.objectField("message");
                    try jw.write(cli.text(withoutProgram(j.text())));
                },
                .pending => {},
            }
            try jw.endObject();
        }
        try jw.endArray();
        try jw.endObject();
        try ctx.out.writeByte('\n');
    } else {
        try ctx.out.print("{d} of {d} written in {d:.1} s", .{ done, s.files.len, seconds });
        if (failed != 0) try ctx.out.print("; {d} failed", .{failed});
        try ctx.out.writeByte('\n');
        if (not_done != 0) {
            try ctx.err.print("bayerz: {s}; not done:\n", .{if (interrupted) "interrupted" else "stopped"});
            for (jobs) |*j| if (j.state == .pending) try ctx.err.print("  {f}\n", .{cli.text(j.input)});
        }
    }
    if (interrupted or not_done != 0 or failed != 0) return .failure;
    return .ok;
}

/// The memory the system can give without swapping, from `/proc/meminfo`; 4 GiB when unknown.
fn memAvailable(io: std.Io) u64 {
    var buf: [4096]u8 = undefined;
    const text = std.Io.Dir.cwd().readFile(io, "/proc/meminfo", &buf) catch return 4 << 30;
    return parseMemAvailable(text) orelse 4 << 30;
}

fn parseMemAvailable(text: []const u8) ?u64 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "MemAvailable:")) continue;
        var words = std.mem.tokenizeAny(u8, line["MemAvailable:".len..], " \t");
        const kib = std.fmt.parseInt(u64, words.next() orelse return null, 10) catch return null;
        return kib * 1024;
    }
    return null;
}

/// `SIZE` as `--memory-limit` takes it: bytes, or a whole number with K, M or G (1024s).
pub fn parseSize(text: []const u8) ?u64 {
    if (text.len == 0) return null;
    const unit: u6 = switch (std.ascii.toUpper(text[text.len - 1])) {
        'K' => 10,
        'M' => 20,
        'G' => 30,
        else => 0,
    };
    const digits = if (unit == 0) text else text[0 .. text.len - 1];
    const n = std.fmt.parseInt(u64, digits, 10) catch return null;
    if (n == 0 or n > (@as(u64, 1) << 50) >> unit) return null;
    return n << unit;
}

const BytesText = struct {
    n: u64,

    pub fn format(b: BytesText, w: *std.Io.Writer) std.Io.Writer.Error!void {
        const gib = @as(f64, @floatFromInt(b.n)) / (1 << 30);
        if (gib >= 1) return w.print("{d:.1} GiB", .{gib});
        try w.print("{d} MiB", .{b.n >> 20});
    }
};

/// `text` without the `bayerz: ` its lines for people start with.
fn withoutProgram(text: []const u8) []const u8 {
    const prefix = "bayerz: ";
    return if (std.mem.startsWith(u8, text, prefix)) text[prefix.len..] else text;
}

/// The lines of a finished job: its warnings, or the reason it failed, and the file written.
fn reportJob(ctx: *const cli.Context, job: *Job, s: Settings) std.Io.Writer.Error!void {
    if (job.text().len != 0) {
        try job.report(ctx.err);
        try ctx.err.flush();
    }
    if (job.state == .done) {
        try ctx.out.print("{f}: {t}, {d} × {d}, {d} bytes ({t})\n", .{ cli.text(job.output), s.format, job.width, job.height, job.bytes, job.backend });
        try ctx.out.flush();
    }
}

fn bytesText(n: u64) BytesText {
    return .{ .n = n };
}

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;

test parseSize {
    try testing.expectEqual(@as(?u64, 1234), parseSize("1234"));
    try testing.expectEqual(@as(?u64, 512 << 20), parseSize("512M"));
    try testing.expectEqual(@as(?u64, 4 << 30), parseSize("4g"));
    try testing.expectEqual(@as(?u64, 64 << 10), parseSize("64K"));
    for ([_][]const u8{ "", "0", "G", "-1G", "1.5G", "4T", "99999999999999999G" }) |bad| try testing.expectEqual(null, parseSize(bad));
}

test parseMemAvailable {
    try testing.expectEqual(@as(?u64, 123 * 1024), parseMemAvailable("MemTotal: 999 kB\nMemFree:  1 kB\nMemAvailable:     123 kB\n"));
    try testing.expectEqual(null, parseMemAvailable("MemTotal: 999 kB\n"));
}

test "the plan follows the backend, the cores and the memory" {
    var srgb = try profiles.Output.srgb(testing.allocator);
    defer srgb.deinit(testing.allocator);
    const base: Settings = .{ .files = &.{}, .out_dir = "", .format = .jpeg, .bits = .@"8", .quality = 90, .long_side = 0, .profile = &srgb, .changes = &.{}, .sidecar = .own, .variant = null, .backend = .auto, .device = null, .jobs = null, .memory_limit = null };
    const gpu = Plan.make(16, 32 << 30, base);
    try testing.expectEqual(4, gpu.decoders);
    try testing.expectEqual(8, gpu.waiting);
    try testing.expectEqual(@as(u64, 16 << 30), gpu.memory_limit);
    var cpu_settings = base;
    cpu_settings.backend = .cpu;
    const cpu = Plan.make(16, 32 << 30, cpu_settings);
    try testing.expectEqual(1, cpu.decoders);
    try testing.expectEqual(2, cpu.waiting);
    // Little memory: one waits; --jobs and --memory-limit are taken as given.
    var tight = base;
    tight.memory_limit = 600 << 20;
    tight.jobs = 3;
    const t = Plan.make(2, 1 << 30, tight);
    try testing.expectEqual(3, t.decoders);
    try testing.expectEqual(1, t.waiting);
    try testing.expectEqual(1, Plan.make(1, 1 << 30, base).decoders);
}

const cli_testing = @import("testing.zig");
const runCli = cli_testing.runCli;
const expectContains = cli_testing.expectContains;

/// Three developable files (one with a sidecar that brightens it), and the directory's path.
fn threeFiles(tmp: *testing.TmpDir, path_buf: []u8) ![]const u8 {
    const dng = try cli_testing.developableDng(testing.allocator, true, 1, null);
    defer testing.allocator.free(dng);
    for ([_][]const u8{ "a.dng", "b.dng", "c.dng" }) |n| try tmp.dir.writeFile(testing.io, .{ .sub_path = n, .data = dng });
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "b.dng.bz", .data = ".{ .schema = 3, .current = \"default\", .variants = .{ .{ .name = \"default\", .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 2 } } } } } } }" });
    return std.fmt.bufPrint(path_buf, ".zig-cache/tmp/{s}", .{&tmp.sub_path});
}

fn args3(buf: *[8][]const u8, store: *[4][256]u8, dir: []const u8, out: []const u8) ![]const []const u8 {
    buf[0] = "render";
    for ([_][]const u8{ "a.dng", "b.dng", "c.dng" }, 1..) |n, i| buf[i] = try std.fmt.bufPrint(&store[i - 1], "{s}/{s}", .{ dir, n });
    buf[4] = "-o";
    buf[5] = try std.fmt.bufPrint(&store[3], "{s}/{s}", .{ dir, out });
    buf[6] = "--backend";
    buf[7] = "cpu";
    return buf[0..8];
}

test "batch: every file written, each with its own sidecar, the plan said, JSON per file" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buf: [128]u8 = undefined;
    const dir = try threeFiles(&tmp, &path_buf);
    var a: [8][]const u8 = undefined;
    var store: [4][256]u8 = undefined;
    {
        var r = try runCli(try args3(&a, &store, dir, "out"));
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "3 files to ");
        try expectContains(r.out.written(), "/out/b.jpg: jpeg, 24 × 16, ");
        try expectContains(r.out.written(), "3 of 3 written in ");
        try testing.expectEqualStrings("", r.err.written());
    }
    // a and c have no edit, b is two stops brighter.
    const ja = try tmp.dir.readFileAlloc(testing.io, "out/a.jpg", testing.allocator, .unlimited);
    defer testing.allocator.free(ja);
    const jb = try tmp.dir.readFileAlloc(testing.io, "out/b.jpg", testing.allocator, .unlimited);
    defer testing.allocator.free(jb);
    const jc = try tmp.dir.readFileAlloc(testing.io, "out/c.jpg", testing.allocator, .unlimited);
    defer testing.allocator.free(jc);
    try testing.expectEqualSlices(u8, ja, jc);
    try testing.expect(!std.mem.eql(u8, ja, jb));
    // The same as render of one file.
    {
        var one_buf: [256]u8 = undefined;
        var in_buf: [256]u8 = undefined;
        var r = try runCli(&.{ "render", try std.fmt.bufPrint(&in_buf, "{s}/a.dng", .{dir}), "-o", try std.fmt.bufPrint(&one_buf, "{s}/one.jpg", .{dir}), "--backend", "cpu" });
        defer r.deinit();
        const one = try tmp.dir.readFileAlloc(testing.io, "one.jpg", testing.allocator, .unlimited);
        defer testing.allocator.free(one);
        try testing.expectEqualSlices(u8, one, ja);
    }
    {
        var j: [9][]const u8 = undefined;
        j[0] = "--json";
        @memcpy(j[1..], try args3(&a, &store, dir, "png"));
        j[6] = try std.fmt.bufPrint(&store[3], "{s}/png/", .{dir});
        var r = try runCli(&(j ++ [_][]const u8{ "--format", "png", "--jobs", "2" }));
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const parsed = try std.json.parseFromSlice(std.json.Value, testing.allocator, r.out.written(), .{});
        defer parsed.deinit();
        const b = parsed.value.object.get("batch").?.object;
        try testing.expectEqual(3, b.get("done").?.integer);
        try testing.expectEqual(2, b.get("plan").?.object.get("decoders").?.integer);
        const files = parsed.value.object.get("files").?.array.items;
        try testing.expectEqualStrings("done", files[2].object.get("status").?.string);
        try testing.expect(std.mem.endsWith(u8, files[2].object.get("output").?.string, "/png/c.png"));
    }
}

test "batch: an output that fails stops the batch, and its stages are waited for" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buf: [128]u8 = undefined;
    const dir = try threeFiles(&tmp, &path_buf);
    var a: [8][]const u8 = undefined;
    var store: [4][256]u8 = undefined;
    const args = try args3(&a, &store, dir, "out");
    // Room for the plan line and little more: a pipe closed early, a full disk.
    var small: [200]u8 = undefined;
    var out: std.Io.Writer = .fixed(&small);
    var err: std.Io.Writer.Allocating = .init(testing.allocator);
    defer err.deinit();
    try testing.expectError(error.WriteFailed, cli.run(testing.allocator, testing.io, .{ .decoder = .in_process }, args, &out, &err.writer));
}

test "batch: a message loses the program's name, never the start of a file's" {
    try testing.expectEqualStrings("bear.ORF: no such file", withoutProgram("bayerz: bear.ORF: no such file"));
    try testing.expectEqualStrings("bear.ORF: no such file", withoutProgram("bear.ORF: no such file"));
}

test "batch: a file that fails does not stop the others; names that clash stop all" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buf: [128]u8 = undefined;
    const dir = try threeFiles(&tmp, &path_buf);
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "b.dng", .data = "not a raw file" });
    var a: [8][]const u8 = undefined;
    var store: [4][256]u8 = undefined;
    {
        var r = try runCli(try args3(&a, &store, dir, "out"));
        defer r.deinit();
        try testing.expectEqual(.failure, r.code);
        try expectContains(r.out.written(), "2 of 3 written in ");
        try expectContains(r.out.written(), "; 1 failed\n");
        try expectContains(r.err.written(), "/b.dng: ");
        try tmp.dir.access(testing.io, "out/a.jpg", .{});
        try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "out/b.jpg", .{}));
    }
    {
        var in1: [256]u8 = undefined;
        var in2: [256]u8 = undefined;
        var o: [256]u8 = undefined;
        try tmp.dir.createDirPath(testing.io, "x");
        const dng = try tmp.dir.readFileAlloc(testing.io, "a.dng", testing.allocator, .unlimited);
        defer testing.allocator.free(dng);
        try tmp.dir.writeFile(testing.io, .{ .sub_path = "x/a.dng", .data = dng });
        var r = try runCli(&.{ "render", try std.fmt.bufPrint(&in1, "{s}/a.dng", .{dir}), try std.fmt.bufPrint(&in2, "{s}/x/a.dng", .{dir}), "-o", try std.fmt.bufPrint(&o, "{s}/clash", .{dir}) });
        defer r.deinit();
        try testing.expectEqual(.usage, r.code);
        try expectContains(r.err.written(), "would both be written to");
    }
}

test "batch: options that belong to one mode, and Ctrl-C before anything starts" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buf: [128]u8 = undefined;
    const dir = try threeFiles(&tmp, &path_buf);
    var a: [8][]const u8 = undefined;
    var store: [4][256]u8 = undefined;
    const many = try args3(&a, &store, dir, "out");
    for ([_]struct { extra: []const []const u8, says: []const u8 }{
        .{ .extra = &.{ "--region", "0,0,4,4" }, .says = "--region is for one file" },
        .{ .extra = &.{ "--jobs", "0" }, .says = "--jobs is 1 to 64" },
        .{ .extra = &.{ "--memory-limit", "lots" }, .says = "--memory-limit is a size" },
        .{ .extra = &.{ "--set", "exposure.ev=11" }, .says = "--set exposure.ev=11: out of range" },
        .{ .extra = &.{ "--format", "jpeg", "--depth", "16" }, .says = "JPEG has 8 bits only" },
        .{ .extra = &.{ "--format", "webp", "--depth", "16" }, .says = "WebP has 8 bits only" },
    }) |c| {
        var all: std.ArrayList([]const u8) = .empty;
        defer all.deinit(testing.allocator);
        try all.appendSlice(testing.allocator, many);
        try all.appendSlice(testing.allocator, c.extra);
        var r = try runCli(all.items);
        defer r.deinit();
        try testing.expectEqual(.usage, r.code);
        try expectContains(r.err.written(), c.says);
    }
    // Nothing was written by a run refused before it started.
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "out/a.jpg", .{}));
    {
        var one: [256]u8 = undefined;
        var o: [256]u8 = undefined;
        var r = try runCli(&.{ "render", try std.fmt.bufPrint(&one, "{s}/a.dng", .{dir}), "-o", try std.fmt.bufPrint(&o, "{s}/a.png", .{dir}), "--jobs", "2" });
        defer r.deinit();
        try testing.expectEqual(.usage, r.code);
        try expectContains(r.err.written(), "--jobs and --memory-limit are for many files");
    }
    // Interrupted before the first file: none done, every one listed.
    var interrupt: cli.Interrupt = .{};
    interrupt.requested.store(true, .release);
    var r = try cli_testing.runWith(.{ .decoder = .in_process, .interrupt = &interrupt }, many);
    defer r.deinit();
    try testing.expectEqual(.failure, r.code);
    try expectContains(r.out.written(), "0 of 3 written in ");
    try expectContains(r.err.written(), "bayerz: interrupted; not done:\n");
    try expectContains(r.err.written(), "/c.dng\n");
    try testing.expect(!interrupt.armed.load(.acquire));
}
