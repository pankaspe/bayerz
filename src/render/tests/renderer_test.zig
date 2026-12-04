const std = @import("std");
const testing = std.testing;
const font = @import("bz_font");
const gpu = @import("bz_gpu");
const kernels = @import("bz_kernels");
const ui = kernels.ui;
const Renderer = @import("../Renderer.zig");

const bg: u32 = 0xff262626;

const Canvas = struct {
    pixels: []u32,
    width: u32,
    height: u32,

    fn init(width: u32, height: u32) !Canvas {
        const pixels = try testing.allocator.alloc(u32, @as(usize, width) * height);
        @memset(pixels, 0xdeadbeef);
        return .{ .pixels = pixels, .width = width, .height = height };
    }

    fn deinit(c: Canvas) void {
        testing.allocator.free(c.pixels);
    }

    fn target(c: Canvas) Renderer.Target {
        return .{ .cpu = .{ .pixels = c.pixels, .width = c.width, .height = c.height, .stride = c.width } };
    }

    fn at(c: Canvas, x: u32, y: u32) u32 {
        return c.pixels[y * c.width + x];
    }
};

test "an empty frame is the background, opaque" {
    var r = try Renderer.init(testing.allocator, testing.io, .{ .atlas_width = 64, .atlas_height = 64 });
    defer r.deinit();
    const c = try Canvas.init(37, 21);
    defer c.deinit();
    r.begin(c.target(), 0x123456);
    try r.end();
    for (c.pixels) |p| try testing.expectEqual(@as(u32, 0xff123456), p);
    try testing.expectEqual(@as(u32, 1), r.stats.batches);
}

test "a rectangle on whole pixels fills exactly them; half a pixel is half" {
    var r = try Renderer.init(testing.allocator, testing.io, .{ .atlas_width = 64, .atlas_height = 64 });
    defer r.deinit();
    const c = try Canvas.init(40, 30);
    defer c.deinit();
    r.begin(c.target(), bg);
    try r.rect(.{ .x0 = 3, .y0 = 5, .x1 = 20, .y1 = 9 }, .{ .color = 0xffe0e0e0 });
    try r.rect(.{ .x0 = 3, .y0 = 20.5, .x1 = 20, .y1 = 22 }, .{ .color = 0xffffffff });
    try r.end();
    for (0..c.height) |y| for (0..c.width) |x| {
        const inside = x >= 3 and x < 20 and y >= 5 and y < 9;
        const p = c.at(@intCast(x), @intCast(y));
        if (inside) try testing.expectEqual(@as(u32, 0xffe0e0e0), p) else if (x >= 3 and x < 20 and y == 20)
            try testing.expectEqual(ui.over(bg, 0xffffffff, 128), p)
        else if (x >= 3 and x < 20 and y == 21)
            try testing.expectEqual(@as(u32, 0xffffffff), p)
        else
            try testing.expectEqual(bg, p);
    };
}

test "a rectangle as wide as floats go is the whole frame, as one a million pixels wide" {
    var r = try Renderer.init(testing.allocator, testing.io, .{ .atlas_width = 64, .atlas_height = 64 });
    defer r.deinit();
    const a = try Canvas.init(24, 20);
    defer a.deinit();
    const b = try Canvas.init(24, 20);
    defer b.deinit();
    const big = std.math.floatMax(f32);
    r.begin(a.target(), bg);
    try r.rect(.{ .x0 = -big, .y0 = -big, .x1 = big, .y1 = big }, .{ .color = 0xff406080, .radius = big, .border = big });
    try r.end();
    r.begin(b.target(), bg);
    try r.rect(.{ .x0 = -1e6, .y0 = -1e6, .x1 = 1e6, .y1 = 1e6 }, .{ .color = 0xff406080, .radius = 1 << 20, .border = 1 << 20 });
    try r.end();
    try testing.expectEqualSlices(u32, b.pixels, a.pixels);
    try testing.expect(a.at(12, 10) != bg);
}

