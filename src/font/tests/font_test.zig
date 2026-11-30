const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Font = @import("../Font.zig");
const Cache = @import("../Cache.zig");
const layout = @import("../layout.zig");
const build = @import("../testing.zig");

const square = build.square;
const bump = build.bump;

fn sample(gpa: Allocator, options: build.SampleOptions) ![]u8 {
    return build.sample(gpa, options);
}

test "font: tables, metrics and the character map" {
    inline for (.{ false, true }) |groups| {
        const bytes = try sample(testing.allocator, .{ .groups = groups });
        defer testing.allocator.free(bytes);
        const f = try Font.init(bytes);
        try testing.expectEqual(1000, f.units_per_em);
        try testing.expectEqual(7, f.glyph_count);
        try testing.expectEqual(@as(f32, 0.016), f.scaleFor(16));
        const m = f.lineMetrics();
        try testing.expectEqual(@as(f32, 800), m.ascent);
        try testing.expectEqual(@as(f32, 200), m.descent);
        try testing.expectEqual(@as(f32, 1000), m.height());
        try testing.expectEqual(1, f.glyphIndex('A'));
        try testing.expectEqual(3, f.glyphIndex(0xE9));
        try testing.expectEqual(6, f.glyphIndex(' '));
        try testing.expectEqual(0, f.glyphIndex('Z'));
        try testing.expectEqual(0, f.glyphIndex(0x1F600));
        try testing.expectEqual(0, f.glyphIndex(0xFFFF));
        try testing.expectEqual(600, f.advance(1));
        try testing.expectEqual(250, f.advance(6));
        try testing.expectEqual(250, f.advance(500)); // past the metrics: the last advance
    }
}

test "font: simple glyph outline" {
    for ([_]bool{ false, true }) |long| {
        const bytes = try sample(testing.allocator, .{ .long_loca = long });
        defer testing.allocator.free(bytes);
        const f = try Font.init(bytes);
        var o: Font.Outline = .{};
        defer o.deinit(testing.allocator);
        try f.outline(testing.allocator, 2, &o);
        try testing.expectEqualSlices(u32, &.{8}, o.ends.items);
        const want = bump[0];
        for (want, o.points.items) |w, p| {
            try testing.expectEqual(@as(f32, @floatFromInt(w.x)), p.x);
            try testing.expectEqual(@as(f32, @floatFromInt(w.y)), p.y);
            try testing.expectEqual(w.on, p.on);
        }
        try f.outline(testing.allocator, 6, &o);
        try testing.expectEqual(0, o.points.items.len);
        try testing.expectEqual(0, o.ends.items.len);
    }
}

test "font: composite glyphs: offset, scale, point matching" {
    const bytes = try sample(testing.allocator, .{});
    defer testing.allocator.free(bytes);
    const f = try Font.init(bytes);
    var o: Font.Outline = .{};
    defer o.deinit(testing.allocator);

    try f.outline(testing.allocator, 3, &o);
    try testing.expectEqualSlices(u32, &.{ 4, 12 }, o.ends.items);
    try testing.expectEqual(Font.Point{ .x = 100, .y = 700, .on = true }, o.points.items[1]);
    try testing.expectEqual(Font.Point{ .x = 1000, .y = -20, .on = true }, o.points.items[4]);
    try testing.expectEqual(Font.Point{ .x = 1100, .y = 80, .on = false }, o.points.items[5]);

    try f.outline(testing.allocator, 4, &o);
    try testing.expectEqual(Font.Point{ .x = 60, .y = 350, .on = true }, o.points.items[1]);

    // The second square's point 0 (100,0) lands on the first one's point 2 (500,700).
    try f.outline(testing.allocator, 5, &o);
    try testing.expectEqual(Font.Point{ .x = 500, .y = 700, .on = true }, o.points.items[4]);
    try testing.expectEqual(Font.Point{ .x = 900, .y = 1400, .on = true }, o.points.items[6]);
}

