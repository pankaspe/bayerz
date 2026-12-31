//! `bayerz-decode` as a real process. `--serve`: files decoded through it, in its sandbox,
//! arrive as `raw.load` reads them, its payloads cross the process boundary in sealed shared
//! memory, and it exits cleanly (no leak: exit code 0, not 70) when its channel closes.
//! `--check`: every forbidden action kills it. `isolate.Pool`: warm helpers shared by threads,
//! and a helper that crashes, hangs or talks nonsense costs its request only.

const std = @import("std");
const linux = @import("bz_core").linux;
const testing = std.testing;
const raw = @import("bz_raw");
const isolate = @import("bz_isolate");
const describe = @import("bz_describe");
const options = @import("options");

const Helper = struct {
    child: std.process.Child,
    channel: isolate.Channel,

    fn start() !Helper {
        const ends = try isolate.Channel.pair();
        errdefer ends[0].close();
        defer ends[1].close(); // the child has its copy
        const child = try std.process.spawn(testing.io, .{
            .argv = &.{ options.helper, "--serve" },
            .stdin = .{ .file = .{ .handle = ends[1].fd, .flags = .{ .nonblocking = false } } },
        });
        return .{ .child = child, .channel = ends[0] };
    }

    /// Closes the channel and waits: the helper must exit with 0.
    fn stop(h: *Helper) !void {
        h.channel.close();
        const term = try h.child.wait(testing.io);
        try testing.expectEqual(std.process.Child.Term{ .exited = 0 }, term);
    }
};

fn expectSame(iso: *isolate.Isolation, bytes: []const u8) !void {
    const gpa = testing.allocator;
    var want = try raw.load(gpa, testing.io, .init(bytes), null);
    defer want.deinit(gpa);
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "f", .data = bytes });
    const file = try tmp.dir.openFile(testing.io, "f", .{});
    defer file.close(testing.io);

    var got = try iso.decode(gpa, testing.io, file, null);
    defer got.deinit(gpa);
    try testing.expect(got.memory == .mapped);
    try testing.expectEqualSlices(u16, want.pixels, got.image.pixels);
    try testing.expectEqualSlices(f32, want.black.levels, got.image.black.levels);
    try testing.expectEqual(want.crop, got.image.crop);
    try testing.expectEqualDeep(want.color, got.image.color);
}

test "decoding through bayerz-decode --serve" {
    const gpa = testing.allocator;
    var h: Helper = try .start();
    var stopped = false;
    defer if (!stopped) {
        h.child.kill(testing.io);
        h.channel.close();
    };
    var iso: isolate.Isolation = .init(.{ .helper = h.channel });

    const px = try raw.testing.sensorPattern(gpa, 64, 48, 11);
    defer gpa.free(px);
    const orf = try raw.testing.compressedOrf(gpa, px, 64, 48);
    defer gpa.free(orf);
    try expectSame(&iso, orf);
    try expectSame(&iso, orf);

    // Lossless JPEG tiles decode on several threads: threads must work in the sandbox.
    const w = 512;
    const ht = 384;
    const v = try raw.testing.sensorPattern(gpa, w, ht, 2);
    defer gpa.free(v);
    const dng = try raw.testing.dngFile(gpa, v, .{ .width = w, .height = ht, .bits = 12, .compression = .lossless_jpeg, .tile = .{ 64, 64 } });
    defer gpa.free(dng);
    try expectSame(&iso, dng);

    // A failure keeps its kind and reason across the process boundary.
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "bad", .data = orf[0 .. orf.len - 100] });
    const bad = try tmp.dir.openFile(testing.io, "bad", .{});
    defer bad.close(testing.io);
    var report: isolate.Isolation.Report = .{};
    try testing.expectError(error.InvalidData, iso.decode(gpa, testing.io, bad, &report));
    try testing.expect(report.diagnostic.reason.len != 0);

    stopped = true;
    try h.stop();
}

test "a helper not started on a socket fails, not hangs" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "f", .data = "x" });
    const file = try tmp.dir.openFile(testing.io, "f", .{});
    defer file.close(testing.io);
    var child = try std.process.spawn(testing.io, .{ .argv = &.{ options.helper, "--serve" }, .stdin = .{ .file = file } });
    try testing.expectEqual(std.process.Child.Term{ .exited = 1 }, try child.wait(testing.io));
}

fn runCheck(name: []const u8) !std.process.Child.Term {
    var child = try std.process.spawn(testing.io, .{ .argv = &.{ options.helper, "--check", name }, .stderr = .ignore });
    return child.wait(testing.io);
}

test "the sandbox kills the helper on any forbidden call" {
    for ([_][]const u8{ "open", "stat", "socket", "exec", "fork", "exec_memory", "write_channel", "signal" }) |name| {
        const term = try runCheck(name);
        testing.expectEqual(std.process.Child.Term{ .signal = .SYS }, term) catch |err| {
            std.debug.print("check {s}: {f}\n", .{ name, term });
            return err;
        };
    }
}

