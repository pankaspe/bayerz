//! Tests of the computational modes and series.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const ByteSource = @import("../ByteSource.zig");
const Metadata = @import("../Metadata.zig");
const modes = @import("../modes.zig");
const raw_testing = @import("../testing.zig");
const Field = raw_testing.TiffBuilder.Field;

fn modeOf(file: []const u8) !modes.Mode {
    const m = try Metadata.read(.init(file), null);
    return modes.of(m);
}

fn orfMode(o: raw_testing.OrfOptions) !modes.Mode {
    const file = try raw_testing.orfWith(testing.allocator, 5220, 3912, o);
    defer testing.allocator.free(file);
    return modeOf(file);
}

fn rw2Mode(note: []const Field) !modes.Mode {
    const px: [20]u16 = @splat(0);
    const file = try raw_testing.rw2File(testing.allocator, &px, 10, .{ .layout = .format5_12, .maker_note = note });
    defer testing.allocator.free(file);
    return modeOf(file);
}

test "OM-1 values as the archive's files hold them: single shot, Live ND64, High Res" {
    const single = [_]u16{ 0, 0, 0, 0, 4, 0x21 };
    try testing.expect(!(try orfMode(.{ .drive_mode = &single, .stacked = .{ 0, 0 } })).any());
    const nd = try orfMode(.{ .drive_mode = &single, .stacked = .{ 3, 64 } });
    try testing.expectEqual(modes.Stack.Kind.live_nd, nd.stack.?.kind);
    try testing.expectEqual(6, nd.stack.?.stops.?);
    try testing.expectEqual(null, nd.series);
    const hr = try orfMode(.{ .drive_mode = &single, .stacked = .{ 8, 8 } });
    try testing.expectEqual(modes.Stack.Kind.high_res_tripod, hr.stack.?.kind);
    const handheld = try orfMode(.{ .stacked = .{ 11, 12 } });
    try testing.expectEqual(modes.Stack.Kind.high_res_handheld, handheld.stack.?.kind);
    // The OM-5's High Res shooting mode is no series.
    try testing.expectEqual(null, (try orfMode(.{ .drive_mode = &.{ 0, 0, 0, 0, 4, 0x30 }, .stacked = .{ 8, 8 } })).series);
}

test "Olympus stacks: GND, composite, live time, focus stacking, HDR; unknown ones dropped" {
    const gnd = (try orfMode(.{ .stacked = .{ 13, 8 } })).stack.?;
    try testing.expectEqual(modes.Stack.Kind.live_gnd, gnd.kind);
    try testing.expectEqual(3, gnd.stops.?);
    const comp = (try orfMode(.{ .stacked = .{ 1, 120 } })).stack.?;
    try testing.expectEqual(modes.Stack.Kind.live_composite, comp.kind);
    try testing.expectEqual(120, comp.frames.?);
    try testing.expectEqual(modes.Stack.Kind.live_time, (try orfMode(.{ .stacked = .{ 4, 30 } })).stack.?.kind);
    const focus = (try orfMode(.{ .stacked = .{ 9, 8 } })).stack.?;
    try testing.expectEqual(modes.Stack.Kind.focus_stack, focus.kind);
    try testing.expectEqual(8, focus.frames.?);
    try testing.expectEqual(2, (try orfMode(.{ .stacked = .{ 6, 4 } })).stack.?.variant.?);
    try testing.expectEqual(null, (try orfMode(.{ .stacked = .{ 99, 4 } })).stack);
    // An ND factor that is no power of two is no ND.
    try testing.expectEqual(null, (try orfMode(.{ .stacked = .{ 3, 6 } })).stack);
}

test "Olympus drive modes: brackets by their bits, bursts, Pro Capture, old bodies" {
    const ae_wb = (try orfMode(.{ .drive_mode = &.{ 5, 3, 0b11, 0, 4, 0x21 } })).series.?;
    try testing.expectEqual(modes.Series.Kind.bracket, ae_wb.kind);
    try testing.expectEqual(3, ae_wb.shot.?);
    try testing.expect(ae_wb.varies.contains(.exposure) and ae_wb.varies.contains(.white_balance));
    try testing.expectEqual(2, ae_wb.varies.count());
    const focus = (try orfMode(.{ .drive_mode = &.{ 5, 12, 1 << 6, 0, 4, 0x21 } })).series.?;
    try testing.expect(focus.varies.contains(.focus));
    try testing.expectEqual(12, focus.shot.?);
    const sh2 = (try orfMode(.{ .drive_mode = &.{ 0, 7, 0, 0, 4, 0x29 } })).series.?;
    try testing.expectEqual(modes.Series.Kind.burst, sh2.kind);
    try testing.expectEqual(7, sh2.shot.?);
    try testing.expectEqual(modes.Series.Kind.pro_capture, (try orfMode(.{ .drive_mode = &.{ 0, 1, 0, 0, 4, 0x43 } })).series.?.kind);
    // Older bodies: the first value alone.
    try testing.expectEqual(modes.Series.Kind.burst, (try orfMode(.{ .drive_mode = &.{ 1, 2 } })).series.?.kind);
    const old = (try orfMode(.{ .drive_mode = &.{ 4, 1, 0, 0, 0 } })).series.?;
    try testing.expectEqual(2, old.varies.count());
    try testing.expectEqual(null, (try orfMode(.{ .drive_mode = &.{ 0, 0 } })).series);
    try testing.expectEqual(null, (try orfMode(.{ .drive_mode = &.{ 0, 0, 0, 0, 4, 0x77 } })).series);
}