test "font: kerning from both pair formats" {
    for ([_]bool{ false, true }) |extension| {
        const bytes = try sample(testing.allocator, .{ .extension = extension });
        defer testing.allocator.free(bytes);
        const f = try Font.init(bytes);
        try testing.expectEqual(2, f.kerning.count);
        try testing.expectEqual(-40 - 100, f.kern(1, 2)); // both lookups apply
        try testing.expectEqual(-5, f.kern(1, 3)); // no pair: the classes only
        try testing.expectEqual(15, f.kern(1, 1));
        try testing.expectEqual(-7, f.kern(2, 1)); // 2 has no class on the left
        try testing.expectEqual(0, f.kern(3, 1)); // class 1 × class 0
        try testing.expectEqual(-100, f.kern(3, 2));
        try testing.expectEqual(0, f.kern(6, 6));
    }
}

test "font: a font that is not one" {
    try testing.expectError(error.Truncated, Font.init(""));
    try testing.expectError(error.NotTrueType, Font.init("OTTO\x00\x00\x00\x00\x00\x00\x00\x00"));
    try testing.expectError(error.NotTrueType, Font.init("wOFF\x00\x00\x00\x00\x00\x00\x00\x00"));
    try testing.expectError(error.Collection, Font.init("ttcf\x00\x01\x00\x00\x00\x00\x00\x00"));
    try testing.expectError(error.MissingTable, Font.init("\x00\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00"));
    // A directory that names bytes past the end.
    try testing.expectError(error.Truncated, Font.init("\x00\x01\x00\x00\x00\x01\x00\x00\x00\x00\x00\x00headxxxx\x00\x00\x00\x10\x00\x00\x00\x40"));
}

fn patched(bytes: []u8, table: *const [4]u8, at: usize, value: u16) void {
    const count = std.mem.readInt(u16, bytes[4..6], .big);
    for (0..count) |i| {
        const rec = 12 + 16 * i;
        if (!std.mem.eql(u8, bytes[rec..][0..4], table)) continue;
        const off = std.mem.readInt(u32, bytes[rec + 8 ..][0..4], .big);
        std.mem.writeInt(u16, bytes[off + at ..][0..2], value, .big);
        return;
    }
    unreachable;
}

test "font: tables with values out of range" {
    const cases = [_]struct { table: *const [4]u8, at: usize, value: u16, err: Font.Error }{
        .{ .table = "head", .at = 12, .value = 0, .err = error.BadTable }, // magic
        .{ .table = "head", .at = 18, .value = 8, .err = error.BadTable }, // units per em
        .{ .table = "head", .at = 18, .value = 20000, .err = error.BadTable },
        .{ .table = "head", .at = 50, .value = 2, .err = error.BadTable }, // loca format
        .{ .table = "head", .at = 50, .value = 1, .err = error.Truncated }, // long loca, short table
        .{ .table = "maxp", .at = 4, .value = 0, .err = error.BadTable },
        .{ .table = "maxp", .at = 4, .value = 9000, .err = error.Truncated }, // loca too short
        .{ .table = "hhea", .at = 34, .value = 0, .err = error.BadTable },
        .{ .table = "hhea", .at = 34, .value = 8, .err = error.BadTable },
        .{ .table = "cmap", .at = 4, .value = 7, .err = error.BadTable }, // not Unicode
        .{ .table = "cmap", .at = 12, .value = 6, .err = error.BadTable }, // format 6
        .{ .table = "cmap", .at = 18, .value = 7, .err = error.BadTable }, // odd segment count
        .{ .table = "cmap", .at = 18, .value = 0xFFFE, .err = error.BadTable }, // past the table
    };
    for (cases) |case| {
        const bytes = try sample(testing.allocator, .{});
        defer testing.allocator.free(bytes);
        patched(bytes, case.table, case.at, case.value);
        try testing.expectError(case.err, Font.init(bytes));
    }
}

