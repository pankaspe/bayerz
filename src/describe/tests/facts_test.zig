//! Tests of `Facts`: the summary read back into texts, and what a hostile document gets.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const raw = @import("bz_raw");
const describe = @import("../root.zig");
const Facts = describe.Facts;

fn summaryOf(gpa: std.mem.Allocator, file: []const u8) ![]u8 {
    const m = try raw.Metadata.read(.init(file), null);
    var w: std.Io.Writer.Allocating = .init(gpa);
    errdefer w.deinit();
    try describe.write(&w.writer, .{ .json = true }, file.len, m);
    return w.toOwnedSlice();
}

fn lineOf(f: *const Facts) ![]u8 {
    var w: std.Io.Writer.Allocating = .init(testing.allocator);
    errdefer w.deinit();
    try f.line(&w.writer);
    return w.toOwnedSlice();
}

test "the facts of an OM-1 file" {
    const gpa = testing.allocator;
    const file = try raw.testing.omSystemOrf(gpa);
    defer gpa.free(file);
    const json = try summaryOf(gpa, file);
    defer gpa.free(json);
    var f = try Facts.read(gpa, json);
    defer f.deinit();
    try testing.expectEqualStrings("OM Digital Solutions OM-1", f.get(.camera).?);
    try testing.expectEqualStrings("BJM000001", f.get(.camera_serial).?);
    try testing.expectEqualStrings("OLYMPUS M.12-100mm F4.0", f.get(.lens).?);
    try testing.expectEqualStrings("2026-08-31 16:34:10 +01:00", f.get(.taken).?);
    const l = try lineOf(&f);
    defer gpa.free(l);
    try testing.expect(std.mem.startsWith(u8, l, "OM-1 · OLYMPUS M.12-100mm F4.0 · "));
    try testing.expect(std.mem.indexOf(u8, l, "ISO ") != null);
}

test "every field, as the summary writes it" {
    const gpa = testing.allocator;
    const json =
        \\{"camera":{"make":"OM Digital Solutions","model":"OM-1","serial_number":"BJ1","software":"Version 1.9"},
        \\"lens":{"model":"OLYMPUS M.12-100mm F4.0","serial_number":"AC2"},
        \\"capture":{"date_time_original":"2026:07:23 10:23:17","offset_time_original":"+01:00",
        \\"exposure_time_s":{"value":0.0015625,"numerator":1,"denominator":640},
        \\"f_number":{"value":5.6,"numerator":56,"denominator":10},"iso":200,
        \\"exposure_bias_ev":{"value":-0.7,"numerator":-7,"denominator":10},
        \\"focal_length_mm":{"value":80,"numerator":80,"denominator":1},"focal_length_35mm":160,
        \\"exposure_program":{"code":3,"name":"aperture priority"},"metering_mode":{"code":5,"name":"multi-segment"},
        \\"flash":{"code":16,"fired":false,"name":"did not fire"},"white_balance":{"code":1,"name":"manual"}}}
    ;
    var f = try Facts.read(gpa, json);
    defer f.deinit();
    const want = [_]struct { Facts.Field, []const u8 }{
        .{ .camera, "OM Digital Solutions OM-1" }, .{ .camera_serial, "BJ1" },
        .{ .software, "Version 1.9" },             .{ .lens, "OLYMPUS M.12-100mm F4.0" },
        .{ .lens_serial, "AC2" },                  .{ .taken, "2026-07-23 10:23:17 +01:00" },
        .{ .shutter, "1/640 s" },                  .{ .aperture, "f/5.6" },
        .{ .iso, "200" },                          .{ .bias, "-0.7 EV" },
        .{ .focal, "80 mm (160 mm in 35 mm)" },    .{ .program, "aperture priority" },
        .{ .metering, "multi-segment" },           .{ .flash, "did not fire" },
        .{ .white_balance, "manual" },
    };
    for (want) |w| try testing.expectEqualStrings(w[1], f.get(w[0]) orelse return error.Missing);
    const l = try lineOf(&f);
    defer gpa.free(l);
    try testing.expectEqualStrings("OM-1 · OLYMPUS M.12-100mm F4.0 · 80 mm · f/5.6 · 1/640 s · ISO 200", l);
}

