//! Every GPU kernel against the CPU one it shares its pixel function with: the same inputs,
//! the results compared within a stated tolerance (the device's fused multiply-adds, divisions
//! and rounding are its own).

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");
const codec = @import("bz_codec");
const Context = @import("../Context.zig");
const Buffer = @import("../Buffer.zig");
const Kernel = @import("../Kernel.zig");

pub fn openOrSkip() !Context {
    return Context.init(testing.allocator, .{ .validation = true }) catch |e| switch (e) {
        error.LoaderNotFound, error.NoDevice, error.IncompatibleDriver => return error.SkipZigTest,
        else => return e,
    };
}

/// Pixels spread over what the pipeline sees: greys from 2^-18 to 2^12, saturated colours at
/// many levels, and random mixes, alpha varied.
fn testPixels(gpa: std.mem.Allocator, random_count: usize) ![]core.Pixel {
    var list: std.ArrayList(core.Pixel) = .empty;
    errdefer list.deinit(gpa);
    var e: f32 = -18;
    while (e <= 12) : (e += 0.125) {
        const v = std.math.exp2(e);
        try list.append(gpa, .{ v, v, v, 1 });
        try list.append(gpa, .{ v, 0, 0, 0.5 });
        try list.append(gpa, .{ 0, v, 0, 0.5 });
        try list.append(gpa, .{ 0, 0, v, 0.5 });
        try list.append(gpa, .{ v, v * 0.3, v * 0.05, 1 });
        try list.append(gpa, .{ v * 0.1, v, v * 0.6, 1 });
    }
    // Outside the picture's range: zero, negative, huge.
    try list.append(gpa, .{ 0, 0, 0, 1 });
    try list.append(gpa, .{ -0.5, 0.2, -3, 1 });
    try list.append(gpa, .{ 1e6, 1e6, 1e6, 1 });
    var prng: std.Random.DefaultPrng = .init(0xA6C5);
    const rng = prng.random();
    for (0..random_count) |_| {
        var p: [4]f32 = undefined;
        for (p[0..3]) |*v| v.* = std.math.exp2(rng.float(f32) * 24 - 14);
        p[3] = rng.float(f32);
        try list.append(gpa, p);
    }
    return list.toOwnedSlice(gpa);
}

/// The largest difference of any lane between two lists of pixels.
pub fn maxDifference(a: []const core.Pixel, b: []const core.Pixel) f32 {
    var worst: f32 = 0;
    for (a, b) |x, y| {
        const d: [4]f32 = @abs(x - y);
        for (d) |v| worst = @max(worst, v);
    }
    return worst;
}

/// Runs a one-buffer, in-place pixel kernel on `pixels` and returns what the device made.
fn runInPlace(c: *Context, spirv: []align(4) const u8, push: anytype, pixels: []const core.Pixel) ![]core.Pixel {
    const bytes = std.mem.sliceAsBytes(pixels);
    var buffer = try Buffer.init(c, bytes.len, .{ .storage_buffer = true }, .device);
    defer buffer.deinit(c);
    try c.upload(buffer, 0, bytes);
    var kernel = try Kernel.init(c, spirv, .{ .buffers = 1, .push_bytes = @sizeOf(@TypeOf(push)) });
    defer kernel.deinit(c);
    try kernel.bind(c, 0, &.{buffer});
    try kernel.dispatch(c, std.mem.asBytes(&push), .{ @intCast((pixels.len + 63) / 64), 1, 1 });
    const out = try testing.allocator.alloc(core.Pixel, pixels.len);
    errdefer testing.allocator.free(out);
    try c.download(buffer, 0, std.mem.sliceAsBytes(out));
    return out;
}

/// AgX on the device with an output space's table at binding 1 (sRGB's table unused).
fn runAgx(c: *Context, push: kernels.agx.Push, pixels: []const core.Pixel, table: ?*const kernels.output.Table) ![]core.Pixel {
    const bytes = std.mem.sliceAsBytes(pixels);
    var buffer = try Buffer.init(c, bytes.len, .{ .storage_buffer = true }, .device);
    defer buffer.deinit(c);
    try c.upload(buffer, 0, bytes);
    var t = try Buffer.init(c, @sizeOf(kernels.output.Table), .{ .storage_buffer = true }, .host);
    defer t.deinit(c);
    if (table) |given| @memcpy(t.items(core.Pixel)[0..given.len], given);
    var kernel = try Kernel.init(c, kernels.spirv.agx, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.agx.Push) });
    defer kernel.deinit(c);
    try kernel.bind(c, 0, &.{ buffer, t });
    try kernel.dispatch(c, std.mem.asBytes(&push), .{ @intCast((pixels.len + 63) / 64), 1, 1 });
    const out = try testing.allocator.alloc(core.Pixel, pixels.len);
    errdefer testing.allocator.free(out);
    try c.download(buffer, 0, std.mem.sliceAsBytes(out));
    return out;
}

