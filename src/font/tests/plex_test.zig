const std = @import("std");
const testing = std.testing;
const font = @import("../root.zig");
const Font = font.Font;

const Glyph = struct { cp: u21, id: u16, advance: u16, area: f64, bounds: [4]f32 };
const Pair = struct { left: u21, right: u21, value: i32 };
const Face = struct {
    units_per_em: u16,
    glyph_count: u16,
    ascender: i16,
    descender: i16,
    line_gap: i16,
    glyphs: []const Glyph,
    kerning_text: []const u8,
    pairs: []const Pair,
};
// Read from the same files by fontTools.
const reference: struct { regular: Face, semibold: Face } = @import("plex_reference.zon");

fn check(bytes: []const u8, want: Face) !void {
    const f = try Font.init(bytes);
    try testing.expectEqual(want.units_per_em, f.units_per_em);
    try testing.expectEqual(want.glyph_count, f.glyph_count);
    try testing.expectEqual(want.ascender, f.ascender);
    try testing.expectEqual(want.descender, f.descender);
    try testing.expectEqual(want.line_gap, f.line_gap);
    try testing.expectEqual(3, f.kerning.count / 4); // three lookups of four subtables

    var o: Font.Outline = .{};
    defer o.deinit(testing.allocator);
    var r: font.raster.Rasterizer = .{};
    defer r.deinit(testing.allocator);
    for (want.glyphs) |g| {
        try testing.expectEqual(g.id, f.glyphIndex(g.cp));
        try testing.expectEqual(g.advance, f.advance(g.id));
        try f.outline(testing.allocator, g.id, &o);
        if (o.points.items.len == 0) {
            try testing.expectEqual(0, g.area);
            continue;
        }
        var lo: [2]f32 = .{ std.math.inf(f32), std.math.inf(f32) };
        var hi: [2]f32 = .{ -std.math.inf(f32), -std.math.inf(f32) };
        for (o.points.items) |p| {
            lo = .{ @min(lo[0], p.x), @min(lo[1], p.y) };
            hi = .{ @max(hi[0], p.x), @max(hi[1], p.y) };
        }
        try testing.expectEqual(g.bounds, [4]f32{ lo[0], lo[1], hi[0], hi[1] });
        // The ink at 64 px matches the outline's area: lines inside the curves make it a
        // little short.
        const scale: f32 = 0.064;
        const b = try r.render(testing.allocator, o.contours(), scale, 0.25);
        var ink: f64 = 0;
        for (b.pixels) |px| ink += @as(f64, @floatFromInt(px)) / 255;
        const area = g.area * scale * scale;
        // Each pixel is rounded to 1/255: along an edge that adds up, either way.
        const rounding = @as(f64, @floatFromInt(b.width + b.height)) * 2 / 255;
        try testing.expect(ink <= area + rounding);
        try testing.expect(area - ink <= area * 0.01 + rounding);
    }

    // Every pair of the text, kerned as fontTools reads GPOS.
    var pairs: usize = 0;
    for (want.kerning_text) |a| for (want.kerning_text) |b| {
        var value: i32 = 0;
        for (want.pairs) |p| if (p.left == a and p.right == b) {
            value = p.value;
        };
        if (value != 0) pairs += 1;
        try testing.expectEqual(value, f.kern(f.glyphIndex(a), f.glyphIndex(b)));
    };
    try testing.expectEqual(want.pairs.len, pairs);
    try testing.expect(pairs > 300);

    // Every glyph of the font reads and draws.
    var cache = try font.Cache.init(testing.allocator, 1024, 1024);
    defer cache.deinit();
    for (0..f.glyph_count) |g| {
        try f.outline(testing.allocator, @intCast(g), &o);
        _ = try cache.get(&f, 0, @intCast(g), 13, @intCast(g % font.Cache.subpixels));
    }
    try testing.expectEqual(0, cache.bad_glyphs);
}

test "plex: Regular and SemiBold read as fontTools reads them" {
    try check(font.plex.regular, reference.regular);
    try check(font.plex.semibold, reference.semibold);
}

test "plex: a line of interface text" {
    const f = try Font.init(font.plex.regular);
    const text = "Esposizione +0,37 EV · Bilanciamento del bianco: Luce diurna (5500 K) — più è già";
    var r = font.layout.run(&f, 13, text);
    var missing: usize = 0;
    var last: f32 = -1;
    while (r.next()) |p| {
        if (p.glyph == 0) missing += 1;
        try testing.expect(p.x > last);
        last = p.x;
    }
    try testing.expectEqual(0, missing);
    const m = f.lineMetrics().scaled(f.scaleFor(13));
    try testing.expectApproxEqAbs(16.9, m.height(), 1e-4);
    try testing.expect(std.mem.indexOf(u8, font.plex.licence, "SIL OPEN FONT LICENSE Version 1.1") != null);
}
