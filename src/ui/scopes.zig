//! Scopes of the picture the screen shows (encoded sRGB words, `0x__RRGGBB`): the histogram of
//! each channel, a waveform of its luma, an RGB parade, a vectorscope. Counted once per preview
//! (`Data.count`), drawn in a box of any size (`scope`), icons in its corner to pick one.

const std = @import("std");
const Ui = @import("Ui.zig");
const widgets = @import("widgets.zig");
const layout = @import("layout.zig");
const Allocator = std.mem.Allocator;
const Id = Ui.Id;
const Rect = layout.Rect;
const Point = layout.Point;
const Painter = Ui.Painter;

pub const Kind = enum(u8) {
    histogram,
    waveform,
    parade,
    vectorscope,

    pub fn label(k: Kind) Ui.Label {
        return .{ .str = switch (k) {
            .histogram => .scope_histogram,
            .waveform => .scope_waveform,
            .parade => .scope_parade,
            .vectorscope => .scope_vectorscope,
        } };
    }
};

/// Rows of the waveform and the parade: levels from black (row 0) to white.
pub const levels = 128;
pub const wave_columns = 256;
/// Columns of each channel in the parade.
pub const parade_columns = 128;
/// Cells a side of the vectorscope.
pub const vector_side = 128;
/// The chroma (Cb, Cr) the vectorscope's edge stands for, each way from the centre.
pub const vector_reach = 0.55;

/// BT.709 luma weights, on encoded values.
const kr = 0.2126;
const kb = 0.0722;
const kg = 1 - kr - kb;

pub const Data = struct {
    histogram: [3][256]u32,
    /// [level][column].
    waveform: [levels][wave_columns]u32,
    /// [channel][level][column].
    parade: [3][levels][parade_columns]u32,
    /// [row][column]: Cb rightwards, Cr upwards (row 0 at the bottom), ±`vector_reach` at the
    /// edges.
    vector: [vector_side][vector_side]u32,

    /// Counts `words` (`width` × `height`, the screen's words; the high byte ignored): the
    /// histogram every pixel, the other scopes one pixel in four (every other one of every
    /// other row), enough for their cells and four times quicker.
    pub fn count(d: *Data, words: []const u32, width: u32, height: u32) void {
        std.debug.assert(words.len == @as(usize, width) * height);
        @memset(std.mem.asBytes(d), 0);
        if (width == 0) return;
        for (words) |w| {
            d.histogram[0][@as(u8, @truncate(w >> 16))] += 1;
            d.histogram[1][@as(u8, @truncate(w >> 8))] += 1;
            d.histogram[2][@as(u8, @truncate(w))] += 1;
        }
        // Columns by steps in 32.32 fixed point, rounded up: the same as `x * columns / width`
        // for any width below 2^16.
        std.debug.assert(width < 1 << 16);
        const wave_step = 2 * (std.math.divCeil(u64, wave_columns << 32, width) catch unreachable);
        const parade_step = 2 * (std.math.divCeil(u64, parade_columns << 32, width) catch unreachable);
        var y: usize = 0;
        while (y < height) : (y += 2) {
            const row = words[y * width ..][0..width];
            var wave_at: u64 = 0;
            var parade_at: u64 = 0;
            var x: usize = 0;
            while (x < width) : (x += 2) {
                const w = row[x];
                const wc: usize = @intCast(wave_at >> 32);
                const pc: usize = @intCast(parade_at >> 32);
                wave_at += wave_step;
                parade_at += parade_step;
                const r: u8 = @truncate(w >> 16);
                const g: u8 = @truncate(w >> 8);
                const b: u8 = @truncate(w);
                const rf: f32 = @floatFromInt(r);
                const gf: f32 = @floatFromInt(g);
                const bf: f32 = @floatFromInt(b);
                const luma = kr * rf + kg * gf + kb * bf;
                d.waveform[level(luma)][wc] += 1;
                d.parade[0][r >> 1][pc] += 1;
                d.parade[1][g >> 1][pc] += 1;
                d.parade[2][b >> 1][pc] += 1;
                const cb = (bf - luma) / (2 * (1 - kb)) / 255;
                const cr = (rf - luma) / (2 * (1 - kr)) / 255;
                d.vector[cell(cr)][cell(cb)] += 1;
            }
        }
    }

    fn level(v: f32) usize {
        return @min(@as(usize, @intFromFloat(v * levels / 256)), levels - 1);
    }

    fn cell(c: f32) usize {
        const at = (c / vector_reach + 1) / 2 * vector_side;
        return @intFromFloat(std.math.clamp(at, 0, vector_side - 1));
    }
};