test "clips nest, and drawing outside them is dropped" {
    var r = try Renderer.init(testing.allocator, testing.io, .{ .atlas_width = 64, .atlas_height = 64 });
    defer r.deinit();
    const c = try Canvas.init(32, 32);
    defer c.deinit();
    r.begin(c.target(), bg);
    try r.pushClip(.{ .x0 = 4, .y0 = 4, .x1 = 20, .y1 = 20 });
    try r.pushClip(.{ .x0 = 10, .y0 = -5, .x1 = 40, .y1 = 16 });
    try r.rect(.{ .x0 = 0, .y0 = 0, .x1 = 32, .y1 = 32 }, .{ .color = 0xffff0000 });
    try r.rect(.{ .x0 = 25, .y0 = 25, .x1 = 30, .y1 = 30 }, .{ .color = 0xff00ff00 });
    r.popClip();
    try testing.expectEqual(Renderer.Box{ .x0 = 4, .y0 = 4, .x1 = 20, .y1 = 20 }, r.clip());
    r.popClip();
    try r.end();
    try testing.expectEqual(@as(u32, 1), r.stats.commands);
    try testing.expectEqual(@as(u32, 1), r.stats.culled);
    for (0..c.height) |y| for (0..c.width) |x| {
        const inside = x >= 10 and x < 20 and y >= 4 and y < 16;
        try testing.expectEqual(if (inside) @as(u32, 0xffff0000) else bg, c.at(@intCast(x), @intCast(y)));
    };
}

test "shapes that cannot be drawn are dropped: not finite, transparent, empty" {
    var r = try Renderer.init(testing.allocator, testing.io, .{ .atlas_width = 64, .atlas_height = 64 });
    defer r.deinit();
    const c = try Canvas.init(16, 16);
    defer c.deinit();
    r.begin(c.target(), bg);
    try r.rect(.{ .x0 = std.math.nan(f32), .y0 = 0, .x1 = 8, .y1 = 8 }, .{ .color = 0xffffffff });
    try r.rect(.{ .x0 = 0, .y0 = 0, .x1 = std.math.inf(f32), .y1 = 8 }, .{ .color = 0xffffffff });
    try r.rect(.{ .x0 = 0, .y0 = 0, .x1 = 8, .y1 = 8 }, .{ .color = 0x00ffffff });
    try r.rect(.{ .x0 = 5, .y0 = 5, .x1 = 5, .y1 = 5 }, .{ .color = 0xffffffff });
    try r.line(0, 0, 8, 8, 0, 0xffffffff);
    try r.line(0, 0, std.math.nan(f32), 8, 1, 0xffffffff);
    _ = try r.text(.{ .font = undefined, .id = 0 }, 12, std.math.nan(f32), 5, "x", 0xffffffff);
    try r.rect(.{ .x0 = -1e30, .y0 = -1e30, .x1 = 1e30, .y1 = 1e30 }, .{ .color = 0xff102030 });
    try r.end();
    try testing.expectEqual(@as(u32, 7), r.stats.culled);
    for (c.pixels) |p| try testing.expectEqual(@as(u32, 0xff102030), p);
}

test "an opaque rectangle over a whole tile hides what is under it from that tile's list" {
    var r = try Renderer.init(testing.allocator, testing.io, .{ .atlas_width = 64, .atlas_height = 64 });
    defer r.deinit();
    const c = try Canvas.init(64, 64);
    defer c.deinit();
    r.begin(c.target(), bg);
    for (0..10) |_| try r.rect(.{ .x0 = 0, .y0 = 0, .x1 = 64, .y1 = 64 }, .{ .color = 0x80ff0000, .radius = 3 });
    try r.rect(.{ .x0 = 0, .y0 = 0, .x1 = 64, .y1 = 64 }, .{ .color = 0xff00ff00 });
    try r.rect(.{ .x0 = 0, .y0 = 0, .x1 = 64, .y1 = 64 }, .{ .color = 0x400000ff });
    try r.end();
    // 64 tiles, two commands each.
    try testing.expectEqual(@as(u64, 128), r.stats.binned);
    for (c.pixels) |p| try testing.expectEqual(ui.over(0xff00ff00, 0x400000ff, 255), p);
}

