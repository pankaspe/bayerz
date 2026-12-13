//! Tests of the EXIF writer: the stream read back by a minimal reader of its own (the RAW
//! parser reads the files the commands write, in the CLI's tests).

const std = @import("std");
const testing = std.testing;
const exif = @import("../exif.zig");

/// A stream's directory at `at`: its entries, read back.
const Read = struct {
    bytes: []const u8,

    fn u16At(r: Read, at: usize) u16 {
        return std.mem.readInt(u16, r.bytes[at..][0..2], .little);
    }
    fn u32At(r: Read, at: usize) u32 {
        return std.mem.readInt(u32, r.bytes[at..][0..4], .little);
    }

    /// The entry with `tag` in the directory at `ifd`: its type, count and value field's offset.
    fn find(r: Read, ifd: usize, tag: u16) ?struct { type: u16, count: u32, field: usize } {
        const n = r.u16At(ifd);
        var last: i32 = -1;
        for (0..n) |k| {
            const e = ifd + 2 + 12 * k;
            const t = r.u16At(e);
            std.debug.assert(@as(i32, t) > last); // sorted
            last = t;
            if (t == tag) return .{ .type = r.u16At(e + 2), .count = r.u32At(e + 4), .field = e + 8 };
        }
        return null;
    }

    /// The bytes of an entry's values.
    fn data(r: Read, ifd: usize, tag: u16, size: usize) []const u8 {
        const e = r.find(ifd, tag).?;
        const n = e.count * size;
        const at = if (n <= 4) e.field else r.u32At(e.field);
        return r.bytes[at..][0..n];
    }

    fn text(r: Read, ifd: usize, tag: u16) []const u8 {
        const d = r.data(ifd, tag, 1);
        std.debug.assert(d[d.len - 1] == 0);
        return d[0 .. d.len - 1];
    }
};

const full: exif.Fields = .{
    .make = "OM Digital Solutions",
    .model = "OM-1",
    .software = "Bayerz 0.0.0",
    .artist = "Ada",
    .copyright = "(c) Ada",
    .date_time_original = "2024:06:01 09:05:30",
    .offset_time_original = "+02:00",
    .exposure_time = .{ .numerator = 1, .denominator = 2000 },
    .f_number = .{ .numerator = 56, .denominator = 10 },
    .iso = 102400,
    .exposure_bias = .{ .numerator = -7, .denominator = 10 },
    .focal_length = .{ .numerator = 250, .denominator = 10 },
    .focal_length_35mm = 50,
    .exposure_program = 3,
    .metering_mode = 3,
    .flash = 16,
    .white_balance = 1,
    .body_serial_number = "BHX",
    .lens_make = "OM",
    .lens_model = "M.Zuiko 12-40mm",
    .lens_serial_number = "ABC",
    .color_space = 0xFFFF,
    .width = 5184,
    .height = 3888,
    .gps = .{
        .latitude = .{ .{ .numerator = 41, .denominator = 1 }, .{ .numerator = 11, .denominator = 1 }, .{ .numerator = 2262, .denominator = 100 } },
        .latitude_ref = 'N',
        .longitude = .{ .{ .numerator = 2, .denominator = 1 }, .{ .numerator = 30, .denominator = 1 }, .{ .numerator = 0, .denominator = 1 } },
        .longitude_ref = 'W',
        .altitude = .{ .numerator = 125, .denominator = 10 },
        .below_sea_level = true,
        .time = .{ .{ .numerator = 7, .denominator = 1 }, .{ .numerator = 5, .denominator = 1 }, .{ .numerator = 30, .denominator = 1 } },
        .date = "2024:06:01",
    },
};