// ---------------------------------------------------------------------------------------------
// Drawing.

pub const Options = struct {
    height: f32 = 120,
};

/// The scope `kind.*` of `data` (empty when null), filling the width; the icons in its top
/// right corner change `kind`. True when they did.
pub fn scope(ui: *Ui, id: Id, kind: *Kind, data: ?*const Data, o: Options) Ui.Error!bool {
    const t = &ui.theme;
    const before = kind.*;
    const paint: Paint = .{
        .kind = kind.*,
        .data = if (data) |d| try copyOf(ui, kind.*, d) else null,
        .trace = t.text,
        .grid = (t.text_dim & 0xffffff) | 0x38 << 24,
        .mark = (t.text_dim & 0xffffff) | 0x90 << 24,
    };
    try ui.open(id, .{
        .width = .fill,
        .height = .px(o.height),
        .fill = t.workspace,
        .radius = t.radius_sm,
        .clip = true,
        .padding = .all(4),
        .gap = 2,
        .direction = .row,
        .align_x = .end,
        .paint = try ui.paintWith(Paint, paint, paintScope),
    });
    for (std.enums.values(Kind), 0..) |k, i| {
        if (try widgets.iconButton(ui, Id.from(id, @src(), i), iconOf(k), .{ .width = 20, .height = 20, .tip = k.label(), .accent = kind.* == k })) kind.* = k;
    }
    ui.close();
    // This frame painted the one before: the next paints the one picked.
    if (kind.* != before) ui.requestFrame();
    return kind.* != before;
}

/// What one frame draws: only the counts of the kind shown, in the frame's arena.
const Shown = union(Kind) {
    histogram: *const [3][256]u32,
    waveform: *const [levels][wave_columns]u32,
    parade: *const [3][levels][parade_columns]u32,
    vectorscope: *const [vector_side][vector_side]u32,
};

fn copyOf(ui: *Ui, kind: Kind, d: *const Data) Allocator.Error!Shown {
    const a = ui.arena();
    return switch (kind) {
        .histogram => .{ .histogram = try dupe(a, d.histogram) },
        .waveform => .{ .waveform = try dupe(a, d.waveform) },
        .parade => .{ .parade = try dupe(a, d.parade) },
        .vectorscope => .{ .vectorscope = try dupe(a, d.vector) },
    };
}

fn dupe(a: Allocator, v: anytype) Allocator.Error!*const @TypeOf(v) {
    const p = try a.create(@TypeOf(v));
    p.* = v;
    return p;
}

const Paint = struct {
    kind: Kind,
    data: ?Shown,
    trace: u32,
    grid: u32,
    mark: u32,
};

const channel_colors: [3]u32 = .{ 0xe04040, 0x40c040, 0x4070f0 };

