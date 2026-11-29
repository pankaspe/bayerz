//! Small TrueType fonts built for tests: chosen glyphs, a character map, kerning pairs.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Point = struct { x: i16, y: i16, on: bool = true };

pub const Component = struct {
    glyph: u16,
    dx: i16 = 0,
    dy: i16 = 0,
    scale: ?f32 = null,
    /// Point matching instead of an offset: this point of the glyph so far, that of the component.
    match: ?[2]u16 = null,
};

pub const Glyph = union(enum) {
    empty,
    simple: []const []const Point,
    composite: []const Component,
    /// Bytes as they are, for malformed glyphs.
    raw: []const u8,
};

pub const Map = struct { cp: u16, glyph: u16 };
pub const Pair = struct { left: u16, right: u16, value: i16 };
pub const ClassKern = struct {
    /// Glyphs given a class; the others are in class 0.
    left: []const [2]u16,
    right: []const [2]u16,
    left_count: u16,
    right_count: u16,
    /// left_count × right_count values, row by row.
    values: []const i16,
};

pub const Spec = struct {
    units_per_em: u16 = 1000,
    ascender: i16 = 800,
    descender: i16 = -200,
    glyphs: []const Glyph,
    /// One per glyph; missing ones are 500.
    advances: []const u16 = &.{},
    cmap: []const Map = &.{},
    pairs: []const Pair = &.{},
    classes: ?ClassKern = null,
    long_loca: bool = false,
    /// Kerning lookups through extension subtables (type 9).
    extension: bool = false,
    /// Character map format 12 (groups) instead of 4 (segments).
    groups: bool = false,
};

const Bytes = std.ArrayList(u8);

fn put16(gpa: Allocator, b: *Bytes, v: anytype) !void {
    const u: u16 = switch (@typeInfo(@TypeOf(v))) {
        .comptime_int => if (v < 0) @bitCast(@as(i16, v)) else @intCast(v),
        .int => |i| if (i.signedness == .signed) @bitCast(@as(i16, @intCast(v))) else @intCast(v),
        else => unreachable,
    };
    try b.appendSlice(gpa, &std.mem.toBytes(std.mem.nativeToBig(u16, u)));
}

fn put32(gpa: Allocator, b: *Bytes, v: u32) !void {
    try b.appendSlice(gpa, &std.mem.toBytes(std.mem.nativeToBig(u32, v)));
}

fn set16(b: *Bytes, at: usize, v: usize) void {
    std.mem.writeInt(u16, b.items[at..][0..2], @intCast(v), .big);
}