test "a stream: header, IFD0 upright with pointers, EXIF and GPS directories" {
    const gpa = testing.allocator;
    const s = try exif.stream(gpa, &full);
    defer gpa.free(s);
    try testing.expectEqualStrings("II*\x00", s[0..4]);
    const r: Read = .{ .bytes = s };
    const ifd0 = r.u32At(4);
    try testing.expectEqual(0, r.u32At(ifd0 + 2 + 12 * @as(usize, r.u16At(ifd0)))); // one IFD
    try testing.expectEqualStrings("OM-1", r.text(ifd0, 0x0110));
    try testing.expectEqualStrings("Bayerz 0.0.0", r.text(ifd0, 0x0131));
    try testing.expectEqualStrings("(c) Ada", r.text(ifd0, 0x8298));
    try testing.expectEqual(1, std.mem.readInt(u16, r.data(ifd0, 0x0112, 2)[0..2], .little));

    const x = r.u32At(r.find(ifd0, 0x8769).?.field);
    try testing.expectEqualStrings("0232", r.data(x, 0x9000, 1));
    try testing.expectEqualStrings("2024:06:01 09:05:30", r.text(x, 0x9003));
    try testing.expectEqual(65535, std.mem.readInt(u16, r.data(x, 0x8827, 2)[0..2], .little));
    const bias = r.data(x, 0x9204, 8);
    try testing.expectEqual(-7, std.mem.readInt(i32, bias[0..4], .little));
    try testing.expectEqual(10, r.find(x, 0x9204).?.type);
    try testing.expectEqual(2000, std.mem.readInt(u32, r.data(x, 0x829A, 8)[4..8], .little));
    try testing.expectEqual(5184, std.mem.readInt(u32, r.data(x, 0xA002, 4)[0..4], .little));
    try testing.expectEqualStrings("M.Zuiko 12-40mm", r.text(x, 0xA434));

    const g = r.u32At(r.find(ifd0, 0x8825).?.field);
    try testing.expectEqualSlices(u8, &.{ 2, 3, 0, 0 }, r.data(g, 0, 1));
    try testing.expectEqualStrings("W", r.text(g, 3));
    try testing.expectEqual(2262, std.mem.readInt(u32, r.data(g, 2, 8)[16..20], .little));
    try testing.expectEqual(1, r.data(g, 5, 1)[0]);
    try testing.expectEqualStrings("2024:06:01", r.text(g, 0x1D));
    // Every offset is even.
    try testing.expectEqual(0, (@intFromPtr(r.data(x, 0x9003, 1).ptr) - @intFromPtr(s.ptr)) & 1);
}

test "a block at an offset: pointers count from the file's start" {
    const gpa = testing.allocator;
    var b = try exif.block(gpa, &.{ .model = "E-1", .iso = 200 }, 1000);
    defer b.deinit(gpa);
    const e = b.entries();
    try testing.expectEqual(3, e.len); // model, orientation, EXIF pointer (no GPS)
    try testing.expectEqual(0x0110, e[0].tag);
    try testing.expectEqualSlices(u8, "E-1\x00", &e[0].value); // fits: inline
    try testing.expectEqual(0x8769, e[2].tag);
    // EXIF directory right at the block's start: IFD0 has no data outside its entries.
    try testing.expectEqual(1000, std.mem.readInt(u32, &e[2].value, .little));
}

test "nothing but the always-there fields" {
    const gpa = testing.allocator;
    const s = try exif.stream(gpa, &.{});
    defer gpa.free(s);
    const r: Read = .{ .bytes = s };
    const ifd0 = r.u32At(4);
    try testing.expectEqual(2, r.u16At(ifd0)); // orientation, EXIF pointer
    try testing.expectEqual(null, r.find(ifd0, 0x8825));
}

test "what is refused" {
    const gpa = testing.allocator;
    try testing.expectError(error.InvalidMetadata, exif.stream(gpa, &.{ .model = "a\x00b" }));
    try testing.expectError(error.InvalidMetadata, exif.stream(gpa, &.{ .artist = &(@as([exif.max_text + 1]u8, @splat('x'))) }));
    var bad = full;
    bad.gps.?.latitude_ref = 'E';
    try testing.expectError(error.InvalidMetadata, exif.stream(gpa, &bad));
}

test "the longest fields fit one JPEG segment" {
    const gpa = testing.allocator;
    const long: []const u8 = &(@as([exif.max_text]u8, @splat('x')));
    var f = full;
    inline for (.{ "make", "model", "software", "artist", "copyright", "date_time_original", "offset_time_original", "body_serial_number", "lens_make", "lens_model", "lens_serial_number" }) |name| @field(f, name) = long;
    f.gps.?.date = long;
    f.jpeg = true;
    const s = try exif.stream(gpa, &f);
    defer gpa.free(s);
    try testing.expect(s.len <= exif.max_stream);
}

test "allocation failures are clean" {
    const run = struct {
        fn f(gpa: std.mem.Allocator) !void {
            const s = try exif.stream(gpa, &full);
            gpa.free(s);
        }
    }.f;
    try testing.checkAllAllocationFailures(testing.allocator, run, .{});
}
