//! The whole chain on one decoded Bayer image, on the CPU: normalise, white balance, demosaic,
//! camera colour to linear Rec.2020 (with the exposure change folded into the matrix), AgX to
//! sRGB. What `bayerz render` runs; each stage is the kernel of its own file, so this is only
//! the order and the choices that link them.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const prepare = @import("prepare.zig");
const demosaic = @import("demosaic.zig");
const input_color = @import("input_color.zig");
const agx = @import("agx.zig");

pub const Options = struct {
    /// Exposure change in stops, before tone mapping.
    ev: f32 = 0,
};

pub const Error = prepare.Error || demosaic.Error || input_color.Error;

/// `image` (the camera's picture: its `crop`) developed to sRGB-encoded values in [0, 1], in a
/// new image the caller frees. Fails on linear raw and on patterns that are not Bayer
/// (`NotMosaic`, `NotBayer`), and on a file with no colour matrix (`NoCalibration`).
pub fn develop(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, options: Options) Error!core.Image {
    const cfa = image.cfa orelse return error.NotMosaic;
    if (!cfa.isBayer()) return error.NotBayer;
    // The colour first: it is cheap, and a file that cannot be developed says so before the
    // heavy stages run.
    const input = try input_color.derive(image.color, .rec2020, .cat16);

    var mosaic = try prepare.normalize(gpa, io, image, image.crop);
    defer mosaic.deinit(gpa);
    try input.multipliers.apply(io, &mosaic);
    var rgb = try demosaic.rcd(gpa, io, mosaic);
    errdefer rgb.deinit(gpa);
    try input_color.apply(io, rgb, input.withExposure(options.ev).kernel());
    try agx.apply(io, rgb);
    return rgb;
}

const testing = std.testing;

/// A flat grey patch as a camera with an identity colour matrix would record it under D65:
/// the sites of each colour hold the neutral's component times `level`.
fn greyPatch(gpa: std.mem.Allocator, level: f32) !raw.SensorImage {
    const n = 32;
    const neutral = [3]f64{ 0.9505, 1.0, 1.089 };
    const pixels = try gpa.alloc(u16, n * n);
    const cfa: raw.SensorImage.Cfa = .bayer("RGGB");
    for (0..n) |y| for (0..n) |x| {
        const c = cfa.at(@intCast(x), @intCast(y)); // 0 red, 1 green, 2 blue
        pixels[y * n + x] = @intFromFloat(@round(neutral[c] * level));
    };
    return .{
        .width = n,
        .height = n,
        .pixels = pixels,
        .cfa = cfa,
        .white = .{ 4095, 4095, 4095, 4095 },
        .active_area = .sized(n, n),
        .crop = .{ .x = 4, .y = 4, .width = 24, .height = 24 },
        .color = .{
            .calibrations = .{ .{ .illuminant = .d65, .color_matrix = .{ 1, 0, 0, 0, 1, 0, 0, 0, 1 } }, null },
            .source = .file,
            .as_shot_neutral = neutral,
        },
    };
}

test "a grey patch comes out grey, in range, brighter with the light and with +EV" {
    var dim = try greyPatch(testing.allocator, 600);
    defer dim.deinit(testing.allocator);
    var bright = try greyPatch(testing.allocator, 1800);
    defer bright.deinit(testing.allocator);

    var a = try develop(testing.allocator, testing.io, dim, .{});
    defer a.deinit(testing.allocator);
    var b = try develop(testing.allocator, testing.io, bright, .{});
    defer b.deinit(testing.allocator);
    var c = try develop(testing.allocator, testing.io, dim, .{ .ev = 1 });
    defer c.deinit(testing.allocator);

    // The crop is the picture.
    try testing.expectEqual(@as(u32, 24), a.width);
    try testing.expectEqual(@as(u32, 24), a.height);
    const centre = 12 * 24 + 12;
    const pa: [4]f32 = a.pixels[centre];
    const pb: [4]f32 = b.pixels[centre];
    const pc: [4]f32 = c.pixels[centre];
    inline for (.{ pa, pb, pc }) |p| {
        for (p[0..3]) |v| try testing.expect(v >= 0 and v <= 1);
        try testing.expectApproxEqAbs(p[0], p[1], 0.01);
        try testing.expectApproxEqAbs(p[1], p[2], 0.01);
    }
    try testing.expect(pb[1] > pa[1]);
    try testing.expect(pc[1] > pa[1]);
}

test "files that cannot be developed say why" {
    var img = try greyPatch(testing.allocator, 600);
    defer img.deinit(testing.allocator);
    var no_matrix = img;
    no_matrix.color = .{};
    try testing.expectError(error.NoCalibration, develop(testing.allocator, testing.io, no_matrix, .{}));
    var linear = img;
    linear.cfa = null;
    try testing.expectError(error.NotMosaic, develop(testing.allocator, testing.io, linear, .{}));
    var odd = img;
    odd.cfa = .bayer("RGBG");
    try testing.expectError(error.NotBayer, develop(testing.allocator, testing.io, odd, .{}));
}

test "failing allocations end cleanly" {
    const Run = struct {
        fn run(gpa: std.mem.Allocator) !void {
            var img = try greyPatch(gpa, 600);
            defer img.deinit(gpa);
            var out = try develop(gpa, testing.io, img, .{});
            out.deinit(gpa);
        }
    };
    try testing.checkAllAllocationFailures(testing.allocator, Run.run, .{});
}