/// The font's bytes, owned by the caller.
pub fn build(gpa: Allocator, spec: Spec) ![]u8 {
    var glyf: Bytes = .empty;
    defer glyf.deinit(gpa);
    var loca: Bytes = .empty;
    defer loca.deinit(gpa);
    for (spec.glyphs) |g| {
        try putLoca(gpa, &loca, glyf.items.len, spec.long_loca);
        try glyph(gpa, &glyf, g);
        if (glyf.items.len % 2 != 0) try glyf.append(gpa, 0);
    }
    try putLoca(gpa, &loca, glyf.items.len, spec.long_loca);

    var head: Bytes = .empty;
    defer head.deinit(gpa);
    try put32(gpa, &head, 0x00010000);
    try put32(gpa, &head, 0x00010000);
    try put32(gpa, &head, 0); // checksum adjustment
    try put32(gpa, &head, 0x5F0F3CF5);
    try put16(gpa, &head, 0); // flags
    try put16(gpa, &head, spec.units_per_em);
    try head.appendNTimes(gpa, 0, 16); // created, modified
    try head.appendNTimes(gpa, 0, 8); // bounding box
    try put16(gpa, &head, 0); // mac style
    try put16(gpa, &head, 8); // lowest size
    try put16(gpa, &head, 2); // direction hint
    try put16(gpa, &head, @as(u16, if (spec.long_loca) 1 else 0));
    try put16(gpa, &head, 0);

    const n: u16 = @intCast(spec.glyphs.len);
    var maxp: Bytes = .empty;
    defer maxp.deinit(gpa);
    try put32(gpa, &maxp, 0x00005000);
    try put16(gpa, &maxp, n);

    var hhea: Bytes = .empty;
    defer hhea.deinit(gpa);
    try put32(gpa, &hhea, 0x00010000);
    try put16(gpa, &hhea, spec.ascender);
    try put16(gpa, &hhea, spec.descender);
    try put16(gpa, &hhea, 0); // line gap
    try hhea.appendNTimes(gpa, 0, 24);
    try put16(gpa, &hhea, n);

    var hmtx: Bytes = .empty;
    defer hmtx.deinit(gpa);
    for (0..n) |i| {
        try put16(gpa, &hmtx, if (i < spec.advances.len) spec.advances[i] else 500);
        try put16(gpa, &hmtx, 0);
    }

    var cmap: Bytes = .empty;
    defer cmap.deinit(gpa);
    if (spec.groups) try cmapGroups(gpa, &cmap, spec.cmap) else try cmapTable(gpa, &cmap, spec.cmap);

    var gpos: Bytes = .empty;
    defer gpos.deinit(gpa);
    if (spec.pairs.len > 0 or spec.classes != null) try gposTable(gpa, &gpos, spec);

    const Table = struct { tag: *const [4]u8, data: []const u8 };
    var tables: [8]Table = undefined;
    var count: usize = 0;
    for ([_]Table{
        .{ .tag = "cmap", .data = cmap.items }, .{ .tag = "glyf", .data = glyf.items },
        .{ .tag = "head", .data = head.items }, .{ .tag = "hhea", .data = hhea.items },
        .{ .tag = "hmtx", .data = hmtx.items }, .{ .tag = "loca", .data = loca.items },
        .{ .tag = "maxp", .data = maxp.items }, .{ .tag = "GPOS", .data = gpos.items },
    }) |t| {
        if (t.data.len == 0) continue;
        tables[count] = t;
        count += 1;
    }
    var out: Bytes = .empty;
    errdefer out.deinit(gpa);
    try put32(gpa, &out, 0x00010000);
    try put16(gpa, &out, count);
    try out.appendNTimes(gpa, 0, 6); // search fields, unused by readers here
    var offset: usize = 12 + 16 * count;
    for (tables[0..count]) |t| {
        try out.appendSlice(gpa, t.tag);
        try put32(gpa, &out, 0);
        try put32(gpa, &out, @intCast(offset));
        try put32(gpa, &out, @intCast(t.data.len));
        offset = std.mem.alignForward(usize, offset + t.data.len, 4);
    }
    for (tables[0..count]) |t| {
        try out.appendSlice(gpa, t.data);
        while (out.items.len % 4 != 0) try out.append(gpa, 0);
    }
    return out.toOwnedSlice(gpa);
}

fn putLoca(gpa: Allocator, loca: *Bytes, offset: usize, long: bool) !void {
    if (long) try put32(gpa, loca, @intCast(offset)) else try put16(gpa, loca, offset / 2);
}

