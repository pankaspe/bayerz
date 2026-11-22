//! Fixed-layout encoding of plain values: integers, floats, bools, enums, arrays, optionals
//! and structs of these, in field order, little-endian, no padding. A type's size and a hash
//! of its layout are known at compile time, so a message's layout is defined once, by its Zig
//! type, and a reader built from other sources notices the difference.
//!
//! Decoding checks what the bytes can say on their own: bools are 0 or 1, exhaustive enums
//! hold one of their values, an absent optional's bytes are zero. An enum takes the whole
//! bytes its tag needs. What the values mean is
//! the caller's to check.

const std = @import("std");

/// Why bytes are not a value of the type.
pub const Error = error{InvalidMessage};

/// Bytes `T` takes.
pub fn size(comptime T: type) comptime_int {
    return comptime switch (@typeInfo(T)) {
        .bool => 1,
        .int => |i| blk: {
            if (i.bits % 8 != 0) @compileError("wire: integers are whole bytes: " ++ @typeName(T));
            break :blk i.bits / 8;
        },
        .float => |f| f.bits / 8,
        .@"enum" => |e| size(std.math.ByteAlignedInt(e.tag_type)),
        .array => |a| a.len * size(a.child),
        .optional => |o| 1 + size(o.child),
        .@"struct" => |s| blk: {
            var n: usize = 0;
            for (s.field_types) |F| n += size(F);
            break :blk n;
        },
        else => @compileError("wire: type not encodable: " ++ @typeName(T)),
    };
}

/// Writes `value` as `size(T)` bytes.
pub fn encode(comptime T: type, value: T, out: *[size(T)]u8) void {
    switch (@typeInfo(T)) {
        .bool => out[0] = @intFromBool(value),
        .int => std.mem.writeInt(T, out, value, .little),
        .float => |f| std.mem.writeInt(@Int(.unsigned, f.bits), out, @bitCast(value), .little),
        .@"enum" => |e| encode(std.math.ByteAlignedInt(e.tag_type), @backingInt(value), out),
        .array => |a| {
            const n = comptime size(a.child);
            for (value, 0..) |v, k| encode(a.child, v, out[k * n ..][0..n]);
        },
        .optional => |o| {
            if (value) |v| {
                out[0] = 1;
                encode(o.child, v, out[1..]);
            } else @memset(out, 0);
        },
        .@"struct" => |s| {
            comptime var at: usize = 0;
            inline for (s.field_names, s.field_types) |name, F| {
                encode(F, @field(value, name), out[at..][0..comptime size(F)]);
                at += comptime size(F);
            }
        },
        else => comptime unreachable,
    }
}

/// Reads a `T` from `size(T)` bytes.
pub fn decode(comptime T: type, bytes: *const [size(T)]u8) Error!T {
    switch (@typeInfo(T)) {
        .bool => return switch (bytes[0]) {
            0 => false,
            1 => true,
            else => error.InvalidMessage,
        },
        .int => return std.mem.readInt(T, bytes, .little),
        .float => |f| return @bitCast(std.mem.readInt(@Int(.unsigned, f.bits), bytes, .little)),
        .@"enum" => |e| {
            const wide = try decode(std.math.ByteAlignedInt(e.tag_type), bytes);
            const tag = std.math.cast(e.tag_type, wide) orelse return error.InvalidMessage;
            return switch (e.mode) {
                .nonexhaustive => @fromBackingInt(tag),
                .exhaustive => std.enums.fromInt(T, tag) orelse error.InvalidMessage,
            };
        },
        .array => |a| {
            var out: T = undefined;
            const n = comptime size(a.child);
            for (&out, 0..) |*v, k| v.* = try decode(a.child, bytes[k * n ..][0..n]);
            return out;
        },
        .optional => |o| return switch (bytes[0]) {
            0 => if (std.mem.allEqual(u8, bytes[1..], 0)) null else error.InvalidMessage,
            1 => try decode(o.child, bytes[1..]),
            else => error.InvalidMessage,
        },
        .@"struct" => |s| {
            var out: T = undefined;
            comptime var at: usize = 0;
            inline for (s.field_names, s.field_types) |name, F| {
                @field(out, name) = try decode(F, bytes[at..][0..comptime size(F)]);
                at += comptime size(F);
            }
            return out;
        },
        else => comptime unreachable,
    }
}

/// FNV-1a 32 of a text describing `T`'s layout: field names, types, enum values, array
/// lengths. Changes whenever the encoding of `T` changes (and on renames).
pub fn layoutHash(comptime T: type) u32 {
    return comptime blk: {
        @setEvalBranchQuota(100_000);
        const text = describe(T);
        var h: u32 = 0x811c9dc5;
        for (text) |c| h = (h ^ c) *% 0x01000193;
        break :blk h;
    };
}

