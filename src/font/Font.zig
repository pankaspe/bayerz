//! A TrueType font (quadratic `glyf` outlines) read from untrusted bytes. `init` checks the
//! table directory and the tables every glyph needs, and keeps slices into the bytes: nothing
//! is copied or allocated, and the bytes must outlive the font. Glyphs are read on demand,
//! each read bounds-checked.
//!
//! Read: the character map (formats 4 and 12), horizontal metrics, simple and composite
//! outlines, and kerning from GPOS pair adjustment (`kern` feature, both formats, the first
//! glyph's advance). Not read: hinting instructions, CFF outlines, collections, the old
//! `kern` table, marks and other GPOS/GSUB lookups.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Font = @This();

/// Largest font read.
pub const max_bytes: usize = 32 << 20;
/// Deepest nesting of composite glyphs.
pub const max_depth = 8;
/// Most points and contours in one glyph, its components included.
pub const max_points = 1 << 16;
pub const max_contours = 1 << 14;
/// Most components read for one glyph, at every depth (empty ones cost no point, so the
/// point limit alone would not end a tree of them).
pub const max_components = 1 << 14;
/// Most kerning lookups and subtables kept; further ones are ignored.
pub const max_kern_lookups = 16;
pub const max_kern_subtables = 64;

pub const Error = error{
    TooLarge,
    /// A table or a field past the end of the bytes.
    Truncated,
    /// Not a TrueType font: CFF outlines, or not a font at all.
    NotTrueType,
    /// A font collection (`ttcf`).
    Collection,
    MissingTable,
    /// A table whose values make no font: a bad magic number, a count out of range, no
    /// character map that can be read.
    BadTable,
};

pub const GlyphError = error{
    OutOfMemory,
    /// Glyph data that does not decode: past its end, a contour end out of order, a component
    /// that names a point it does not have.
    BadGlyph,
    TooDeep,
    TooManyPoints,
};

pub const GlyphId = u16;

/// One point of an outline in font units, y up. Off-curve points are quadratic control points;
/// between two of them lies an implied on-curve point.
pub const Point = struct {
    x: f32,
    y: f32,
    on: bool,
};

/// A glyph's contours, reused from glyph to glyph (`outline` clears it, keeping its memory).
pub const Outline = struct {
    points: std.ArrayList(Point) = .empty,
    /// One past the last point of each contour.
    ends: std.ArrayList(u32) = .empty,
    /// Flags of the simple glyph being decoded.
    flags: std.ArrayList(u8) = .empty,

    pub fn deinit(o: *Outline, gpa: Allocator) void {
        o.points.deinit(gpa);
        o.ends.deinit(gpa);
        o.flags.deinit(gpa);
        o.* = undefined;
    }

    pub fn clear(o: *Outline) void {
        o.points.clearRetainingCapacity();
        o.ends.clearRetainingCapacity();
    }

    pub fn contours(o: *const Outline) Contours {
        return .{ .points = o.points.items, .ends = o.ends.items };
    }
};

/// Contours to draw: points as in a glyph (font units, y up), one past each contour's last.
pub const Contours = struct {
    points: []const Point,
    ends: []const u32,
};

/// A drawing that is not a font's glyph (the logo), drawn like one: `units_per_em` units make
/// the size asked for, the origin is its baseline's left end.
pub const Shape = struct {
    /// Tells it from other shapes in a cache.
    id: u16,
    units_per_em: f32,
    contours: Contours,
};

/// Line spacing, in font units: ascent above the baseline and descent below it, both positive.
pub const LineMetrics = struct {
    ascent: f32,
    descent: f32,
    line_gap: f32,

    pub fn height(m: LineMetrics) f32 {
        return m.ascent + m.descent + m.line_gap;
    }

    pub fn scaled(m: LineMetrics, scale: f32) LineMetrics {
        return .{ .ascent = m.ascent * scale, .descent = m.descent * scale, .line_gap = m.line_gap * scale };
    }
};

bytes: []const u8,
units_per_em: u16,
glyph_count: u16,
long_loca: bool,
ascender: i16,
descender: i16,
line_gap: i16,
hmetric_count: u16,
hmtx: []const u8,
loca: []const u8,
glyf: []const u8,
cmap: Cmap,
kerning: Kerning,