fn glyph(gpa: Allocator, b: *Bytes, g: Glyph) !void {
    switch (g) {
        .empty => {},
        .raw => |bytes| try b.appendSlice(gpa, bytes),
        .simple => |contours| {
            try put16(gpa, b, contours.len);
            var min_x: i16 = std.math.maxInt(i16);
            var min_y: i16 = std.math.maxInt(i16);
            var max_x: i16 = std.math.minInt(i16);
            var max_y: i16 = std.math.minInt(i16);
            for (contours) |c| for (c) |p| {
                min_x = @min(min_x, p.x);
                min_y = @min(min_y, p.y);
                max_x = @max(max_x, p.x);
                max_y = @max(max_y, p.y);
            };
            for ([_]i16{ min_x, min_y, max_x, max_y }) |v| try put16(gpa, b, v);
            var end: usize = 0;
            for (contours) |c| {
                end += c.len;
                try put16(gpa, b, end - 1);
            }
            try put16(gpa, b, 0); // no instructions
            // Flags in the shortest form, runs of equal flags repeated.
            var flags: std.ArrayList(u8) = .empty;
            defer flags.deinit(gpa);
            var px: i32 = 0;
            var py: i32 = 0;
            for (contours) |c| for (c) |p| {
                var f: u8 = if (p.on) 0x01 else 0;
                f |= axisFlag(@as(i32, p.x) - px, 0x02, 0x10);
                f |= axisFlag(@as(i32, p.y) - py, 0x04, 0x20);
                px = p.x;
                py = p.y;
                try flags.append(gpa, f);
            };
            var i: usize = 0;
            while (i < flags.items.len) {
                var run: usize = 1;
                while (i + run < flags.items.len and flags.items[i + run] == flags.items[i] and run < 256) run += 1;
                if (run > 1) {
                    try b.append(gpa, flags.items[i] | 0x08);
                    try b.append(gpa, @intCast(run - 1));
                } else try b.append(gpa, flags.items[i]);
                i += run;
            }
            inline for (.{ "x", "y" }) |axis| {
                var prev: i32 = 0;
                for (contours) |c| for (c) |p| {
                    const v: i32 = @field(p, axis);
                    const d = v - prev;
                    prev = v;
                    if (d == 0) {} else if (@abs(d) <= 255) {
                        try b.append(gpa, @intCast(@abs(d)));
                    } else try put16(gpa, b, @as(i16, @intCast(d)));
                };
            }
        },
        .composite => |parts| {
            try put16(gpa, b, -1);
            try b.appendNTimes(gpa, 0, 8);
            for (parts, 0..) |c, i| {
                var f: u16 = 0x0001;
                if (c.match == null) f |= 0x0002;
                if (c.scale != null) f |= 0x0008;
                if (i + 1 < parts.len) f |= 0x0020;
                try put16(gpa, b, f);
                try put16(gpa, b, c.glyph);
                if (c.match) |m| {
                    try put16(gpa, b, m[0]);
                    try put16(gpa, b, m[1]);
                } else {
                    try put16(gpa, b, c.dx);
                    try put16(gpa, b, c.dy);
                }
                if (c.scale) |s| try put16(gpa, b, @as(i16, @intFromFloat(s * 16384)));
            }
        },
    }
}

/// The short form when the delta fits a byte, "same as before" when it is 0.
fn axisFlag(d: i32, short: u8, same_or_positive: u8) u8 {
    if (d == 0) return same_or_positive;
    if (@abs(d) <= 255) return short | (if (d > 0) same_or_positive else 0);
    return 0;
}

fn cmapTable(gpa: Allocator, b: *Bytes, map: []const Map) !void {
    try put16(gpa, b, 0);
    try put16(gpa, b, 1);
    try put16(gpa, b, 3);
    try put16(gpa, b, 1);
    try put32(gpa, b, 12);
    // Format 4, one segment per character (sorted), then the closing 0xFFFF segment.
    const sorted = try gpa.dupe(Map, map);
    defer gpa.free(sorted);
    std.mem.sort(Map, sorted, {}, struct {
        fn lt(_: void, x: Map, y: Map) bool {
            return x.cp < y.cp;
        }
    }.lt);
    const segs = sorted.len + 1;
    try put16(gpa, b, 4);
    try put16(gpa, b, 16 + 8 * segs);
    try put16(gpa, b, 0);
    try put16(gpa, b, 2 * segs);
    try b.appendNTimes(gpa, 0, 6);
    for (sorted) |m| try put16(gpa, b, m.cp);
    try put16(gpa, b, 0xFFFF);
    try put16(gpa, b, 0);
    for (sorted) |m| try put16(gpa, b, m.cp);
    try put16(gpa, b, 0xFFFF);
    for (sorted) |m| try put16(gpa, b, @as(u16, m.glyph -% m.cp));
    try put16(gpa, b, 1);
    for (0..segs) |_| try put16(gpa, b, 0);
}

fn cmapGroups(gpa: Allocator, b: *Bytes, map: []const Map) !void {
    try put16(gpa, b, 0);
    try put16(gpa, b, 1);
    try put16(gpa, b, 3);
    try put16(gpa, b, 10);
    try put32(gpa, b, 12);
    const sorted = try gpa.dupe(Map, map);
    defer gpa.free(sorted);
    std.mem.sort(Map, sorted, {}, struct {
        fn lt(_: void, x: Map, y: Map) bool {
            return x.cp < y.cp;
        }
    }.lt);
    try put16(gpa, b, 12);
    try put16(gpa, b, 0);
    try put32(gpa, b, @intCast(16 + 12 * sorted.len));
    try put32(gpa, b, 0);
    try put32(gpa, b, @intCast(sorted.len));
    for (sorted) |m| {
        try put32(gpa, b, m.cp);
        try put32(gpa, b, m.cp);
        try put32(gpa, b, m.glyph);
    }
}

