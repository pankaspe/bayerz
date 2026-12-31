const std = @import("std");
const builtin = @import("builtin");
const linux = @import("bz_core").linux;
const wire = @import("../wayland/wire.zig");
const testing = std.testing;

const native = builtin.cpu.arch.endian();

const Thing = struct {
    pub const name = "thing";
    pub const version = 1;
};

const Every = struct {
    i: i32,
    u: u32,
    f: wire.Fixed,
    s: wire.String,
    ns: ?wire.String,
    a: wire.Array,
    o: wire.Id(Thing),
    no: ?wire.Id(Thing),
    n: wire.NewId(Thing),
    fd: wire.Fd,
    b: wire.UntypedNewId,
};

fn words(comptime n: usize, bytes: []const u8) [n]u32 {
    var out: [n]u32 = undefined;
    for (&out, 0..) |*w, i| w.* = std.mem.readInt(u32, bytes[i * 4 ..][0..4], native);
    return out;
}

test "every argument type encodes as the protocol says and decodes back" {
    const args: Every = .{
        .i = -5,
        .u = 0xdead_beef,
        .f = .fromFloat(-1.5),
        .s = "abc",
        .ns = null,
        .a = "hello",
        .o = @fromBackingInt(@intCast(7)),
        .no = null,
        .n = .{ .id = @fromBackingInt(@intCast(9)) },
        .fd = .{ .raw = 42 },
        .b = .{ .interface = "wl_shm", .version = 2, .id = 10 },
    };
    const size = try wire.encodedSize(Every, args);
    var buf: [128]u8 = undefined;
    var fds: [1]linux.fd_t = undefined;
    try wire.encode(Every, buf[0..size], 3, 4, args, &fds);
    try testing.expectEqual(@as(usize, 76), size);
    try testing.expectEqual(@as(linux.fd_t, 42), fds[0]);

    const expected = [_]u32{
        3,                                       @as(u32, 76) << 16 | 4,
        @bitCast(@as(i32, -5)),                  0xdead_beef,
        @bitCast(@as(i32, -384)),                4,
        std.mem.readInt(u32, "abc\x00", native),
        0, // null string
        5,
        std.mem.readInt(u32, "hell", native),
        std.mem.readInt(u32, "o\x00\x00\x00", native),
        7,
        0,
        9,
        7,
        std.mem.readInt(u32, "wl_s", native),
        std.mem.readInt(u32, "hm\x00\x00", native),
        2,
        10,
    };
    try testing.expectEqualSlices(u32, &expected, &words(expected.len, buf[0..size]));

    const h = wire.Header.read(buf[0..8]);
    try testing.expectEqual(wire.Header{ .object = 3, .opcode = 4, .size = 76 }, h);

    var q: wire.FdQueue = .{};
    q.push(42);
    const back = try wire.decode(Every, buf[8..size], &q);
    try testing.expectEqual(@as(usize, 0), q.len);
    try testing.expectEqual(args.i, back.i);
    try testing.expectEqual(args.u, back.u);
    try testing.expectEqual(@as(f64, -1.5), back.f.toFloat());
    try testing.expectEqualStrings("abc", back.s);
    try testing.expectEqual(null, back.ns);
    try testing.expectEqualStrings("hello", back.a);
    try testing.expectEqual(args.o, back.o);
    try testing.expectEqual(null, back.no);
    try testing.expectEqual(args.n.id, back.n.id);
    try testing.expectEqual(@as(linux.fd_t, 42), back.fd.raw);
    try testing.expectEqualStrings("wl_shm", back.b.interface);
    try testing.expectEqual(@as(u32, 10), back.b.id);
}

test "fixed point is 24.8" {
    try testing.expectEqual(@as(i32, 256), @backingInt(wire.Fixed.fromInt(1)));
    try testing.expectEqual(@as(f64, 0.5), wire.Fixed.fromFloat(0.5).toFloat());
    try testing.expectEqual(@as(f64, -0.00390625), (@as(wire.Fixed, @fromBackingInt(@intCast(-1)))).toFloat());
    try testing.expectEqual(@as(i32, std.math.maxInt(i32)), @backingInt(wire.Fixed.fromFloat(1e12)));
}

test "header sizes that no message has" {
    try testing.expect((wire.Header{ .object = 1, .opcode = 0, .size = 8 }).sizeValid());
    try testing.expect((wire.Header{ .object = 1, .opcode = 0, .size = 4096 }).sizeValid());
    try testing.expect(!(wire.Header{ .object = 1, .opcode = 0, .size = 4 }).sizeValid());
    try testing.expect(!(wire.Header{ .object = 1, .opcode = 0, .size = 10 }).sizeValid());
    try testing.expect(!(wire.Header{ .object = 1, .opcode = 0, .size = 4100 }).sizeValid());
}