fn paintScope(v: *const Paint, p: *Painter, a: Rect) Allocator.Error!void {
    switch (v.kind) {
        .histogram => {
            const empty: [0]u32 = .{};
            var ch: [3]widgets.Channel = @splat(.{ .bins = &empty, .color = 0 });
            if (v.data) |d| for (&ch, d.histogram, channel_colors) |*c, *bins, col| {
                c.* = .{ .bins = bins, .color = 0x90 << 24 | col };
            };
            try widgets.paintHistogram(&.{ .channels = &ch, .log = true, .at = null, .line = 0 }, p, a);
        },
        .waveform => {
            try levelLines(p, a, v.grid);
            if (v.data) |d| try trace(p, a, wave_columns, d.waveform, v.trace & 0xffffff);
        },
        .parade => {
            const gap: f32 = 3;
            const w = (a.w - 2 * gap) / 3;
            for (0..3) |c| {
                const x = a.x + @as(f32, @floatFromInt(c)) * (w + gap);
                const part: Rect = .{ .x = x, .y = a.y, .w = w, .h = a.h };
                try levelLines(p, part, v.grid);
                if (v.data) |d| try trace(p, part, parade_columns, &d.parade[c], channel_colors[c]);
            }
        },
        .vectorscope => try paintVector(v, p, a),
    }
}

/// Lines at 0, 25, 50, 75 and 100 %.
fn levelLines(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    for (0..5) |i| {
        const y = a.y + a.h - 1 - (a.h - 1) * @as(f32, @floatFromInt(i)) / 4;
        try p.rect(.{ .x = a.x, .y = y, .w = a.w, .h = 1 }, color, 0, 0);
    }
}

/// Counts as an image of `color` over `a`, row 0 at the bottom, made at the size it has on the
/// screen: cells stretched whole would be some a pixel wider than others, and stripe the trace.
fn trace(p: *Painter, a: Rect, comptime cols: usize, counts: *const [levels][cols]u32, color: u32) Allocator.Error!void {
    // Each column by the pixels it counted: a width no multiple of the columns gives some more.
    var totals: [cols]u32 = @splat(0);
    for (counts) |row| for (&totals, row) |*t, n| {
        t.* += n;
    };
    const fullest: f32 = @floatFromInt(std.mem.max(u32, &totals));
    var peak: f32 = 0;
    for (counts) |row| for (row, totals) |n, t| {
        if (n > 0) peak = @max(peak, evened(n, t, fullest));
    };
    if (peak == 0) return;
    const s = p.ui.geometry.scale.factor();
    const width = sidePixels(a.x, a.w, s);
    const height = sidePixels(a.y, a.h, s);
    if (width == 0 or height == 0) return;
    const arena = p.ui.arena();
    const top = @log(1 + peak);
    const across = try arena.alloc(f32, levels * width);
    for (0..levels) |r| {
        var cells: [cols]f32 = undefined;
        for (&cells, counts[levels - 1 - r], totals) |*c, n, t| c.* = if (n == 0) 0 else @floatFromInt(alphaOf(@log(1 + evened(n, t, fullest)) / top));
        for (0..width) |x| across[r * width + x] = blended(&cells, 1, cols, x, width);
    }
    const px = try arena.alloc(u32, width * height);
    for (0..height) |y| for (0..width) |x| {
        const alpha: u32 = @intFromFloat(@round(blended(across[x..], width, levels, y, height)));
        px[y * width + x] = if (alpha == 0) 0 else alpha << 24 | color;
    };
    try p.image(a, width, height, px);
}

/// `n` of a column that counted `total`, as if it had counted `fullest`.
fn evened(n: u32, total: u32, fullest: f32) f32 {
    return @as(f32, @floatFromInt(n)) * (fullest / @as(f32, @floatFromInt(total)));
}

/// The pixels a side of `length` from `at` covers at scale `s`, as boxes are snapped.
fn sidePixels(at: f32, length: f32, s: f32) u32 {
    return @intFromFloat(std.math.clamp(@round((at + length) * s) - @round(at * s), 0, 8192));
}