test "Panasonic: the maker note in the JpgFromRaw's EXIF; the GH4's bracket 6 of 7" {
    const gh4 = try rw2Mode(&.{
        .{ .tag = 0x2A, .value = .{ .shorts = &.{2} } },
        .{ .tag = 0x2B, .value = .{ .longs = &.{6} } },
        .{ .tag = 0x45, .value = .{ .shorts = &.{6} } },
    });
    const s = gh4.series.?;
    try testing.expectEqual(modes.Series.Kind.bracket, s.kind);
    try testing.expect(s.varies.contains(.exposure));
    try testing.expectEqual(6, s.shot.?);
    try testing.expectEqual(7, s.of.?);
    try testing.expectEqual(null, gh4.stack);

    const plain = try rw2Mode(&.{
        .{ .tag = 0x2A, .value = .{ .shorts = &.{0} } },
        .{ .tag = 0x2B, .value = .{ .longs = &.{0} } },
        .{ .tag = 0xBB, .value = .{ .longs = &.{1} } },
    });
    try testing.expect(!plain.any());
    const hr = try rw2Mode(&.{.{ .tag = 0xBB, .value = .{ .longs = &.{0x1001} } }});
    try testing.expectEqual(modes.Stack.Kind.high_res, hr.stack.?.kind);
    const hdr = try rw2Mode(&.{.{ .tag = 0x9E, .value = .{ .shorts = &.{32968} } }});
    try testing.expectEqual(modes.Stack.Kind.hdr, hdr.stack.?.kind);
    try testing.expectEqual(2, hdr.stack.?.stops.?);
    const focus = try rw2Mode(&.{
        .{ .tag = 0x2A, .value = .{ .shorts = &.{3} } },
        .{ .tag = 0x2B, .value = .{ .longs = &.{14} } },
    });
    try testing.expect(focus.series.?.varies.contains(.focus));
    try testing.expectEqual(null, focus.series.?.of);
    try testing.expectEqual(modes.Series.Kind.burst, (try rw2Mode(&.{.{ .tag = 0x2A, .value = .{ .shorts = &.{1} } }})).series.?.kind);
}

test "an RW2 without a JpgFromRaw, or with its EXIF or note mark spoiled, has no maker note" {
    const a = testing.allocator;
    const px: [20]u16 = @splat(0);
    const bare = try raw_testing.rw2File(a, &px, 10, .{ .layout = .format5_12 });
    defer a.free(bare);
    try testing.expectEqual(null, (try Metadata.read(.init(bare), null)).panasonic_note);

    const file = try raw_testing.rw2File(a, &px, 10, .{ .layout = .format5_12, .maker_note = &.{.{ .tag = 0x2A, .value = .{ .shorts = &.{2} } }} });
    defer a.free(file);
    try testing.expect((try Metadata.read(.init(file), null)).panasonic_note != null);
    for ([_][]const u8{ "Panasonic\x00", "Exif\x00" }) |mark| {
        const bad = try a.dupe(u8, file);
        defer a.free(bad);
        bad[std.mem.indexOf(u8, bad, mark).?] = 'X';
        const m = try Metadata.read(.init(bad), null);
        try testing.expectEqual(null, m.panasonic_note);
        try testing.expect(!modes.of(m).any());
    }
}

test "EXIF dates as seconds" {
    try testing.expectEqual(0, modes.secondsOf("1970:01:01 00:00:00").?);
    try testing.expectEqual(951782400, modes.secondsOf("2000:02:29 00:00:00").?);
    try testing.expectEqual(1797158354, modes.secondsOf("2026:12:13 10:39:14").?);
    try testing.expectEqual(1, modes.secondsOf("1970-01-01T00:00:01Z").?);
    for ([_][]const u8{ "", "2026:12:13", "2026:13:01 00:00:00", "2026:12:13 24:00:00", "    :  :     :  :  ", "0000:01:01 00:00:00" }) |t| {
        try testing.expectEqual(null, modes.secondsOf(t));
    }
}

fn shot(kind: modes.Series.Kind, n: ?u32, time: ?i64) modes.Shot {
    return .{ .series = .{ .kind = kind, .varies = if (kind == .bracket) .initOne(.exposure) else .empty, .shot = n }, .camera = "OM-1 BJMA", .time = time };
}

