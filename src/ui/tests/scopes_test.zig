const std = @import("std");
const testing = std.testing;
const font = @import("bz_font");
const platform = @import("bz_platform");
const Ui = @import("../Ui.zig");
const scopes = @import("../scopes.zig");
const Data = scopes.Data;

const ms = std.time.ns_per_ms;

fn sum(comptime T: type, v: *const T) u64 {
    var n: u64 = 0;
    for (std.mem.bytesAsSlice(u32, std.mem.asBytes(v))) |c| n += c;
    return n;
}

test "the histogram counts every pixel, the other scopes one in four, where its colour says" {
    const d = try testing.allocator.create(Data);
    defer testing.allocator.destroy(d);
    // 8 × 2: the even pixels of the first row black, mid grey, pure red and white (the high
    // byte, the marks, is not a colour); the others counted in the histogram alone.
    const o: u32 = 0x00123456;
    const words = [_]u32{ 0xc0000000, o, 0x00808080, o, 0x00ff0000, o, 0x40ffffff, o, o, o, o, o, o, o, o, o };
    d.count(&words, 8, 2);
    try testing.expectEqual(@as(u64, 16), sum(@TypeOf(d.histogram), &d.histogram) / 3);
    try testing.expectEqual(@as(u32, 1), d.histogram[0][0]);
    try testing.expectEqual(@as(u32, 2), d.histogram[0][255]);
    try testing.expectEqual(@as(u32, 1), d.histogram[1][0x80]);
    try testing.expectEqual(@as(u32, 12), d.histogram[2][0x56]);
    inline for (.{ &d.waveform, &d.vector }) |a| try testing.expectEqual(@as(u64, 4), sum(@TypeOf(a.*), a));
    try testing.expectEqual(@as(u64, 12), sum(@TypeOf(d.parade), &d.parade));
    // Waveform: black at the bottom of the first column, white at the top of the last
    // quarter; red's luma (0.2126) a fifth of the way up, halfway across.
    try testing.expectEqual(@as(u32, 1), d.waveform[0][0]);
    try testing.expectEqual(@as(u32, 1), d.waveform[scopes.levels - 1][3 * scopes.wave_columns / 4]);
    try testing.expectEqual(@as(u32, 1), d.waveform[27][scopes.wave_columns / 2]);
    // Parade: red's red channel at the top, its green at the bottom, same column.
    const col = scopes.parade_columns / 2;
    try testing.expectEqual(@as(u32, 1), d.parade[0][scopes.levels - 1][col]);
    try testing.expectEqual(@as(u32, 1), d.parade[0][scopes.levels - 1][3 * scopes.parade_columns / 4]);
    try testing.expectEqual(@as(u32, 1), d.parade[1][0][col]);
    // Vectorscope: greys at the centre, red up and a little left (Cb −0.115, Cr 0.5).
    const mid = scopes.vector_side / 2;
    try testing.expectEqual(@as(u32, 3), d.vector[mid][mid] + d.vector[mid - 1][mid - 1] + d.vector[mid - 1][mid] + d.vector[mid][mid - 1]);
    try testing.expectEqual(@as(u32, 1), d.vector[122][50]);
}

test "columns land where an exact division puts them, at any width" {
    const d = try testing.allocator.create(Data);
    defer testing.allocator.destroy(d);
    for ([_]u32{ 2, 3, 7, 254, 255, 256, 257, 907, 1280, 4095, 65535 }) |width| {
        const words = try testing.allocator.alloc(u32, width);
        defer testing.allocator.free(words);
        // Each pixel's level is its column's, as the waveform puts it: white where the column
        // is odd.
        for (words, 0..) |*w, x| w.* = if ((x * scopes.wave_columns / width) % 2 == 1) 0xffffff else 0;
        d.count(words, width, 1);
        for (0..scopes.wave_columns) |c| try testing.expectEqual(@as(u32, 0), if (c % 2 == 1) d.waveform[0][c] else d.waveform[scopes.levels - 1][c]);
    }
}

test "a picture of no pixels counts nothing" {
    const d = try testing.allocator.create(Data);
    defer testing.allocator.destroy(d);
    d.count(&.{}, 0, 0);
    try testing.expectEqual(@as(u64, 0), sum(Data, d));
}

const Fonts = struct {
    regular: font.Font,
    semibold: font.Font,

    fn init() !Fonts {
        return .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
    }
};

const Scene = struct {
    kind: scopes.Kind = .histogram,
    data: ?*const Data = null,
    changes: u32 = 0,

    fn build(s: *Scene, ui: *Ui) !void {
        try ui.open(.none, .{ .width = .px(300), .direction = .column });
        if (try scopes.scope(ui, ui.id(@src()), &s.kind, s.data, .{})) s.changes += 1;
        ui.close();
    }
};