test "missing or misshapen fields are left out" {
    const gpa = testing.allocator;
    var f = try Facts.read(gpa,
        \\{"camera":"OM-1","lens":{"model":7},"capture":{"iso":"200","f_number":{"numerator":"56","denominator":10},
        \\"exposure_time_s":{"numerator":1,"denominator":1e3},"focal_length_mm":{"numerator":0,"denominator":0},
        \\"date_time_original":"yesterday","flash":[1],"iso":12}}
    );
    defer f.deinit();
    try testing.expect(f.get(.camera) == null and f.get(.lens) == null and f.get(.aperture) == null);
    try testing.expect(f.get(.shutter) == null and f.get(.focal) == null and f.get(.flash) == null);
    try testing.expectEqualStrings("yesterday", f.get(.taken).?);
    // A duplicated field: the last one.
    try testing.expectEqualStrings("12", f.get(.iso).?);
    const l = try lineOf(&f);
    defer gpa.free(l);
    try testing.expectEqualStrings("ISO 12", l);

    var empty = try Facts.read(gpa, "{}");
    defer empty.deinit();
    const none = try lineOf(&empty);
    defer gpa.free(none);
    try testing.expectEqualStrings("", none);

    for ([_][]const u8{ "", "[]", "\"x\"", "{", "{} {}", "nul" }) |bad| {
        try testing.expectError(error.InvalidDocument, Facts.read(gpa, bad));
    }
}

test "long texts are cut on a character, control characters replaced" {
    const gpa = testing.allocator;
    var long: [400]u8 = undefined;
    for (0..200) |k| long[2 * k ..][0..2].* = "é".*;
    const json = try std.fmt.allocPrint(gpa, "{{\"lens\":{{\"model\":\"{s}\"}},\"camera\":{{\"model\":\"a\\u001bb\"}}}}", .{&long});
    defer gpa.free(json);
    var f = try Facts.read(gpa, json);
    defer f.deinit();
    const lens = f.get(.lens).?;
    try testing.expectEqual(Facts.max_text, lens.len);
    try testing.expect(std.unicode.utf8ValidateSlice(lens));
    try testing.expectEqualStrings("a\u{FFFD}b", f.get(.camera).?);
}

fn readFacts(gpa: std.mem.Allocator, bytes: []const u8) !void {
    var f = try Facts.read(gpa, bytes);
    defer f.deinit();
    var buf: [2048]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    f.line(&w) catch {};
}

fn modeLineOf(f: *const Facts) ![]u8 {
    var w: std.Io.Writer.Allocating = .init(testing.allocator);
    errdefer w.deinit();
    try f.modeLine(&w.writer);
    return w.toOwnedSlice();
}

test "modes: from the file to the summary to the texts and the badge" {
    const gpa = testing.allocator;
    const Case = struct { raw.testing.OrfOptions, ?[]const u8, ?[]const u8, ?[]const u8 };
    const cases = [_]Case{
        .{ .{ .stacked = .{ 8, 8 } }, "Tripod High Res", null, "HR" },
        .{ .{ .stacked = .{ 3, 64 } }, "Live ND64 (6 EV)", null, "ND64" },
        .{ .{ .stacked = .{ 13, 4 } }, "Live GND4 (2 EV)", null, "GND4" },
        .{ .{ .stacked = .{ 9, 10 } }, "Focus stacked in camera, 10 frames", null, "Stack" },
        .{ .{ .stacked = .{ 5, 4 } }, "HDR1 (merged in camera)", null, "HDR" },
        .{ .{ .drive_mode = &.{ 5, 2, 0b11, 0, 4, 0x21 } }, null, "Exposure + white balance bracket, frame 2", "Bkt 2" },
        .{ .{ .drive_mode = &.{ 0, 5, 0, 0, 4, 0x49 } }, null, "Pro Capture burst, frame 5", "ProCap 5" },
        .{ .{ .drive_mode = &.{ 0, 0, 0, 0, 4, 0x21 }, .stacked = .{ 0, 0 } }, null, null, null },
    };
    for (cases) |c| {
        const file = try raw.testing.orfWith(gpa, 16, 16, c[0]);
        defer gpa.free(file);
        const json = try summaryOf(gpa, file);
        defer gpa.free(json);
        var f = try Facts.read(gpa, json);
        defer f.deinit();
        for ([_]Facts.Field{ .mode, .series }, [_]?[]const u8{ c[1], c[2] }) |field, want| {
            if (want) |w| try testing.expectEqualStrings(w, f.get(field).?) else try testing.expectEqual(null, f.get(field));
        }
        if (c[3]) |b| try testing.expectEqualStrings(b, f.badge.?) else try testing.expectEqual(null, f.badge);
    }
}

