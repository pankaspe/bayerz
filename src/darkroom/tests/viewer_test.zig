const std = @import("std");
const darkroom = @import("../root.zig");
const Library = darkroom.Library;
const Viewer = @import("../viewer.zig");
const testing = std.testing;
const io = testing.io;

fn listed(names: []const struct { []const u8, bool }) !Library {
    var lib: Library = .init(testing.allocator, io);
    errdefer lib.deinit();
    for (names) |n| try lib.entries.append(testing.allocator, .{ .name = n[0], .folder = n[1] });
    return lib;
}

test "neighbours: the photos before and after, folders skipped" {
    var lib = try listed(&.{ .{ "Alps", true }, .{ "trip", true }, .{ "a.ORF", false }, .{ "b.ORF", false }, .{ "c.ORF", false } });
    defer lib.deinit();
    var n = Viewer.neighbours(&lib, 2);
    try testing.expectEqual(@as(?usize, 3), n.next);
    try testing.expectEqual(@as(?usize, null), n.previous);
    n = Viewer.neighbours(&lib, 3);
    try testing.expectEqual(@as(?usize, 4), n.next);
    try testing.expectEqual(@as(?usize, 2), n.previous);
    n = Viewer.neighbours(&lib, 4);
    try testing.expectEqual(@as(?usize, null), n.next);
    try testing.expectEqual(@as(?usize, 2), Viewer.end(&lib, false));
    try testing.expectEqual(@as(?usize, 4), Viewer.end(&lib, true));
}

test "position: only the photos shown are counted" {
    var lib = try listed(&.{ .{ "Alps", true }, .{ "a.ORF", false }, .{ "b.3FR", false }, .{ "c.ORF", false } });
    defer lib.deinit();
    try testing.expectEqual([2]usize{ 1, 2 }, Viewer.position(&lib, 1));
    try testing.expectEqual([2]usize{ 2, 2 }, Viewer.position(&lib, 3));
}

test "neighbours: a folder of folders has no photos" {
    var lib = try listed(&.{ .{ "Alps", true }, .{ "trip", true } });
    defer lib.deinit();
    try testing.expectEqual(@as(?usize, null), Viewer.end(&lib, false));
    try testing.expectEqual(@as(?usize, null), Viewer.end(&lib, true));
    try testing.expectEqual(@as(?usize, null), Viewer.neighbours(&lib, 0).next);
}

test "bilinear: flat stays flat, a ramp is filled in between" {
    const flat: [4]u32 = @splat(0xff336699);
    var out: [36]u32 = undefined;
    Viewer.bilinear(&flat, 2, 2, &out, 6, 6);
    for (out) |x| try testing.expectEqual(@as(u32, 0xff336699), x);
    // Black to white over two pixels made four: the ends kept, the middle between.
    const ramp = [_]u32{ 0xff000000, 0xffffffff };
    var wide: [4]u32 = undefined;
    Viewer.bilinear(&ramp, 2, 1, &wide, 4, 1);
    try testing.expectEqual(@as(u32, 0xff000000), wide[0]);
    try testing.expectEqual(@as(u32, 0xffffffff), wide[3]);
    const mid = wide[1] & 0xff;
    try testing.expect(mid > 0x30 and mid < 0x80);
    try testing.expectEqual(mid, wide[1] >> 16 & 0xff);
    // Made smaller works too.
    var one: [1]u32 = undefined;
    Viewer.bilinear(&ramp, 2, 1, &one, 1, 1);
    try testing.expect(one[0] & 0xff > 0x60 and one[0] & 0xff < 0xa0);
}

test "arrangement: two side by side, four in two rows, nine at most a page" {
    const cases = [_][3]usize{ .{ 1, 1, 1 }, .{ 2, 2, 1 }, .{ 3, 3, 1 }, .{ 4, 2, 2 }, .{ 5, 3, 2 }, .{ 6, 3, 2 }, .{ 7, 3, 3 }, .{ 9, 3, 3 } };
    for (cases) |c| {
        const a = Viewer.arrangement(c[0]);
        try testing.expectEqual(c[1], a.columns);
        try testing.expectEqual(c[2], a.rows);
        try testing.expect(a.columns * a.rows >= c[0]);
    }
    try testing.expect(Viewer.arrangement(Viewer.per_page).columns * Viewer.arrangement(Viewer.per_page).rows == Viewer.per_page);
}

test "leanOf: photos compared keep towards the page's middle" {
    try testing.expectEqual(.middle, Viewer.leanOf(0, 1));
    try testing.expectEqual(.end, Viewer.leanOf(0, 2));
    try testing.expectEqual(.start, Viewer.leanOf(1, 2));
    try testing.expectEqual(.end, Viewer.leanOf(0, 3));
    try testing.expectEqual(.middle, Viewer.leanOf(1, 3));
    try testing.expectEqual(.start, Viewer.leanOf(2, 3));
}