test "AgX into each output space: the device and the CPU agree" {
    var c = try openOrSkip();
    defer c.deinit();
    const input = try testPixels(testing.allocator, 20000);
    defer testing.allocator.free(input);
    const table = try testing.allocator.create(kernels.output.Table);
    defer testing.allocator.destroy(table);
    const look: kernels.agx.Look = .{ .contrast = 1.3, .saturation = 1.2 };
    for ([_]core.profile.Builtin{ .display_p3, .prophoto, .rec2020 }) |b| {
        try kernels.output.build(b.rgb(), table);
        for ([_]kernels.agx.Look{ .{}, look }) |l| {
            var push: kernels.agx.Push = .init(@intCast(input.len), l);
            push.space = 1;
            const got = try runAgx(&c, push, input, table);
            defer testing.allocator.free(got);
            var image = try core.Image.init(testing.allocator, @intCast(input.len), 1);
            defer image.deinit(testing.allocator);
            @memcpy(image.pixels, input);
            try kernels.agx.apply(testing.io, image, l, table);
            try testing.expect(maxDifference(got, image.pixels) <= 2 * kernels.agx.max_look_error);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "AgX: the device and the CPU agree" {
    var c = try openOrSkip();
    defer c.deinit();
    const input = try testPixels(testing.allocator, 20000);
    defer testing.allocator.free(input);
    const got = try runAgx(&c, kernels.agx.Push{ .count = @intCast(input.len) }, input, null);
    defer testing.allocator.free(got);
    const want = try testing.allocator.dupe(core.Pixel, input);
    defer testing.allocator.free(want);
    for (want) |*p| p.* = kernels.agx.toSrgb(p.*);
    const worst = maxDifference(got, want);
    try testing.expect(worst <= kernels.agx.max_absolute_error);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "AgX with a look: the device and the CPU agree" {
    var c = try openOrSkip();
    defer c.deinit();
    const looks = [_]kernels.agx.Look{
        .{ .contrast = 1.6, .pivot = -0.7, .saturation = 1.4, .hue = 0.6, .brightness = 0.8 },
        .{ .white = 3, .black = -7, .toe = 6, .shoulder = 1, .toe_start = 0.3, .target_black = 0.05 },
        .{ .saturation = 0.5, .hue = 1 },
    };
    for (looks) |look| try agxLook(&c, look);
}

fn agxLook(c: *Context, look: kernels.agx.Look) !void {
    const input = try testPixels(testing.allocator, 20000);
    defer testing.allocator.free(input);
    const push: kernels.agx.Push = .init(@intCast(input.len), look);
    const got = try runAgx(c, push, input, null);
    defer testing.allocator.free(got);
    const want = try testing.allocator.dupe(core.Pixel, input);
    defer testing.allocator.free(want);
    for (want) |*p| p.* = kernels.agx.toSrgbWith(p.*, &push);
    // Both are within `max_look_error` of the exact form.
    try testing.expect(maxDifference(got, want) <= 2 * kernels.agx.max_look_error);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

/// A device buffer holding `bytes`.
fn deviceBuffer(c: *Context, bytes: []const u8) !Buffer {
    // Whole words, and never empty.
    const size = @max(std.mem.alignForward(usize, bytes.len, 4), 4);
    var b = try Buffer.init(c, size, .{ .storage_buffer = true }, .device);
    errdefer b.deinit(c);
    try c.upload(b, 0, bytes);
    return b;
}

/// An empty device buffer of `size` bytes.
fn emptyBuffer(c: *Context, size: usize) !Buffer {
    return Buffer.init(c, @max(size, 4), .{ .storage_buffer = true }, .device);
}

/// Runs a kernel once over `items` invocations, with these buffers bound in order.
fn run(c: *Context, spirv: []align(4) const u8, buffers: []const Buffer, push: anytype, items: u32) !void {
    var kernel = try Kernel.init(c, spirv, .{ .buffers = @intCast(buffers.len), .push_bytes = @sizeOf(@TypeOf(push)) });
    defer kernel.deinit(c);
    try kernel.bind(c, 0, buffers);
    try kernel.dispatch(c, std.mem.asBytes(&push), .{ kernels.groupsFor(items), 1, 1 });
}

fn downloadAs(c: *Context, comptime T: type, b: Buffer, n: usize) ![]T {
    const out = try testing.allocator.alloc(T, n);
    errdefer testing.allocator.free(out);
    try c.download(b, 0, std.mem.sliceAsBytes(out));
    return out;
}

/// A sensor with a black pattern of 2 × 4, deltas per column and per row, an active area inside
/// the raw area and a crop inside that: every offset the normalisation has.
pub fn testSensor(gpa: std.mem.Allocator, width: u32, height: u32, seed: u64) !raw.SensorImage {
    const pixels = try gpa.alloc(u16, @as(usize, width) * height);
    errdefer gpa.free(pixels);
    var prng: std.Random.DefaultPrng = .init(seed);
    for (pixels) |*p| p.* = prng.random().uintAtMost(u16, 4095);
    const active: core.Rect = .{ .x = 4, .y = 2, .width = width - 6, .height = height - 5 };
    const levels = try gpa.dupe(f32, &.{ 250, 252, 255, 249, 251, 253, 248, 256 });
    errdefer gpa.free(levels);
    const dh = try gpa.alloc(f32, active.width);
    errdefer gpa.free(dh);
    for (dh, 0..) |*d, i| d.* = @as(f32, @floatFromInt(i % 5)) * 0.25 - 0.5;
    const dv = try gpa.alloc(f32, active.height);
    for (dv, 0..) |*d, i| d.* = @as(f32, @floatFromInt(i % 7)) * 0.5 - 1;
    return .{
        .width = width,
        .height = height,
        .pixels = pixels,
        .cfa = .bayer("RGGB"),
        .black = .{ .rows = 2, .columns = 4, .levels = levels, .delta_h = dh, .delta_v = dv },
        .white = .{ 4095, 4095, 4095, 4095 },
        .active_area = active,
        .crop = .{ .x = active.x + 3, .y = active.y + 1, .width = active.width - 7, .height = active.height - 4 },
    };
}

test "normalise: the device and the CPU give the same bits" {
    var c = try openOrSkip();
    defer c.deinit();
    var image = try testSensor(testing.allocator, 203, 101, 11);
    defer image.deinit(testing.allocator);
    var want = try kernels.normalize(testing.allocator, testing.io, image, image.crop);
    defer want.deinit(testing.allocator);

    const inputs = try kernels.prepare.gpuInputs(testing.allocator, image, image.crop);
    defer testing.allocator.free(inputs.params);
    var samples = try deviceBuffer(&c, std.mem.sliceAsBytes(image.pixels));
    defer samples.deinit(&c);
    var params = try deviceBuffer(&c, std.mem.sliceAsBytes(inputs.params));
    defer params.deinit(&c);
    const n = image.crop.area();
    var out = try emptyBuffer(&c, @intCast(n * 4));
    defer out.deinit(&c);
    try run(&c, kernels.spirv.normalize, &.{ samples, out, params }, inputs.push, @intCast(n));
    const got = try downloadAs(&c, f32, out, @intCast(n));
    defer testing.allocator.free(got);
    try testing.expectEqualSlices(f32, want.samples, got);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "normalise: a sensor with no black levels, and the whole active area" {
    var c = try openOrSkip();
    defer c.deinit();
    var image = try testSensor(testing.allocator, 66, 34, 5);
    defer image.deinit(testing.allocator);
    testing.allocator.free(image.black.levels);
    testing.allocator.free(image.black.delta_h);
    testing.allocator.free(image.black.delta_v);
    image.black = .{};
    var want = try kernels.normalize(testing.allocator, testing.io, image, image.active_area);
    defer want.deinit(testing.allocator);
    const inputs = try kernels.prepare.gpuInputs(testing.allocator, image, image.active_area);
    defer testing.allocator.free(inputs.params);
    var samples = try deviceBuffer(&c, std.mem.sliceAsBytes(image.pixels));
    defer samples.deinit(&c);
    var params = try deviceBuffer(&c, std.mem.sliceAsBytes(inputs.params));
    defer params.deinit(&c);
    const n: usize = @intCast(image.active_area.area());
    var out = try emptyBuffer(&c, n * 4);
    defer out.deinit(&c);
    try run(&c, kernels.spirv.normalize, &.{ samples, out, params }, inputs.push, @intCast(n));
    const got = try downloadAs(&c, f32, out, n);
    defer testing.allocator.free(got);
    try testing.expectEqualSlices(f32, want.samples, got);
}

/// The patterns the kernels on the mosaic take: every Bayer order, X-Trans from two of its sites.
const patterns = [_]raw.SensorImage.Cfa{ .bayer("RGGB"), .bayer("GRBG"), .bayer("GBRG"), .bayer("BGGR"), .xtrans, raw.SensorImage.Cfa.xtrans.shifted(4, 1) };

test "white balance: the device and the CPU give the same bits, for every pattern" {
    var c = try openOrSkip();
    defer c.deinit();
    const m: kernels.Multipliers = .{ .rgb = .{ 2.1, 1, 1.6 } };
    for (patterns) |cfa| {
        const w = 37;
        const h = 22;
        var mosaic: kernels.Mosaic = .{ .width = w, .height = h, .samples = try testing.allocator.alloc(f32, w * h), .cfa = cfa };
        defer mosaic.deinit(testing.allocator);
        var prng: std.Random.DefaultPrng = .init(3);
        for (mosaic.samples) |*v| v.* = prng.random().float(f32) * 1.5 - 0.1;
        var buffer = try deviceBuffer(&c, std.mem.sliceAsBytes(mosaic.samples));
        defer buffer.deinit(&c);
        try m.apply(testing.io, &mosaic);
        const push: kernels.white_balance.Push = .init(m, mosaic.cfa, w, h);
        try run(&c, kernels.spirv.white_balance, &.{buffer}, push, w * h);
        const got = try downloadAs(&c, f32, buffer, w * h);
        defer testing.allocator.free(got);
        try testing.expectEqualSlices(f32, mosaic.samples, got);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "highlights: the device and the CPU agree, for every pattern and both methods" {
    var c = try openOrSkip();
    defer c.deinit();
    const m: kernels.Multipliers = .{ .rgb = .{ 2.1, 1, 1.6 } };
    for (patterns) |cfa| {
        for ([_]kernels.highlights.Method{ .reconstruct, .clip }) |method| {
            const w = 37;
            const h = 22;
            var mosaic: kernels.Mosaic = .{ .width = w, .height = h, .samples = try testing.allocator.alloc(f32, w * h), .cfa = cfa };
            defer mosaic.deinit(testing.allocator);
            // Light up to twice the clip, held at the clip as the sensor holds it: a third of
            // the sites clipped, some of every colour.
            var prng: std.Random.DefaultPrng = .init(5);
            for (mosaic.samples) |*v| v.* = @min(prng.random().float(f32) * 2, 1) - 0.01;
            try m.apply(testing.io, &mosaic);
            const r: kernels.highlights.Reconstruction = .{ .method = method, .chroma = .{ 0.05, -0.1, 0.02 } };
            var src = try deviceBuffer(&c, std.mem.sliceAsBytes(mosaic.samples));
            defer src.deinit(&c);
            var out = try emptyBuffer(&c, w * h * 4);
            defer out.deinit(&c);
            try kernels.highlights.apply(testing.allocator, testing.io, &mosaic, m, r);
            try run(&c, kernels.spirv.highlights, &.{ src, out }, kernels.highlights.Push.init(r, m, mosaic.cfa, w, h), w * h);
            const got = try downloadAs(&c, f32, out, w * h);
            defer testing.allocator.free(got);
            for (mosaic.samples, got) |want, have| try testing.expectApproxEqAbs(want, have, 1e-6);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "input colour: the device and the CPU agree" {
    var c = try openOrSkip();
    defer c.deinit();
    const input = try testPixels(testing.allocator, 5000);
    defer testing.allocator.free(input);
    const matrix: core.Mat3 = .{ .rows = .{
        .{ 1.7, -0.5, -0.2 },
        .{ -0.3, 1.4, -0.1 },
        .{ 0.05, -0.45, 1.4 },
    } };
    const k = matrix.kernel();
    var buffer = try deviceBuffer(&c, std.mem.sliceAsBytes(input));
    defer buffer.deinit(&c);
    try run(&c, kernels.spirv.input_color, &.{buffer}, kernels.input_color.Push.init(k, @intCast(input.len)), @intCast(input.len));
    const got = try downloadAs(&c, core.Pixel, buffer, input.len);
    defer testing.allocator.free(got);
    const want = try testing.allocator.dupe(core.Pixel, input);
    defer testing.allocator.free(want);
    for (want) |*p| p.* = k.apply(p.*);
    // Relative: the inputs run over thirty stops.
    for (want, got) |w, g| {
        const wa: [4]f32 = w;
        const ga: [4]f32 = g;
        for (wa, ga) |a, b| try testing.expectApproxEqRel(a, b, 2e-6);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

/// A mosaic of something like a photograph: smooth shading, a few edges, a fine pattern and
/// noise, as a camera behind a colour filter array would record it.
pub fn testMosaic(gpa: std.mem.Allocator, w: u32, h: u32, order: *const [4]u8, seed: u64) !kernels.Mosaic {
    return testMosaicOf(gpa, w, h, switch (order[0]) {
        'R' => if (order[1] == 'G') .bayer("RGGB") else unreachable,
        'G' => if (order[1] == 'R') .bayer("GRBG") else .bayer("GBRG"),
        else => .bayer("BGGR"),
    }, seed);
}

pub fn testMosaicOf(gpa: std.mem.Allocator, w: u32, h: u32, cfa: raw.SensorImage.Cfa, seed: u64) !kernels.Mosaic {
    const m: kernels.Mosaic = .{ .width = w, .height = h, .samples = try gpa.alloc(f32, @as(usize, w) * h), .cfa = cfa };
    var prng: std.Random.DefaultPrng = .init(seed);
    const rng = prng.random();
    for (0..h) |y| for (0..w) |x| {
        const fx: f32 = @floatFromInt(x);
        const fy: f32 = @floatFromInt(y);
        const shade = 0.3 + 0.4 * (fx / @as(f32, @floatFromInt(w))) + 0.2 * @sin(fy * 0.07);
        const edge: f32 = if (@mod(fx + fy * 0.5, 41) < 9) 0.25 else 0;
        const fine: f32 = if (@mod(fx, 6) < 3) 0.08 else -0.04;
        const color: f32 = switch (m.cfa.at(@intCast(x), @intCast(y))) {
            0 => 1.0,
            1 => 0.8,
            else => 0.55,
        };
        m.samples[y * w + x] = (shade + edge + fine) * color + (rng.float(f32) - 0.5) * 0.02;
    };
    return m;
}

/// The device's demosaic of `mosaic`: six passes in one recording over planes that never leave it.
fn gpuDemosaic(c: *Context, mosaic: kernels.Mosaic) ![]core.Pixel {
    const n = @as(usize, mosaic.width) * mosaic.height;
    var cfa = try deviceBuffer(c, std.mem.sliceAsBytes(mosaic.samples));
    defer cfa.deinit(c);
    // Low-pass, direction, vertical share, green, red, blue.
    var planes: [6]Buffer = undefined;
    var made: usize = 0;
    defer for (planes[0..made]) |*p| p.deinit(c);
    for (&planes) |*p| {
        p.* = try emptyBuffer(c, n * 4);
        made += 1;
    }
    var out = try emptyBuffer(c, n * @sizeOf(core.Pixel));
    defer out.deinit(c);
    var kernel = try Kernel.init(c, kernels.spirv.demosaic, .{ .buffers = 8, .push_bytes = @sizeOf(kernels.demosaic.Push) });
    defer kernel.deinit(c);
    try kernel.bind(c, 0, &.{ cfa, planes[0], planes[1], planes[2], planes[3], planes[4], planes[5], out });
    var r = try c.record();
    errdefer r.deinit();
    for (0..kernels.demosaic.Push.passes) |pass| {
        const push = kernels.demosaic.Push.init(mosaic, @intCast(pass));
        try r.dispatch(&kernel, 0, std.mem.asBytes(&push), .{ kernels.groupsFor(@intCast(n)), 1, 1 });
    }
    try r.submit();
    return downloadAs(c, core.Pixel, out, n);
}

/// How the device's picture differs from the CPU's: the largest difference, and how many
/// values differ by more than `loose`.
const Comparison = struct { worst: f32, beyond: usize, total: usize };

fn compare(a: []const core.Pixel, b: []const core.Pixel, loose: f32) Comparison {
    var r: Comparison = .{ .worst = 0, .beyond = 0, .total = a.len * 4 };
    for (a, b) |x, y| {
        const d: [4]f32 = @abs(x - y);
        for (d) |v| {
            r.worst = @max(r.worst, v);
            if (v > loose) r.beyond += 1;
        }
    }
    return r;
}

test "demosaic: the device and the CPU agree, for every pattern and size" {
    var c = try openOrSkip();
    defer c.deinit();
    const sizes = [_][2]u32{ .{ 37, 29 }, .{ 130, 71 }, .{ 2, 2 }, .{ 3, 17 }, .{ 200, 130 } };
    inline for (.{ "RGGB", "GRBG", "GBRG", "BGGR" }) |order| {
        for (sizes) |size| {
            var mosaic = try testMosaic(testing.allocator, size[0], size[1], order, size[0] * 31 + size[1]);
            defer mosaic.deinit(testing.allocator);
            var want = try kernels.demosaic.rcd(testing.allocator, testing.io, mosaic);
            defer want.deinit(testing.allocator);
            const got = try gpuDemosaic(&c, mosaic);
            defer testing.allocator.free(got);
            const r = compare(want.pixels, got, 1e-4);
            // Measured: at most 4.8e-7, a few ulps (the device fuses and divides its own way).
            try testing.expect(r.worst <= 2e-6);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "quantise: the device and the CPU give the same samples, turned every way" {
    var c = try openOrSkip();
    defer c.deinit();
    for ([_][2]u32{ .{ 7, 5 }, .{ 67, 41 }, .{ 1, 9 } }) |size| {
        var image = try core.Image.init(testing.allocator, size[0], size[1]);
        defer image.deinit(testing.allocator);
        var prng: std.Random.DefaultPrng = .init(size[0] * 977 + size[1]);
        const rng = prng.random();
        for (image.pixels) |*p| {
            // Mostly inside [0, 1], some outside, some exactly on a rounding boundary.
            p.* = .{ rng.float(f32) * 1.4 - 0.2, rng.float(f32), @as(f32, @floatFromInt(rng.uintLessThan(u32, 511))) / 510, 0.5 };
        }
        var buffer = try deviceBuffer(&c, std.mem.sliceAsBytes(image.pixels));
        defer buffer.deinit(&c);
        for (std.enums.values(core.Orientation)) |orientation| {
            for ([_]u32{ 8, 16 }) |bits| {
                for ([_]codec.Raster.Channels{ .rgb, .grey }) |channels| {
                    var want = try codec.Raster.quantize(testing.allocator, testing.io, image, if (bits == 8) .@"8" else .@"16", channels, orientation);
                    defer want.deinit(testing.allocator);
                    const push = kernels.quantize.Push.init(size[0], size[1], orientation, bits, @intCast(channels.count()));
                    var out = try emptyBuffer(&c, push.words() * 4);
                    defer out.deinit(&c);
                    try run(&c, kernels.spirv.quantize, &.{ buffer, out }, push, push.words());
                    const got = try downloadAs(&c, u8, out, push.bytes());
                    defer testing.allocator.free(got);
                    // Within one step, and rarely that: only samples on a rounding boundary can
                    // fall either side, the device fusing multiply and add where the CPU does not.
                    var off_by_one: usize = 0;
                    switch (want.samples) {
                        .@"8" => |w| for (w, got) |a, b| {
                            try testing.expect(@abs(@as(i32, a) - b) <= 1);
                            off_by_one += @intFromBool(a != b);
                        },
                        .@"16" => |w| for (w, 0..) |a, q| {
                            const b = std.mem.readInt(u16, got[q * 2 ..][0..2], .little);
                            try testing.expect(@abs(@as(i32, a) - b) <= 1);
                            off_by_one += @intFromBool(a != b);
                        },
                    }
                    try testing.expect(off_by_one * 200 <= want.width * want.height * channels.count());
                    try testing.expectEqual(want.width, orientation.size(size[0], size[1])[0]);
                }
            }
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "superpixels: the device and the CPU give the same bits, for every Bayer order" {
    var c = try openOrSkip();
    defer c.deinit();
    inline for (.{ "RGGB", "GRBG", "GBRG", "BGGR" }) |order| {
        for ([_][2]u32{ .{ 37, 29 }, .{ 2, 2 }, .{ 130, 71 } }) |size| {
            var mosaic = try testMosaic(testing.allocator, size[0], size[1], order, size[0] + size[1]);
            defer mosaic.deinit(testing.allocator);
            var want = try core.Image.init(testing.allocator, size[0] / 2, size[1] / 2);
            defer want.deinit(testing.allocator);
            try kernels.demosaic.superpixel(testing.io, mosaic, want);
            var src = try deviceBuffer(&c, std.mem.sliceAsBytes(mosaic.samples));
            defer src.deinit(&c);
            const n = want.width * want.height;
            var out = try emptyBuffer(&c, n * @sizeOf(core.Pixel));
            defer out.deinit(&c);
            try run(&c, kernels.spirv.superpixel, &.{ src, out }, kernels.demosaic.SuperpixelPush.init(mosaic), n);
            const got = try downloadAs(&c, core.Pixel, out, n);
            defer testing.allocator.free(got);
            // Sums of two values and a halving: exact on both.
            try testing.expectEqualSlices(core.Pixel, want.pixels, got);
        }
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "scale: the device and the CPU agree, at whole and odd ratios, on a part" {
    var c = try openOrSkip();
    defer c.deinit();
    // Light in [0, 1], as a base holds.
    const w = 61;
    const h = 37;
    var src_image = try core.Image.init(testing.allocator, w, h);
    defer src_image.deinit(testing.allocator);
    var prng: std.Random.DefaultPrng = .init(11);
    for (src_image.pixels) |*px| px.* = .{ prng.random().float(f32), prng.random().float(f32), prng.random().float(f32), 1 };
    var src = try deviceBuffer(&c, std.mem.sliceAsBytes(src_image.pixels));
    defer src.deinit(&c);
    for ([_]kernels.scale.Push{
        .{ .stride = w, .x = 0, .y = 0, .src_width = w, .src_height = h, .width = w, .height = h },
        .{ .stride = w, .x = 0, .y = 0, .src_width = 60, .src_height = 36, .width = 20, .height = 12 },
        .{ .stride = w, .x = 0, .y = 0, .src_width = w, .src_height = h, .width = 17, .height = 11 },
        .{ .stride = w, .x = 7, .y = 5, .src_width = 40, .src_height = 23, .width = 13, .height = 9 },
        .{ .stride = w, .x = 3, .y = 2, .src_width = 20, .src_height = 20, .width = 20, .height = 20 },
    }) |push| {
        var want = try kernels.scale.part(testing.allocator, testing.io, src_image, push);
        defer want.deinit(testing.allocator);
        var out = try emptyBuffer(&c, push.count() * @sizeOf(core.Pixel));
        defer out.deinit(&c);
        try run(&c, kernels.spirv.scale, &.{ src, out }, push, push.count());
        const got = try downloadAs(&c, core.Pixel, out, push.count());
        defer testing.allocator.free(got);
        const r = compare(want.pixels, got, 1e-5);
        try testing.expect(r.worst <= 2e-6);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "capture sharpening: every pass on the device agrees with the CPU, masked or not" {
    var c = try openOrSkip();
    defer c.deinit();
    const gpa = testing.allocator;
    const w = 97;
    const h = 61;
    const n = w * h;
    var image = try core.Image.init(gpa, w, h);
    defer image.deinit(gpa);
    var prng: std.Random.DefaultPrng = .init(0x5A4E);
    const rng = prng.random();
    // Edges, texture and noise over a wide range of light, a few black and negative pixels.
    for (image.pixels, 0..) |*p, i| {
        const x = i % w;
        const y = i / w;
        const base: f32 = if ((x / 7 + y / 5) % 2 == 0) 0.6 else 0.03;
        const v = base * (1 + 0.05 * (rng.float(f32) - 0.5)) * std.math.exp2(@as(f32, @floatFromInt(y)) / 12 - 2);
        p.* = .{ v * 0.7, v, v * 1.3, 1 };
        if (i % 251 == 0) p.* = .{ 0, 0, 0, 1 };
        if (i % 397 == 0) p.* = .{ -0.02, 0.01, -0.05, 1 };
    }
    const mask = try gpa.alloc(f32, n);
    defer gpa.free(mask);
    for (mask, 0..) |*m, i| m.* = @as(f32, @floatFromInt(i % w)) / w;
    for ([_]struct { s: kernels.sharpen.Settings, masked: bool, opacity: f32 }{
        .{ .s = .{}, .masked = false, .opacity = 1 },
        .{ .s = .{ .amount = 2, .radius = 1.5, .threshold = 0 }, .masked = true, .opacity = 0.7 },
        .{ .s = .{ .amount = 0.5, .radius = 0.35, .threshold = 4 }, .masked = false, .opacity = 0.5 },
    }) |case| {
        var sharpened = try core.Image.init(gpa, w, h);
        defer sharpened.deinit(gpa);
        @memcpy(sharpened.pixels, image.pixels);
        const want = sharpened.pixels;
        try kernels.sharpen.apply(gpa, testing.io, sharpened, case.s, if (case.masked) mask else null, case.opacity, 0.8, 1);
        var picture = try deviceBuffer(&c, std.mem.sliceAsBytes(image.pixels));
        defer picture.deinit(&c);
        var planes: [4]Buffer = undefined;
        for (&planes, 0..) |*b, made| b.* = emptyBuffer(&c, n * 4) catch |e| {
            for (planes[0..made]) |*q| q.deinit(&c);
            return e;
        };
        defer for (&planes) |*b| b.deinit(&c);
        var m = try deviceBuffer(&c, std.mem.sliceAsBytes(mask));
        defer m.deinit(&c);
        var kernel = try Kernel.init(&c, kernels.spirv.sharpen, .{ .buffers = 6, .push_bytes = @sizeOf(kernels.sharpen.Push) });
        defer kernel.deinit(&c);
        try kernel.bind(&c, 0, &.{ picture, planes[0], planes[1], planes[2], planes[3], m });
        const push = kernels.sharpen.Push.init(case.s, w, h, 1, 0.8, case.opacity, case.masked).?;
        var rec = try c.record();
        errdefer rec.deinit();
        for (kernels.sharpen.passes(push).slice()) |mode| {
            const q = push.with(mode);
            try rec.dispatch(&kernel, 0, std.mem.asBytes(&q), .{ kernels.groupsFor(n), 1, 1 });
        }
        try rec.submit();
        const got = try downloadAs(&c, core.Pixel, picture, n);
        defer gpa.free(got);
        // Relative: the light spans several stops.
        var worst: f32 = 0;
        for (want, got) |a, b| inline for (0..3) |ch| {
            worst = @max(worst, @abs(a[ch] - b[ch]) / @max(@abs(a[ch]), 1e-3));
        };
        try testing.expect(worst <= 1e-3);
        try testing.expect(maxDifference(want, image.pixels) > 1e-3);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "sharpening on the formed picture: every pass on the device agrees with the CPU, masked or not" {
    var c = try openOrSkip();
    defer c.deinit();
    const gpa = testing.allocator;
    const w = 101;
    const h = 67;
    const n = w * h;
    var image = try core.Image.init(gpa, w, h);
    defer image.deinit(gpa);
    var prng: std.Random.DefaultPrng = .init(0x5A4F);
    const rng = prng.random();
    // Edges and texture in encoded values, a few at black and white.
    for (image.pixels, 0..) |*p, i| {
        const x = i % w;
        const y = i / w;
        const base: f32 = if ((x / 7 + y / 5) % 2 == 0) 0.7 else 0.15;
        const v = base + 0.03 * (rng.float(f32) - 0.5);
        p.* = .{ v * 0.9, v, v * 0.8, 1 };
        if (i % 251 == 0) p.* = .{ 0, 0, 0, 1 };
        if (i % 397 == 0) p.* = .{ 1, 1, 1, 1 };
    }
    const mask = try gpa.alloc(f32, n);
    defer gpa.free(mask);
    for (mask, 0..) |*m, i| m.* = @as(f32, @floatFromInt(i % w)) / w;
    for ([_]struct { s: kernels.unsharp.Settings, masked: bool, opacity: f32 }{
        .{ .s = .{}, .masked = false, .opacity = 1 },
        .{ .s = .{ .amount = 3, .radius = 1.5, .edges = 0.4, .halo_light = 0, .halo_dark = 0.5, .medium = 1, .coarse = 0.5 }, .masked = true, .opacity = 0.7 },
        .{ .s = .{ .amount = 0.5, .radius = 0.4, .threshold = 0.02 }, .masked = false, .opacity = 0.5 },
    }) |case| {
        var sharpened = try core.Image.init(gpa, w, h);
        defer sharpened.deinit(gpa);
        @memcpy(sharpened.pixels, image.pixels);
        const want = sharpened.pixels;
        try kernels.unsharp.apply(gpa, testing.io, sharpened, case.s, if (case.masked) mask else null, case.opacity, 1);
        var picture = try deviceBuffer(&c, std.mem.sliceAsBytes(image.pixels));
        defer picture.deinit(&c);
        var planes: [5]Buffer = undefined;
        for (&planes, 0..) |*b, made| b.* = emptyBuffer(&c, n * 4) catch |e| {
            for (planes[0..made]) |*q| q.deinit(&c);
            return e;
        };
        defer for (&planes) |*b| b.deinit(&c);
        var m = try deviceBuffer(&c, std.mem.sliceAsBytes(mask));
        defer m.deinit(&c);
        var kernel = try Kernel.init(&c, kernels.spirv.unsharp, .{ .buffers = 7, .push_bytes = @sizeOf(kernels.unsharp.Push) });
        defer kernel.deinit(&c);
        try kernel.bind(&c, 0, &.{ picture, planes[0], planes[1], planes[2], planes[3], planes[4], m });
        const push = kernels.unsharp.Push.init(case.s, w, h, 1, case.opacity, case.masked).?;
        var rec = try c.record();
        errdefer rec.deinit();
        const passes = push.passes();
        for (passes.slice()) |step| {
            const q = push.with(step.mode, step.scale);
            try rec.dispatch(&kernel, 0, std.mem.asBytes(&q), .{ kernels.groupsFor(n), 1, 1 });
        }
        try rec.submit();
        const got = try downloadAs(&c, core.Pixel, picture, n);
        defer gpa.free(got);
        try testing.expect(maxDifference(want, got) <= 1e-4);
        try testing.expect(maxDifference(want, image.pixels) > 1e-3);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "denoise: every pass on the device agrees with the CPU, the half-size level included" {
    for ([_]raw.SensorImage.Cfa{ .bayer("GRBG"), .xtrans, raw.SensorImage.Cfa.xtrans.shifted(4, 1) }) |cfa| try denoiseAgrees(cfa);
}

fn denoiseAgrees(cfa: raw.SensorImage.Cfa) !void {
    var c = try openOrSkip();
    defer c.deinit();
    const gpa = testing.allocator;
    const w = 211;
    const h = 173;
    const n = w * h;
    const balance: kernels.Multipliers = .{ .rgb = .{ 2.1, 1, 1.6 } };
    const model: kernels.denoise.Model = .{ .a = 1e-3, .b = 1e-5 };
    // Patches of light over a ramp, with the model's noise: edges, flats, a few negative sites.
    const samples = try gpa.alloc(f32, n);
    defer gpa.free(samples);
    var prng: std.Random.DefaultPrng = .init(0xD3);
    const rng = prng.random();
    for (samples, 0..) |*v, i| {
        const x = i % w;
        const y = i / w;
        const light: f32 = (if ((x / 23 + y / 17) % 2 == 0) @as(f32, 0.4) else 0.05) + 0.001 * @as(f32, @floatFromInt(x));
        const col = cfa.at(@intCast(x), @intCast(y));
        const pre = light / balance.rgb[col];
        v.* = (pre + model.sigma(pre) * rng.floatNorm(f32)) * balance.rgb[col];
    }
    // At an odd place of the sensor: the half level's blocks start inside the first ones.
    const ox = 7;
    const oy = 5;
    var want: kernels.Mosaic = .{ .width = w, .height = h, .samples = try gpa.dupe(f32, samples), .cfa = cfa };
    defer want.deinit(gpa);
    try kernels.denoise.apply(gpa, testing.io, &want, ox, oy, model, balance, .{}, false);
    const push = kernels.denoise.Push.init(model, balance, cfa, .{}, w, h, ox, oy).?;
    const half = push.half().?;
    const fn_ = push.planeLen();
    const hn = half.planeLen();
    var mosaic = try deviceBuffer(&c, std.mem.sliceAsBytes(samples));
    defer mosaic.deinit(&c);
    var full: [4]Buffer = undefined;
    for (&full, 0..) |*b, made| b.* = emptyBuffer(&c, fn_ * 4) catch |e| {
        for (full[0..made]) |*q| q.deinit(&c);
        return e;
    };
    defer for (&full) |*b| b.deinit(&c);
    var small: [5]Buffer = undefined;
    for (&small, 0..) |*b, made| b.* = emptyBuffer(&c, hn * 4) catch |e| {
        for (small[0..made]) |*q| q.deinit(&c);
        return e;
    };
    defer for (&small) |*b| b.deinit(&c);
    const Planes = kernels.denoise.Planes;
    var kernel = try Kernel.init(&c, if (cfa.isBayer()) kernels.spirv.denoise else kernels.spirv.denoise_xtrans, .{ .buffers = 4, .push_bytes = @sizeOf(kernels.denoise.Push), .sets = std.enums.values(Planes).len });
    defer kernel.deinit(&c);
    try kernel.bind(&c, @backingInt(Planes.pack_full), &.{ mosaic, full[0], full[0], full[0] });
    try kernel.bind(&c, @backingInt(Planes.full), &.{ full[0], full[1], full[2], full[3] });
    try kernel.bind(&c, @backingInt(Planes.pack_half), &.{ mosaic, small[0], small[0], small[0] });
    try kernel.bind(&c, @backingInt(Planes.down), &.{ full[3], small[4], small[4], small[4] });
    try kernel.bind(&c, @backingInt(Planes.half), &.{ small[0], small[1], small[2], small[3] });
    try kernel.bind(&c, @backingInt(Planes.up), &.{ full[3], small[3], small[4], small[4] });
    try kernel.bind(&c, @backingInt(Planes.unpack), &.{ mosaic, full[0], full[3], full[3] });
    try kernel.bind(&c, @backingInt(Planes.unpack_half), &.{ mosaic, small[0], small[3], small[3] });
    var rec = try c.record();
    errdefer rec.deinit();
    for (kernels.denoise.steps(.full)) |st| {
        const q = (if (st.half) half else push).with(st.mode);
        try rec.dispatch(&kernel, @backingInt(st.planes), std.mem.asBytes(&q), .{ kernels.groupsFor(q.count), 1, 1 });
    }
    try rec.submit();
    const got = try downloadAs(&c, f32, mosaic, n);
    defer gpa.free(got);
    var worst: f32 = 0;
    for (want.samples, got) |x, y| worst = @max(worst, @abs(x - y));
    try testing.expect(worst <= 1e-4);
    var changed: f32 = 0;
    for (want.samples, samples) |x, y| changed = @max(changed, @abs(x - y));
    try testing.expect(changed > 1e-2);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "hot pixels: the device fixes the same sites as the CPU" {
    var c = try openOrSkip();
    defer c.deinit();
    const gpa = testing.allocator;
    const w = 157;
    const h = 91;
    const n = w * h;
    // Noise over a ramp, with lone spikes, a spread point of light and a border to mirror.
    const samples = try gpa.alloc(f32, n);
    defer gpa.free(samples);
    var prng: std.Random.DefaultPrng = .init(0x407);
    const rng = prng.random();
    for (samples, 0..) |*v, i| v.* = 0.05 + 0.002 * @as(f32, @floatFromInt(i % w)) + 0.01 * rng.floatNorm(f32);
    for (0..60) |k| samples[(k * 7919) % n] = 0.9;
    samples[0] = 0.8;
    for ([_]raw.SensorImage.Cfa{ .bayer("GRBG"), .xtrans }) |cfa| {
        var want: kernels.Mosaic = .{ .width = w, .height = h, .samples = try gpa.dupe(f32, samples), .cfa = cfa };
        defer want.deinit(gpa);
        const fixed = try kernels.hot_pixels.apply(gpa, testing.io, &want, .{});
        try testing.expect(fixed >= 50);
        const push = kernels.hot_pixels.Push.init(.{}, cfa, w, h).?;
        var in = try deviceBuffer(&c, std.mem.sliceAsBytes(samples));
        defer in.deinit(&c);
        var out = try emptyBuffer(&c, n * 4);
        defer out.deinit(&c);
        var kernel = try Kernel.init(&c, kernels.spirv.hot_pixels, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.hot_pixels.Push) });
        defer kernel.deinit(&c);
        try kernel.bind(&c, 0, &.{ in, out });
        var rec = try c.record();
        errdefer rec.deinit();
        try rec.dispatch(&kernel, 0, std.mem.asBytes(&push), .{ kernels.groupsFor(push.count), 1, 1 });
        try rec.submit();
        const got = try downloadAs(&c, f32, out, n);
        defer gpa.free(got);
        for (want.samples, got) |x, y| try testing.expectApproxEqAbs(x, y, 1e-6);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "false colours: the device takes out the same dots as the CPU, at the edges too" {
    var c = try openOrSkip();
    defer c.deinit();
    const gpa = testing.allocator;
    const w = 131;
    const h = 67;
    const n = w * h;
    // Colour regions with noise and lone coloured dots, some at the border.
    var img = try core.Image.init(gpa, w, h);
    defer img.deinit(gpa);
    var prng: std.Random.DefaultPrng = .init(0xFC);
    const rng = prng.random();
    for (img.pixels, 0..) |*p, i| {
        const g = 0.2 + 0.001 * @as(f32, @floatFromInt(i % w)) + 0.01 * rng.floatNorm(f32);
        p.* = if (i % w < 60) .{ 1.5 * g, g, 0.7 * g, 1 } else .{ g + 0.02 * rng.floatNorm(f32), g, g + 0.02 * rng.floatNorm(f32), 1 };
    }
    for (0..40) |k| img.pixels[(k * 7919) % n] = .{ 0.9, 0.3, 0.05, 1 };
    img.pixels[0] = .{ 0.05, 0.3, 0.9, 1 };
    const original = try gpa.dupe(core.Pixel, img.pixels);
    defer gpa.free(original);
    try kernels.false_colour.apply(gpa, testing.io, img, .high);
    const push = kernels.false_colour.Push.init(.high, w, h).?;
    var pic = try deviceBuffer(&c, std.mem.sliceAsBytes(original));
    defer pic.deinit(&c);
    var a = try emptyBuffer(&c, n * 4);
    defer a.deinit(&c);
    var b = try emptyBuffer(&c, n * 4);
    defer b.deinit(&c);
    var kernel = try Kernel.init(&c, kernels.spirv.false_colour, .{ .buffers = 3, .push_bytes = @sizeOf(kernels.false_colour.Push) });
    defer kernel.deinit(&c);
    try kernel.bind(&c, 0, &.{ pic, a, b });
    var rec = try c.record();
    errdefer rec.deinit();
    for (0..kernels.false_colour.Level.high.passes()) |_| for ([_]kernels.false_colour.Mode{ .differences, .medians }) |mode| {
        const p = push.with(mode);
        try rec.dispatch(&kernel, 0, std.mem.asBytes(&p), .{ kernels.groupsFor(push.count), 1, 1 });
    };
    try rec.submit();
    const got = try downloadAs(&c, core.Pixel, pic, n);
    defer gpa.free(got);
    for (img.pixels, got) |x, y| inline for (0..4) |ch| try testing.expectApproxEqAbs(x[ch], y[ch], 1e-6);
    var changed: f32 = 0;
    for (img.pixels, original) |x, y| changed = @max(changed, @abs(x[0] - y[0]));
    try testing.expect(changed > 0.1);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "chromatic aberration: the device shifts red and blue as the CPU does, at the edges too" {
    for ([_]raw.SensorImage.Cfa{ .bayer("GRBG"), .xtrans, raw.SensorImage.Cfa.xtrans.shifted(5, 2) }) |cfa| try shiftAgrees(cfa);
}

fn shiftAgrees(cfa: raw.SensorImage.Cfa) !void {
    var c = try openOrSkip();
    defer c.deinit();
    const gpa = testing.allocator;
    const w = 133;
    const h = 71;
    const n = w * h;
    var prng: std.Random.DefaultPrng = .init(0xCA);
    const rng = prng.random();
    const original = try gpa.alloc(f32, n);
    defer gpa.free(original);
    for (original, 0..) |*v, i| {
        const x: f32 = @floatFromInt(i % w);
        const y: f32 = @floatFromInt(i / w);
        v.* = 0.4 + 0.2 * @sin(0.3 * x + 0.2 * y) + 0.02 * rng.floatNorm(f32);
    }
    var model: kernels.chromatic.Model = .{ .cx = 900, .cy = 600, .inv_norm = 1.0 / 1000.0 };
    model.red = .{ .tx = 0.3, .a = 2.5, .b = -1 };
    model.blue = .{ .ty = -0.2, .a = -1.5, .c = 0.8 };
    const samples = try gpa.dupe(f32, original);
    var want: kernels.Mosaic = .{ .width = w, .height = h, .samples = samples, .cfa = cfa };
    defer want.deinit(gpa);
    // At an offset in the sensor, as a view far from the centre is.
    try kernels.chromatic.apply(gpa, testing.io, &want, model, 1500, 40);
    const push = kernels.chromatic.Push.init(model, cfa, w, h, 1500, 40).?;
    var in = try deviceBuffer(&c, std.mem.sliceAsBytes(original));
    defer in.deinit(&c);
    var g = try emptyBuffer(&c, n * 4);
    defer g.deinit(&c);
    var out = try emptyBuffer(&c, n * 4);
    defer out.deinit(&c);
    var kernel = try Kernel.init(&c, kernels.spirv.chromatic, .{ .buffers = 3, .push_bytes = @sizeOf(kernels.chromatic.Push) });
    defer kernel.deinit(&c);
    try kernel.bind(&c, 0, &.{ in, g, out });
    var rec = try c.record();
    errdefer rec.deinit();
    for ([_]kernels.chromatic.Mode{ .green, .shift }) |mode| {
        const p = push.with(mode);
        try rec.dispatch(&kernel, 0, std.mem.asBytes(&p), .{ kernels.groupsFor(push.count), 1, 1 });
    }
    try rec.submit();
    const got = try downloadAs(&c, f32, out, n);
    defer gpa.free(got);
    for (want.samples, got) |x, y| try testing.expectApproxEqAbs(x, y, 1e-5);
    var changed: f32 = 0;
    for (want.samples, original) |x, y| changed = @max(changed, @abs(x - y));
    try testing.expect(changed > 0.05);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "purple fringes: the device greys the same rims as the CPU, at the edges too" {
    var c = try openOrSkip();
    defer c.deinit();
    const gpa = testing.allocator;
    const w = 97;
    const h = 53;
    const n = w * h;
    var img = try core.Image.init(gpa, w, h);
    defer img.deinit(gpa);
    var prng: std.Random.DefaultPrng = .init(0xF1);
    const rng = prng.random();
    // Bright light crossed by dark branches with purple rims, some at the border.
    for (img.pixels, 0..) |*p, i| {
        const x = i % w;
        const y = i / w;
        const dark = (x + 2 * y) % 23 < 3 or x == 0;
        const rim = (x + 2 * y) % 23 == 3 or x == 1;
        const l = 0.8 + 0.05 * rng.float(f32);
        p.* = if (dark) .{ 0.02, 0.02, 0.02, 1 } else if (rim) .{ 0.25, 0.08 + 0.05 * rng.float(f32), 0.35, 1 } else .{ l, l, l, 1 };
    }
    const original = try gpa.dupe(core.Pixel, img.pixels);
    defer gpa.free(original);
    for ([_]bool{ false, true }) |half| {
        @memcpy(img.pixels, original);
        try kernels.fringe.apply(gpa, testing.io, img, .high, half);
        const push = kernels.fringe.Push.init(.high, w, h, half).?;
        var pic = try deviceBuffer(&c, std.mem.sliceAsBytes(original));
        defer pic.deinit(&c);
        var l = try emptyBuffer(&c, n * 4);
        defer l.deinit(&c);
        var kernel = try Kernel.init(&c, kernels.spirv.fringe, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.fringe.Push) });
        defer kernel.deinit(&c);
        try kernel.bind(&c, 0, &.{ pic, l });
        var rec = try c.record();
        errdefer rec.deinit();
        for ([_]kernels.fringe.Mode{ .luminance, .fix }) |mode| {
            const p = push.with(mode);
            try rec.dispatch(&kernel, 0, std.mem.asBytes(&p), .{ kernels.groupsFor(push.count), 1, 1 });
        }
        try rec.submit();
        const got = try downloadAs(&c, core.Pixel, pic, n);
        defer gpa.free(got);
        for (img.pixels, got) |x, y| inline for (0..4) |ch| try testing.expectApproxEqAbs(x[ch], y[ch], 1e-4);
        var changed: f32 = 0;
        for (img.pixels, original) |x, y| changed = @max(changed, @abs(x[2] - y[2]));
        try testing.expect(changed > 0.1);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "test pattern: the device and the CPU make the same bits, at an offset in long rows" {
    var c = try openOrSkip();
    defer c.deinit();
    const gpa = testing.allocator;
    const p: kernels.pattern.Push = .{ .width = 301, .height = 77, .offset = 3 * 320 + 5, .stride = 320, .frame = 41 };
    const words = p.offset + p.stride * p.height;
    var buffer = try Buffer.init(&c, words * 4, .{ .storage_buffer = true, .transfer_dst = true }, .readback);
    defer buffer.deinit(&c);
    var r = try c.record();
    errdefer r.deinit();
    try r.fill(buffer, 0, buffer.size, 0x12345678);
    var kernel = try Kernel.init(&c, kernels.spirv.pattern, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.pattern.Push) });
    defer kernel.deinit(&c);
    try kernel.bind(&c, 0, &.{buffer});
    try r.dispatch(&kernel, 0, std.mem.asBytes(&p), .{ (p.width * p.height + 63) / 64, 1, 1 });
    try r.submit();

    const want = try gpa.alloc(u32, words);
    defer gpa.free(want);
    @memset(want, 0x12345678);
    kernels.pattern.fill(want, p);
    try testing.expectEqualSlices(u32, want, buffer.items(u32)[0..words]);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "window corners: the device and the CPU make the same bits, at an offset in long rows" {
    var c = try openOrSkip();
    defer c.deinit();
    const gpa = testing.allocator;
    for ([_]u32{ 1, 4, 12, 64 }) |radius| {
        const p: kernels.window.Push = .{ .offset = 5 * 333 + 7, .stride = 333, .width = 301, .height = 157, .radius = radius };
        const words = p.offset + p.stride * p.height;
        const content = try gpa.alloc(u32, words);
        defer gpa.free(content);
        const shadow = try gpa.alloc(u32, words);
        defer gpa.free(shadow);
        var prng: std.Random.DefaultPrng = .init(radius);
        for (content) |*v| v.* = prng.random().int(u32) | 0xff000000;
        for (shadow) |*v| v.* = @as(u32, prng.random().int(u8)) << 24;
        var out = try Buffer.init(&c, words * 4, .{ .storage_buffer = true }, .readback);
        defer out.deinit(&c);
        var under = try Buffer.init(&c, words * 4, .{ .storage_buffer = true }, .host);
        defer under.deinit(&c);
        @memcpy(out.items(u32)[0..words], content);
        @memcpy(under.items(u32)[0..words], shadow);
        var kernel = try Kernel.init(&c, kernels.spirv.window, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.window.Push) });
        defer kernel.deinit(&c);
        try kernel.bind(&c, 0, &.{ out, under });
        var r = try c.record();
        errdefer r.deinit();
        try r.dispatch(&kernel, 0, std.mem.asBytes(&p), .{ kernels.groupsFor(kernels.window.count(radius)), 1, 1 });
        try r.submit();
        kernels.window.round(content, shadow, p);
        try testing.expectEqualSlices(u32, content, out.items(u32)[0..words]);
    }
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "the device cube: the device and the CPU agree" {
    var c = try openOrSkip();
    defer c.deinit();
    // A CMYK device of a 3-point grid whose inks bend with the colour.
    var data: [27 * 4]f32 = undefined;
    for (&data, 0..) |*v, i| v.* = @as(f32, @floatFromInt((i * 37 + i / 4 * 11) % 23)) / 22;
    const stages = [_]core.lut.Stage{.{ .clut = .{ .inputs = 3, .outputs = 4, .grid = .{ 3, 3, 3, 0 }, .data = &data } }};
    const device: core.lut.Output = .{ .channels = 4, .to_device = .{ .inputs = 3, .outputs = 4, .stages = &stages }, .to_pcs = .lab, .perceptual_v4 = true };
    const table = try testing.allocator.create(kernels.cube.Table);
    defer testing.allocator.destroy(table);
    try kernels.cube.build(testing.io, &device, table);
    const input = try testPixels(testing.allocator, 20000);
    defer testing.allocator.free(input);
    for (input) |*p| p.* = core.simd.clamp(p.*, 0, 1.2);

    const bytes = std.mem.sliceAsBytes(input);
    var buffer = try Buffer.init(&c, bytes.len, .{ .storage_buffer = true }, .device);
    defer buffer.deinit(&c);
    try c.upload(buffer, 0, bytes);
    var t = try Buffer.init(&c, @sizeOf(kernels.cube.Table), .{ .storage_buffer = true }, .host);
    defer t.deinit(&c);
    @memcpy(t.items(core.Pixel)[0..table.len], table);
    var kernel = try Kernel.init(&c, kernels.spirv.cube, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.cube.Push) });
    defer kernel.deinit(&c);
    try kernel.bind(&c, 0, &.{ buffer, t });
    const push: kernels.cube.Push = .{ .count = @intCast(input.len) };
    try kernel.dispatch(&c, std.mem.asBytes(&push), .{ @intCast((input.len + 63) / 64), 1, 1 });
    const got = try testing.allocator.alloc(core.Pixel, input.len);
    defer testing.allocator.free(got);
    try c.download(buffer, 0, std.mem.sliceAsBytes(got));

    var image = try core.Image.init(testing.allocator, @intCast(input.len), 1);
    defer image.deinit(testing.allocator);
    @memcpy(image.pixels, input);
    try kernels.cube.applyImage(testing.io, image, table);
    try testing.expect(maxDifference(got, image.pixels) <= 1e-5);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}
