const std = @import("std");
const linux = std.os.linux;
const testing = std.testing;
const core = @import("bz_core");
const dmabuf = @import("../wayland/dmabuf.zig");
const Feedback = dmabuf.Feedback;
const native = @import("builtin").cpu.arch.endian();

fn entry(format: u32, modifier: u64) [16]u8 {
    var e: [16]u8 = @splat(0xAA);
    std.mem.writeInt(u32, e[0..4], format, native);
    std.mem.writeInt(u64, e[8..16], modifier, native);
    return e;
}

fn indices(comptime list: []const u16) []const u8 {
    return std.mem.sliceAsBytes(list);
}

const dev = std.mem.toBytes(@as(u64, 0xe280));
const other = std.mem.toBytes(@as(u64, 0xe200));

test "a tranche on a device with linear ARGB8888 makes that device take it, from the next done" {
    var f: Feedback = .{};
    const three = entry(1, 0) ++ entry(dmabuf.argb8888, 7) ++ entry(dmabuf.argb8888, 0);
    f.onTableBytes(&three);
    f.onMainDevice(&dev);
    f.onTrancheDevice(&other);
    f.onTrancheFormats(indices(&.{ 0, 1 }));
    f.onTrancheDone();
    f.onTrancheDevice(&dev);
    f.onTrancheFormats(indices(&.{1}));
    f.onTrancheFormats(indices(&.{2}));
    f.onTrancheDone();
    try testing.expect(!f.takes(.{ 0xe280, null }));
    f.onDone();
    try testing.expect(f.takes(.{ 0xe280, null }));
    try testing.expect(!f.takes(.{ 0xe200, null }));
    try testing.expectEqual(null, f.last_error);

    // A new batch replaces it whole; the table stays the last one sent.
    f.onTrancheDevice(&other);
    f.onTrancheFormats(indices(&.{2}));
    f.onTrancheDone();
    f.onDone();
    try testing.expect(f.takes(.{ null, 0xe200 }));
    try testing.expect(!f.takes(.{ 0xe280, null }));
}

const table = entry(dmabuf.argb8888, 0);

test "what the compositor gets wrong is named and takes nothing" {
    const Case = struct { err: dmabuf.Error, run: *const fn (*Feedback) void };
    const cases = [_]Case{
        .{ .err = error.NoTable, .run = struct {
            fn f(fb: *Feedback) void {
                fb.onTrancheFormats(indices(&.{0}));
            }
        }.f },
        .{ .err = error.BadTable, .run = struct {
            fn f(fb: *Feedback) void {
                fb.onTableBytes(table[0..15]);
            }
        }.f },
        .{ .err = error.BadIndex, .run = struct {
            fn f(fb: *Feedback) void {
                fb.onTableBytes(&table);
                fb.onTrancheFormats(indices(&.{1}));
            }
        }.f },
        .{ .err = error.BadIndex, .run = struct {
            fn f(fb: *Feedback) void {
                fb.onTableBytes(&table);
                fb.onTrancheFormats(&.{0});
            }
        }.f },
        .{ .err = error.BadDevice, .run = struct {
            fn f(fb: *Feedback) void {
                fb.onMainDevice(dev[0..4]);
            }
        }.f },
    };
    for (cases) |c| {
        var f: Feedback = .{};
        c.run(&f);
        f.onTrancheDevice(&dev);
        f.onTableBytes(&table);
        f.onTrancheFormats(indices(&.{0}));
        f.onTrancheDone();
        f.onDone();
        try testing.expectEqual(c.err, f.last_error.?);
        try testing.expect(!f.takes(.{ 0xe280, null }));
        // The next batch, if right, is taken.
        f.onTrancheDevice(&dev);
        f.onTrancheFormats(indices(&.{0}));
        f.onTrancheDone();
        f.onDone();
        try testing.expect(f.takes(.{ 0xe280, null }));
    }
}

fn memfd(bytes: []const u8) !linux.fd_t {
    const rc = linux.memfd_create("table", linux.MFD.CLOEXEC);
    if (linux.errno(rc) != .SUCCESS) return error.SystemResources;
    const fd: linux.fd_t = @intCast(rc);
    var done: usize = 0;
    while (done < bytes.len) done += linux.write(fd, bytes[done..].ptr, bytes.len - done);
    return fd;
}

test "a table read from its descriptor across chunks; one shorter than said is refused" {
    const gpa = testing.allocator;
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(gpa);
    for (0..700) |i| try bytes.appendSlice(gpa, &entry(@intCast(i), 0));
    try bytes.appendSlice(gpa, &entry(dmabuf.argb8888, 0));
    const fd = try memfd(bytes.items);
    defer _ = linux.close(fd);
    var f: Feedback = .{};
    f.onTableFd(fd, @intCast(bytes.items.len));
    try testing.expectEqual(701, f.entries);
    try testing.expectEqual(1, f.match_count);
    try testing.expectEqual(700, f.matches[0]);

    f.onTableFd(fd, @intCast(bytes.items.len + 16));
    f.onDone();
    try testing.expectEqual(error.TableUnreadable, f.last_error.?);
    f.onTableFd(fd, dmabuf.max_table_bytes + 16);
    f.onDone();
    try testing.expectEqual(error.BadTable, f.last_error.?);
}

/// Feedback events from bytes: an opcode then its argument's bytes (a length byte first).
fn feed(_: std.mem.Allocator, bytes: []const u8) !void {
    var f: Feedback = .{};
    var i: usize = 0;
    while (i < bytes.len) {
        const op = bytes[i];
        i += 1;
        const n: usize = if (i < bytes.len) @min(bytes[i], bytes.len - i - 1) else 0;
        const arg = if (i < bytes.len) bytes[i + 1 ..][0..n] else bytes[0..0];
        i += if (i < bytes.len) 1 + n else 0;
        switch (op % 6) {
            0 => f.onTableBytes(arg),
            1 => f.onMainDevice(arg),
            2 => f.onTrancheDevice(arg),
            3 => f.onTrancheFormats(arg),
            4 => f.onTrancheDone(),
            else => f.onDone(),
        }
        if (f.device_count > dmabuf.max_devices or f.match_count > dmabuf.max_matches) @panic("over the bounds");
        if (f.last_error != null and f.device_count != 0) @panic("devices from a batch with an error");
    }
}

test "any feedback bytes are handled safely (fuzz)" {
    const seed = [_]u8{ 0, 16 } ++ table ++ [_]u8{ 2, 8 } ++ dev ++ [_]u8{ 3, 2, 0, 0, 4, 0, 5, 0 };
    try feed(testing.allocator, &seed);
    // An argument of 255 bytes (the length byte's largest) moves past it whole.
    try feed(testing.allocator, &([_]u8{ 0, 255 } ++ @as([255]u8, @splat(7)) ++ [_]u8{5}));
    // Nothing here allocates; the fuzz target is the whole check.
    try core.testing.fuzzParser(feed, &.{&seed});
}