pub fn init(bytes: []const u8) Error!Font {
    if (bytes.len > max_bytes) return error.TooLarge;
    switch (try be32(bytes, 0)) {
        0x00010000, tag("true") => {},
        tag("ttcf") => return error.Collection,
        else => return error.NotTrueType,
    }
    const count = try be16(bytes, 4);
    var head: ?[]const u8 = null;
    var maxp: ?[]const u8 = null;
    var hhea: ?[]const u8 = null;
    var hmtx: ?[]const u8 = null;
    var loca: ?[]const u8 = null;
    var glyf: ?[]const u8 = null;
    var cmap: ?[]const u8 = null;
    var gpos: ?[]const u8 = null;
    for (0..count) |i| {
        const rec = 12 + 16 * i;
        const t = try be32(bytes, rec);
        const table = try sub(bytes, try be32(bytes, rec + 8), try be32(bytes, rec + 12));
        const slot: *?[]const u8 = switch (t) {
            tag("head") => &head,
            tag("maxp") => &maxp,
            tag("hhea") => &hhea,
            tag("hmtx") => &hmtx,
            tag("loca") => &loca,
            tag("glyf") => &glyf,
            tag("cmap") => &cmap,
            tag("GPOS") => &gpos,
            else => continue,
        };
        if (slot.* == null) slot.* = table;
    }
    const h = head orelse return error.MissingTable;
    const m = maxp orelse return error.MissingTable;
    const hh = hhea orelse return error.MissingTable;

    if (h.len < 54 or try be32(h, 12) != 0x5F0F3CF5) return error.BadTable;
    const upem = try be16(h, 18);
    if (upem < 16 or upem > 16384) return error.BadTable;
    const long_loca = switch (try be16(h, 50)) {
        0 => false,
        1 => true,
        else => return error.BadTable,
    };
    const glyph_count = try be16(m, 4);
    if (glyph_count == 0) return error.BadTable;
    if (hh.len < 36) return error.Truncated;
    const hmetric_count = try be16(hh, 34);
    if (hmetric_count == 0 or hmetric_count > glyph_count) return error.BadTable;

    const mtx = hmtx orelse return error.MissingTable;
    if (mtx.len < @as(usize, hmetric_count) * 4) return error.Truncated;
    const lo = loca orelse return error.MissingTable;
    if (lo.len < (@as(usize, glyph_count) + 1) * @as(usize, if (long_loca) 4 else 2)) return error.Truncated;

    return .{
        .bytes = bytes,
        .units_per_em = upem,
        .glyph_count = glyph_count,
        .long_loca = long_loca,
        .ascender = @bitCast(try be16(hh, 4)),
        .descender = @bitCast(try be16(hh, 6)),
        .line_gap = @bitCast(try be16(hh, 8)),
        .hmetric_count = hmetric_count,
        .hmtx = mtx,
        .loca = lo,
        .glyf = glyf orelse return error.MissingTable,
        .cmap = try Cmap.init(cmap orelse return error.MissingTable),
        .kerning = if (gpos) |g| Kerning.init(g) else .{},
    };
}

/// Pixels per font unit at a size of `px` pixels per em.
pub fn scaleFor(f: *const Font, px: f32) f32 {
    return px / @as(f32, @floatFromInt(f.units_per_em));
}

pub fn lineMetrics(f: *const Font) LineMetrics {
    return .{
        .ascent = @floatFromInt(f.ascender),
        .descent = -@as(f32, @floatFromInt(f.descender)),
        .line_gap = @floatFromInt(@max(f.line_gap, 0)),
    };
}

/// The glyph of a character, 0 (the font's missing-glyph box) when it has none.
pub fn glyphIndex(f: *const Font, codepoint: u21) GlyphId {
    const g = f.cmap.lookup(codepoint);
    return if (g < f.glyph_count) @intCast(g) else 0;
}

/// Advance width in font units.
pub fn advance(f: *const Font, glyph: GlyphId) u16 {
    const i = @min(glyph, f.hmetric_count - 1);
    return be16(f.hmtx, @as(usize, i) * 4) catch unreachable; // checked in init
}