fn gposTable(gpa: Allocator, b: *Bytes, spec: Spec) !void {
    var subtables: [2]Bytes = .{ .empty, .empty };
    defer for (&subtables) |*s| s.deinit(gpa);
    var lookups: usize = 0;
    if (spec.pairs.len > 0) {
        try pairFormat1(gpa, &subtables[lookups], spec.pairs);
        lookups += 1;
    }
    if (spec.classes) |c| {
        try pairFormat2(gpa, &subtables[lookups], c);
        lookups += 1;
    }
    // Header, script list (DFLT, default language), feature list (kern), lookup list.
    try put16(gpa, b, 1);
    try put16(gpa, b, 0);
    try put16(gpa, b, 10);
    try put16(gpa, b, 0); // feature list, set below
    try put16(gpa, b, 0); // lookup list, set below
    try put16(gpa, b, 1);
    try b.appendSlice(gpa, "DFLT");
    try put16(gpa, b, 8);
    try put16(gpa, b, 4);
    try put16(gpa, b, 0);
    try put16(gpa, b, 0);
    try put16(gpa, b, 0xFFFF);
    try put16(gpa, b, 1);
    try put16(gpa, b, 0);
    set16(b, 6, b.items.len);
    const features = b.items.len;
    try put16(gpa, b, 1);
    try b.appendSlice(gpa, "kern");
    try put16(gpa, b, 8);
    try put16(gpa, b, 0);
    try put16(gpa, b, lookups);
    for (0..lookups) |i| try put16(gpa, b, i);
    std.debug.assert(b.items.len - features == 12 + 2 * lookups);
    set16(b, 8, b.items.len);
    const list = b.items.len;
    try put16(gpa, b, lookups);
    for (0..lookups) |_| try put16(gpa, b, 0);
    for (subtables[0..lookups], 0..) |s, i| {
        set16(b, list + 2 + 2 * i, b.items.len - list);
        const lookup = b.items.len;
        try put16(gpa, b, @as(u16, if (spec.extension) 9 else 2));
        try put16(gpa, b, 0);
        try put16(gpa, b, 1);
        try put16(gpa, b, 8);
        if (spec.extension) {
            std.debug.assert(b.items.len - lookup == 8);
            try put16(gpa, b, 1);
            try put16(gpa, b, 2);
            try put32(gpa, b, 8);
        }
        try b.appendSlice(gpa, s.items);
    }
}

fn coverage(gpa: Allocator, b: *Bytes, glyphs: []const u16) !void {
    try put16(gpa, b, 1);
    try put16(gpa, b, glyphs.len);
    for (glyphs) |g| try put16(gpa, b, g);
}

fn pairFormat1(gpa: Allocator, b: *Bytes, pairs: []const Pair) !void {
    const sorted = try gpa.dupe(Pair, pairs);
    defer gpa.free(sorted);
    std.mem.sort(Pair, sorted, {}, struct {
        fn lt(_: void, x: Pair, y: Pair) bool {
            return x.left < y.left or (x.left == y.left and x.right < y.right);
        }
    }.lt);
    var firsts: std.ArrayList(u16) = .empty;
    defer firsts.deinit(gpa);
    for (sorted) |p| if (firsts.items.len == 0 or firsts.items[firsts.items.len - 1] != p.left) try firsts.append(gpa, p.left);
    const n = firsts.items.len;
    try put16(gpa, b, 1);
    try put16(gpa, b, 0); // coverage, set below
    try put16(gpa, b, 4); // XAdvance of the first glyph
    try put16(gpa, b, 0);
    try put16(gpa, b, n);
    for (0..n) |_| try put16(gpa, b, 0);
    var i: usize = 0;
    for (firsts.items, 0..) |left, k| {
        set16(b, 10 + 2 * k, b.items.len);
        var count: usize = 0;
        while (i + count < sorted.len and sorted[i + count].left == left) count += 1;
        try put16(gpa, b, count);
        for (sorted[i..][0..count]) |p| {
            try put16(gpa, b, p.right);
            try put16(gpa, b, p.value);
        }
        i += count;
    }
    set16(b, 2, b.items.len);
    try coverage(gpa, b, firsts.items);
}