test "window: 1:1 around the centre, kept inside the photo, a small photo centred" {
    // A 1000-pixel photo in a 200-pixel view, its middle in the middle.
    var x = Viewer.window(1000, 200, 0.5);
    try testing.expectEqual(@as(u32, 400), x.from);
    try testing.expectEqual(@as(u32, 200), x.count);
    try testing.expectEqual(@as(u32, 0), x.at);
    // Its edges: never past them.
    x = Viewer.window(1000, 200, 0);
    try testing.expectEqual(@as(u32, 0), x.from);
    x = Viewer.window(1000, 200, 1);
    try testing.expectEqual(@as(u32, 800), x.from);
    x = Viewer.window(1000, 200, std.math.nan(f32));
    try testing.expectEqual(@as(u32, 400), x.from);
    // Smaller than the view: all of it, centred.
    x = Viewer.window(100, 200, 0.9);
    try testing.expectEqual(@as(u32, 0), x.from);
    try testing.expectEqual(@as(u32, 100), x.count);
    try testing.expectEqual(@as(u32, 50), x.at);
}

test "differs: a value another photo has otherwise, unknown values left out" {
    const shots = [_]darkroom.shot.Shot{
        .{ .exposure = 1.0 / 250.0, .aperture = 56, .iso = 200, .focal = 120 },
        .{ .exposure = 1.0 / 60.0, .aperture = 80, .iso = 200, .focal = 120 },
        .{ .exposure = 1.0 / 250.0, .aperture = 0, .iso = 200, .focal = 0 },
    };
    try testing.expect(Viewer.differs(&shots, 0, .shutter));
    try testing.expect(Viewer.differs(&shots, 0, .aperture));
    try testing.expect(!Viewer.differs(&shots, 0, .iso));
    try testing.expect(!Viewer.differs(&shots, 0, .focal));
    // Not known: never marked.
    try testing.expect(!Viewer.differs(&shots, 2, .aperture));
    try testing.expect(!Viewer.differs(&shots, 2, .focal));
    // The same shutter written twice a hair apart is the same.
    const near = [_]darkroom.shot.Shot{ .{ .exposure = 0.004 }, .{ .exposure = 0.0040001 } };
    try testing.expect(!Viewer.differs(&near, 0, .shutter));
    // Alone: nothing to differ from.
    try testing.expect(!Viewer.differs(shots[0..1], 0, .shutter));
    try testing.expect(!Viewer.differs(&shots, 9, .iso));
}

test "resample: the same size copied, halved by means, a part taken" {
    var src: [16]u32 = undefined;
    for (&src, 0..) |*px, i| px.* = 0xff000000 | @as(u32, @intCast(i * 16)) << 16 | @as(u32, @intCast(i)) << 8 | 0x10;
    var same: [16]u32 = undefined;
    Viewer.resample(&src, 4, 4, .{ 0, 0, 4, 4 }, &same, 4, 4);
    try testing.expectEqualSlices(u32, &src, &same);
    // A 2 × 2 part from (1, 2), copied.
    var part: [4]u32 = undefined;
    Viewer.resample(&src, 4, 4, .{ 1, 2, 2, 2 }, &part, 2, 2);
    try testing.expectEqualSlices(u32, &.{ src[9], src[10], src[13], src[14] }, &part);
    // Halved: each pixel the mean of the four under it.
    var half: [4]u32 = undefined;
    Viewer.resample(&src, 4, 4, .{ 0, 0, 4, 4 }, &half, 2, 2);
    for (0..2) |y| for (0..2) |x| {
        var sum: u32 = 0;
        for (0..2) |dy| for (0..2) |dx| {
            sum += src[(2 * y + dy) * 4 + 2 * x + dx] >> 8 & 0xff;
        };
        try testing.expectEqual((sum + 2) / 4, half[y * 2 + x] >> 8 & 0xff);
        try testing.expectEqual(@as(u32, 0xff), half[y * 2 + x] >> 24);
        try testing.expectEqual(@as(u32, 0x10), half[y * 2 + x] & 0xff);
    };
    // Made larger: between neighbours, the corners kept.
    var big: [64]u32 = undefined;
    Viewer.resample(&src, 4, 4, .{ 0, 0, 4, 4 }, &big, 8, 8);
    try testing.expectEqual(src[0], big[0]);
    try testing.expectEqual(src[15], big[63]);
}

test "ease: from 0 to 1, quick first" {
    try testing.expectEqual(@as(f32, 0), Viewer.ease(0));
    try testing.expectEqual(@as(f32, 1), Viewer.ease(1));
    try testing.expectEqual(@as(f32, 1), Viewer.ease(2));
    try testing.expect(Viewer.ease(0.5) > 0.5);
}