test "images: a copy at 1:1, pixels doubled at 2:1, a part, opacity" {
    var r = try Renderer.init(testing.allocator, testing.io, .{ .atlas_width = 64, .atlas_height = 64 });
    defer r.deinit();
    var src: [12]u32 = undefined;
    for (&src, 0..) |*p, i| p.* = 0xff000000 | @as(u32, @intCast(i)) * 0x111111;
    const img = try r.addImage(4, 3, &src);
    const c = try Canvas.init(30, 20);
    defer c.deinit();
    r.begin(c.target(), bg);
    try r.image(img, null, 1, 1, 4, 3, 255);
    try r.image(img, null, 10, 1, 8, 6, 255);
    try r.image(img, .{ .x = 1, .y = 1, .width = 2, .height = 2 }, 1, 10, 2, 2, 255);
    try r.image(img, null, -2, 15, 4, 3, 128);
    try r.end();
    for (0..3) |y| for (0..4) |x| {
        const want = src[y * 4 + x];
        try testing.expectEqual(want, c.at(@intCast(1 + x), @intCast(1 + y)));
        for (0..2) |dy| for (0..2) |dx| try testing.expectEqual(want, c.at(@intCast(10 + 2 * x + dx), @intCast(1 + 2 * y + dy)));
    };
    try testing.expectEqual(src[5], c.at(1, 10));
    try testing.expectEqual(src[10], c.at(2, 11));
    try testing.expectEqual(bg, c.at(3, 10));
    // Cut by the frame's left edge: column 2 of the image lands on x = 0.
    try testing.expectEqual(ui.over(bg, src[2], 128), c.at(0, 15));
    try testing.expectEqual(ui.over(bg, src[11], 128), c.at(1, 17));
}

test "a frame's own images are drawn, then forgotten; images kept before stay" {
    var r = try Renderer.init(testing.allocator, testing.io, .{ .atlas_width = 64, .atlas_height = 64 });
    defer r.deinit();
    const kept_px: [4]u32 = @splat(0xff00ff00);
    const kept = try r.addImage(2, 2, &kept_px);
    const c = try Canvas.init(16, 8);
    defer c.deinit();
    // Half transparent red over the background; transparent pixels leave it.
    const once = [_]u32{ 0x80ff0000, 0 };
    for (0..2) |_| {
        r.begin(c.target(), bg);
        try r.imageOnce(2, 1, &once, 0, 0, 4, 2);
        try r.image(kept, null, 8, 0, 2, 2, 255);
        try r.end();
        try testing.expectEqual(@as(usize, 4), r.store.items.len);
        try testing.expectEqual(ui.over(bg, 0x80ff0000, 255), c.at(1, 1));
        try testing.expectEqual(bg, c.at(3, 0));
        try testing.expectEqual(@as(u32, 0xff00ff00), c.at(9, 1));
    }
    // A wrong size is not drawn.
    r.begin(c.target(), bg);
    try r.imageOnce(3, 1, &once, 0, 0, 4, 2);
    try r.end();
    try testing.expectEqual(bg, c.at(1, 1));
}

fn plexFace() !font.Font {
    return font.Font.init(font.plex.regular);
}