/// Pixel `i` of `of` over `n` cells (one every `stride` of `cells`): the cells about its middle,
/// weighed by a tent as wide as a cell or a pixel, the wider.
pub fn blended(cells: []const f32, stride: usize, n: usize, i: usize, of: usize) f32 {
    const step = @as(f32, @floatFromInt(n)) / @as(f32, @floatFromInt(of));
    const reach = @max(1, step);
    const at = (@as(f32, @floatFromInt(i)) + 0.5) * step - 0.5;
    const last: f32 = @floatFromInt(n - 1);
    var k: usize = @intFromFloat(@max(0, @ceil(at - reach)));
    const end: usize = @intFromFloat(@min(last, @floor(at + reach)));
    var sum: f32 = 0;
    var weights: f32 = 0;
    while (k <= end) : (k += 1) {
        const w = reach - @abs(@as(f32, @floatFromInt(k)) - at);
        sum += w * cells[k * stride];
        weights += w;
    }
    return if (weights > 0) sum / weights else 0;
}

/// Counts as an image over `a`, row 0 at the bottom: each cell its own of `colors` (row 0 at the
/// top) as bright as it is full, on a log scale so a few pixels still show.
fn density(p: *Painter, a: Rect, comptime cols: usize, comptime rows: usize, counts: *const [rows][cols]u32, colors: []const u32) Allocator.Error!void {
    std.debug.assert(colors.len == cols * rows);
    var peak: u32 = 0;
    for (counts) |row| for (row) |c| {
        peak = @max(peak, c);
    };
    if (peak == 0) return;
    const top = @log(1 + @as(f32, @floatFromInt(peak)));
    const px = try p.ui.arena().alloc(u32, cols * rows);
    for (0..rows) |r| for (0..cols) |c| {
        const n = counts[rows - 1 - r][c];
        const i = r * cols + c;
        px[i] = if (n == 0) 0 else alphaOf(@log(1 + @as(f32, @floatFromInt(n))) / top) << 24 | colors[i];
    };
    try p.image(a, cols, rows, px);
}

fn alphaOf(f: f32) u32 {
    return @intFromFloat(255 * std.math.clamp(0.22 + 0.78 * f, 0, 1));
}

/// The colour each cell of the vectorscope stands for (its chroma at a light grey), row 0 at
/// the top.
fn vectorColors(out: *[vector_side * vector_side]u32) void {
    for (0..vector_side) |row| for (0..vector_side) |col| {
        const cb = ((@as(f32, @floatFromInt(col)) + 0.5) / vector_side * 2 - 1) * vector_reach;
        const cr = -((@as(f32, @floatFromInt(row)) + 0.5) / vector_side * 2 - 1) * vector_reach;
        const y = 0.6;
        const r = y + 2 * (1 - kr) * cr;
        const b = y + 2 * (1 - kb) * cb;
        const g = (y - kr * r - kb * b) / kg;
        var px: u32 = 0;
        for ([3]f32{ r, g, b }) |c| px = px << 8 | @as(u32, @intFromFloat(255 * std.math.clamp(c, 0, 1)));
        out[row * vector_side + col] = px;
    };
}

/// Where chroma (Cb, Cr) lands in the square `s`.
fn chromaAt(s: Rect, cb: f32, cr: f32) Point {
    return .{ .x = s.x + s.w / 2 * (1 + cb / vector_reach), .y = s.y + s.h / 2 * (1 - cr / vector_reach) };
}

fn chromaOf(rgb: [3]f32) [2]f32 {
    const y = kr * rgb[0] + kg * rgb[1] + kb * rgb[2];
    return .{ (rgb[2] - y) / (2 * (1 - kb)), (rgb[0] - y) / (2 * (1 - kr)) };
}