test "font: a broken GPOS leaves the font without kerning" {
    const cases = [_]struct { at: usize, value: u16 }{
        .{ .at = 0, .value = 2 }, // version
        .{ .at = 6, .value = 0xFFF0 }, // feature list past the end
        .{ .at = 8, .value = 0xFFF0 },
    };
    for (cases) |case| {
        const bytes = try sample(testing.allocator, .{});
        defer testing.allocator.free(bytes);
        patched(bytes, "GPOS", case.at, case.value);
        const f = try Font.init(bytes);
        try testing.expectEqual(0, f.kerning.count);
        try testing.expectEqual(0, f.kern(1, 2));
        try testing.expectEqual(1, f.glyphIndex('A'));
    }
}

fn oneGlyph(gpa: Allocator, g: build.Glyph) ![]u8 {
    return build.build(gpa, .{ .glyphs = &.{ .empty, g, .{ .simple = square } }, .cmap = &.{.{ .cp = 'A', .glyph = 1 }} });
}

test "font: malformed glyphs" {
    const cases = [_]struct { glyph: build.Glyph, err: Font.GlyphError }{
        .{ .glyph = .{ .raw = "\x01" }, .err = error.BadGlyph }, // 256 contours, no end points
        .{ .glyph = .{ .raw = "\x00\x01\x00\x00\x00\x00\x00\x00\x00\x00" }, .err = error.BadGlyph }, // no end points
        .{ .glyph = .{ .raw = "\x00\x02\x00\x00\x00\x00\x00\x00\x00\x00\x00\x05\x00\x02\x00\x00" }, .err = error.BadGlyph }, // ends out of order
        .{ .glyph = .{ .raw = "\x00\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x00\x09\x05" }, .err = error.BadGlyph }, // a flag run past the points
        .{ .glyph = .{ .raw = "\x00\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x01" }, .err = error.BadGlyph }, // no x
        .{ .glyph = .{ .raw = "\x00\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\xff\xff\x01" }, .err = error.BadGlyph }, // instructions past the end
        .{ .glyph = .{ .raw = "\xff\xfe\x00\x00\x00\x00\x00\x00\x00\x00" }, .err = error.BadGlyph }, // -2 contours
        .{ .glyph = .{ .raw = "\xff\xff\x00\x00\x00\x00\x00\x00\x00\x00\x00\x03" }, .err = error.BadGlyph }, // component cut
        .{ .glyph = .{ .composite = &.{.{ .glyph = 1 }} }, .err = error.TooDeep }, // itself
        .{ .glyph = .{ .composite = &.{.{ .glyph = 9 }} }, .err = error.BadGlyph }, // no such glyph
        .{ .glyph = .{ .composite = &.{ .{ .glyph = 2 }, .{ .glyph = 2, .match = .{ 4, 0 } } } }, .err = error.BadGlyph },
        .{ .glyph = .{ .composite = &.{ .{ .glyph = 2 }, .{ .glyph = 2, .match = .{ 0, 4 } } } }, .err = error.BadGlyph },
        .{ .glyph = .{ .composite = &.{.{ .glyph = 2, .match = .{ 0, 0 } }} }, .err = error.BadGlyph }, // nothing to match
    };
    for (cases) |case| {
        const bytes = try oneGlyph(testing.allocator, case.glyph);
        defer testing.allocator.free(bytes);
        const f = try Font.init(bytes);
        var o: Font.Outline = .{};
        defer o.deinit(testing.allocator);
        try testing.expectError(case.err, f.outline(testing.allocator, 1, &o));
        try testing.expectError(error.BadGlyph, f.outline(testing.allocator, 3, &o));
        try f.outline(testing.allocator, 2, &o); // the next glyph still reads
        try testing.expectEqual(4, o.points.items.len);
    }
}