test "text: glyphs from the atlas at the pen, and the pen's end" {
    var r = try Renderer.init(testing.allocator, testing.io, .{});
    defer r.deinit();
    const f = try plexFace();
    const c = try Canvas.init(120, 30);
    defer c.deinit();
    r.begin(c.target(), bg);
    const end = try r.text(.{ .font = &f, .id = 0 }, 16, 4.3, 20, "Bayerz ÀÉ", 0xffdcdcdc);
    try r.end();
    try testing.expectApproxEqAbs(4.3 + font.layout.width(&f, 16, "Bayerz ÀÉ"), end, 1e-3);
    var inked: u32 = 0;
    var full: u32 = 0;
    for (0..c.height) |y| for (0..c.width) |x| {
        const p = c.at(@intCast(x), @intCast(y));
        if (p != bg) inked += 1;
        if (p == 0xffdcdcdc) full += 1;
        // Nothing left of the pen, nor past its end.
        if (x < 4 or @as(f32, @floatFromInt(x)) > end + 1) try testing.expectEqual(bg, p);
    };
    try testing.expect(inked > 150 and full > 20);
}

/// Every pixel against every command in order, with no tiles: what the tiles must give.
fn reference(cmds: []const u32, out: Canvas, background: u32, atlas: []const u32, atlas_width: u32, images: []const u32) !void {
    const n: u32 = @intCast(cmds.len / ui.words);
    const bins = try testing.allocator.alloc(u32, n + 2);
    defer testing.allocator.free(bins);
    bins[0] = 2;
    bins[1] = 2 + n;
    for (bins[2..], 0..) |*b, i| b.* = @intCast(i);
    const W = struct { v: []const u32 };
    const p: ui.Push = .{ .width = out.width, .height = out.height, .offset = 0, .stride = out.width, .tiles_x = 1, .background = background, .load = 0, .atlas_width = atlas_width };
    for (0..out.height) |y| for (0..out.width) |x| {
        out.pixels[y * out.width + x] = ui.pixel(&p, W{ .v = cmds }, W{ .v = bins }, W{ .v = atlas }, W{ .v = images }, W{ .v = images }, @intCast(x), @intCast(y), 0, background);
    };
}

/// Shapes of every kind at random places, some under clips, some opaque over whole tiles.
fn scene(r: *Renderer, rng: std.Random, img: Renderer.Image, face: ?Renderer.Face, width: u32, height: u32) !void {
    const w: f32 = @floatFromInt(width);
    const h: f32 = @floatFromInt(height);
    for (0..120) |i| {
        const color: u32 = if (rng.boolean()) 0xff000000 | rng.int(u32) else rng.int(u32);
        const x0 = rng.float(f32) * (w + 20) - 10;
        const y0 = rng.float(f32) * (h + 20) - 10;
        const x1 = x0 + rng.float(f32) * w * 0.6;
        const y1 = y0 + rng.float(f32) * h * 0.6;
        if (i % 17 == 3) try r.pushClip(.{ .x0 = rng.intRangeAtMost(i32, -5, 40), .y0 = rng.intRangeAtMost(i32, -5, 40), .x1 = rng.intRangeAtMost(i32, 20, 140), .y1 = rng.intRangeAtMost(i32, 20, 100) });
        if (i % 17 == 9 and r.clips.items.len > 0) r.popClip();
        switch (rng.uintLessThan(u8, 6)) {
            0 => try r.rect(.{ .x0 = @floor(x0), .y0 = @floor(y0), .x1 = @ceil(x1), .y1 = @ceil(y1) }, .{ .color = color | 0xff000000 }),
            1 => try r.rect(.{ .x0 = x0, .y0 = y0, .x1 = x1, .y1 = y1 }, .{ .color = color, .radius = rng.float(f32) * 12, .border = if (rng.boolean()) rng.float(f32) * 4 else 0 }),
            2 => try r.line(x0, y0, x1, y1, rng.float(f32) * 4, color),
            3 => try r.image(img, null, @intFromFloat(x0), @intFromFloat(y0), rng.intRangeAtMost(u32, 1, 40), rng.intRangeAtMost(u32, 1, 40), rng.int(u8)),
            else => if (face) |fc| {
                _ = try r.text(fc, 8 + rng.float(f32) * 20, x0, y0, "Esposizione +0,37 EV", color);
            } else try r.rect(.{ .x0 = x0, .y0 = y0, .x1 = x1, .y1 = y1 }, .{ .color = color }),
        }
    }
    while (r.clips.items.len > 0) r.popClip();
}