test "modes: the line for a tab's tip; unknown kinds and numbers out of range dropped" {
    const gpa = testing.allocator;
    var f = try Facts.read(gpa,
        \\{"mode":{"stack":{"kind":"high_res"},"series":{"kind":"bracket","varies":["exposure","nonsense",3],"shot":6,"of":7}}}
    );
    defer f.deinit();
    const l = try modeLineOf(&f);
    defer gpa.free(l);
    try testing.expectEqualStrings("High Res · Exposure bracket, frame 6 of 7", l);
    try testing.expectEqualStrings("HR", f.badge.?);

    var g = try Facts.read(gpa,
        \\{"mode":{"stack":{"kind":"warp_drive","stops":6},"series":{"kind":"burst","shot":0,"of":99999999}}}
    );
    defer g.deinit();
    try testing.expectEqual(null, g.get(.mode));
    try testing.expectEqualStrings("Burst", g.get(.series).?);
    try testing.expectEqualStrings("Burst", g.badge.?);

    var h = try Facts.read(gpa,
        \\{"mode":{"stack":{"kind":"live_nd","stops":99},"series":"bracket"}}
    );
    defer h.deinit();
    try testing.expectEqualStrings("Live ND", h.get(.mode).?);
    try testing.expectEqual(null, h.get(.series));
}

test "reading facts survives every failed allocation" {
    const gpa = testing.allocator;
    const file = try raw.testing.omSystemOrf(gpa);
    defer gpa.free(file);
    const json = try summaryOf(gpa, file);
    defer gpa.free(json);
    try core.testing.expectAllocationFailureSafe(readFacts, json);
    try core.testing.expectAllocationFailureSafe(readFacts, "{\"camera\":{\"model\":");
    try core.testing.expectAllocationFailureSafe(readFacts, "{\"mode\":{\"stack\":{\"kind\":\"hdr\",\"stops\":2},\"series\":{\"kind\":\"burst\",\"varies\":[],\"shot\":3}}}");
}

test "fuzz: facts" {
    try core.testing.fuzzParser(readFacts, &.{
        "{\"camera\":{\"make\":\"A\",\"model\":\"B\"},\"capture\":{\"iso\":100,\"f_number\":{\"numerator\":4,\"denominator\":1}}}",
        "{\"capture\":{\"date_time_original\":\"2026:01:02 03:04:05\",\"focal_length_mm\":{\"numerator\":25,\"denominator\":2},\"focal_length_35mm\":50}}",
        "{\"mode\":{\"stack\":{\"kind\":\"live_gnd\",\"stops\":3},\"series\":{\"kind\":\"bracket\",\"varies\":[\"focus\"],\"shot\":2,\"of\":5}}}",
    });
}

test "the shooting values as numbers, those in range" {
    var f = try Facts.read(testing.allocator,
        \\{"capture":{"iso":6400,"focal_length_mm":{"numerator":120,"denominator":10},
        \\ "f_number":{"numerator":28,"denominator":10},"exposure_time_s":{"numerator":1,"denominator":0}}}
    );
    defer f.deinit();
    try testing.expectEqual(@as(?u32, 6400), f.iso);
    try testing.expectEqual(@as(?f64, 12), f.focal_mm);
    try testing.expectApproxEqRel(@as(f64, 2.8), f.f_number.?, 1e-12);
    try testing.expectEqual(@as(?f64, null), f.exposure_s);
    var g = try Facts.read(testing.allocator,
        \\{"capture":{"iso":-5,"focal_length_mm":{"numerator":-1,"denominator":1}}}
    );
    defer g.deinit();
    try testing.expectEqual(@as(?u32, null), g.iso);
    try testing.expectEqual(@as(?f64, null), g.focal_mm);
}