fn describe(comptime T: type) []const u8 {
    return comptime switch (@typeInfo(T)) {
        .bool, .int, .float => @typeName(T),
        .@"enum" => |e| blk: {
            var s: []const u8 = "enum(" ++ @typeName(e.tag_type) ++ (if (e.mode == .exhaustive) ")" else ",_)") ++ "{";
            for (e.field_names, e.field_values) |name, value| s = s ++ name ++ std.fmt.comptimePrint("={d},", .{value});
            break :blk s ++ "}";
        },
        .array => |a| std.fmt.comptimePrint("[{d}]", .{a.len}) ++ describe(a.child),
        .optional => |o| "?" ++ describe(o.child),
        .@"struct" => |st| blk: {
            var s: []const u8 = "struct{";
            for (st.field_names, st.field_types) |name, F| s = s ++ name ++ ":" ++ describe(F) ++ ",";
            break :blk s ++ "}";
        },
        else => @compileError("wire: type not encodable: " ++ @typeName(T)),
    };
}

const testing = std.testing;

const Shade = enum(u8) { dark, light };
const Code = enum(u16) { a = 1, b = 7, _ };
const Sample = struct {
    flag: bool,
    count: u32,
    delta: i16,
    gain: f32,
    exact: f64,
    shade: Shade,
    code: Code,
    some: ?u16,
    none: ?u16,
    list: [3]u8,
    inner: struct { x: u8, y: ?Shade },
};

const sample: Sample = .{
    .flag = true,
    .count = 0x01020304,
    .delta = -2,
    .gain = 1.5,
    .exact = -0.25,
    .shade = .light,
    .code = @fromBackingInt(9),
    .some = 0xabcd,
    .none = null,
    .list = .{ 7, 8, 9 },
    .inner = .{ .x = 5, .y = .dark },
};

test "size is the sum of the fields, no padding" {
    try testing.expectEqual(1 + 4 + 2 + 4 + 8 + 1 + 2 + 3 + 3 + 3 + (1 + 2), size(Sample));
}

test "round trip, little-endian, in field order" {
    var bytes: [size(Sample)]u8 = undefined;
    encode(Sample, sample, &bytes);
    try testing.expectEqualSlices(u8, &.{ 1, 4, 3, 2, 1, 0xfe, 0xff }, bytes[0..7]);
    const back = try decode(Sample, &bytes);
    try testing.expectEqualDeep(sample, back);
}

test "decoding rejects what no value encodes to" {
    var good: [size(Sample)]u8 = undefined;
    encode(Sample, sample, &good);
    const offsets = struct {
        const flag = 0;
        const shade = 1 + 4 + 2 + 4 + 8;
        const none = shade + 1 + 2 + 3;
        const inner_y = size(Sample) - 2;
    };
    var bad = good;
    bad[offsets.flag] = 2;
    try testing.expectError(error.InvalidMessage, decode(Sample, &bad));
    bad = good;
    bad[offsets.shade] = 2; // not a Shade
    try testing.expectError(error.InvalidMessage, decode(Sample, &bad));
    bad = good;
    bad[offsets.none] = 2; // optional tag neither 0 nor 1
    try testing.expectError(error.InvalidMessage, decode(Sample, &bad));
    bad = good;
    bad[offsets.none + 2] = 1; // absent, but its bytes are not zero
    try testing.expectError(error.InvalidMessage, decode(Sample, &bad));
    bad = good;
    bad[offsets.inner_y + 1] = 9; // present, not a Shade
    try testing.expectError(error.InvalidMessage, decode(Sample, &bad));
}

test "the layout hash follows the layout" {
    const A = struct { x: u32, y: u8 };
    const B = struct { x: u32, y: u16 };
    const C = struct { y: u8, x: u32 };
    const D = struct { x: u32, z: u8 };
    try testing.expectEqual(layoutHash(A), layoutHash(struct { x: u32, y: u8 }));
    try testing.expect(layoutHash(A) != layoutHash(B));
    try testing.expect(layoutHash(A) != layoutHash(C));
    try testing.expect(layoutHash(A) != layoutHash(D));
    try testing.expect(layoutHash(enum(u8) { a, b }) != layoutHash(enum(u8) { a, c }));
    try testing.expect(layoutHash(enum(u8) { a, b }) != layoutHash(enum(u8) { a, b, _ }));
}

test "fuzz decoding" {
    const Target = struct {
        fn one(_: void, smith: *testing.Smith) anyerror!void {
            var bytes: [size(Sample)]u8 = @splat(0);
            _ = smith.slice(&bytes);
            const v = decode(Sample, &bytes) catch return;
            // What decodes encodes back to the same bytes.
            var again: [size(Sample)]u8 = undefined;
            encode(Sample, v, &again);
            try testing.expectEqualSlices(u8, &bytes, &again);
        }
    };
    try testing.fuzz({}, Target.one, .{});
}