fn testImage(r: *Renderer, rng: std.Random) !Renderer.Image {
    var px: [17 * 11]u32 = undefined;
    for (&px) |*p| p.* = rng.int(u32);
    return r.addImage(17, 11, &px);
}

test "tiles give what every command over every pixel gives, bit for bit" {
    const f = try plexFace();
    for ([_]u64{ 1, 2, 3, 4, 5, 6 }) |seed| {
        var r = try Renderer.init(testing.allocator, testing.io, .{});
        defer r.deinit();
        var prng: std.Random.DefaultPrng = .init(seed);
        const img = try testImage(&r, prng.random());
        // Not a multiple of the tile.
        const c = try Canvas.init(131, 77);
        defer c.deinit();
        const want = try Canvas.init(131, 77);
        defer want.deinit();
        r.begin(c.target(), bg);
        try scene(&r, prng.random(), img, .{ .font = &f, .id = 0 }, c.width, c.height);
        const cmds = try testing.allocator.dupe(u32, r.cmds.items);
        defer testing.allocator.free(cmds);
        try r.end();
        try testing.expectEqual(@as(u32, 1), r.stats.batches);
        try reference(cmds, want, bg, r.cache.words(), r.cache.width, r.store.items);
        try testing.expectEqualSlices(u32, want.pixels, c.pixels);
    }
}

test "a frame whose glyphs overflow the atlas, drawn in parts, is the same frame" {
    const f = try plexFace();
    const c = try Canvas.init(200, 120);
    defer c.deinit();
    const want = try Canvas.init(200, 120);
    defer want.deinit();
    for ([_]struct { atlas: u16, canvas: Canvas }{ .{ .atlas = 1024, .canvas = want }, .{ .atlas = 48, .canvas = c } }) |run| {
        var r = try Renderer.init(testing.allocator, testing.io, .{ .atlas_width = run.atlas, .atlas_height = run.atlas });
        defer r.deinit();
        r.begin(run.canvas.target(), bg);
        try r.rect(.{ .x0 = 10, .y0 = 10, .x1 = 190, .y1 = 110 }, .{ .color = 0xffd2d2d2, .radius = 8 });
        for (0..6) |line| {
            const y: f32 = @floatFromInt(28 + line * 15);
            _ = try r.text(.{ .font = &f, .id = 0 }, 11 + @as(f32, @floatFromInt(line)), 16 + @as(f32, @floatFromInt(line)) * 0.25, y, "Luce diurna 5500 K àé", 0xff1e1e1e);
            try r.line(14, y + 2, 186, y + 2, 1, 0x60000000);
        }
        try r.end();
        if (run.atlas == 1024) try testing.expectEqual(@as(u32, 1), r.stats.batches) else try testing.expect(r.stats.batches > 2);
    }
    try testing.expectEqualSlices(u32, want.pixels, c.pixels);
}

test "a steady frame allocates nothing" {
    const f = try plexFace();
    var failing = std.testing.FailingAllocator.init(testing.allocator, .{});
    var r = try Renderer.init(failing.allocator(), testing.io, .{});
    defer r.deinit();
    var prng: std.Random.DefaultPrng = .init(9);
    const img = try testImage(&r, prng.random());
    const c = try Canvas.init(160, 90);
    defer c.deinit();
    var allocations: usize = 0;
    for (0..3) |i| {
        prng = .init(10);
        r.begin(c.target(), bg);
        try scene(&r, prng.random(), img, .{ .font = &f, .id = 0 }, c.width, c.height);
        try r.end();
        if (i == 1) allocations = failing.allocations;
    }
    try testing.expectEqual(allocations, failing.allocations);
}