fn pairFormat2(gpa: Allocator, b: *Bytes, c: ClassKern) !void {
    try put16(gpa, b, 2);
    try put16(gpa, b, 0); // coverage
    try put16(gpa, b, 4);
    try put16(gpa, b, 0);
    try put16(gpa, b, 0); // class definitions
    try put16(gpa, b, 0);
    try put16(gpa, b, c.left_count);
    try put16(gpa, b, c.right_count);
    for (c.values) |v| try put16(gpa, b, v);
    set16(b, 2, b.items.len);
    var lefts: std.ArrayList(u16) = .empty;
    defer lefts.deinit(gpa);
    for (c.left) |e| try lefts.append(gpa, e[0]);
    std.mem.sort(u16, lefts.items, {}, std.sort.asc(u16));
    try coverage(gpa, b, lefts.items);
    inline for (.{ 8, 10 }, .{ c.left, c.right }) |at, classes| {
        set16(b, at, b.items.len);
        // Format 2: one range per glyph (sorted).
        const sorted = try gpa.dupe([2]u16, classes);
        defer gpa.free(sorted);
        std.mem.sort([2]u16, sorted, {}, struct {
            fn lt(_: void, x: [2]u16, y: [2]u16) bool {
                return x[0] < y[0];
            }
        }.lt);
        try put16(gpa, b, 2);
        try put16(gpa, b, sorted.len);
        for (sorted) |e| {
            try put16(gpa, b, e[0]);
            try put16(gpa, b, e[0]);
            try put16(gpa, b, e[1]);
        }
    }
}

pub const square: []const []const Point = &.{&.{
    .{ .x = 100, .y = 0 },   .{ .x = 100, .y = 700 },
    .{ .x = 500, .y = 700 }, .{ .x = 500, .y = 0 },
}};
// Three control points in a row (one flag repeated), long and zero moves.
pub const bump: []const []const Point = &.{&.{
    .{ .x = 0, .y = 0 },                  .{ .x = 100, .y = 100, .on = false },
    .{ .x = 200, .y = 200, .on = false }, .{ .x = 300, .y = 300, .on = false },
    .{ .x = 600, .y = 0 },                .{ .x = 600, .y = -1000 },
    .{ .x = 600, .y = -1000 },            .{ .x = 0, .y = -1000 },
}};

pub const SampleOptions = struct { long_loca: bool = false, extension: bool = false, groups: bool = false };

/// Seven glyphs: .notdef, a square, a curve, composites (offset, scaled, point matched), a
/// space; mapped from A-E, space and é; kerned by pairs and by classes.
pub fn sample(gpa: Allocator, extra: SampleOptions) ![]u8 {
    return build(gpa, .{
        .glyphs = &.{
            .empty, // .notdef
            .{ .simple = square },
            .{ .simple = bump },
            .{ .composite = &.{ .{ .glyph = 1 }, .{ .glyph = 2, .dx = 1000, .dy = -20 } } },
            .{ .composite = &.{.{ .glyph = 1, .dx = 10, .scale = 0.5 }} },
            .{ .composite = &.{ .{ .glyph = 1 }, .{ .glyph = 1, .match = .{ 2, 0 } } } },
            .empty, // a space
        },
        .advances = &.{ 500, 600, 650, 1700, 300, 1000, 250 },
        .cmap = &.{ .{ .cp = 'A', .glyph = 1 }, .{ .cp = 'B', .glyph = 2 }, .{ .cp = 'C', .glyph = 3 }, .{ .cp = 'D', .glyph = 4 }, .{ .cp = 'E', .glyph = 5 }, .{ .cp = ' ', .glyph = 6 }, .{ .cp = 0xE9, .glyph = 3 } },
        .pairs = &.{ .{ .left = 1, .right = 2, .value = -40 }, .{ .left = 1, .right = 1, .value = 15 }, .{ .left = 2, .right = 1, .value = -7 } },
        .classes = .{
            .left = &.{ .{ 1, 1 }, .{ 3, 1 } },
            .right = &.{ .{ 2, 1 }, .{ 3, 2 } },
            .left_count = 2,
            .right_count = 3,
            .values = &.{ 0, 0, 0, 0, -100, -5 },
        },
        .long_loca = extra.long_loca,
        .extension = extra.extension,
        .groups = extra.groups,
    });
}