test "font: points bounded" {
    // A composite of 64 squares of 4 points each, nested to fan out: 4^6 squares would be
    // 16384 points; 4^8 is past max_points.
    var glyphs: [10]build.Glyph = undefined;
    glyphs[0] = .empty;
    glyphs[1] = .{ .simple = square };
    const parts = [_][4]build.Component{
        @splat(.{ .glyph = 1 }), @splat(.{ .glyph = 2 }), @splat(.{ .glyph = 3 }), @splat(.{ .glyph = 4 }),
        @splat(.{ .glyph = 5 }), @splat(.{ .glyph = 6 }), @splat(.{ .glyph = 7 }), @splat(.{ .glyph = 8 }),
    };
    for (2..10) |i| glyphs[i] = .{ .composite = &parts[i - 2] };
    const bytes = try build.build(testing.allocator, .{ .glyphs = &glyphs });
    defer testing.allocator.free(bytes);
    const f = try Font.init(bytes);
    var o: Font.Outline = .{};
    defer o.deinit(testing.allocator);
    try f.outline(testing.allocator, 7, &o);
    try testing.expectEqual(4 * 4096, o.points.items.len);
    try testing.expectError(error.TooManyPoints, f.outline(testing.allocator, 9, &o));
}

test "font: a tree of empty components ends" {
    // Each level 1000 components of the next, the last empty: no point is ever added, so
    // only the count of components read stops 1000^7 visits.
    var glyphs: [10]build.Glyph = undefined;
    glyphs[0] = .empty;
    glyphs[1] = .empty;
    var parts: [8][1000]build.Component = undefined;
    for (2..10) |i| {
        parts[i - 2] = @splat(.{ .glyph = @intCast(i - 1) });
        glyphs[i] = .{ .composite = &parts[i - 2] };
    }
    const bytes = try build.build(testing.allocator, .{ .glyphs = &glyphs });
    defer testing.allocator.free(bytes);
    const f = try Font.init(bytes);
    var o: Font.Outline = .{};
    defer o.deinit(testing.allocator);
    try testing.expectError(error.TooManyPoints, f.outline(testing.allocator, 9, &o));
    try f.outline(testing.allocator, 2, &o);
    try testing.expectEqual(0, o.points.items.len);
}

/// Everything the interface does with a font: open it, read and draw glyphs, kern, lay out.
fn exercise(gpa: Allocator, bytes: []const u8) !void {
    const f = try Font.init(bytes);
    var cache = try Cache.init(gpa, 128, 128);
    defer cache.deinit();
    const n = @min(f.glyph_count, 32);
    for (0..n) |g| {
        const id: Font.GlyphId = @intCast(g);
        _ = cache.get(&f, 0, id, 12, @intCast(g % Cache.subpixels)) catch |err| switch (err) {
            error.AtlasFull => cache.reset(),
            else => return err,
        };
        _ = f.kern(id, @intCast((g * 7 + 3) % f.glyph_count));
        _ = f.advance(id);
    }
    var r = layout.run(&f, 14, "AB\xc3\xa9 \xff\xe2\x82CDE");
    while (r.next()) |p| {
        _ = cache.get(&f, 1, p.glyph, 14, Cache.snap(p.x).subpixel) catch |err| switch (err) {
            error.AtlasFull => cache.reset(),
            else => return err,
        };
    }
}

test "font: allocation failures" {
    const bytes = try sample(testing.allocator, .{});
    defer testing.allocator.free(bytes);
    try core.testing.expectAllocationFailureSafe(exercise, bytes);
}

test "font: fuzz" {
    var seeds: [3][]u8 = undefined;
    seeds[0] = try sample(testing.allocator, .{});
    defer testing.allocator.free(seeds[0]);
    seeds[1] = try sample(testing.allocator, .{ .long_loca = true, .extension = true, .groups = true });
    defer testing.allocator.free(seeds[1]);
    seeds[2] = try oneGlyph(testing.allocator, .{ .composite = &.{ .{ .glyph = 2, .scale = 1.5 }, .{ .glyph = 2, .match = .{ 1, 3 } } } });
    defer testing.allocator.free(seeds[2]);
    for (seeds) |s| try testing.expect(s.len <= core.testing.max_fuzz_input);
    try core.testing.fuzzParser(exercise, &.{ seeds[0], seeds[1], seeds[2] });
}