test "grouping: numbered frames close in time form a series; a new first frame, a gap, another body or kind start another" {
    const t = 1_800_000_000;
    var shots = [_]modes.Shot{
        .{ .series = null, .time = t },
        shot(.bracket, 1, t + 1),
        shot(.bracket, 2, t + 2),
        shot(.bracket, 3, t + 3),
        shot(.bracket, 1, t + 4), // a new bracket
        shot(.bracket, 2, t + 40), // too late
        shot(.burst, 3, t + 41), // another kind
        shot(.burst, 4, t + 41),
        shot(.burst, 6, t + 41), // a frame missing
        shot(.burst, null, t + 42), // no number: time alone
    };
    var first: [shots.len]usize = undefined;
    modes.group(&shots, &first);
    try testing.expectEqualSlices(usize, &.{ 0, 1, 1, 1, 4, 5, 6, 6, 8, 8 }, &first);

    shots[3].camera = "OM-1 other";
    modes.group(&shots, &first);
    try testing.expectEqual(3, first[3]);
}

test "grouping: a bracket ends at its last frame; a long exposure widens the gap" {
    const t = 1_800_000_000;
    var a = shot(.bracket, 3, t);
    a.series.?.of = 3;
    var b = shot(.bracket, 4, t + 1);
    b.series.?.of = 3;
    try testing.expect(!modes.continues(a, b));
    var slow = shot(.burst, 1, t);
    slow.exposure_s = 30;
    try testing.expect(modes.continues(slow, shot(.burst, 2, t + 31)));
    try testing.expect(!modes.continues(slow, shot(.burst, 2, t + 33)));
    try testing.expect(!modes.continues(shot(.burst, 1, t + 5), shot(.burst, 2, t)));
}

fn readAny(_: Allocator, bytes: []const u8) !void {
    const m = Metadata.read(.init(bytes), null) catch return;
    std.mem.doNotOptimizeAway(modes.of(m));
}

test "fuzz: modes of any file" {
    const a = testing.allocator;
    // An RW2 of metadata alone: its IFD0 holds the JpgFromRaw only.
    const jpeg = try raw_testing.panasonicJpeg(a, &.{
        .{ .tag = 0x2A, .value = .{ .shorts = &.{2} } },
        .{ .tag = 0x2B, .value = .{ .longs = &.{6} } },
        .{ .tag = 0x45, .value = .{ .shorts = &.{6} } },
        .{ .tag = 0x9E, .value = .{ .shorts = &.{200} } },
    });
    defer a.free(jpeg);
    var b: raw_testing.TiffBuilder = try .initMagic(a, .little, "IIU\x00");
    defer b.deinit();
    b.setFirstIfd(try b.ifd(&.{.{ .tag = 0x2E, .value = .{ .undef = jpeg } }}));
    const rw2 = try b.finish();
    defer a.free(rw2);
    try testing.expect(rw2.len <= core.testing.max_fuzz_input);
    try testing.expect((try modeOf(rw2)).series.?.of.? == 7);
    const orf = try raw_testing.orfWith(a, 16, 16, .{ .drive_mode = &.{ 5, 2, 1, 0, 4, 0x21 }, .stacked = .{ 3, 8 } });
    defer a.free(orf);
    try core.testing.fuzzParser(readAny, if (orf.len <= core.testing.max_fuzz_input) &.{ rw2, orf } else &.{rw2});
}

test "files of several frames: Pentax's Pixel Shift, a RAF with two" {
    const gpa = testing.allocator;
    var px: [48 * 24]u16 = @splat(300);
    for ([_][]const u8{ &.{ 1, 1, 4, 0, 0 }, &.{ 0, 1, 4, 0, 0 } }, [_]bool{ true, false }) |info, on| {
        const file = try raw_testing.pefFile(gpa, &px, 48, .{ .note = &.{.{ .tag = 0x243, .value = .{ .undef = info } }} });
        defer gpa.free(file);
        const m = try modeOf(file);
        try testing.expectEqual(on, m.any());
        if (on) try testing.expectEqual(modes.Stack{ .kind = .pixel_shift, .frames = 4 }, m.stack.?);
    }
    for ([_]bool{ true, false }) |twice| {
        const file = try raw_testing.rafFile(gpa, &px, 48, .{ .twice = twice });
        defer gpa.free(file);
        const m = try modeOf(file);
        try testing.expectEqual(twice, m.any());
        if (twice) try testing.expectEqual(modes.Stack{ .kind = .two_frames, .frames = 2 }, m.stack.?);
    }
}

test "a DNG of Pixel Shift frames: the camera's own says it, one with the frames merged does not" {
    const gpa = testing.allocator;
    // The maker note among the DNG's private data: one field, its bytes after the IFD.
    const note = "PENTAX \x00II" ++ "\x01\x00" ++ "\x43\x02\x07\x00\x05\x00\x00\x00\x1c\x00\x00\x00" ++ "\x00\x00\x00\x00" ++ "\x01\x01\x04\x00\x00";
    const px: [12 * 10 * 3]u16 = @splat(900);
    for ([_]u8{ 1, 3 }) |samples| {
        const file = try raw_testing.dngFile(gpa, px[0 .. 12 * 10 * @as(usize, samples)], .{ .width = 12, .height = 10, .bits = 14, .samples = samples, .ifd0_extra = &.{
            .{ .tag = 50740, .value = .{ .bytes = note } },
        } });
        defer gpa.free(file);
        const m = try modeOf(file);
        try testing.expectEqual(samples == 1, m.any());
    }
}