fn paintVector(v: *const Paint, p: *Painter, a: Rect) Allocator.Error!void {
    const side = @floor(@min(a.w, a.h));
    const s: Rect = .{ .x = @round(a.x + (a.w - side) / 2), .y = @round(a.y + (a.h - side) / 2), .w = side, .h = side };
    const centre = chromaAt(s, 0, 0);
    // The circle of full chroma, the axes, and the line skin tones follow.
    const radius = side / 2 * 0.5 / vector_reach;
    try p.rect(.{ .x = centre.x - radius, .y = centre.y - radius, .w = 2 * radius, .h = 2 * radius }, v.grid, radius, 1);
    try p.line(.{ .x = s.x, .y = centre.y }, .{ .x = s.x + s.w, .y = centre.y }, 1, v.grid);
    try p.line(.{ .x = centre.x, .y = s.y }, .{ .x = centre.x, .y = s.y + s.h }, 1, v.grid);
    const skin = std.math.degreesToRadians(123.0);
    try p.line(centre, .{ .x = centre.x + radius * @cos(skin), .y = centre.y - radius * @sin(skin) }, 1, v.mark);
    // The primaries and secondaries at 75 %.
    const targets = [_][3]f32{ .{ 1, 0, 0 }, .{ 1, 1, 0 }, .{ 0, 1, 0 }, .{ 0, 1, 1 }, .{ 0, 0, 1 }, .{ 1, 0, 1 } };
    for (targets) |rgb| {
        const c = chromaOf(.{ 0.75 * rgb[0], 0.75 * rgb[1], 0.75 * rgb[2] });
        const at = chromaAt(s, c[0], c[1]);
        try p.rect(.{ .x = @round(at.x - 3), .y = @round(at.y - 3), .w = 6, .h = 6 }, v.mark, 0, 1);
    }
    if (v.data) |d| {
        const colors = try p.ui.arena().create([vector_side * vector_side]u32);
        vectorColors(colors);
        try density(p, s, vector_side, vector_side, d.vectorscope, colors);
    }
}

// ---------------------------------------------------------------------------------------------
// The picker's icons, 12 px.

fn iconOf(k: Kind) widgets.IconPaintFn {
    return switch (k) {
        .histogram => paintHistogramIcon,
        .waveform => paintWaveformIcon,
        .parade => paintParadeIcon,
        .vectorscope => paintVectorIcon,
    };
}

fn iconBox(a: Rect) Rect {
    return .{ .x = @round(a.x + (a.w - 12) / 2), .y = @round(a.y + (a.h - 12) / 2), .w = 12, .h = 12 };
}

/// Columns rising and falling.
fn paintHistogramIcon(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const b = iconBox(a);
    const hs = [_]f32{ 3, 7, 11, 8, 4, 2 };
    for (hs, 0..) |h, i| try p.rect(.{ .x = b.x + @as(f32, @floatFromInt(i)) * 2, .y = b.y + 12 - h, .w = 2, .h = h }, color, 0, 0);
}

/// A trace across, between a floor and a ceiling.
fn paintWaveformIcon(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const b = iconBox(a);
    const ys = [_]f32{ 8, 4, 6, 2, 7, 5, 9 };
    for (ys[0 .. ys.len - 1], ys[1..], 0..) |y0, y1, i| {
        const x = b.x + @as(f32, @floatFromInt(i)) * 2;
        try p.line(.{ .x = x, .y = b.y + y0 }, .{ .x = x + 2, .y = b.y + y1 }, 1.25, color);
    }
    try p.rect(.{ .x = b.x, .y = b.y + 11, .w = 12, .h = 1 }, color, 0, 0);
}

/// Three traces side by side.
fn paintParadeIcon(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const b = iconBox(a);
    const tops = [_]f32{ 3, 1, 5 };
    for (tops, 0..) |top, i| try p.rect(.{ .x = b.x + @as(f32, @floatFromInt(i)) * 4.5, .y = b.y + top, .w = 3, .h = 11 - top }, color, 0, 0);
    try p.rect(.{ .x = b.x, .y = b.y + 11, .w = 12, .h = 1 }, color, 0, 0);
}

/// A circle with its centre.
fn paintVectorIcon(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const b = iconBox(a);
    try p.rect(b, color, 6, 1.25);
    try p.rect(.{ .x = b.x + 5, .y = b.y + 5, .w = 2, .h = 2 }, color, 0, 0);
}
