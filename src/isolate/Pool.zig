//! Warm helpers: each a `bayerz-decode --serve` process with its channel, started when first
//! needed (up to `size` at once) and kept for the next file. Safe to use from several threads:
//! each request takes an idle helper, or starts one, or waits for one.
//!
//! A helper that times out is killed. One that dies (a crash, or its sandbox killing it) or
//! breaks the protocol is reaped and not asked again; the next request starts a new one. The
//! failure is the request's alone: a file that kills its helper cannot be read, nothing else
//! is affected.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Isolation = @import("Isolation.zig");
const Channel = @import("Channel.zig");
const Pool = @This();

gpa: Allocator,
io: std.Io,
options: Options,
mutex: std.Io.Mutex = .init,
/// Signaled when a helper becomes idle or a slot empty.
changed: std.Io.Condition = .init,
slots: []Slot,

pub const Options = struct {
    /// The helper's command line, `.{ path, "--serve" }` (copied by `init`).
    argv: []const []const u8,
    /// Most helpers alive at once: the files decoded at the same time.
    size: u16,
    /// How long one request may take, in milliseconds.
    timeout_ms: u32 = 60_000,
    /// Where the helpers' stderr goes (only a crash writes there).
    stderr: enum { ignore, inherit } = .ignore,
};

const Slot = struct {
    state: enum { empty, idle, busy } = .empty,
    child: std.process.Child = undefined,
    iso: Isolation = undefined,
};

pub const Error = error{
    /// The helper died on this file: a crash, or its sandbox killed it. The report says which.
    HelperCrashed,
    /// No helper could be started.
    HelperUnavailable,
} || Isolation.Error;

pub const Decoded = Isolation.Decoded;
pub const Report = Isolation.Report;

/// A pool of at most `options.size` helpers; none started yet. `options.argv` is copied.
pub fn init(gpa: Allocator, io: std.Io, options: Options) Allocator.Error!Pool {
    std.debug.assert(options.size >= 1);
    const slots = try gpa.alloc(Slot, options.size);
    errdefer gpa.free(slots);
    @memset(slots, .{});
    var copy = options;
    copy.argv = try dupeArgv(gpa, options.argv);
    return .{ .gpa = gpa, .io = io, .options = copy, .slots = slots };
}

fn dupeArgv(gpa: Allocator, argv: []const []const u8) Allocator.Error![]const []const u8 {
    const out = try gpa.alloc([]const u8, argv.len);
    var n: usize = 0;
    errdefer {
        for (out[0..n]) |a| gpa.free(a);
        gpa.free(out);
    }
    for (argv) |a| {
        out[n] = try gpa.dupe(u8, a);
        n += 1;
    }
    return out;
}

/// Stops every helper and frees the pool. No request may be running.
pub fn deinit(pool: *Pool) void {
    _ = pool.stop();
    for (pool.options.argv) |a| pool.gpa.free(a);
    pool.gpa.free(pool.options.argv);
    pool.gpa.free(pool.slots);
    pool.* = undefined;
}

/// Stops every helper: each sees its channel close, and exits. Returns whether all of them
/// exited with code 0 (a helper built with safety checks exits 70 when it leaked). No
/// request may be running; the pool starts new helpers if asked again.
pub fn stop(pool: *Pool) bool {
    var clean = true;
    for (pool.slots) |*s| switch (s.state) {
        .empty => {},
        .idle => {
            s.iso.backend.helper.close();
            const term = s.child.wait(pool.io) catch null;
            if (term == null or !term.?.success()) clean = false;
            s.state = .empty;
        },
        .busy => unreachable,
    };
    return clean;
}

/// Reads the RAW file `file` through a helper. See `Isolation.decode`.
pub fn decode(pool: *Pool, gpa: Allocator, file: std.Io.File, report: ?*Report) Error!Decoded {
    const Op = struct {
        gpa: Allocator,
        file: std.Io.File,
        report: ?*Report,
        fn run(o: @This(), iso: *Isolation, io: std.Io) Isolation.Error!Decoded {
            return iso.decode(o.gpa, io, o.file, o.report);
        }
    };
    return pool.call(Decoded, report, Op{ .gpa = gpa, .file = file, .report = report });
}