fn frameUnder(gpa: std.mem.Allocator) !void {
    const f = try plexFace();
    var r = try Renderer.init(gpa, testing.io, .{ .atlas_width = 64, .atlas_height = 64 });
    defer r.deinit();
    var prng: std.Random.DefaultPrng = .init(11);
    const img = try testImage(&r, prng.random());
    var px: [48 * 32]u32 = undefined;
    r.begin(.{ .cpu = .{ .pixels = &px, .width = 48, .height = 32, .stride = 48 } }, bg);
    try scene(&r, prng.random(), img, .{ .font = &f, .id = 0 }, 48, 32);
    try r.end();
}

test "out of memory anywhere in a frame leaks nothing" {
    try testing.checkAllAllocationFailures(testing.allocator, frameUnder, .{});
}

fn openOrSkip() !gpu.Context {
    return gpu.Context.init(testing.allocator, .{ .validation = true }) catch |e| switch (e) {
        error.LoaderNotFound, error.NoDevice, error.IncompatibleDriver => return error.SkipZigTest,
        else => return e,
    };
}

/// The same frame on the device and on the CPU: the largest difference of a channel, and
/// how many pixels differ at all.
fn compareWithGpu(ctx: *gpu.Context, atlas: u16, seed: u64, width: u32, height: u32) !struct { worst: u32, differ: usize, batches: u32 } {
    const f = try plexFace();
    const face: Renderer.Face = .{ .font = &f, .id = 0 };
    const c = try Canvas.init(width, height);
    defer c.deinit();
    {
        var r = try Renderer.init(testing.allocator, testing.io, .{ .atlas_width = atlas, .atlas_height = atlas });
        defer r.deinit();
        var prng: std.Random.DefaultPrng = .init(seed);
        const img = try testImage(&r, prng.random());
        r.begin(c.target(), bg);
        try scene(&r, prng.random(), img, face, width, height);
        try r.end();
    }
    var r = try Renderer.initGpu(testing.allocator, testing.io, ctx, .{ .atlas_width = atlas, .atlas_height = atlas });
    defer r.deinit();
    // The frame sits inside a larger buffer: offset and stride are honoured.
    const stride = width + 5;
    var out = try gpu.Buffer.init(ctx, (@as(u64, stride) * (height + 2) + 3) * 4, .{ .storage_buffer = true }, .readback);
    defer out.deinit(ctx);
    const words = out.items(u32);
    @memset(words, 0x01020304);
    const offset = stride + 3;
    var prng: std.Random.DefaultPrng = .init(seed);
    const img = try testImage(&r, prng.random());
    var rec = try ctx.record();
    errdefer rec.deinit();
    r.begin(.{ .gpu = .{ .recording = &rec, .buffer = out, .offset = offset, .stride = stride, .width = width, .height = height } }, bg);
    try scene(&r, prng.random(), img, face, width, height);
    try r.end();
    try rec.submit();
    var worst: u32 = 0;
    var differ: usize = 0;
    for (0..words.len) |i| {
        const y = (i -| offset) / stride;
        const x = (i -| offset) % stride;
        if (i < offset or y >= height or x >= width) {
            try testing.expectEqual(@as(u32, 0x01020304), words[i]);
            continue;
        }
        const a = words[i];
        const b = c.at(@intCast(x), @intCast(y));
        if (a != b) differ += 1;
        inline for (.{ 0, 8, 16, 24 }) |s| {
            const da: i32 = @intCast((a >> s) & 0xff);
            const db: i32 = @intCast((b >> s) & 0xff);
            worst = @max(worst, @abs(da - db));
        }
    }
    try testing.expectEqual(@as(u32, 0), ctx.validationErrors());
    return .{ .worst = worst, .differ = differ, .batches = r.stats.batches };
}