test "pictures: kept while drawn, let go of a frame after the last drawing, none leaked" {
    var v = Viewer.init(testing.allocator);
    defer v.deinit();
    v.frame = 1;
    const a = try v.pictureOf(1, 4, 4);
    try testing.expect(a.fresh);
    const again = try v.pictureOf(1, 4, 4);
    try testing.expect(!again.fresh and again.p == a.p);
    // Another size of the same source: another picture.
    try testing.expect((try v.pictureOf(1, 2, 2)).fresh);
    _ = try v.pictureOf(2, 3, 3);
    try testing.expectEqual(@as(usize, 3), v.pictures.items.len);
    // The next frame draws only the first: the others stay one frame more (a frame built may
    // still be on its way to the screen), then go.
    v.frame = 2;
    v.sweep();
    _ = try v.pictureOf(1, 4, 4);
    try testing.expectEqual(@as(usize, 3), v.pictures.items.len);
    v.frame = 3;
    v.sweep();
    try testing.expectEqual(@as(usize, 1), v.pictures.items.len);
    try testing.expectEqual(@as(u64, 1), v.pictures.items[0].key);
    v.letGo();
    try testing.expectEqual(@as(usize, 0), v.pictures.items.len);
}

test "pictures: allocation failures leak nothing" {
    try testing.checkAllAllocationFailures(testing.allocator, struct {
        fn run(a: std.mem.Allocator) !void {
            var v = Viewer.init(a);
            defer v.deinit();
            v.frame = 1;
            _ = try v.pictureOf(1, 8, 8);
            _ = try v.pictureOf(2, 8, 8);
            v.frame = 3;
            v.sweep();
        }
    }.run, .{});
}

test "lookedAt: the 1:1 picture made ahead only once a photo has been looked at a while" {
    var v: Viewer = .init(testing.allocator);
    defer v.deinit();
    const ms = std.time.ns_per_ms;
    // Just shown: not yet, a frame wanted 400 ms on.
    try testing.expectEqual(@as(?u64, 1000 * ms + 400 * ms), v.lookedAt(1000 * ms, "/a.ORF"));
    try testing.expect(v.lookedAt(1399 * ms, "/a.ORF") != null);
    try testing.expectEqual(@as(?u64, null), v.lookedAt(1400 * ms, "/a.ORF"));
    // Another photo: the wait begins again; back to the first one too.
    try testing.expectEqual(@as(?u64, 1500 * ms + 400 * ms), v.lookedAt(1500 * ms, "/b.ORF"));
    try testing.expect(v.lookedAt(1600 * ms, "/a.ORF") != null);
    // Opened again: the wait too.
    try testing.expectEqual(@as(?u64, null), v.lookedAt(2000 * ms, "/a.ORF"));
    v.opened(true);
    try testing.expect(v.lookedAt(2001 * ms, "/a.ORF") != null);
}

test "closing: back into the cells only when something was drawn and motion is not reduced" {
    var v = Viewer.init(testing.allocator);
    defer v.deinit();
    v.opened(false);
    try testing.expect(v.motion != null);
    // Nothing drawn yet: closes at once.
    try testing.expect(!v.closing(false));
    try testing.expect(!v.ghosting());
    v.drawn_count = 1;
    v.drawn[0] = .{ .at = 7, .rect = .{}, .picture = null };
    try testing.expect(!v.closing(true));
    try testing.expect(v.closing(false));
    try testing.expect(v.ghosting());
    var ats: [Viewer.per_page]usize = undefined;
    try testing.expectEqualSlices(usize, &.{7}, v.ghostEntries(&ats));
    // Opened still: no motion, 1:1 left.
    v.zoom.on = true;
    v.opened(true);
    try testing.expect(v.motion == null and !v.zoom.on);
}

test "the quick look's panels and keys' line read on every theme: text 4.5:1" {
    const bz_ui = @import("bz_ui");
    const contrast = bz_ui.theme.contrast;
    const t = Viewer.chrome_theme;
    for ([_]u32{ t.text, t.text_dim }) |ink| try testing.expect(contrast(ink, t.panel) >= 4.5);
    try testing.expect(contrast(Viewer.hint_color, Viewer.veil_color) >= 4.5);
    // The panels stand off the backdrop.
    try testing.expect(contrast(t.panel, Viewer.veil_color) > 1.2);
}

test "movedCentre: at the photo's edge it stays there, the way back begins at once" {
    // 1000 pixels, 200 seen: the centre goes from 0.1 to 0.9.
    try std.testing.expectApproxEqAbs(@as(f32, 0.55), Viewer.movedCentre(0.5, 50, 1000, 200), 1e-6);
    const edge = Viewer.movedCentre(0.5, 5000, 1000, 200);
    try std.testing.expectApproxEqAbs(@as(f32, 0.9), edge, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.89), Viewer.movedCentre(edge, -10, 1000, 200), 1e-6);
    // Opened at the very corner, it moves at once too.
    try std.testing.expectApproxEqAbs(@as(f32, 0.11), Viewer.movedCentre(0, 10, 1000, 200), 1e-6);
    // All of it seen: nothing to move.
    try std.testing.expectEqual(@as(f32, 0.3), Viewer.movedCentre(0.3, 10, 100, 200));
}