/// Describes `file` through a helper. See `Isolation.describe`.
pub fn describe(pool: *Pool, gpa: Allocator, file: std.Io.File, options: Isolation.Describe, report: ?*Report) Error!Isolation.Document {
    const Op = struct {
        gpa: Allocator,
        file: std.Io.File,
        options: Isolation.Describe,
        report: ?*Report,
        fn run(o: @This(), iso: *Isolation, io: std.Io) Isolation.Error!Isolation.Document {
            return iso.describe(o.gpa, io, o.file, o.options, o.report);
        }
    };
    return pool.call(Isolation.Document, report, Op{ .gpa = gpa, .file = file, .options = options, .report = report });
}

/// Finds the largest JPEG embedded in `file` through a helper. See `Isolation.preview`.
pub fn preview(pool: *Pool, gpa: Allocator, file: std.Io.File, report: ?*Report) Error!?Isolation.Preview {
    const Op = struct {
        gpa: Allocator,
        file: std.Io.File,
        report: ?*Report,
        fn run(o: @This(), iso: *Isolation, io: std.Io) Isolation.Error!?Isolation.Preview {
            return iso.preview(o.gpa, io, o.file, o.report);
        }
    };
    return pool.call(?Isolation.Preview, report, Op{ .gpa = gpa, .file = file, .report = report });
}

/// Runs `op` on an idle helper; a helper that failed is replaced (see the top).
fn call(pool: *Pool, comptime T: type, report: ?*Report, op: anytype) Error!T {
    const slot = try pool.acquire(report);
    if (op.run(&slot.iso, pool.io)) |v| {
        pool.release(slot);
        return v;
    } else |err| switch (err) {
        error.HelperGone => {
            // It is dying or dead: reap it, and say how it ended.
            const term = slot.child.wait(pool.io) catch null;
            pool.discard(slot);
            if (report) |r| r.diagnostic = .{ .reason = ending(term) };
            return error.HelperCrashed;
        },
        error.TimedOut, error.HelperFailed => {
            slot.child.kill(pool.io);
            pool.discard(slot);
            return err;
        },
        // The file's failures: the helper is fine.
        else => {
            pool.release(slot);
            return err;
        },
    }
}

fn ending(term: ?std.process.Child.Term) []const u8 {
    const t = term orelse return "helper died";
    return switch (t) {
        .signal => |sig| if (sig == .SYS) "helper killed by its sandbox (a forbidden system call)" else "helper crashed",
        .exited => "helper exited",
        else => "helper died",
    };
}

/// An idle helper, marked busy: started when there is room, else waited for.
fn acquire(pool: *Pool, report: ?*Report) Error!*Slot {
    const io = pool.io;
    pool.mutex.lockUncancelable(io);
    const slot = while (true) {
        var free: ?*Slot = null;
        for (pool.slots) |*s| switch (s.state) {
            .idle => {
                s.state = .busy;
                pool.mutex.unlock(io);
                return s;
            },
            .empty => free = free orelse s,
            .busy => {},
        };
        if (free) |s| {
            s.state = .busy;
            break s;
        }
        pool.changed.waitUncancelable(io, &pool.mutex);
    };
    pool.mutex.unlock(io);
    pool.start(slot) catch {
        pool.empty(slot);
        if (report) |r| r.diagnostic = .{ .reason = "cannot start the helper" };
        return error.HelperUnavailable;
    };
    return slot;
}

/// Starts a helper in `slot` (marked busy, empty until now).
fn start(pool: *Pool, slot: *Slot) !void {
    const ends = try Channel.pair();
    defer ends[1].close(); // the child has its copy
    errdefer ends[0].close();
    slot.child = try std.process.spawn(pool.io, .{
        .argv = pool.options.argv,
        .stdin = .{ .file = .{ .handle = ends[1].fd, .flags = .{ .nonblocking = false } } },
        .stdout = .ignore,
        .stderr = switch (pool.options.stderr) {
            .ignore => .ignore,
            .inherit => .inherit,
        },
    });
    slot.iso = .init(.{ .helper = ends[0] });
    slot.iso.timeout_ms = pool.options.timeout_ms;
}

fn release(pool: *Pool, slot: *Slot) void {
    pool.mutex.lockUncancelable(pool.io);
    slot.state = .idle;
    pool.mutex.unlock(pool.io);
    pool.changed.signal(pool.io);
}

/// Empties `slot`, whose helper is gone: closes its channel.
fn discard(pool: *Pool, slot: *Slot) void {
    slot.iso.backend.helper.close();
    pool.empty(slot);
}

fn empty(pool: *Pool, slot: *Slot) void {
    pool.mutex.lockUncancelable(pool.io);
    slot.state = .empty;
    slot.iso = undefined;
    pool.mutex.unlock(pool.io);
    pool.changed.signal(pool.io);
}