/// Kerning between two glyphs side by side, in font units: added to the first one's advance.
pub fn kern(f: *const Font, left: GlyphId, right: GlyphId) i32 {
    return f.kerning.pair(left, right);
}

/// Reads a glyph's contours into `out` (cleared first), in font units.
pub fn outline(f: *const Font, gpa: Allocator, glyph: GlyphId, out: *Outline) GlyphError!void {
    out.clear();
    var budget: u32 = max_components;
    try f.appendGlyph(gpa, glyph, out, .identity, 0, &budget);
}

const Affine = struct {
    a: f32,
    b: f32,
    c: f32,
    d: f32,
    e: f32,
    f: f32,

    const identity: Affine = .{ .a = 1, .b = 0, .c = 0, .d = 1, .e = 0, .f = 0 };

    fn apply(t: Affine, x: f32, y: f32) [2]f32 {
        return .{ t.a * x + t.c * y + t.e, t.b * x + t.d * y + t.f };
    }

    /// `t` after `inner`: a point goes through `inner` first.
    fn after(t: Affine, inner: Affine) Affine {
        return .{
            .a = t.a * inner.a + t.c * inner.b,
            .b = t.b * inner.a + t.d * inner.b,
            .c = t.a * inner.c + t.c * inner.d,
            .d = t.b * inner.c + t.d * inner.d,
            .e = t.a * inner.e + t.c * inner.f + t.e,
            .f = t.b * inner.e + t.d * inner.f + t.f,
        };
    }
};

fn glyphData(f: *const Font, glyph: GlyphId) GlyphError![]const u8 {
    if (glyph >= f.glyph_count) return error.BadGlyph;
    const i: usize = glyph;
    const start: usize, const end: usize = if (f.long_loca)
        .{ be32(f.loca, i * 4) catch unreachable, be32(f.loca, i * 4 + 4) catch unreachable }
    else
        .{ @as(usize, be16(f.loca, i * 2) catch unreachable) * 2, @as(usize, be16(f.loca, i * 2 + 2) catch unreachable) * 2 };
    if (end < start or end > f.glyf.len) return error.BadGlyph;
    return f.glyf[start..end];
}

fn appendGlyph(f: *const Font, gpa: Allocator, glyph: GlyphId, out: *Outline, t: Affine, depth: u32, budget: *u32) GlyphError!void {
    const data = try f.glyphData(glyph);
    if (data.len == 0) return; // no outline: a space
    const contours: i16 = @bitCast(be16(data, 0) catch return error.BadGlyph);
    if (contours >= 0) return appendSimple(gpa, data, @intCast(contours), out, t);
    if (contours != -1) return error.BadGlyph;
    if (depth >= max_depth) return error.TooDeep;

    const base = out.points.items.len;
    var pos: usize = 10;
    while (true) {
        const flags = be16(data, pos) catch return error.BadGlyph;
        const child = be16(data, pos + 2) catch return error.BadGlyph;
        pos += 4;
        if (budget.* == 0) return error.TooManyPoints;
        budget.* -= 1;
        var arg1: i32 = undefined;
        var arg2: i32 = undefined;
        const xy_values = flags & 0x0002 != 0;
        if (flags & 0x0001 != 0) {
            const a = be16(data, pos) catch return error.BadGlyph;
            const b = be16(data, pos + 2) catch return error.BadGlyph;
            arg1 = if (xy_values) @as(i16, @bitCast(a)) else @as(i32, a);
            arg2 = if (xy_values) @as(i16, @bitCast(b)) else @as(i32, b);
            pos += 4;
        } else {
            const a = byte(data, pos) catch return error.BadGlyph;
            const b = byte(data, pos + 1) catch return error.BadGlyph;
            arg1 = if (xy_values) @as(i8, @bitCast(a)) else @as(i32, a);
            arg2 = if (xy_values) @as(i8, @bitCast(b)) else @as(i32, b);
            pos += 2;
        }
        var m: Affine = .identity;
        if (flags & 0x0008 != 0) {
            const s = try f2dot14(data, pos);
            m.a = s;
            m.d = s;
            pos += 2;
        } else if (flags & 0x0040 != 0) {
            m.a = try f2dot14(data, pos);
            m.d = try f2dot14(data, pos + 2);
            pos += 4;
        } else if (flags & 0x0080 != 0) {
            m.a = try f2dot14(data, pos);
            m.b = try f2dot14(data, pos + 2);
            m.c = try f2dot14(data, pos + 4);
            m.d = try f2dot14(data, pos + 6);
            pos += 8;
        }

        const first = out.points.items.len;
        if (xy_values) {
            var dx: f32 = @floatFromInt(arg1);
            var dy: f32 = @floatFromInt(arg2);
            // The offset is in the parent's units unless the component asks for it scaled.
            if (flags & 0x0800 != 0 and flags & 0x1000 == 0) {
                const scaled = m.apply(dx, dy);
                dx = scaled[0];
                dy = scaled[1];
            }
            m.e = dx;
            m.f = dy;
            try f.appendGlyph(gpa, child, out, t.after(m), depth + 1, budget);
        } else {
            // Point matching: the child's point arg2 lands on point arg1 of the components
            // before it.
            try f.appendGlyph(gpa, child, out, t.after(m), depth + 1, budget);
            const parent_point = base + @as(usize, @intCast(arg1));
            const child_point: usize = @intCast(arg2);
            if (parent_point >= first or first + child_point >= out.points.items.len) return error.BadGlyph;
            const p = out.points.items[parent_point];
            const c = out.points.items[first + child_point];
            const dx = p.x - c.x;
            const dy = p.y - c.y;
            for (out.points.items[first..]) |*q| {
                q.x += dx;
                q.y += dy;
            }
        }
        if (flags & 0x0020 == 0) break;
    }
}