fn body(comptime ws: []const u32) [ws.len * 4]u8 {
    var out: [ws.len * 4]u8 = undefined;
    for (ws, 0..) |w, i| std.mem.writeInt(u32, out[i * 4 ..][0..4], w, native);
    return out;
}

const Str = struct { s: wire.String };
const OptStr = struct { s: ?wire.String };
const Arr = struct { a: wire.Array };
const Two = struct { a: u32, b: u32 };
const Obj = struct { o: wire.Id(Thing) };
const New = struct { n: wire.NewId(Thing) };
const Fds = struct { a: wire.Fd, x: u32, b: wire.Fd };

test "malformed arguments are refused" {
    var q: wire.FdQueue = .{};
    const word = std.mem.readInt(u32, "ab\x00\x00", native);
    // A string must end with its NUL, have no other, and be present when required.
    try testing.expectError(error.BadString, wire.decode(Str, &body(&.{ 2, std.mem.readInt(u32, "ab\x00\x00", native) }), &q));
    try testing.expectError(error.BadString, wire.decode(Str, &body(&.{ 3, std.mem.readInt(u32, "a\x00b\x00", native) }), &q));
    try testing.expectError(error.BadString, wire.decode(Str, &body(&.{0}), &q));
    try testing.expectEqualStrings("ab", (try wire.decode(Str, &body(&.{ 3, word }), &q)).s);
    try testing.expectEqual(null, (try wire.decode(OptStr, &body(&.{0}), &q)).s);
    // Lengths beyond the message, short padding, missing or extra words.
    try testing.expectError(error.BadLength, wire.decode(Str, &body(&.{ 9, word }), &q));
    try testing.expectError(error.BadLength, wire.decode(Str, &body(&.{0xffff_ffff}), &q));
    try testing.expectError(error.BadLength, wire.decode(Arr, &body(&.{ 5, word }), &q));
    try testing.expectError(error.BadLength, wire.decode(Arr, &body(&.{0xffff_fffd}), &q));
    try testing.expectError(error.BadLength, wire.decode(Two, &body(&.{1}), &q));
    try testing.expectError(error.BadLength, wire.decode(Two, &body(&.{ 1, 2, 3 }), &q));
    try testing.expectError(error.BadLength, wire.decode(Two, "\x01\x00\x00\x00\x02\x00", &q));
    // Required objects and new ids are never 0.
    try testing.expectError(error.NullObject, wire.decode(Obj, &body(&.{0}), &q));
    try testing.expectError(error.NullObject, wire.decode(New, &body(&.{0}), &q));
}

test "descriptors are taken only by a whole good message, in order" {
    var q: wire.FdQueue = .{};
    q.push(10);
    // One descriptor queued, two needed: nothing is taken.
    try testing.expectError(error.MissingFd, wire.decode(Fds, &body(&.{5}), &q));
    try testing.expectEqual(@as(usize, 1), q.len);
    q.push(11);
    // Bad bytes after the descriptors: nothing is taken either.
    try testing.expectError(error.BadLength, wire.decode(Fds, &body(&.{ 5, 6 }), &q));
    try testing.expectEqual(@as(usize, 2), q.len);
    const got = try wire.decode(Fds, &body(&.{5}), &q);
    try testing.expectEqual(@as(linux.fd_t, 10), got.a.raw);
    try testing.expectEqual(@as(linux.fd_t, 11), got.b.raw);
    try testing.expectEqual(@as(usize, 0), q.len);
}

test "the descriptor queue wraps around" {
    var q: wire.FdQueue = .{};
    for (0..3) |round| {
        for (0..wire.FdQueue.capacity) |i| q.push(@intCast(i + round));
        try testing.expectEqual(@as(usize, 0), q.free());
        for (0..wire.FdQueue.capacity) |i| {
            const got = try wire.decode(struct { fd: wire.Fd }, "", &q);
            try testing.expectEqual(@as(linux.fd_t, @intCast(i + round)), got.fd.raw);
        }
    }
}

test "requests the protocol cannot carry are refused" {
    var long: [wire.max_message]u8 = @splat('x');
    try testing.expectError(error.MessageTooLarge, wire.encodedSize(Arr, .{ .a = &long }));
    try testing.expectEqual(@as(usize, wire.max_message), try wire.encodedSize(Arr, .{ .a = long[0 .. wire.max_message - 12] }));
    var buf: [16]u8 = undefined;
    try testing.expectError(error.BadString, wire.encode(Str, buf[0..16], 1, 0, .{ .s = "a\x00b" }, &.{}));
}