test "the device draws the frame the CPU draws, within a step where an edge rounds" {
    var ctx = try openOrSkip();
    defer ctx.deinit();
    for ([_]u64{ 1, 2, 3 }) |seed| {
        const d = try compareWithGpu(&ctx, 1024, seed, 203, 117);
        try testing.expectEqual(@as(u32, 1), d.batches);
        try testing.expect(d.worst <= 1);
        try testing.expect(d.differ * 100 < 203 * 117);
    }
    // In parts: the atlas fills up.
    const d = try compareWithGpu(&ctx, 48, 4, 203, 117);
    try testing.expect(d.batches > 1);
    try testing.expect(d.worst <= 1);
}

/// Photo words: a ramp, some pixels marked highlight, some shadow, some both.
fn photoWords(words: []u32) void {
    for (words, 0..) |*w, i| {
        const v: u32 = @intCast(i * 37 % 256);
        const m: u32 = @intCast(i % 4);
        w.* = 0xfc000000 | m << 24 | v << 16 | (255 - v) << 8 | (v ^ 0x5a);
    }
}

fn photoScene(r: *Renderer) !void {
    const p: Renderer.Photo = .{ .offset = 3, .width = 6, .height = 4 };
    try r.photo(p, null, 2, 2, 6, 4, .{});
    try r.photo(p, null, 10, 2, 12, 8, .{ .highlights = true, .shadows = true });
    try r.photo(p, .{ .x = 2, .y = 1, .width = 3, .height = 2 }, 2, 12, 3, 2, .{ .shadows = true });
    try r.photo(p, null, 10, 11, 12, 8, .{ .highlights = true, .shadows = true, .stripes = true });
    // Out of the photos' words: dropped.
    try r.photo(.{ .offset = 20, .width = 6, .height = 4 }, null, 0, 0, 6, 4, .{});
    try r.rect(.{ .x0 = 4, .y0 = 3, .x1 = 6, .y1 = 5 }, .{ .color = 0x80ffffff });
}

test "photos: opaque, 1:1 and doubled, a part, the clipping marks when asked, as stripes too, the rest dropped" {
    var r = try Renderer.init(testing.allocator, testing.io, .{ .atlas_width = 64, .atlas_height = 64 });
    defer r.deinit();
    var words: [3 + 24]u32 = undefined;
    photoWords(&words);
    const c = try Canvas.init(30, 20);
    defer c.deinit();
    // No photos set: nothing drawn.
    r.begin(c.target(), bg);
    try r.photo(.{ .offset = 0, .width = 1, .height = 1 }, null, 0, 0, 1, 1, .{});
    try r.end();
    try testing.expectEqual(@as(u32, 1), r.stats.culled);
    r.setPhotos(.{ .cpu = &words });
    r.begin(c.target(), bg);
    try photoScene(&r);
    try r.end();
    try testing.expectEqual(@as(u32, 1), r.stats.culled);
    const plain = struct {
        fn f(w: u32) u32 {
            return 0xff000000 | (w & 0xffffff);
        }
    }.f;
    for (0..4) |y| for (0..6) |x| {
        const w = words[3 + y * 6 + x];
        if (x < 2 or x >= 4 or y < 1 or y >= 3) try testing.expectEqual(plain(w), c.at(@intCast(2 + x), @intCast(2 + y)));
        const m = (w >> 24) & 3;
        const marked: u32 = if (m & 1 != 0) 0xff000000 | kernels.display.highlight_color else if (m & 2 != 0) 0xff000000 | kernels.display.shadow_color else plain(w);
        for (0..2) |dy| for (0..2) |dx| try testing.expectEqual(marked, c.at(@intCast(10 + 2 * x + dx), @intCast(2 + 2 * y + dy)));
    };
    // The part: shadows only.
    const w = words[3 + 1 * 6 + 2];
    const m = (w >> 24) & 3;
    try testing.expectEqual(if (m & 2 != 0) 0xff000000 | kernels.display.shadow_color else plain(w), c.at(2, 12));
    // Blending over a photo works on its plain colour.
    try testing.expectEqual(ui.over(plain(words[3 + 1 * 6 + 2]), 0x80ffffff, 255), c.at(4, 3));
    // Stripes: a marked pixel shows its colour only on its own diagonals, the photo between.
    var striped = [2]u32{ 0, 0 };
    for (0..8) |y| for (0..12) |x| {
        const fx: u32 = @intCast(10 + x);
        const fy: u32 = @intCast(11 + y);
        const v = words[3 + (y / 2) * 6 + x / 2];
        const mk = (v >> 24) & 3;
        const want: u32 = if (mk & 1 != 0 and ui.onStripe(fx, fy, true))
            0xff000000 | kernels.display.highlight_color
        else if (mk & 2 != 0 and ui.onStripe(fx, fy, false))
            0xff000000 | kernels.display.shadow_color
        else
            plain(v);
        try testing.expectEqual(want, c.at(fx, fy));
        if (mk != 0) striped[@intFromBool(want == plain(v))] += 1;
    };
    // Both: marked pixels coloured and marked pixels left as they are.
    try testing.expect(striped[0] > 0 and striped[1] > 0);
}