fn frames(ui: *Ui, s: *Scene, now: u64) !void {
    var n: u32 = 0;
    while (ui.needsFrame(now)) : (n += 1) {
        if (n > 16) return error.NeverSettles;
        try ui.begin(now);
        try s.build(ui);
        _ = try ui.end();
    }
}

fn images(ui: *const Ui) usize {
    var n: usize = 0;
    for (ui.packet()) |c| n += @intFromBool(c == .image);
    return n;
}

test "the corner's icons pick the scope; a waveform, parade or vectorscope is an image" {
    const fonts = try Fonts.init();
    var ui: Ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(400, 300, .one), .{});
    defer ui.deinit();
    const d = try testing.allocator.create(Data);
    defer testing.allocator.destroy(d);
    var words: [64 * 32]u32 = undefined;
    for (&words, 0..) |*px, i| px.* = @intCast((i * 2654435761) & 0xffffff);
    d.count(&words, 64, 32);
    var s: Scene = .{ .data = d };
    var now: u64 = 0;
    try frames(&ui, &s, now);
    try testing.expectEqual(@as(usize, 0), images(&ui));
    // Four icons, 20 wide with gaps of 2, in the top right corner (4 px in): the last is the
    // vectorscope's.
    const want = [_]scopes.Kind{ .vectorscope, .parade, .waveform };
    const xs = [_]f32{ 286, 264, 242 };
    for (want, xs, 0..) |k, x, i| {
        for ([_]platform.event.Kind{
            .{ .pointer_motion = .{ .pos = .{ .x = x, .y = 14 } } },
            .{ .pointer_button = .{ .pos = .{ .x = x, .y = 14 }, .button = .left, .pressed = true } },
            .{ .pointer_button = .{ .pos = .{ .x = x, .y = 14 }, .button = .left, .pressed = false } },
        }) |e| {
            now += 10 * ms;
            try ui.feed(&.{.{ .time = now, .kind = e }});
            try frames(&ui, &s, now);
        }
        try testing.expectEqual(k, s.kind);
        try testing.expectEqual(@as(u32, @intCast(i + 1)), s.changes);
        // The parade is three images; the others one.
        try testing.expectEqual(@as(usize, if (k == .parade) 3 else 1), images(&ui));
    }
    // No counts yet: the graticule alone.
    s.data = null;
    ui.requestFrame();
    try frames(&ui, &s, now);
    try testing.expectEqual(@as(usize, 0), images(&ui));
}

test "a trace is drawn at its size on the screen, even counts evenly" {
    // Any number of pixels over the cells: even cells stay even, and nothing is lost at an edge.
    const flat: [256]f32 = @splat(200);
    for ([_]usize{ 1, 97, 128, 255, 256, 292, 584 }) |of| for (0..of) |i| {
        try testing.expectApproxEqAbs(@as(f32, 200), scopes.blended(&flat, 1, flat.len, i, of), 1e-3);
    };
    // One lit cell keeps its weight wherever it falls among the pixels (stretched whole, up to 42 % off).
    for ([_]usize{ 20, 21, 22, 23, 24 }) |lit| {
        var one: [64]f32 = @splat(0);
        one[lit] = 100;
        var lit_sum: f32 = 0;
        for (0..90) |i| lit_sum += scopes.blended(&one, 1, one.len, i, 90);
        try testing.expectApproxEqRel(@as(f32, 100.0 * 90.0 / 64.0), lit_sum, 0.15);
    }

    const fonts = try Fonts.init();
    var ui: Ui = .init(testing.allocator, .{ .regular = &fonts.regular, .semibold = &fonts.semibold }, try .fromLogical(400, 300, .one), .{});
    defer ui.deinit();
    const d = try testing.allocator.create(Data);
    defer testing.allocator.destroy(d);
    // A width that gives some columns one pixel and others two.
    var words: [907]u32 = @splat(0x808080);
    d.count(&words, 907, 1);
    var s: Scene = .{ .kind = .waveform, .data = d };
    try frames(&ui, &s, 0);
    var seen = false;
    for (ui.packet()) |c| if (c == .image) {
        seen = true;
        const im = c.image;
        try testing.expectEqual(@as(i64, im.box.x1 - im.box.x0), im.width);
        try testing.expectEqual(@as(i64, im.box.y1 - im.box.y0), im.height);
        // Every column of an even grey alike.
        for (0..im.height) |y| for (1..im.width) |x| try testing.expectEqual(im.pixels[y * im.width], im.pixels[y * im.width + x]);
    };
    try testing.expect(seen);
}