fn appendSimple(gpa: Allocator, data: []const u8, contours: usize, out: *Outline, t: Affine) GlyphError!void {
    if (contours == 0) return;
    if (out.ends.items.len + contours > max_contours) return error.TooManyPoints;
    var last: i32 = -1;
    for (0..contours) |i| {
        const end: i32 = be16(data, 10 + 2 * i) catch return error.BadGlyph;
        if (end < last) return error.BadGlyph;
        last = end;
    }
    const count: usize = @intCast(last + 1);
    const base = out.points.items.len;
    if (base + count > max_points) return error.TooManyPoints;
    var pos = 10 + 2 * contours;
    const instructions = be16(data, pos) catch return error.BadGlyph;
    pos += 2 + @as(usize, instructions);

    const flags = &out.flags;
    flags.clearRetainingCapacity();
    try flags.ensureTotalCapacity(gpa, count);
    while (flags.items.len < count) {
        const fl = byte(data, pos) catch return error.BadGlyph;
        pos += 1;
        var repeat: usize = 1;
        if (fl & 0x08 != 0) {
            repeat += byte(data, pos) catch return error.BadGlyph;
            pos += 1;
        }
        if (flags.items.len + repeat > count) return error.BadGlyph;
        flags.appendNTimesAssumeCapacity(fl, repeat);
    }

    try out.points.ensureUnusedCapacity(gpa, count);
    try out.ends.ensureUnusedCapacity(gpa, contours);
    // x coordinates first, kept in the points; then y, and only then the transform.
    var x: i32 = 0;
    for (flags.items) |fl| {
        if (fl & 0x02 != 0) {
            const d: i32 = byte(data, pos) catch return error.BadGlyph;
            pos += 1;
            x += if (fl & 0x10 != 0) d else -d;
        } else if (fl & 0x10 == 0) {
            x += @as(i16, @bitCast(be16(data, pos) catch return error.BadGlyph));
            pos += 2;
        }
        out.points.appendAssumeCapacity(.{ .x = @floatFromInt(x), .y = 0, .on = fl & 0x01 != 0 });
    }
    var y: i32 = 0;
    for (flags.items, out.points.items[base..]) |fl, *p| {
        if (fl & 0x04 != 0) {
            const d: i32 = byte(data, pos) catch return error.BadGlyph;
            pos += 1;
            y += if (fl & 0x20 != 0) d else -d;
        } else if (fl & 0x20 == 0) {
            y += @as(i16, @bitCast(be16(data, pos) catch return error.BadGlyph));
            pos += 2;
        }
        const q = t.apply(p.x, @floatFromInt(y));
        p.x = q[0];
        p.y = q[1];
    }
    for (0..contours) |i| {
        const end: u32 = be16(data, 10 + 2 * i) catch unreachable;
        out.ends.appendAssumeCapacity(@intCast(base + end + 1));
    }
}