test "stripes: half of each period, rising for highlights and falling for shadows" {
    var on: u32 = 0;
    for (0..ui.stripe_period) |x| on += @intFromBool(ui.onStripe(@intCast(x), 5, true));
    try testing.expectEqual(ui.stripe_period / 2, on);
    // Along a rising diagonal a highlight stripe stays put, a shadow stripe does not.
    for (0..32) |k| {
        const x: u32 = @intCast(40 + k);
        const y: u32 = @intCast(40 - k);
        try testing.expectEqual(ui.onStripe(40, 40, true), ui.onStripe(x, y, true));
        try testing.expectEqual(ui.onStripe(40, 40, false), ui.onStripe(x, @intCast(40 + k), false));
    }
    // Across the wrap of x − y.
    try testing.expectEqual(ui.onStripe(0, 1, false), ui.onStripe(ui.stripe_period, ui.stripe_period + 1, false));
}

test "photos on the device: the frame the CPU draws, bit for bit" {
    var ctx = try openOrSkip();
    defer ctx.deinit();
    var words: [3 + 24]u32 = undefined;
    photoWords(&words);
    const c = try Canvas.init(30, 20);
    defer c.deinit();
    {
        var r = try Renderer.init(testing.allocator, testing.io, .{ .atlas_width = 64, .atlas_height = 64 });
        defer r.deinit();
        r.setPhotos(.{ .cpu = &words });
        r.begin(c.target(), bg);
        try photoScene(&r);
        try r.end();
    }
    var r = try Renderer.initGpu(testing.allocator, testing.io, &ctx, .{ .atlas_width = 64, .atlas_height = 64 });
    defer r.deinit();
    var photos = try gpu.Buffer.init(&ctx, words.len * 4, .{ .storage_buffer = true }, .device);
    defer photos.deinit(&ctx);
    try ctx.upload(photos, 0, std.mem.sliceAsBytes(&words));
    var out = try gpu.Buffer.init(&ctx, 30 * 20 * 4, .{ .storage_buffer = true }, .readback);
    defer out.deinit(&ctx);
    r.setPhotos(.{ .gpu = photos });
    var rec = try ctx.record();
    errdefer rec.deinit();
    r.begin(.{ .gpu = .{ .recording = &rec, .buffer = out, .offset = 0, .stride = 30, .width = 30, .height = 20 } }, bg);
    try photoScene(&r);
    try r.end();
    try rec.submit();
    try testing.expectEqualSlices(u32, c.pixels, out.items(u32));
    try testing.expectEqual(@as(u32, 0), ctx.validationErrors());
}