test "each layer holds alone, and what the helper does is allowed" {
    for ([_][]const u8{ "landlock", "limits", "allowed" }) |name| {
        const term = try runCheck(name);
        testing.expectEqual(std.process.Child.Term{ .exited = 0 }, term) catch |err| {
            std.debug.print("check {s}: {f}\n", .{ name, term });
            return err;
        };
    }
}

/// A file in a temporary directory, open for reading.
const TmpFile = struct {
    tmp: testing.TmpDir,
    file: std.Io.File,

    fn init(f: *TmpFile, bytes: []const u8) !void {
        f.tmp = testing.tmpDir(.{});
        errdefer f.tmp.cleanup();
        try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "f", .data = bytes });
        f.file = try f.tmp.dir.openFile(testing.io, "f", .{});
    }

    fn deinit(f: *TmpFile) void {
        f.file.close(testing.io);
        f.tmp.cleanup();
    }
};

fn smallOrf(gpa: std.mem.Allocator, seed: u64) ![]u8 {
    const px = try raw.testing.sensorPattern(gpa, 64, 48, seed);
    defer gpa.free(px);
    return raw.testing.compressedOrf(gpa, px, 64, 48);
}

fn expectDecodes(pool: *isolate.Pool, file: std.Io.File, want: []const u16) !void {
    var d = try pool.decode(testing.allocator, file, null);
    defer d.deinit(testing.allocator);
    try testing.expectEqualSlices(u16, want, d.image.pixels);
}

test "a pool keeps its helper warm" {
    const gpa = testing.allocator;
    var pool: isolate.Pool = try .init(gpa, testing.io, .{ .argv = &.{ options.helper, "--serve" }, .size = 2 });
    defer pool.deinit();
    const orf = try smallOrf(gpa, 1);
    defer gpa.free(orf);
    var want = try raw.load(gpa, testing.io, .init(orf), null);
    defer want.deinit(gpa);
    var f: TmpFile = undefined;
    try f.init(orf);
    defer f.deinit();

    try expectDecodes(&pool, f.file, want.pixels);
    const first = pool.slots[0].child.id;
    for (0..5) |_| try expectDecodes(&pool, f.file, want.pixels);
    // One request at a time: the same process answered them all.
    try testing.expectEqual(first, pool.slots[0].child.id);
    try testing.expectEqual(.empty, pool.slots[1].state);
}

const Shared = struct {
    pool: *isolate.Pool,
    file: std.Io.File,
    want: []const u16,
    failures: std.atomic.Value(u32) = .init(0),

    fn run(s: *Shared) void {
        for (0..4) |_| expectDecodes(s.pool, s.file, s.want) catch {
            _ = s.failures.fetchAdd(1, .monotonic);
        };
    }
};

test "threads share a pool: every file decoded right, at most size helpers" {
    const gpa = testing.allocator;
    var pool: isolate.Pool = try .init(gpa, testing.io, .{ .argv = &.{ options.helper, "--serve" }, .size = 3 });
    defer pool.deinit();
    const orf = try smallOrf(gpa, 2);
    defer gpa.free(orf);
    var want = try raw.load(gpa, testing.io, .init(orf), null);
    defer want.deinit(gpa);
    var f: TmpFile = undefined;
    try f.init(orf);
    defer f.deinit();

    var shared: Shared = .{ .pool = &pool, .file = f.file, .want = want.pixels };
    var threads: [6]std.Thread = undefined;
    for (&threads) |*t| t.* = try std.Thread.spawn(.{}, Shared.run, .{&shared});
    for (threads) |t| t.join();
    try testing.expectEqual(@as(u32, 0), shared.failures.load(.monotonic));
    for (pool.slots) |slot| try testing.expect(slot.state != .busy);
}

test "a helper that crashes, hangs or talks nonsense costs its request only" {
    const gpa = testing.allocator;
    var pool: isolate.Pool = try .init(gpa, testing.io, .{ .argv = &.{options.fake_helper}, .size = 1, .timeout_ms = 300 });
    defer pool.deinit();
    const orf = try smallOrf(gpa, 3);
    defer gpa.free(orf);
    var want = try raw.load(gpa, testing.io, .init(orf), null);
    defer want.deinit(gpa);
    var good: TmpFile = undefined;
    try good.init(orf);
    defer good.deinit();

    const cases = [_]struct { head: []const u8, err: isolate.Pool.Error, reason: []const u8 }{
        .{ .head = "CRASH", .err = error.HelperCrashed, .reason = "helper killed by its sandbox (a forbidden system call)" },
        .{ .head = "HANG!", .err = error.TimedOut, .reason = "helper did not answer in time" },
        .{ .head = "GARBG", .err = error.HelperFailed, .reason = "helper sent a malformed reply" },
        // Gone from the channel, alive in fact: the pool must not wait for it.
        .{ .head = "CLOSE", .err = error.HelperCrashed, .reason = "helper crashed" },
        .{ .head = "EMPTY", .err = error.HelperCrashed, .reason = "helper crashed" },
    };
    try expectDecodes(&pool, good.file, want.pixels);
    for (cases) |c| {
        const before = pool.slots[0].child.id;
        var bad: TmpFile = undefined;
        try bad.init(c.head);
        defer bad.deinit();
        var report: isolate.Pool.Report = .{};
        try testing.expectError(c.err, pool.decode(gpa, bad.file, &report));
        try testing.expectEqualStrings(c.reason, report.diagnostic.reason);
        try testing.expectEqual(.empty, pool.slots[0].state);
        // The next file gets a new helper, and decodes.
        try expectDecodes(&pool, good.file, want.pixels);
        try testing.expect(pool.slots[0].child.id != before);
    }
}