fn f2dot14(data: []const u8, pos: usize) GlyphError!f32 {
    const v: i16 = @bitCast(be16(data, pos) catch return error.BadGlyph);
    return @as(f32, @floatFromInt(v)) / 16384.0;
}

/// The character map: the best subtable of the ones read.
pub const Cmap = struct {
    format: enum { segments, groups },
    table: []const u8,
    count: u32,

    fn init(cmap: []const u8) Error!Cmap {
        const records = try be16(cmap, 2);
        var best: ?Cmap = null;
        var best_rank: u8 = 0;
        for (0..records) |i| {
            const rec = 4 + 8 * i;
            const platform = try be16(cmap, rec);
            const encoding = try be16(cmap, rec + 2);
            const offset = try be32(cmap, rec + 4);
            const unicode = platform == 0 or (platform == 3 and (encoding == 1 or encoding == 10));
            if (!unicode or offset >= cmap.len) continue;
            const table = cmap[offset..];
            const c = parseSubtable(table) catch continue;
            const rank: u8 = if (c.format == .groups) 2 else 1;
            if (rank > best_rank) {
                best = c;
                best_rank = rank;
            }
        }
        return best orelse error.BadTable;
    }

    fn parseSubtable(table: []const u8) Error!Cmap {
        switch (try be16(table, 0)) {
            4 => {
                // The length field is 16 bits and some fonts outgrow it: the rest of the table
                // bounds the subtable.
                const seg_x2 = try be16(table, 6);
                if (seg_x2 == 0 or seg_x2 % 2 != 0) return error.BadTable;
                const segs: usize = seg_x2 / 2;
                if (table.len < 16 + 8 * segs) return error.Truncated;
                return .{ .format = .segments, .table = table, .count = @intCast(segs) };
            },
            12 => {
                const len = try be32(table, 4);
                const t = try sub(table, 0, len);
                const groups = try be32(t, 12);
                if (groups > (t.len -| 16) / 12) return error.Truncated;
                return .{ .format = .groups, .table = t, .count = groups };
            },
            else => return error.BadTable,
        }
    }

    pub fn lookup(c: Cmap, cp: u21) u32 {
        return switch (c.format) {
            .segments => c.segment(cp) catch 0,
            .groups => c.group(cp) catch 0,
        };
    }

    fn segment(c: Cmap, cp: u21) error{Truncated}!u32 {
        if (cp > 0xFFFF) return 0;
        const t = c.table;
        const n: usize = c.count;
        // The first segment whose end is at or past the character.
        var lo: usize = 0;
        var hi: usize = n;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (try be16(t, 14 + 2 * mid) < cp) lo = mid + 1 else hi = mid;
        }
        if (lo == n) return 0;
        const start = try be16(t, 16 + 2 * n + 2 * lo);
        if (start > cp) return 0;
        const delta = try be16(t, 16 + 4 * n + 2 * lo);
        const range_pos = 16 + 6 * n + 2 * lo;
        const range = try be16(t, range_pos);
        if (range == 0) return @as(u16, @truncate(cp)) +% delta;
        const g = try be16(t, range_pos + range + 2 * (@as(usize, cp) - start));
        return if (g == 0) 0 else g +% delta;
    }

    fn group(c: Cmap, cp: u21) error{Truncated}!u32 {
        const t = c.table;
        var lo: usize = 0;
        var hi: usize = c.count;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const rec = 16 + 12 * mid;
            if (try be32(t, rec + 4) < cp) {
                lo = mid + 1;
            } else if (try be32(t, rec) > cp) {
                hi = mid;
            } else {
                const g = @as(u64, try be32(t, rec + 8)) + (cp - try be32(t, rec));
                return if (g > std.math.maxInt(u16)) 0 else @intCast(g);
            }
        }
        return 0;
    }
};

/// The pair adjustment subtables of GPOS's `kern` lookups, in lookup order.
pub const Kerning = struct {
    gpos: []const u8 = &.{},
    /// Offsets into `gpos` of the subtables, and the lookup each belongs to.
    subtables: [max_kern_subtables]u32 = undefined,
    lookups: [max_kern_subtables]u8 = undefined,
    count: u8 = 0,

    /// Any error leaves the font without kerning (or with the subtables found before it).
    fn init(gpos: []const u8) Kerning {
        var k: Kerning = .{ .gpos = gpos };
        k.collect() catch {};
        return k;
    }

    fn collect(k: *Kerning) error{ Truncated, BadTable }!void {
        const g = k.gpos;
        if (try be16(g, 0) != 1) return error.BadTable;
        const features: usize = try be16(g, 6);
        const lookup_list: usize = try be16(g, 8);
        // The lookup indices of every `kern` feature, each once, in lookup order.
        var indices: [max_kern_lookups]u16 = undefined;
        var n: usize = 0;
        const feature_count = try be16(g, features);
        for (0..feature_count) |i| {
            const rec = features + 2 + 6 * i;
            if (try be32(g, rec) != tag("kern")) continue;
            const feature = features + @as(usize, try be16(g, rec + 4));
            const count = try be16(g, feature + 2);
            for (0..count) |j| {
                const index = try be16(g, feature + 4 + 2 * j);
                if (std.mem.indexOfScalar(u16, indices[0..n], index) != null) continue;
                if (n == indices.len) break;
                indices[n] = index;
                n += 1;
            }
        }
        std.mem.sort(u16, indices[0..n], {}, std.sort.asc(u16));

        const lookup_count = try be16(g, lookup_list);
        for (indices[0..n], 0..) |index, li| {
            if (index >= lookup_count) continue;
            const lookup = lookup_list + @as(usize, try be16(g, lookup_list + 2 + 2 * @as(usize, index)));
            const kind = try be16(g, lookup);
            if (kind != 2 and kind != 9) continue;
            const subtables = try be16(g, lookup + 4);
            for (0..subtables) |s| {
                var at = lookup + @as(usize, try be16(g, lookup + 6 + 2 * s));
                if (kind == 9) {
                    if (try be16(g, at) != 1 or try be16(g, at + 2) != 2) continue;
                    at += try be32(g, at + 4);
                }
                if (!validPairPos(g, at)) continue;
                if (k.count == max_kern_subtables) return;
                k.subtables[k.count] = std.math.cast(u32, at) orelse return error.BadTable;
                k.lookups[k.count] = @intCast(li);
                k.count += 1;
            }
        }
    }

    fn validPairPos(g: []const u8, at: usize) bool {
        const format = be16(g, at) catch return false;
        const header: usize = switch (format) {
            1 => 10,
            2 => 16,
            else => return false,
        };
        if (at > g.len or g.len - at < header) return false;
        const coverage = be16(g, at + 2) catch return false;
        return at + coverage < g.len;
    }

    pub fn pair(k: Kerning, left: GlyphId, right: GlyphId) i32 {
        var total: i32 = 0;
        var done: ?u8 = null;
        for (k.subtables[0..k.count], k.lookups[0..k.count]) |at, lookup| {
            if (done == lookup) continue;
            const value = pairPos(k.gpos, at, left, right) catch null;
            if (value) |v| {
                total += v;
                done = lookup;
            }
        }
        return total;
    }

    /// The first glyph's advance change from one subtable, null when it does not apply.
    fn pairPos(g: []const u8, at: usize, left: GlyphId, right: GlyphId) error{Truncated}!?i32 {
        const index = try coverageIndex(g, at + try be16(g, at + 2), left) orelse return null;
        const vf1 = try be16(g, at + 4);
        const vf2 = try be16(g, at + 6);
        const size1 = valueSize(vf1);
        const size2 = valueSize(vf2);
        // XAdvance follows XPlacement and YPlacement when they are present.
        const advance_at: ?usize = if (vf1 & 0x0004 != 0) 2 * @as(usize, @popCount(vf1 & 0x0003)) else null;
        switch (try be16(g, at)) {
            1 => {
                if (index >= try be16(g, at + 8)) return null;
                const set = at + @as(usize, try be16(g, at + 10 + 2 * index));
                const record = 2 + size1 + size2;
                var lo: usize = 0;
                var hi: usize = try be16(g, set);
                while (lo < hi) {
                    const mid = lo + (hi - lo) / 2;
                    const rec = set + 2 + record * mid;
                    const second = try be16(g, rec);
                    if (second < right) {
                        lo = mid + 1;
                    } else if (second > right) {
                        hi = mid;
                    } else {
                        const off = advance_at orelse return 0;
                        return @as(i16, @bitCast(try be16(g, rec + 2 + off)));
                    }
                }
                return null;
            },
            2 => {
                const class1 = try classOf(g, at + try be16(g, at + 8), left);
                const class2 = try classOf(g, at + try be16(g, at + 10), right);
                const count1 = try be16(g, at + 12);
                const count2 = try be16(g, at + 14);
                if (class1 >= count1 or class2 >= count2) return null;
                const off = advance_at orelse return 0;
                const rec = at + 16 + (@as(usize, class1) * count2 + class2) * (size1 + size2);
                return @as(i16, @bitCast(try be16(g, rec + off)));
            },
            else => return null,
        }
    }

    fn valueSize(format: u16) usize {
        return 2 * @as(usize, @popCount(format & 0x00ff));
    }

    fn coverageIndex(g: []const u8, at: usize, glyph: GlyphId) error{Truncated}!?u16 {
        const format = try be16(g, at);
        const count = try be16(g, at + 2);
        var lo: usize = 0;
        var hi: usize = count;
        switch (format) {
            1 => while (lo < hi) {
                const mid = lo + (hi - lo) / 2;
                const v = try be16(g, at + 4 + 2 * mid);
                if (v < glyph) lo = mid + 1 else if (v > glyph) hi = mid else return @intCast(mid);
            },
            2 => while (lo < hi) {
                const mid = lo + (hi - lo) / 2;
                const rec = at + 4 + 6 * mid;
                if (try be16(g, rec + 2) < glyph) {
                    lo = mid + 1;
                } else if (try be16(g, rec) > glyph) {
                    hi = mid;
                } else {
                    const i = @as(u32, try be16(g, rec + 4)) + (glyph - try be16(g, rec));
                    return std.math.cast(u16, i);
                }
            },
            else => {},
        }
        return null;
    }

    fn classOf(g: []const u8, at: usize, glyph: GlyphId) error{Truncated}!u16 {
        switch (try be16(g, at)) {
            1 => {
                const start = try be16(g, at + 2);
                const count = try be16(g, at + 4);
                if (glyph < start or glyph - start >= count) return 0;
                return be16(g, at + 6 + 2 * @as(usize, glyph - start));
            },
            2 => {
                var lo: usize = 0;
                var hi: usize = try be16(g, at + 2);
                while (lo < hi) {
                    const mid = lo + (hi - lo) / 2;
                    const rec = at + 4 + 6 * mid;
                    if (try be16(g, rec + 2) < glyph) {
                        lo = mid + 1;
                    } else if (try be16(g, rec) > glyph) {
                        hi = mid;
                    } else return be16(g, rec + 4);
                }
                return 0;
            },
            else => return 0,
        }
    }
};

pub fn tag(comptime s: *const [4]u8) u32 {
    return std.mem.readInt(u32, s, .big);
}

fn sub(bytes: []const u8, offset: usize, len: usize) error{Truncated}![]const u8 {
    if (offset > bytes.len or bytes.len - offset < len) return error.Truncated;
    return bytes[offset..][0..len];
}

fn byte(bytes: []const u8, offset: usize) error{Truncated}!u8 {
    if (offset >= bytes.len) return error.Truncated;
    return bytes[offset];
}

fn be16(bytes: []const u8, offset: usize) error{Truncated}!u16 {
    if (offset > bytes.len or bytes.len - offset < 2) return error.Truncated;
    return std.mem.readInt(u16, bytes[offset..][0..2], .big);
}

fn be32(bytes: []const u8, offset: usize) error{Truncated}!u32 {
    if (offset > bytes.len or bytes.len - offset < 4) return error.Truncated;
    return std.mem.readInt(u32, bytes[offset..][0..4], .big);
}