test "stopping a helper that ignores its channel closing kills it, and says it was not clean" {
    const gpa = testing.allocator;
    var pool: isolate.Pool = try .init(gpa, testing.io, .{ .argv = &.{options.fake_helper}, .size = 1, .stop_grace_ms = 50 });
    defer pool.deinit();
    var deaf: TmpFile = undefined;
    try deaf.init("DEAF! not a RAW file");
    defer deaf.deinit();
    // The helper answers (a refusal: the file is no RAW) and stays warm.
    try testing.expect(std.meta.isError(pool.decode(gpa, deaf.file, null)));
    try testing.expectEqual(.idle, pool.slots[0].state);
    try testing.expect(!pool.stop());
    try testing.expectEqual(.empty, pool.slots[0].state);
}

test "a helper that cannot enter its sandbox is not the file's fault" {
    const gpa = testing.allocator;
    var pool: isolate.Pool = try .init(gpa, testing.io, .{ .argv = &.{options.fake_helper}, .size = 1 });
    defer pool.deinit();
    var bad: TmpFile = undefined;
    try bad.init("NOBOX");
    defer bad.deinit();
    var report: isolate.Pool.Report = .{};
    try testing.expectError(error.HelperUnavailable, pool.decode(gpa, bad.file, &report));
    try testing.expectEqualStrings("helper cannot enter its sandbox", report.diagnostic.reason);
}

test "a helper that cannot start is reported, and the pool stays usable" {
    var pool: isolate.Pool = try .init(testing.allocator, testing.io, .{ .argv = &.{"/nonexistent/bayerz-decode"}, .size = 1 });
    defer pool.deinit();
    var f: TmpFile = undefined;
    try f.init("x");
    defer f.deinit();
    for (0..2) |_| {
        var report: isolate.Pool.Report = .{};
        try testing.expectError(error.HelperUnavailable, pool.decode(testing.allocator, f.file, &report));
        try testing.expectEqualStrings("cannot start the helper", report.diagnostic.reason);
    }
}

test "descriptions and previews through the sandboxed helper are the ones written here" {
    const gpa = testing.allocator;
    var pool: isolate.Pool = try .init(gpa, testing.io, .{ .argv = &.{ options.helper, "--serve" }, .size = 1 });
    defer pool.deinit();
    const orf = try raw.testing.omSystemOrf(gpa);
    defer gpa.free(orf);
    var f: TmpFile = undefined;
    try f.init(orf);
    defer f.deinit();
    const m = try raw.Metadata.read(.init(orf), null);
    for ([_]isolate.Isolation.Describe{ .{}, .{ .json = true }, .{ .structure = true }, .{ .structure = true, .json = true } }) |o| {
        var want: std.Io.Writer.Allocating = .init(gpa);
        defer want.deinit();
        try describe.write(&want.writer, .{ .structure = o.structure, .json = o.json }, orf.len, m);
        var doc = try pool.describe(gpa, f.file, o, null);
        defer doc.deinit(gpa);
        try testing.expectEqualStrings(want.written(), doc.bytes);
        try testing.expect(doc.memory == .mapped);
    }
    const p = (try pool.preview(gpa, f.file, null)).?;
    try testing.expectEqual(raw.previews.find(m).largest().?, p);
    try testing.expect(pool.stop());
}

test "a helper killed while idle is replaced, the next file is not blamed" {
    const gpa = testing.allocator;
    var pool: isolate.Pool = try .init(gpa, testing.io, .{ .argv = &.{ options.helper, "--serve" }, .size = 1 });
    defer pool.deinit();
    const orf = try smallOrf(gpa, 3);
    defer gpa.free(orf);
    var want = try raw.load(gpa, testing.io, .init(orf), null);
    defer want.deinit(gpa);
    var f: TmpFile = undefined;
    try f.init(orf);
    defer f.deinit();

    try expectDecodes(&pool, f.file, want.pixels);
    const pid = pool.slots[0].child.id.?;
    _ = linux.kill(pid, .KILL);
    // Until it is a zombie its channel may still look alive.
    var info: linux.siginfo_t = undefined;
    _ = linux.waitid(.PID, pid, &info, linux.W.EXITED | linux.W.NOWAIT, null);
    try expectDecodes(&pool, f.file, want.pixels);
    try testing.expect(pool.slots[0].child.id.? != pid);
}
