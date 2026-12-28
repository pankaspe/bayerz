//! The whole chain on one decoded image, on the CPU: normalise, white balance, hot
//! pixels, highlight reconstruction, denoise, demosaic (linear raw, which has no mosaic, goes
//! through `linear` instead of these),
//! camera colour to linear Rec.2020 (with the exposure change folded into the matrix), the named
//! masks, the stages an edit adds (masked white balance, capture sharpening, exposures), AgX
//! to sRGB. What `bayerz render` runs;
//! each stage is the kernel of its own file, so this is only the order and the choices that link
//! them.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const prepare = @import("prepare.zig");
const demosaic = @import("demosaic.zig");
const xtrans = @import("xtrans.zig");
const linear = @import("linear.zig");
const input_color = @import("input_color.zig");
const agx = @import("agx.zig");
const output_space = @import("output.zig");
const cube = @import("cube.zig");
const scale = @import("scale.zig");
const exposure = @import("exposure.zig");
const mask = @import("mask.zig");
const highlights = @import("highlights.zig");
const white_point = @import("white_point.zig");
const sharpen = @import("sharpen.zig");
const denoise = @import("denoise.zig");
const hot_pixels = @import("hot_pixels.zig");
const unsharp = @import("unsharp.zig");
const white_balance = @import("white_balance.zig");
const capture_blur = @import("capture_blur.zig");
const colour_equalizer = @import("colour_equalizer.zig");
const colour_grading = @import("colour_grading.zig");
const black_white = @import("black_white.zig");
const local_contrast = @import("local_contrast.zig");
const graduated = @import("graduated.zig");
const vignette = @import("vignette.zig");
const false_colour = @import("false_colour.zig");
const chromatic = @import("chromatic.zig");
const fringe = @import("fringe.zig");
const lens = @import("lens.zig");
const crop_kernel = @import("crop.zig");
const retouch = @import("retouch.zig");

pub const Options = struct {
    /// The part of the picture kept: what a view of all of it shows (`framedView`), and what a
    /// vignette's oval and AgX's range are read on. Masks' shapes stay on the whole picture.
    crop: crop_kernel.Crop = .{},
    /// The hot sites of the sensor fixed (in the base: the first half of the chain); null: left
    /// as they are.
    hot_pixels: ?hot_pixels.Settings = .{},
    /// What becomes of the clipped highlights (in the base too); null: nothing, they keep the
    /// colour the white balance gives them.
    highlights: ?highlights.Method = .reconstruct,
    /// The lens's lateral chromatic aberration read from the photo and taken out (in the base
    /// too).
    lateral_ca: bool = true,
    /// The sensor's noise taken out of the mosaic (in the base too); null: left as it is.
    denoise: ?denoise.Settings = null,
    /// The demosaic's false colours taken out (in the base too; superpixels have none).
    false_colour: false_colour.Level = .low,
    /// The purple fringes near strong edges taken out (in the base too).
    fringe: fringe.Level = .low,
    /// The lens's distortion and falloff the camera recorded, undone (in the base too).
    lens: lens.Use = .{},
    /// Spots covered, in order, before the lens is corrected (in the base too).
    retouch: []const retouch.Spot = &.{},
    /// Then more denoising, each through a mask (in the base too): `Making.masked`.
    denoised: []const MaskedDenoise = &.{},
    /// The named masks theirs use (`Making.named`).
    raw_named: []const mask.Mask = &.{},
    /// The light the picture is balanced for, folded into the input colour matrix.
    white: white_point.White = .as_shot,
    /// How fully its colours are adapted to the working white, 0 to 1.
    adaptation: f32 = 1,
    /// The picture's own exposure in stops; null: the camera's own (its baseline exposure).
    exposure: ?f32 = null,
    /// Exposure change in stops beyond it; both are folded into the input colour matrix.
    ev: f32 = 0,
    /// Masks evaluated once, on the picture after input colour read as it was before `ev`:
    /// the same zone for every stage that uses them (they use no other named mask).
    named: []const mask.Mask = &.{},
    /// What runs after input colour, in order: white balance stages, then capture sharpening,
    /// then exposures, then graduated filters, vignettes, local contrast, colour equalizers and gradings
    /// (the masks of the first two read the picture before `ev`).
    stages: []const Stage = &.{},
    /// AgX's look: contrast and saturation on the formed picture.
    look: agx.Look = .{},
    /// The output space the formed picture is encoded for (`output.build`); null: sRGB.
    target: ?*const output_space.Table = null,
    /// What runs on the formed picture, after AgX, in order: sharpening. Their masks read the
    /// scene as the stages leave it.
    post: []const Post = &.{},
    /// Sharpening for the output, last, in the result's own pixels (not scaled with the view):
    /// for a picture made smaller, sharpening at its final size.
    output: ?unsharp.Settings = null,
    /// A device of lookup tables (CMYK, or RGB) the picture is turned into at the very end,
    /// from `target` (then Rec. 2020's table): `cube.build`.
    device: ?*const cube.Table = null,
    /// The last stage's mask shown over the picture (the last post stage's when there are
    /// any, which then do not run): the picture a dim grey, the mask yellow over it
    /// (`mask.overlay`).
    show_mask: bool = false,

    /// The stops folded into `image`'s input colour matrix: the picture's own, then `ev`.
    pub fn inputEv(o: Options, image: raw.SensorImage) f64 {
        return (if (o.exposure) |e| e else image.color.baseline_exposure) + o.ev;
    }

    /// The stops folded beyond the camera's own. Masks read the picture without them: with the
    /// camera's exposure in it, as it is shown unedited.
    pub fn change(o: Options, image: raw.SensorImage) f32 {
        return @floatCast(o.inputEv(image) - image.color.baseline_exposure);
    }

    /// What the light is scaled by for the named masks and those read before the exposure: the
    /// stops beyond the camera's undone. A denoise's mask (a `raw` stage, shown) reads the
    /// picture's own exposure, as the masked denoising does: nothing undone.
    pub fn prescale(o: Options, image: raw.SensorImage) f32 {
        for (o.stages) |s| if (s == .raw) return 1;
        return 1 / exposure.gain(o.change(image));
    }

    /// Whether a stage needs a mask evaluated.
    fn masked(o: Options) bool {
        for (o.stages) |s| switch (s) {
            inline else => |e| if (e.mask != null) return true,
        };
        for (o.post) |p| if (p.mask != null) return true;
        return false;
    }

    /// Whether the mask shown is a post stage's.
    pub fn showsPost(o: Options) bool {
        return o.show_mask and o.post.len != 0;
    }

    /// Whether capture sharpening reads its radius from the photo.
    pub fn readsBlur(o: Options) bool {
        for (o.stages) |s| switch (s) {
            .sharpen => |sh| if (sh.auto) return true,
            else => {},
        };
        return false;
    }

    /// What the base is made with. The balance is in only when a mask there reads it.
    pub fn making(o: Options) Making {
        var m: Making = .{ .hot_pixels = o.hot_pixels, .highlights = o.highlights, .lateral_ca = o.lateral_ca, .denoise = o.denoise, .false_colour = o.false_colour, .fringe = o.fringe, .lens = o.lens, .retouch = o.retouch };
        if (o.denoised.len != 0) {
            m.masked = o.denoised;
            m.named = o.raw_named;
            m.white = o.white;
            m.adaptation = o.adaptation;
            m.exposure = o.exposure;
        }
        return m;
    }

    /// The scene `white` and `adaptation` stand for in `image`.
    pub fn scene(o: Options, gpa: std.mem.Allocator, image: raw.SensorImage) std.mem.Allocator.Error!input_color.Scene {
        return sceneOf(gpa, image, o.white, o.adaptation);
    }
};

fn sceneOf(gpa: std.mem.Allocator, image: raw.SensorImage, white: white_point.White, adaptation: f32) std.mem.Allocator.Error!input_color.Scene {
    // A monochrome sensor saw no colour of the light: balancing would only tint its greys.
    if (image.isGrey()) return .{};
    return .{ .light = try white_point.light(gpa, image, white), .degree = std.math.clamp(adaptation, 0, 1) };
}

/// The input colour of `image` balanced as `options` say, without the exposure.
pub fn inputOf(gpa: std.mem.Allocator, image: raw.SensorImage, options: Options) (input_color.Error || std.mem.Allocator.Error)!input_color.Input {
    return input_color.deriveFor(image.color, .rec2020, .cat16, try options.scene(gpa, image));
}

/// The matrix that takes a picture balanced by `primary` (its input matrix) to one balanced
/// for `white` at `adaptation`: what a white balance stage applies, in the working space.
pub fn rebalance(gpa: std.mem.Allocator, image: raw.SensorImage, primary: core.Mat3, white: white_point.White, adaptation: f32) (input_color.Error || std.mem.Allocator.Error)!core.Mat3 {
    const other = try input_color.deriveFor(image.color, .rec2020, .cat16, try sceneOf(gpa, image, white, adaptation));
    const back = primary.inverse() orelse return error.Singular;
    const m = other.matrix.mul(back);
    if (!m.isFinite()) return error.Singular;
    return m;
}

/// What the first half of the chain (the base) is made with.
pub const Making = struct {
    hot_pixels: ?hot_pixels.Settings = .{},
    highlights: ?highlights.Method = .reconstruct,
    lateral_ca: bool = true,
    denoise: ?denoise.Settings = null,
    false_colour: false_colour.Level = .low,
    fringe: fringe.Level = .low,
    lens: lens.Use = .{},
    /// Spots covered, in order, after the demosaic and before the lens.
    retouch: []const retouch.Spot = &.{},
    /// Denoising through masks, in order, after `denoise`: each reads the mosaic as it was
    /// before any denoise and moves the result towards its own by its mask.
    masked: []const MaskedDenoise = &.{},
    /// The named masks their masks use.
    named: []const mask.Mask = &.{},
    /// The balance and exposure their masks read the picture with (null: the camera's own).
    white: white_point.White = .as_shot,
    adaptation: f32 = 1,
    exposure: ?f32 = null,

    /// What a cache of bases is keyed by: the same for the same making, holding no pointers.
    pub const Key = struct {
        hot_pixels: ?hot_pixels.Settings,
        highlights: ?highlights.Method,
        lateral_ca: bool,
        denoise: ?denoise.Settings,
        false_colour: false_colour.Level,
        fringe: fringe.Level,
        lens: lens.Use,
        /// A hash of the rest (0 without masked denoising and spots).
        rest: u64,

        pub fn eql(a: Key, b: Key) bool {
            return std.meta.eql(a, b);
        }
    };

    pub fn key(m: Making) Key {
        var rest: u64 = 0;
        if (m.masked.len != 0) {
            var h: std.hash.Wyhash = .init(0);
            digest(&h, m.masked);
            digest(&h, m.named);
            digest(&h, m.white);
            digest(&h, m.adaptation);
            digest(&h, m.exposure);
            rest = h.final();
        }
        if (m.retouch.len != 0) {
            var h: std.hash.Wyhash = .init(rest);
            digest(&h, m.retouch);
            rest = h.final();
        }
        return .{ .hot_pixels = m.hot_pixels, .highlights = m.highlights, .lateral_ca = m.lateral_ca, .denoise = m.denoise, .false_colour = m.false_colour, .fringe = m.fringe, .lens = m.lens, .rest = rest };
    }
};

/// Feeds `v` to `h`, through slices, optionals and unions; floats by their bits.
fn digest(h: *std.hash.Wyhash, v: anytype) void {
    const T = @TypeOf(v);
    switch (@typeInfo(T)) {
        .float => h.update(std.mem.asBytes(&v)),
        .int => h.update(std.mem.asBytes(&v)),
        .void => {},
        .bool => h.update(&.{@intFromBool(v)}),
        .@"enum" => digest(h, @backingInt(v)),
        .optional => if (v) |x| {
            h.update(&.{1});
            digest(h, x);
        } else h.update(&.{0}),
        .array => for (v) |x| digest(h, x),
        .vector => |info| inline for (0..info.len) |k| digest(h, v[k]),
        .pointer => |info| {
            comptime std.debug.assert(info.size == .slice);
            digest(h, @as(u64, v.len));
            for (v) |x| digest(h, x);
        },
        .@"struct" => |info| inline for (info.field_names) |name| digest(h, @field(v, name)),
        .@"union" => switch (v) {
            inline else => |x, tag| {
                digest(h, tag);
                digest(h, x);
            },
        },
        else => @compileError("cannot digest " ++ @typeName(T)),
    }
}

/// A denoise through a mask (null: everywhere) at an opacity, on the mosaic.
pub const MaskedDenoise = struct {
    settings: denoise.Settings = .{},
    mask: ?mask.Mask = null,
    opacity: f32 = 1,
};

/// The input colour the masks of the masked denoising read the picture with: balanced and
/// exposed as `made` says (the picture's own exposure, not the stops added after it).
pub fn rawInput(gpa: std.mem.Allocator, image: raw.SensorImage, made: Making) (input_color.Error || std.mem.Allocator.Error)!core.Mat3.Kernel {
    const input = try input_color.deriveFor(image.color, .rec2020, .cat16, try sceneOf(gpa, image, made.white, made.adaptation));
    return input.withExposure(made.exposure orelse image.color.baseline_exposure).kernel();
}

/// Where the superpixels of the mosaic of `developed` (the picture's half, rounded down) lie:
/// what those masks are placed by.
pub fn rawPlace(image: raw.SensorImage, developed: core.Rect) mask.Place {
    const w = developed.width / 2;
    const h = developed.height / 2;
    const r: Resolved = .{ .area = .{ .x = developed.x, .y = developed.y, .width = 2 * w, .height = 2 * h }, .developed = developed, .width = w, .height = h, .half = true };
    return r.place(image);
}

pub const Stage = union(enum) {
    /// The capture blur undone, through a mask (null: everywhere) at an opacity; `auto`: its
    /// radius read from the photo (`captureRadius`), the settings' when it cannot be.
    sharpen: struct { settings: sharpen.Settings = .{}, auto: bool = false, mask: ?mask.Mask = null, opacity: f32 = 1 },
    /// Light times 2^ev, through a mask (null: everywhere) at an opacity.
    exposure: struct { ev: f32, mask: ?mask.Mask = null, opacity: f32 = 1 },
    /// One side of a line darkened or lightened (a graduated filter), through a mask (null:
    /// everywhere) at an opacity.
    graduated: struct { settings: graduated.Settings, mask: ?mask.Mask = null, opacity: f32 = 1 },
    /// The edges darkened or lightened (a vignette), through a mask (null: everywhere) at an
    /// opacity.
    vignette: struct { settings: vignette.Settings, mask: ?mask.Mask = null, opacity: f32 = 1 },
    /// Detail of the light made stronger or softer, through a mask (null: everywhere) at an
    /// opacity; its mask reads the picture as the stages before it leave it.
    local_contrast: struct { settings: local_contrast.Settings, mask: ?mask.Mask = null, opacity: f32 = 1 },
    /// Hue, saturation and brightness changed by hue, through a mask (null: everywhere) at an
    /// opacity; its mask reads the picture as the exposures leave it.
    colour_equalizer: struct { settings: colour_equalizer.Settings, mask: ?mask.Mask = null, opacity: f32 = 1 },
    /// Shadows, midtones and highlights graded, through a mask (null: everywhere) at an
    /// opacity; its mask reads the picture as the stages before it leave it.
    colour_grading: struct { settings: colour_grading.Settings, mask: ?mask.Mask = null, opacity: f32 = 1 },
    /// The picture made grey from its colours (black and white's mix), through a mask (null:
    /// everywhere) at an opacity; a post stage may finish it with the same mask (`Post.stage`).
    black_white: struct { mix: black_white.Mix, mask: ?mask.Mask = null, opacity: f32 = 1 },
    /// The picture rebalanced for another light, through a mask at an opacity: mixed light.
    white_balance: struct { white: white_point.White, adaptation: f32 = 1, mask: ?mask.Mask = null, opacity: f32 = 1 },
    /// Nothing done: a masked denoise's mask, to be shown (read with the picture's own
    /// exposure, `Options.prescale`).
    raw: struct { mask: ?mask.Mask = null },
};

/// A stage on the formed picture: sharpening, or black and white's finish, through a mask
/// (null: everywhere) at an opacity.
pub const Post = struct {
    settings: unsharp.Settings = .{},
    /// Set: black and white's finish instead of sharpening.
    finish: ?black_white.Finish = null,
    mask: ?mask.Mask = null,
    opacity: f32 = 1,
    /// Set (with a mask): the mask is the one stage `stage` read, before it ran, rather than
    /// one read on the scene as the stages leave it.
    stage: ?usize = null,
};

/// The capture blur of `image` as capture sharpening's radius takes it; null when the photo
/// does not show it.
pub fn captureRadius(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage) (std.mem.Allocator.Error || error{Canceled})!?f32 {
    return (try capture_blur.estimate(gpa, io, image)).sigma;
}

/// The lens's lateral chromatic aberration as `image` shows it.
pub fn lateralCa(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage) (std.mem.Allocator.Error || error{Canceled})!chromatic.Estimate {
    return chromatic.estimate(gpa, io, image);
}

/// Which part of the camera's picture is developed, and at what size. In the sensor's own
/// orientation (the picture is turned upright after).
pub const View = struct {
    /// Relative to the camera's picture (its `crop`); empty: all of it. Ignored with a `frame`.
    area: core.Rect = .{},
    /// The size of the result, at most the area's (the frame's); 0: its own.
    width: u32 = 0,
    height: u32 = 0,
    /// A turned part instead of `area`: a straightened crop.
    frame: ?Frame = null,

    /// The area and size `v` means for `image`, checked.
    pub fn resolve(v: View, image: raw.SensorImage) error{OutOfBounds}!Resolved {
        return v.resolveWith(image, &.{});
    }

    /// `resolve`, the developed area grown by what `spots` touching it read.
    pub fn resolveWith(v: View, image: raw.SensorImage, spots: []const retouch.Spot) error{OutOfBounds}!Resolved {
        const crop = image.crop;
        const area: core.Rect = if (v.frame) |f| try f.bounds(crop.width, crop.height) else if (v.area.isEmpty()) .sized(crop.width, crop.height) else v.area;
        if (area.isEmpty() or area.right() > crop.width or area.bottom() > crop.height) return error.OutOfBounds;
        // What the result spans: the frame's sides, or the area's.
        const spans: [2]u32 = if (v.frame) |f| f.sides() else .{ area.width, area.height };
        const width = if (v.width == 0) spans[0] else v.width;
        const height = if (v.height == 0) spans[1] else v.height;
        if (width > spans[0] or height > spans[1]) return error.OutOfBounds;
        const absolute: core.Rect = .{ .x = crop.x + area.x, .y = crop.y + area.y, .width = area.width, .height = area.height };
        // Half the size or less: a superpixel per 2 × 2 cell, far cheaper than the demosaic.
        const half = width * 2 <= spans[0] and height * 2 <= spans[1] and area.width >= 2 and area.height >= 2;
        // The chain sees a margin of real neighbours around the area (within the camera's
        // picture), so the part is the same as in the whole picture.
        var developed: core.Rect = around(absolute, marginOf(image.cfa), crop);
        // Superpixels stay on the area's own cells.
        if (half) developed = evenWith(developed, absolute, crop);
        // With a lens that bends the picture, also what the area is read from.
        if (distortionOf(image)) |m| {
            const read = m.reach(area);
            const at: core.Rect = .{ .x = crop.x + read.x, .y = crop.y + read.y, .width = read.width, .height = read.height };
            const pad: u32 = marginOf(image.cfa) + lens_reach * @as(u32, if (half) 2 else 1);
            developed = cover(developed, around(at, pad, crop));
            if (half) developed = evenWith(developed, absolute, crop);
        }
        const size: [2]f32 = .{ @floatFromInt(crop.width), @floatFromInt(crop.height) };
        const inside: core.Rect = .{ .x = developed.x - crop.x, .y = developed.y - crop.y, .width = developed.width, .height = developed.height };
        if (retouch.reach(spots, size, inside)) |read| {
            const at: core.Rect = .{ .x = crop.x + read.x, .y = crop.y + read.y, .width = read.width, .height = read.height };
            developed = cover(developed, around(at, marginOf(image.cfa), crop));
            if (half) developed = evenWith(developed, absolute, crop);
        }
        return .{ .area = absolute, .developed = developed, .width = width, .height = height, .half = half, .frame = v.frame };
    }
};

/// A turned part of the camera's picture (a straightened crop), in its pixels relative to its
/// `crop`: a result point `d` from the frame's centre lies at centre + R(turn)·d.
pub const Frame = struct {
    centre: [2]f64,
    /// Its sides, at full size.
    size: [2]f64,
    /// Radians, R the usual rotation (clockwise on a picture whose rows go down).
    turn: f64,
    /// It reaches beyond the picture (the crop tool's view): what lies outside is dark.
    spill: bool = false,

    /// Its sides in whole pixels: what a result at full size has.
    pub fn sides(f: Frame) [2]u32 {
        return .{ @intFromFloat(@max(1, @round(f.size[0]))), @intFromFloat(@max(1, @round(f.size[1]))) };
    }

    /// A result of `width` × `height` pixel's centre (index + 0.5) in the camera's picture.
    pub fn affine(f: Frame, width: u32, height: u32) [6]f64 {
        const kx = f.size[0] / @as(f64, @floatFromInt(width));
        const ky = f.size[1] / @as(f64, @floatFromInt(height));
        const c = @cos(f.turn);
        const s = @sin(f.turn);
        const ox = f.centre[0] - (c * f.size[0] - s * f.size[1]) / 2;
        const oy = f.centre[1] - (s * f.size[0] + c * f.size[1]) / 2;
        return .{ c * kx, -s * ky, ox, s * kx, c * ky, oy };
    }

    /// The pixels it covers, rounded out, within a picture of `width` × `height`.
    fn bounds(f: Frame, width: u32, height: u32) error{OutOfBounds}!core.Rect {
        const m = f.affine(1, 1);
        var lo = [2]f64{ std.math.inf(f64), std.math.inf(f64) };
        var hi = [2]f64{ -std.math.inf(f64), -std.math.inf(f64) };
        for ([_][2]f64{ .{ 0, 0 }, .{ 1, 0 }, .{ 0, 1 }, .{ 1, 1 } }) |p| {
            const q = crop_kernel.apply(m, p);
            lo = .{ @min(lo[0], q[0]), @min(lo[1], q[1]) };
            hi = .{ @max(hi[0], q[0]), @max(hi[1], q[1]) };
        }
        const w: f64 = @floatFromInt(width);
        const h: f64 = @floatFromInt(height);
        if (!f.spill and !(lo[0] > -1 and lo[1] > -1 and hi[0] < w + 1 and hi[1] < h + 1)) return error.OutOfBounds;
        const left = std.math.clamp(@floor(lo[0]), 0, w - 1);
        const top = std.math.clamp(@floor(lo[1]), 0, h - 1);
        const right = std.math.clamp(@ceil(hi[0]), left + 1, w);
        const bottom = std.math.clamp(@ceil(hi[1]), top + 1, h);
        return .{ .x = @intFromFloat(left), .y = @intFromFloat(top), .width = @intFromFloat(right - left), .height = @intFromFloat(bottom - top) };
    }
};

/// `r` with `pad` more on each side, within `crop`.
fn around(r: core.Rect, pad: u32, crop: core.Rect) core.Rect {
    const left = @min(pad, r.x - crop.x);
    const top = @min(pad, r.y - crop.y);
    const right = @min(pad, crop.right() - r.right());
    const bottom = @min(pad, crop.bottom() - r.bottom());
    return .{ .x = r.x - left, .y = r.y - top, .width = @intCast(r.width + left + right), .height = @intCast(r.height + top + bottom) };
}

/// The smallest rectangle holding both.
fn cover(a: core.Rect, b: core.Rect) core.Rect {
    const x = @min(a.x, b.x);
    const y = @min(a.y, b.y);
    return .{ .x = x, .y = y, .width = @intCast(@max(a.right(), b.right()) - x), .height = @intCast(@max(a.bottom(), b.bottom()) - y) };
}

/// `r` (holding `inner`) moved out by a site where needed so that it starts an even number of
/// sites before `inner`, and as long as whole cells allow, within `crop`.
fn evenWith(r: core.Rect, inner: core.Rect, crop: core.Rect) core.Rect {
    var x = r.x;
    var y = r.y;
    if ((inner.x - x) % 2 != 0) x = if (x > crop.x) x - 1 else x + 1;
    if ((inner.y - y) % 2 != 0) y = if (y > crop.y) y - 1 else y + 1;
    const right = @max(r.right(), inner.right());
    const bottom = @max(r.bottom(), inner.bottom());
    return .{ .x = x, .y = y, .width = @intCast(right - x), .height = @intCast(bottom - y) };
}

/// The distortion `image`'s lens recorded, as the developed area is read (null: none).
fn distortionOf(image: raw.SensorImage) ?lens.Model {
    return lens.Model.init(image.lens, .{ .vignetting = false }, image.crop.width, image.crop.height);
}

/// Pixels of the developed picture its resampling reads beyond a point.
const lens_reach = 4;

/// From a picture of `w` × `h` in the sensor's orientation to the upright one, continuous:
/// u = o[0]·x + o[1]·y + o[2], v = o[3]·x + o[4]·y + o[5] (the form of `Orientation.map`).
pub fn uprightAffine(o: core.Orientation, width: u32, height: u32) [6]f64 {
    const w: f64 = @floatFromInt(width);
    const h: f64 = @floatFromInt(height);
    return switch (o) {
        .normal => .{ 1, 0, 0, 0, 1, 0 },
        .mirror_horizontal => .{ -1, 0, w, 0, 1, 0 },
        .rotate_180 => .{ -1, 0, w, 0, -1, h },
        .mirror_vertical => .{ 1, 0, 0, 0, -1, h },
        .transpose => .{ 0, 1, 0, 1, 0, 0 },
        .rotate_90_cw => .{ 0, -1, h, 1, 0, 0 },
        .transverse => .{ 0, -1, h, -1, 0, w },
        .rotate_270_cw => .{ 0, 1, 0, -1, 0, w },
    };
}

/// The size of `image`'s picture kept by `c` (upright pixels).
pub fn framedSize(image: raw.SensorImage, c: crop_kernel.Crop) [2]u32 {
    const up = image.orientation.size(image.crop.width, image.crop.height);
    return c.fitted(up[0], up[1]).size(up[0], up[1]);
}

/// The view of `region` of the picture kept by `c` (its upright pixels; empty: all of it) at
/// `width` × `height` (upright; 0: the region's size), in the sensor's orientation.
pub fn framedView(image: raw.SensorImage, c: crop_kernel.Crop, region: core.Rect, width: u32, height: u32) error{OutOfBounds}!View {
    const o = image.orientation;
    const up = o.size(image.crop.width, image.crop.height);
    const k = c.fitted(up[0], up[1]);
    const kept = k.size(up[0], up[1]);
    const r: core.Rect = if (region.isEmpty()) .sized(kept[0], kept[1]) else region;
    if (r.isEmpty() or r.right() > kept[0] or r.bottom() > kept[1]) return error.OutOfBounds;
    const w = if (width == 0) r.width else width;
    const h = if (height == 0) r.height else height;
    if (k.angle == 0) {
        const at = k.rect(up[0], up[1]);
        return uprightView(image, .{ .x = at[0] + r.x, .y = at[1] + r.y, .width = r.width, .height = r.height }, w, h);
    }
    if (w == 0 or h == 0 or w > r.width or h > r.height) return error.OutOfBounds;
    // The region's centre on the upright picture, then in the sensor's orientation.
    const mid = k.toPicture(up[0], up[1], .{ @as(f64, @floatFromInt(r.x)) + @as(f64, @floatFromInt(r.width)) / 2, @as(f64, @floatFromInt(r.y)) + @as(f64, @floatFromInt(r.height)) / 2 });
    const centre = crop_kernel.apply(crop_kernel.invert(uprightAffine(o, image.crop.width, image.crop.height)), mid);
    const sides = o.size(r.width, r.height);
    // A mirror turns the other way.
    const mirrored = switch (o) {
        .mirror_horizontal, .mirror_vertical, .transpose, .transverse => true,
        else => false,
    };
    const turn = std.math.degreesToRadians(if (mirrored) k.angle else -k.angle);
    const sensor = o.size(w, h);
    return .{ .width = sensor[0], .height = sensor[1], .frame = .{ .centre = centre, .size = .{ @floatFromInt(sides[0]), @floatFromInt(sides[1]) }, .turn = turn, .spill = k.spill } };
}

/// The view of `region` of `image`'s upright picture at `width` × `height` (upright too; at
/// most the region's size), in the sensor's orientation; `OutOfBounds` when the region is not
/// within the upright picture.
pub fn uprightView(image: raw.SensorImage, region: core.Rect, width: u32, height: u32) error{OutOfBounds}!View {
    const o = image.orientation;
    const w = image.crop.width;
    const h = image.crop.height;
    const upright = o.size(w, h);
    if (region.isEmpty() or region.right() > upright[0] or region.bottom() > upright[1]) return error.OutOfBounds;
    if (width == 0 or height == 0 or width > region.width or height > region.height) return error.OutOfBounds;
    const a = o.unmap(region.x, region.y, w, h);
    const b = o.unmap(@intCast(region.right() - 1), @intCast(region.bottom() - 1), w, h);
    const area: core.Rect = .{
        .x = @min(a[0], b[0]),
        .y = @min(a[1], b[1]),
        .width = @max(a[0], b[0]) - @min(a[0], b[0]) + 1,
        .height = @max(a[1], b[1]) - @min(a[1], b[1]) + 1,
    };
    const sensor = o.size(width, height);
    return .{ .area = area, .width = sensor[0], .height = sensor[1] };
}

/// Neighbours the demosaic and the denoise read on each side of a mosaic of `cfa`, and more.
pub fn marginOf(cfa: ?raw.SensorImage.Cfa) u32 {
    const cell = if (cfa) |c| c.cell() orelse 2 else 2;
    return 16 + fringe.reach + hot_pixels.reach + chromatic.reach + denoise.reach(cell);
}

/// A view made concrete for one image, in the sensor's coordinates.
pub const Resolved = struct {
    /// The part of the picture asked for.
    area: core.Rect,
    /// What is normalised and demosaiced: the area, with a margin.
    developed: core.Rect,
    width: u32,
    height: u32,
    /// Superpixels instead of the demosaic.
    half: bool,
    /// The turned part shown, when it is one (`area` then bounds it).
    frame: ?Frame = null,

    /// Pixels of the result per pixel of the camera's picture.
    pub fn scale(r: Resolved) f32 {
        const across: f64 = if (r.frame) |f| f.size[0] else @floatFromInt(r.area.width);
        return @floatCast(@as(f64, @floatFromInt(r.width)) / across);
    }

    /// A result pixel's centre (index + 0.5) in the camera's picture (relative to its crop).
    pub fn source(r: Resolved, image: raw.SensorImage) [6]f64 {
        if (r.frame) |f| return f.affine(r.width, r.height);
        const crop = image.crop;
        const kx = @as(f64, @floatFromInt(r.area.width)) / @as(f64, @floatFromInt(r.width));
        const ky = @as(f64, @floatFromInt(r.area.height)) / @as(f64, @floatFromInt(r.height));
        return .{ kx, 0, @floatFromInt(r.area.x - crop.x), 0, ky, @floatFromInt(r.area.y - crop.y) };
    }

    /// Where the result's pixels lie in the whole upright picture of `image`: for masks' shapes.
    pub fn place(r: Resolved, image: raw.SensorImage) mask.Place {
        const crop = image.crop;
        // A result pixel's centre in the camera's picture, continuous, as an index's function.
        const s = r.source(image);
        const at: [6]f64 = .{ s[0], s[1], s[2] + 0.5 * (s[0] + s[1]), s[3], s[4], s[5] + 0.5 * (s[3] + s[4]) };
        // Then turned upright.
        const size = image.orientation.size(crop.width, crop.height);
        return .{
            .m = crop_kernel.compose(uprightAffine(image.orientation, crop.width, crop.height), at),
            .size = .{ @floatFromInt(size[0]), @floatFromInt(size[1]) },
            .scale = r.scale(),
        };
    }

    pub fn eql(a: Resolved, b: Resolved) bool {
        return std.meta.eql(a, b);
    }
};

pub const Error = prepare.Error || demosaic.Error || xtrans.Error || input_color.Error || error{Canceled};

/// What tells one image from another for a cache of its bases: its sizes, areas and levels, where
/// its samples are, and a few thousand of them spread over the picture. Cheap (no pass over every
/// sample) and, for two images alive at once, never the same.
pub fn identity(image: raw.SensorImage) u64 {
    var h: std.hash.Wyhash = .init(0);
    h.update(std.mem.asBytes(&[_]u64{ image.width, image.height, image.channels, image.pixels.len, @intFromPtr(image.pixels.ptr) }));
    h.update(std.mem.asBytes(&image.crop));
    h.update(std.mem.asBytes(&image.white));
    h.update(std.mem.sliceAsBytes(image.black.levels));
    const step = @max(1, image.pixels.len / 4096);
    var i: usize = 0;
    while (i < image.pixels.len) : (i += step) h.update(std.mem.asBytes(&image.pixels[i]));
    return h.final();
}

/// `image` (the camera's picture: its `crop`) developed to sRGB-encoded values in [0, 1], in a
/// new image the caller frees. Fails on linear raw of neither one nor three colours and on patterns
/// neither Bayer nor X-Trans (`NotMosaic`, `NotBayer`), and on a file with no colour matrix (`NoCalibration`).
pub fn develop(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, options: Options) Error!core.Image {
    return developView(gpa, io, image, try wholeView(image, options.crop), options);
}

/// All of the picture `c` keeps, at full size.
pub fn wholeView(image: raw.SensorImage, c: crop_kernel.Crop) error{OutOfBounds}!View {
    if (c.isWhole()) return .{};
    return framedView(image, c, .{}, 0, 0);
}

/// `develop` of a view: a part of the picture, at a size.
pub fn developView(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, view: View, options: Options) Error!core.Image {
    const r = try view.resolve(image);
    var rgb = try base(gpa, io, image, view, options.making());
    errdefer rgb.deinit(gpa);
    try finishInPlace(gpa, io, image, rgb, r.place(image), options);
    return rgb;
}

/// `developView` without AgX: the scene's light of a view as the stages of `options` leave it,
/// what a mask reads (the picker's sample). A new image the caller frees.
pub fn sceneView(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, view: View, options: Options) Error!core.Image {
    const r = try view.resolve(image);
    var rgb = try base(gpa, io, image, view, options.making());
    errdefer rgb.deinit(gpa);
    try sceneInPlace(gpa, io, image, rgb, r.place(image), options);
    return rgb;
}

/// The first half of the chain, which only the hot pixels, the highlight method, the denoise and
/// the false colours of an edit change: the view of `image` normalised, balanced, its hot sites
/// fixed, its highlights rebuilt, denoised, demosaiced (or made of superpixels), its false
/// colours taken out and scaled, in the camera's linear RGB. What a cache
/// keeps: the second half (`finish`) starts from it.
pub fn base(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, view: View, made: Making) Error!core.Image {
    const r = try view.resolveWith(image, made.retouch);
    var rgb = try demosaiced(gpa, io, image, r, made);
    const optics = lensModel(image, made);
    // The part asked for, at its size: the demosaiced picture itself when that is all of it.
    const src: core.Rect = if (r.half)
        .{ .x = (r.area.x - r.developed.x) / 2, .y = (r.area.y - r.developed.y) / 2, .width = r.area.width / 2, .height = r.area.height / 2 }
    else
        .{ .x = r.area.x - r.developed.x, .y = r.area.y - r.developed.y, .width = r.area.width, .height = r.area.height };
    if (optics == null and r.frame == null and src.x == 0 and src.y == 0 and src.width == rgb.width and src.height == rgb.height and r.width == rgb.width and r.height == rgb.height) return rgb;
    defer rgb.deinit(gpa);
    if (optics != null or r.frame != null) {
        const p = lensPush(optics, r, image, rgb.width, rgb.height);
        return lens.apply(gpa, io, rgb, image.shading.gains, p) catch |err| switch (err) {
            error.OutOfBounds => unreachable, // the push is made for `rgb`
            else => |e| return e,
        };
    }
    return scale.part(gpa, io, rgb, .{ .stride = rgb.width, .x = src.x, .y = src.y, .src_width = src.width, .src_height = src.height, .width = r.width, .height = r.height }) catch |err| switch (err) {
        error.OutOfBounds => unreachable, // `resolve` keeps the part within
        else => |e| return e,
    };
}

/// Where `spot` best takes its picture from (`retouch.findSource`), read on the picture as
/// `made` leaves it before the lens, its spots covered: the offset in fractions of the camera's
/// picture, null when no place nearby fits.
pub fn findSource(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, made: Making, spot: retouch.Spot) Error!?[2]f32 {
    const c = image.crop;
    const area = retouch.searchArea(spot, .{ @floatFromInt(c.width), @floatFromInt(c.height) }) orelse return null;
    // A large neighbourhood is read at half its size: superpixels, quick.
    const view: View = if (@max(area.width, area.height) > 1600) .{ .area = area, .width = area.width / 2, .height = area.height / 2 } else .{ .area = area };
    const r = try view.resolveWith(image, made.retouch);
    var rgb = try demosaiced(gpa, io, image, r, made);
    defer rgb.deinit(gpa);
    return retouch.findSource(gpa, rgb, retouchFrame(image, r), spot);
}

/// The developed area of `r`, demosaiced (or its superpixels), its spots covered: the base
/// before the lens's resample.
fn demosaiced(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, r: Resolved, made: Making) Error!core.Image {
    const cfa = image.cfa orelse return undemosaiced(gpa, io, image, r, made);
    if (cfa.cell() == null) return error.NotBayer;
    const six = !cfa.isBayer();
    // The colour first: it is cheap, and a file that cannot be developed says so before the
    // heavy stages run.
    const input = try input_color.derive(image.color, .rec2020, .cat16);

    var mosaic = try prepare.normalize(gpa, io, image, r.developed);
    defer mosaic.deinit(gpa);
    try input.multipliers.apply(io, &mosaic);
    if (made.hot_pixels) |settings| _ = try hot_pixels.apply(gpa, io, &mosaic, settings);
    if (try highlights.survey(gpa, io, image, input.multipliers, made.highlights)) |rec| {
        try highlights.apply(gpa, io, &mosaic, input.multipliers, rec);
    }
    if (made.lateral_ca) if ((try lateralCa(gpa, io, image)).model) |m| {
        try chromatic.apply(gpa, io, &mosaic, m, r.developed.x, r.developed.y);
    };
    const model: ?denoise.Model = if (made.denoise != null or made.masked.len != 0) try denoise.readModel(gpa, io, image) else null;
    if (model) |md| {
        // What the masked denoising starts from, before any.
        const original: ?[]f32 = if (made.masked.len != 0) try gpa.dupe(f32, mosaic.samples) else null;
        defer if (original) |o| gpa.free(o);
        if (made.denoise) |settings| try denoise.apply(gpa, io, &mosaic, r.developed.x, r.developed.y, md, input.multipliers, settings, r.half);
        if (original) |o| try denoiseMasked(gpa, io, image, &mosaic, o, r, made, md, input.multipliers);
    }
    var rgb = if (r.half) blk: {
        var half = try core.Image.init(gpa, mosaic.width / 2, mosaic.height / 2);
        errdefer half.deinit(gpa);
        if (six) try xtrans.halved(gpa, io, mosaic, half) else try demosaic.superpixel(io, mosaic, half);
        break :blk half;
    } else blk: {
        var full = if (six) try xtrans.demosaic(gpa, io, mosaic) else try demosaic.rcd(gpa, io, mosaic);
        errdefer full.deinit(gpa);
        try false_colour.apply(gpa, io, full, made.false_colour);
        break :blk full;
    };
    {
        errdefer rgb.deinit(gpa);
        try fringe.apply(gpa, io, rgb, made.fringe, r.half);
        try retouch.apply(gpa, io, rgb, made.retouch, retouchFrame(image, r));
    }
    return rgb;
}

/// `demosaiced` of linear raw. What works on photosites (hot pixels, lateral aberration, denoise)
/// has nothing to work on.
fn undemosaiced(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, r: Resolved, made: Making) Error!core.Image {
    if (!linear.holds(image)) return error.NotMosaic;
    const input = try input_color.derive(image.color, .rec2020, .cat16);
    const rebuild = try highlights.survey(gpa, io, image, input.multipliers, made.highlights);
    var rgb = try linear.picture(gpa, io, image, r.developed, input.multipliers, rebuild, r.half);
    errdefer rgb.deinit(gpa);
    if (!image.isGrey()) {
        if (!r.half) try false_colour.apply(gpa, io, rgb, made.false_colour);
        try fringe.apply(gpa, io, rgb, made.fringe, r.half);
    }
    try retouch.apply(gpa, io, rgb, made.retouch, retouchFrame(image, r));
    return rgb;
}

/// Where the demosaiced picture of view `r` of `image` lies on the camera's picture.
pub fn retouchFrame(image: raw.SensorImage, r: Resolved) retouch.Frame {
    const c = image.crop;
    return .{
        .origin = .{ @floatFromInt(r.developed.x - c.x), @floatFromInt(r.developed.y - c.y) },
        .step = if (r.half) 2 else 1,
        .size = .{ @floatFromInt(c.width), @floatFromInt(c.height) },
    };
}

/// Between the camera's picture (fractions in the sensor's orientation: where spots lie) and
/// the picture developed whole (fractions of the upright picture, its lens corrected, uncut).
pub const Placing = struct {
    orientation: core.Orientation,
    /// The camera's picture, pixels in the sensor's orientation.
    size: [2]f64,
    model: ?lens.Model,

    pub fn of(image: raw.SensorImage, use: lens.Use) Placing {
        return .from(.{ .orientation = image.orientation, .width = image.crop.width, .height = image.crop.height, .lens = image.lens }, use);
    }

    /// What placing needs of a picture: kept by the window while its RAW is let go.
    pub const Shape = struct {
        orientation: core.Orientation = .normal,
        width: u32 = 0,
        height: u32 = 0,
        lens: raw.SensorImage.Lens = .{},

        pub fn of(image: raw.SensorImage) Shape {
            return .{ .orientation = image.orientation, .width = image.crop.width, .height = image.crop.height, .lens = image.lens };
        }
    };

    pub fn from(sh: Shape, use: lens.Use) Placing {
        return .{
            .orientation = sh.orientation,
            .size = .{ @floatFromInt(@max(sh.width, 1)), @floatFromInt(@max(sh.height, 1)) },
            .model = lens.Model.init(sh.lens, .{ .distortion = use.distortion, .vignetting = false }, sh.width, sh.height),
        };
    }

    /// The upright picture's size, pixels.
    pub fn uprightSize(p: Placing) [2]f64 {
        return if (p.orientation.swapsAxes()) .{ p.size[1], p.size[0] } else p.size;
    }

    /// Where point `at` of the camera's picture shows on the developed one.
    pub fn upright(p: Placing, at: [2]f64) [2]f64 {
        var q = [2]f64{ at[0] * p.size[0], at[1] * p.size[1] };
        if (p.model) |m| if (m.distortion != null) {
            // The correction undone: the point whose source is `q`, found by turns.
            const r = q;
            for (0..24) |_| {
                const s = m.source(q[0], q[1]);
                q = .{ q[0] + (r[0] - s[0]), q[1] + (r[1] - s[1]) };
            }
        };
        const w = p.size[0];
        const h = p.size[1];
        const u: [2]f64 = switch (p.orientation) {
            .normal => q,
            .mirror_horizontal => .{ w - q[0], q[1] },
            .rotate_180 => .{ w - q[0], h - q[1] },
            .mirror_vertical => .{ q[0], h - q[1] },
            .transpose => .{ q[1], q[0] },
            .rotate_90_cw => .{ h - q[1], q[0] },
            .transverse => .{ h - q[1], w - q[0] },
            .rotate_270_cw => .{ q[1], w - q[0] },
        };
        const up = p.uprightSize();
        return .{ u[0] / up[0], u[1] / up[1] };
    }

    /// Where point `at` of the developed picture lies on the camera's.
    pub fn sensor(p: Placing, at: [2]f64) [2]f64 {
        const up = p.uprightSize();
        const x = at[0] * up[0];
        const y = at[1] * up[1];
        const w = p.size[0];
        const h = p.size[1];
        var q: [2]f64 = switch (p.orientation) {
            .normal => .{ x, y },
            .mirror_horizontal => .{ w - x, y },
            .rotate_180 => .{ w - x, h - y },
            .mirror_vertical => .{ x, h - y },
            .transpose => .{ y, x },
            .rotate_90_cw => .{ y, h - x },
            .transverse => .{ w - y, h - x },
            .rotate_270_cw => .{ w - y, x },
        };
        if (p.model) |m| q = m.source(q[0], q[1]);
        return .{ q[0] / w, q[1] / h };
    }
};

/// The lens correction's push for view `r` of `image`, read from its developed picture
/// (`width` × `height`: the developed area, or its superpixels).
pub fn lensPush(model: ?lens.Model, r: Resolved, image: raw.SensorImage, width: u32, height: u32) lens.Push {
    const c = image.crop;
    const developed: core.Rect = .{ .x = r.developed.x - c.x, .y = r.developed.y - c.y, .width = r.developed.width, .height = r.developed.height };
    var p = lens.Push.turned(model, r.source(image), r.width, r.height, developed, width, height, if (r.half) 0.5 else 1);
    if (r.frame) |f| if (f.spill) p.outside(c.width, c.height);
    return p;
}

/// The lens correction `made` asks for `image` (null: none, or none recorded).
pub fn lensModel(image: raw.SensorImage, made: Making) ?lens.Model {
    return lens.Model.initShaded(image.lens, image.shading, made.lens, image.crop.width, image.crop.height);
}

/// `made.masked` on `mosaic` (of `r.developed`), each denoising `original` (the mosaic before
/// any) and moving the mosaic towards it by its mask, read on `original`'s superpixels.
fn denoiseMasked(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, mosaic: *prepare.Mosaic, original: []const f32, r: Resolved, made: Making, model: denoise.Model, multipliers: white_balance.Multipliers) Error!void {
    const w = mosaic.width;
    const h = mosaic.height;
    if (w < 2 or h < 2) return;
    var half = try core.Image.init(gpa, w / 2, h / 2);
    defer half.deinit(gpa);
    const before: prepare.Mosaic = .{ .width = w, .height = h, .samples = @constCast(original), .cfa = mosaic.cfa };
    if (mosaic.cfa.isBayer()) try demosaic.superpixel(io, before, half) else try xtrans.halved(gpa, io, before, half);
    try input_color.apply(io, half, try rawInput(gpa, image, made));
    const place = rawPlace(image, r.developed);
    var named: RawNamed = try .init(gpa, io, half, made, place);
    defer named.deinit(gpa);
    const weights = try gpa.alloc(f32, half.pixels.len);
    defer gpa.free(weights);
    const other = try gpa.alloc(f32, original.len);
    defer gpa.free(other);
    for (made.masked) |q| {
        if (q.mask) |m| try mask.evaluate(gpa, io, half, m, named.planes, 1, place, weights) else @memset(weights, 1);
        @memcpy(other, original);
        var own: prepare.Mosaic = .{ .width = w, .height = h, .samples = other, .cfa = mosaic.cfa };
        try denoise.apply(gpa, io, &own, r.developed.x, r.developed.y, model, multipliers, q.settings, r.half);
        try denoise.blend(io, mosaic.samples, other, w, h, weights, q.opacity);
    }
}

/// The named masks of the masked denoising, read on `half` (its superpixels after `rawInput`).
const RawNamed = struct {
    planes: [][]f32,
    made: usize = 0,

    fn init(gpa: std.mem.Allocator, io: std.Io, half: core.Image, made: Making, place: mask.Place) Error!RawNamed {
        var out: RawNamed = .{ .planes = try gpa.alloc([]f32, made.named.len) };
        errdefer out.deinit(gpa);
        for (made.named, out.planes) |m, *plane| {
            plane.* = try gpa.alloc(f32, half.pixels.len);
            out.made += 1;
            try mask.evaluate(gpa, io, half, m, &.{}, 1, place, plane.*);
        }
        return out;
    }

    fn deinit(n: *RawNamed, gpa: std.mem.Allocator) void {
        for (n.planes[0..n.made]) |p| gpa.free(p);
        gpa.free(n.planes);
    }
};

/// How much of the photo each of `made.masked` takes, 0 to 1 (its mask's mean weight, the
/// opacity aside; 1 without a mask), into `out` (one each): its mask read as the masked
/// denoising reads it, on the whole picture made at most `side` pixels along its longer side
/// (on the CPU). What tells a mask that selects nothing in the photo.
pub fn maskedShares(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, made: Making, side: u32, out: []f32) Error!void {
    std.debug.assert(out.len == made.masked.len and side > 0);
    if (made.masked.len == 0) return;
    const crop = image.crop;
    if (crop.width < 2 or crop.height < 2) return error.OutOfBounds;
    const div = @max(2, (@max(crop.width, crop.height) + side - 1) / side);
    const view: View = .{ .width = @max(crop.width / div, 1), .height = @max(crop.height / div, 1) };
    const r = try view.resolve(image);
    // The picture before any denoise, as `base` makes it for the masked denoising.
    var before = made;
    before.denoise = null;
    before.masked = &.{};
    var rgb = try base(gpa, io, image, view, before);
    defer rgb.deinit(gpa);
    try input_color.apply(io, rgb, try rawInput(gpa, image, made));
    const place = r.place(image);
    var named: RawNamed = try .init(gpa, io, rgb, made, place);
    defer named.deinit(gpa);
    const weights = try gpa.alloc(f32, rgb.pixels.len);
    defer gpa.free(weights);
    for (made.masked, out) |q, *share| {
        const m = q.mask orelse {
            share.* = 1;
            continue;
        };
        try mask.evaluate(gpa, io, rgb, m, named.planes, 1, place, weights);
        var sum: f64 = 0;
        for (weights) |v| sum += v;
        share.* = @floatCast(sum / @as(f64, @floatFromInt(weights.len)));
    }
}

/// The second half of the chain on a copy of `from` (what `base` gave for view `r`; it is left
/// as it is): input colour with the exposure, the masks and stages, AgX. A new image the caller
/// frees.
pub fn finish(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, from: core.Image, r: Resolved, options: Options) Error!core.Image {
    var rgb = try core.Image.init(gpa, from.width, from.height);
    errdefer rgb.deinit(gpa);
    @memcpy(rgb.pixels, from.pixels);
    try finishInPlace(gpa, io, image, rgb, r.place(image), options);
    return rgb;
}

/// `finish` in place, for a base used once; `place` is `Resolved.place` of its view (where the
/// masks' shapes fall, and how much their radii shrink).
pub fn finishInPlace(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, rgb: core.Image, place: mask.Place, options: Options) Error!void {
    var kept: Kept = .{};
    defer kept.deinit(gpa);
    try sceneKeeping(gpa, io, image, rgb, place, options, &kept);
    try agx.apply(io, rgb, options.look, options.target);
    if (options.showsPost()) return;
    for (options.post, 0..) |p, k| {
        const plane = if (p.mask != null) kept.planes[k] else null;
        if (p.finish) |f| {
            try black_white.finish(io, rgb, plane, f, p.opacity, place);
        } else try unsharp.apply(gpa, io, rgb, p.settings, plane, p.opacity, place.scale);
    }
    if (options.output) |o| try unsharp.apply(gpa, io, rgb, o, null, 1, 1);
    if (options.device) |d| try cube.applyImage(io, rgb, d);
}

/// The post stages' masks, made with the scene and kept for after AgX; or, given `shown`, the
/// mask shown, written there in place of the overlay.
const Kept = struct {
    planes: [][]f32 = &.{},
    made: usize = 0,
    shown: ?[]f32 = null,

    /// The mask shown into `shown` (1 everywhere for none): true when it was asked for.
    fn show(k: *const Kept, plane: ?[]const f32) bool {
        const out = k.shown orelse return false;
        if (plane) |p| @memcpy(out, p[0..out.len]) else @memset(out, 1);
        return true;
    }

    fn deinit(k: *Kept, gpa: std.mem.Allocator) void {
        for (k.planes[0..k.made]) |p| gpa.free(p);
        gpa.free(k.planes);
    }
};

/// What mask thumbnails are read on: the whole picture made small, kept from one reading to the
/// next while its making is the same (the caller's to free).
pub const ThumbBase = struct {
    key: Making.Key,
    size: [2]u32,
    rgb: core.Image,

    pub fn deinit(b: *ThumbBase, gpa: std.mem.Allocator) void {
        b.rgb.deinit(gpa);
        b.* = undefined;
    }
};

/// The upright size of a thumbnail of `image` fitting `box` (width, height), at least 1 × 1.
pub fn thumbSize(image: raw.SensorImage, box: [2]u32) [2]u32 {
    const up = image.orientation.size(image.crop.width, image.crop.height);
    if (up[0] == 0 or up[1] == 0) return .{ 1, 1 };
    const fw: f64 = @floatFromInt(box[0]);
    const fh: f64 = @floatFromInt(box[1]);
    const aspect = @as(f64, @floatFromInt(up[0])) / @as(f64, @floatFromInt(up[1]));
    const w: u32 = @intFromFloat(@max(1, @min(@round(@min(fw, fh * aspect)), @as(f64, @floatFromInt(up[0])))));
    const h: u32 = @intFromFloat(@max(1, @min(@round(@min(fh, fw / aspect)), @as(f64, @floatFromInt(up[1])))));
    return .{ w, h };
}

/// Thumbnails of the masks shown by each of `shows` (each with `Options.show_mask`), upright,
/// `size` (`thumbSize`), 0 to 255 by pixel into `out` (one slice of `size` each; 255 for a
/// stage without a mask), on a square-root scale so that a faint mask still shows. Each mask is read at `thumb_detail` times the size and averaged down:
/// a thin bright ridge the mask takes still shows, where a mask read on the averaged picture
/// would miss it. Read on the whole picture made small without denoising (too fine to matter
/// there): `cache` keeps that picture for the next call while its making stays.
pub fn maskThumbs(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, size: [2]u32, shows: []const Options, out: []const []u8, cache: *?ThumbBase) Error!void {
    std.debug.assert(shows.len == out.len);
    const o = image.orientation;
    const up = o.size(image.crop.width, image.crop.height);
    // Read finer where the picture allows.
    const k: u32 = if (size[0] * thumb_detail <= up[0] and size[1] * thumb_detail <= up[1]) thumb_detail else 1;
    const read = [2]u32{ size[0] * k, size[1] * k };
    const view = try uprightView(image, .sized(up[0], up[1]), read[0], read[1]);
    const r = try view.resolve(image);
    const n = @as(usize, view.width) * view.height;
    const plane = try gpa.alloc(f32, n);
    defer gpa.free(plane);
    var rgb = try core.Image.init(gpa, view.width, view.height);
    defer rgb.deinit(gpa);
    for (shows, out) |opts, dst| {
        std.debug.assert(opts.show_mask and dst.len == @as(usize, size[0]) * size[1]);
        var made = opts.making();
        made.denoise = null;
        made.masked = &.{};
        made.named = &.{};
        const key = made.key();
        const fresh = if (cache.*) |*c| c.key.eql(key) and std.mem.eql(u32, &c.size, &read) else false;
        if (!fresh) {
            if (cache.*) |*c| c.deinit(gpa);
            cache.* = null;
            // Made first: a failure leaves the cache empty.
            const rgb_base = try base(gpa, io, image, view, made);
            cache.* = .{ .key = key, .size = read, .rgb = rgb_base };
        }
        @memcpy(rgb.pixels, cache.*.?.rgb.pixels);
        var kept: Kept = .{ .shown = plane };
        defer kept.deinit(gpa);
        try sceneKeeping(gpa, io, image, rgb, r.place(image), opts, &kept);
        // Upright, each pixel the mean of its k × k.
        const share = 1 / @as(f32, @floatFromInt(k * k));
        for (0..size[1]) |ty| for (0..size[0]) |tx| {
            var sum: f32 = 0;
            for (0..k) |dy| for (0..k) |dx| {
                const at = o.unmap(@intCast(tx * k + dx), @intCast(ty * k + dy), view.width, view.height);
                const v = plane[@as(usize, at[1]) * view.width + at[0]];
                sum += if (v >= 0) @min(v, 1) else 0;
            };
            dst[ty * size[0] + tx] = @intFromFloat(@round(@sqrt(sum * share) * 255));
        };
    }
}

/// How much finer than its thumbnail a mask is read.
pub const thumb_detail = 4;

/// The upright size of a picture of `image` covering `box` (width, height): the smallest at
/// the photo's shape with neither side short of the box's, within the photo's own.
pub fn coverSize(image: raw.SensorImage, box: [2]u32) [2]u32 {
    const up = image.orientation.size(image.crop.width, image.crop.height);
    if (up[0] == 0 or up[1] == 0) return .{ 1, 1 };
    const fw: f64 = @floatFromInt(up[0]);
    const fh: f64 = @floatFromInt(up[1]);
    const k = @min(1, @max(@as(f64, @floatFromInt(box[0])) / fw, @as(f64, @floatFromInt(box[1])) / fh));
    return .{ @intFromFloat(@max(1, @round(fw * k))), @intFromFloat(@max(1, @round(fh * k))) };
}

/// `finishInPlace` but AgX: the scene's light as AgX takes it.
fn sceneInPlace(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, rgb: core.Image, place: mask.Place, options: Options) Error!void {
    return sceneKeeping(gpa, io, image, rgb, place, options, null);
}

/// `sceneInPlace`, keeping in `kept` (when given) the masks of the post stages.
fn sceneKeeping(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, rgb: core.Image, place: mask.Place, options: Options, kept: ?*Kept) Error!void {
    const input = try inputOf(gpa, image, options);
    try input_color.apply(io, rgb, input.withExposure(options.inputEv(image)).kernel());
    try stages(gpa, io, image, input.matrix, rgb, place, options, kept);
}

/// AgX's range for `image` developed as `options` say (exposure, white balance and masked
/// stages in): the scene of `rangeView`, on the CPU, read by `agx.autoRange`.
pub fn autoRange(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, options: Options) Error!agx.Range {
    var rgb = try scene(gpa, io, image, try rangeView(image, options.crop), options);
    defer rgb.deinit(gpa);
    return agx.autoRange(gpa, io, rgb, options.look);
}

/// `view` of the scene: linear Rec.2020 with the exposure and the stages, before AgX, in a new
/// image the caller frees.
pub fn scene(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, view: View, options: Options) Error!core.Image {
    const r = try view.resolve(image);
    var rgb = try base(gpa, io, image, view, options.making());
    errdefer rgb.deinit(gpa);
    try sceneInPlace(gpa, io, image, rgb, r.place(image), options);
    return rgb;
}

/// What AgX's range is read from: the whole picture at half its size (a superpixel per 2 × 2
/// cell: no mean over an area, which would lift the darkest light).
pub fn rangeView(image: raw.SensorImage, c: crop_kernel.Crop) Error!View {
    if (c.isWhole()) {
        const w = image.crop.width;
        const h = image.crop.height;
        if (w < 2 or h < 2) return error.OutOfBounds;
        return .{ .width = w / 2, .height = h / 2 };
    }
    // Only what is kept.
    const kept = framedSize(image, c);
    if (kept[0] < 2 or kept[1] < 2) return error.OutOfBounds;
    return framedView(image, c, .{}, kept[0] / 2, kept[1] / 2);
}

/// The named masks, then each stage, on `rgb` (after input colour); then, into `kept` when
/// given, the masks of the post stages (or the one shown).
fn stages(gpa: std.mem.Allocator, io: std.Io, image: raw.SensorImage, primary: core.Mat3, rgb: core.Image, place: mask.Place, options: Options, kept: ?*Kept) Error!void {
    const post = kept != null or options.showsPost();
    if (options.stages.len == 0 and !(post and options.post.len != 0)) return;
    const n = rgb.pixels.len;
    const planes = try gpa.alloc([]f32, options.named.len);
    defer gpa.free(planes);
    var made: usize = 0;
    defer for (planes[0..made]) |p| gpa.free(p);
    // What the light was before the exposure folded into the matrix.
    const undo = options.prescale(image);
    for (options.named, planes) |m, *plane| {
        plane.* = try gpa.alloc(f32, n);
        made += 1;
        try mask.evaluate(gpa, io, rgb, m, &.{}, undo, place, plane.*);
    }
    const scratch: []f32 = if (options.masked()) try gpa.alloc(f32, n) else &.{};
    defer gpa.free(scratch);
    var radius: ?f32 = null;
    if (options.readsBlur()) radius = try captureRadius(gpa, io, image);
    // The post stages' planes, made first: some take the mask a stage reads.
    const keeping: ?*Kept = if (kept) |k| (if (k.shown == null and !options.showsPost()) k else null) else null;
    if (keeping) |k| {
        k.planes = try gpa.alloc([]f32, options.post.len);
        for (options.post) |p| {
            k.planes[k.made] = if (p.mask != null) try gpa.alloc(f32, n) else &.{};
            k.made += 1;
        }
    }
    for (options.stages, 0..) |s, at| switch (s) {
        .sharpen => |sh| {
            // It comes before exposure: its mask and its threshold read the picture without it.
            if (sh.mask) |m| try mask.evaluate(gpa, io, rgb, m, planes, undo, place, scratch);
            var settings = sh.settings;
            if (sh.auto) if (radius) |r| {
                settings.radius = r;
            };
            try sharpen.apply(gpa, io, rgb, settings, if (sh.mask != null) scratch else null, sh.opacity, undo, place.scale);
        },
        .exposure => |e| {
            if (e.mask) |m| try mask.evaluate(gpa, io, rgb, m, planes, 1, place, scratch);
            try mask.applyExposure(io, rgb, if (e.mask != null) scratch else null, exposure.gain(e.ev), e.opacity);
        },
        .graduated => |q| {
            if (q.mask) |m| try mask.evaluate(gpa, io, rgb, m, planes, 1, place, scratch);
            try graduated.apply(io, rgb, if (q.mask != null) scratch else null, q.settings, q.opacity, place);
        },
        .vignette => |q| {
            if (q.mask) |m| try mask.evaluate(gpa, io, rgb, m, planes, 1, place, scratch);
            try vignette.apply(io, rgb, if (q.mask != null) scratch else null, q.settings, q.opacity, options.crop.framedPlace(place));
        },
        .local_contrast => |q| {
            if (q.mask) |m| try mask.evaluate(gpa, io, rgb, m, planes, 1, place, scratch);
            try local_contrast.apply(gpa, io, rgb, q.settings, if (q.mask != null) scratch else null, q.opacity, place.scale);
        },
        .colour_equalizer => |q| {
            if (q.mask) |m| try mask.evaluate(gpa, io, rgb, m, planes, 1, place, scratch);
            try colour_equalizer.apply(io, rgb, if (q.mask != null) scratch else null, q.settings, q.opacity);
        },
        .colour_grading => |q| {
            if (q.mask) |m| try mask.evaluate(gpa, io, rgb, m, planes, 1, place, scratch);
            try colour_grading.apply(io, rgb, if (q.mask != null) scratch else null, q.settings, q.opacity);
        },
        .black_white => |q| {
            if (q.mask) |m| try mask.evaluate(gpa, io, rgb, m, planes, 1, place, scratch);
            if (keeping) |k| if (q.mask != null) for (options.post, k.planes) |p, plane| {
                if (p.stage == at and p.mask != null) @memcpy(plane, scratch);
            };
            try black_white.mix(io, rgb, if (q.mask != null) scratch else null, q.mix, q.opacity);
        },
        .white_balance => |w| {
            const m = try rebalance(gpa, image, primary, w.white, w.adaptation);
            // White balance comes before exposure: its mask reads the picture without it.
            if (w.mask) |mk| try mask.evaluate(gpa, io, rgb, mk, planes, undo, place, scratch);
            try mask.applyMatrix(io, rgb, if (w.mask != null) scratch else null, m.kernel(), @splat(0), w.opacity);
        },
        .raw => |w| if (w.mask) |mk| try mask.evaluate(gpa, io, rgb, mk, planes, undo, place, scratch),
    };
    if (options.showsPost()) {
        // The last post stage's mask, read like an exposure's: the scene as the stages leave it.
        const last = options.post[options.post.len - 1];
        if (last.mask) |m| try mask.evaluate(gpa, io, rgb, m, planes, 1, place, scratch);
        if (kept) |k| if (k.show(if (last.mask != null) scratch else null)) return;
        try overlay(io, rgb, if (last.mask != null) scratch else null);
        return;
    }
    if (keeping) |k| for (options.post, k.planes) |p, plane| {
        if (p.mask) |m| if (p.stage == null) try mask.evaluate(gpa, io, rgb, m, planes, 1, place, plane);
    };
    if (options.show_mask) {
        const shown = switch (options.stages[options.stages.len - 1]) {
            inline else => |e| e.mask != null,
        };
        if (kept) |k| if (k.show(if (shown) scratch else null)) return;
        try overlay(io, rgb, if (shown) scratch else null);
    }
}

/// The picture a dim grey, `plane` (null: everywhere) yellow over it.
fn overlay(io: std.Io, rgb: core.Image, plane: ?[]const f32) Error!void {
    try mask.applyMatrix(io, rgb, null, mask.overlay.grey, @splat(0), 1);
    try mask.applyMatrix(io, rgb, plane, .{ .cols = @splat(@splat(0)) }, mask.overlay.yellow, mask.overlay.strength);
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

test "the default exposure: stops added before the edit's, and what masks read" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 64, 48);
    defer img.deinit(gpa);
    var plain = try develop(gpa, testing.io, img, .{ .ev = 1 });
    defer plain.deinit(gpa);
    img.color.baseline_exposure = 1;
    var default = try develop(gpa, testing.io, img, .{});
    defer default.deinit(gpa);
    try testing.expectEqualSlices(core.Pixel, plain.pixels, default.pixels);

    // The same light either way (+1 - 1 = 0), but a named mask reads the picture before the
    // edit's exposure: with the default one in it (+1), or without (0).
    const named = [_]mask.Mask{.{ .parts = &.{
        .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 70, 100, 100 } } } },
    } }};
    const bright = [_]Stage{.{ .exposure = .{ .ev = 1, .mask = .{ .parts = &.{.{ .op = .add, .source = .{ .plane = 0 } }} } } }};
    var shown = try develop(gpa, testing.io, img, .{ .ev = -1, .named = &named, .stages = &bright });
    defer shown.deinit(gpa);
    img.color.baseline_exposure = 0;
    var unshown = try develop(gpa, testing.io, img, .{ .named = &named, .stages = &bright });
    defer unshown.deinit(gpa);
    var brighter: usize = 0;
    for (shown.pixels, unshown.pixels) |a, b| brighter += @intFromBool(a[1] > b[1] + 0.01);
    try testing.expect(brighter > shown.pixels.len / 10);
}

test "an X-Trans sensor: a grey patch comes out grey, a part is the whole's" {
    const gpa = testing.allocator;
    var img = try greyPatch(gpa, 1200);
    defer img.deinit(gpa);
    img.cfa = .xtrans;
    for (img.pixels, 0..) |*p, i| p.* = @intFromFloat(@round(img.color.as_shot_neutral.?[img.cfa.?.at(@intCast(i % 32), @intCast(i / 32))] * 1200));
    var whole = try develop(gpa, testing.io, img, .{});
    defer whole.deinit(gpa);
    for (whole.pixels) |p| {
        try testing.expectApproxEqAbs(p[1], p[0], 2e-3);
        try testing.expectApproxEqAbs(p[1], p[2], 2e-3);
        try testing.expectApproxEqAbs(whole.pixels[0][1], p[1], 2e-3);
    }
    var prng: std.Random.DefaultPrng = .init(8);
    for (img.pixels) |*p| p.* = prng.random().intRangeAtMost(u16, 300, 1500);
    var grainy = try develop(gpa, testing.io, img, .{});
    defer grainy.deinit(gpa);
    var part = try developView(gpa, testing.io, img, .{ .area = .{ .x = 5, .y = 3, .width = 11, .height = 12 } }, .{});
    defer part.deinit(gpa);
    for (0..12) |y| for (0..11) |x| inline for (0..3) |ch| {
        try testing.expectApproxEqAbs(grainy.pixels[(y + 3) * grainy.width + x + 5][ch], part.pixels[y * part.width + x][ch], 2e-3);
    };
}

test "linear raw: a grey patch comes out as from a mosaic, a part is the whole's, half size too" {
    const gpa = testing.allocator;
    var mosaic = try greyPatch(gpa, 1200);
    defer mosaic.deinit(gpa);
    var img = mosaic;
    img.cfa = null;
    img.channels = 3;
    img.pixels = try gpa.alloc(u16, 3 * 32 * 32);
    defer gpa.free(img.pixels);
    for (img.pixels, 0..) |*p, i| p.* = @intFromFloat(@round(img.color.as_shot_neutral.?[i % 3] * 1200));
    // What works on photosites changes nothing here, asked or not.
    var want = try develop(gpa, testing.io, mosaic, .{});
    defer want.deinit(gpa);
    for ([_]Options{ .{}, .{ .denoise = .{}, .denoised = &.{.{}} } }) |o| {
        var got = try develop(gpa, testing.io, img, o);
        defer got.deinit(gpa);
        try testing.expectEqual(want.width, got.width);
        for (want.pixels, got.pixels) |a, b| inline for (0..3) |c| try testing.expectApproxEqAbs(a[c], b[c], 1e-4);
    }
    var prng: std.Random.DefaultPrng = .init(8);
    for (img.pixels) |*p| p.* = prng.random().intRangeAtMost(u16, 300, 1500);
    var whole = try develop(gpa, testing.io, img, .{});
    defer whole.deinit(gpa);
    var part = try developView(gpa, testing.io, img, .{ .area = .{ .x = 5, .y = 3, .width = 11, .height = 12 } }, .{});
    defer part.deinit(gpa);
    for (0..12) |y| for (0..11) |x| {
        try testing.expectEqual(whole.pixels[(y + 3) * whole.width + x + 5], part.pixels[y * part.width + x]);
    };
    var half = try developView(gpa, testing.io, img, .{ .width = 12, .height = 12 }, .{});
    defer half.deinit(gpa);
    try testing.expectEqual(12, half.width);
}

test "a monochrome sensor: grey whatever the balance, brighter with the light" {
    const gpa = testing.allocator;
    var img = try greyPatch(gpa, 600);
    defer img.deinit(gpa);
    img.cfa = null;
    img.color = .grey;
    for (img.pixels, 0..) |*p, i| p.* = @intCast(300 + i);
    var plain = try develop(gpa, testing.io, img, .{});
    defer plain.deinit(gpa);
    for (plain.pixels) |p| {
        try testing.expectApproxEqAbs(p[1], p[0], 1e-4);
        try testing.expectApproxEqAbs(p[1], p[2], 1e-4);
    }
    try testing.expect(plain.pixels[23 * 24][1] > plain.pixels[0][1]);
    for ([_]white_point.White{ .auto, .{ .preset = .tungsten }, .{ .custom = .{ .kelvin = 3000, .tint = 20 } } }) |white| {
        var other = try develop(gpa, testing.io, img, .{ .white = white, .adaptation = 0.5 });
        defer other.deinit(gpa);
        try testing.expectEqualSlices(core.Pixel, plain.pixels, other.pixels);
    }
}

test "files that cannot be developed say why" {
    var img = try greyPatch(testing.allocator, 600);
    defer img.deinit(testing.allocator);
    var no_matrix = img;
    no_matrix.color = .{};
    try testing.expectError(error.NoCalibration, develop(testing.allocator, testing.io, no_matrix, .{}));
    var two = img;
    two.cfa = null;
    two.channels = 2;
    two.width /= 2;
    two.active_area = .sized(16, 32);
    two.crop = .sized(16, 32);
    try testing.expectError(error.NotMosaic, develop(testing.allocator, testing.io, two, .{}));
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
            // With post stages, one masked, auto radius and output sharpening.
            const full: mask.Mask = .{ .parts = &.{} };
            const post = [_]Post{ .{ .mask = full, .opacity = 0.5 }, .{}, .{ .mask = full } };
            const auto = [_]Stage{.{ .sharpen = .{ .auto = true } }};
            var more = try develop(gpa, testing.io, img, .{ .stages = &auto, .post = &post, .output = .{} });
            more.deinit(gpa);
        }
    };
    try testing.checkAllAllocationFailures(testing.allocator, Run.run, .{});
}

/// A textured picture (noise and edges), so a demosaic that read the wrong neighbours shows.
fn texture(gpa: std.mem.Allocator, w: u32, h: u32) !raw.SensorImage {
    var img = try greyPatch(gpa, 600);
    gpa.free(img.pixels);
    img.pixels = try gpa.alloc(u16, @as(usize, w) * h);
    var prng = std.Random.DefaultPrng.init(7);
    for (img.pixels, 0..) |*v, i| {
        const edge: u16 = if ((i % w) / 9 % 2 == 0) 900 else 200;
        v.* = edge + prng.random().uintLessThan(u16, 400);
    }
    img.width = w;
    img.height = h;
    img.active_area = .sized(w, h);
    img.crop = .{ .x = 2, .y = 4, .width = w - 6, .height = h - 8 };
    return img;
}

test "a part developed alone is that part of the whole, to the bit" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 120, 96);
    defer img.deinit(gpa);
    var whole = try develop(gpa, testing.io, img, .{ .ev = 0.5 });
    defer whole.deinit(gpa);
    // Inside, against an edge of the picture, and in a corner.
    for ([_]core.Rect{
        .{ .x = 30, .y = 21, .width = 40, .height = 33 },
        .{ .x = 0, .y = 10, .width = 25, .height = 50 },
        .{ .x = 90, .y = 70, .width = 24, .height = 18 },
    }) |area| {
        var part = try developView(gpa, testing.io, img, .{ .area = area }, .{ .ev = 0.5 });
        defer part.deinit(gpa);
        try testing.expectEqual(area.width, part.width);
        for (0..area.height) |y| {
            const want = whole.row(@intCast(area.y + y))[area.x..][0..area.width];
            try testing.expectEqualSlices(core.Pixel, want, part.row(@intCast(y)));
        }
    }
}

test "retouching: a part developed alone is that part of the whole, its spots' sources read beyond it" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 120, 96);
    defer img.deinit(gpa);
    const segs = [_]core.Pixel{ .{ 0.6, 0.2, 0.75, 0.25 }, .{ 0.75, 0.25, 0.7, 0.45 }, .{ 0.7, 0.45, 0.6, 0.2 } };
    const spots = [_]retouch.Spot{
        .{ .shape = .{ .circle = .{ .centre = .{ 0.3, 0.4 }, .radius = 0.05 } }, .source = .{ 0.25, 0.1 }, .feather = 0.02 },
        .{ .shape = .{ .circle = .{ .centre = .{ 0.2, 0.7 }, .radius = 0.04 } }, .source = .{ -0.15, 0 }, .feather = 0, .mode = .clone },
        .{ .shape = .{ .path = &segs }, .source = .{ -0.2, 0.3 }, .feather = 0.01 },
    };
    const options: Options = .{ .retouch = &spots };
    var whole = try develop(gpa, testing.io, img, options);
    defer whole.deinit(gpa);
    var plain = try develop(gpa, testing.io, img, .{});
    defer plain.deinit(gpa);
    try testing.expect(!std.mem.eql(u8, std.mem.sliceAsBytes(whole.pixels), std.mem.sliceAsBytes(plain.pixels)));
    for ([_]core.Rect{
        .{ .x = 25, .y = 25, .width = 20, .height = 16 },
        .{ .x = 0, .y = 50, .width = 30, .height = 30 },
        .{ .x = 60, .y = 10, .width = 30, .height = 30 },
    }) |area| {
        var part = try developView(gpa, testing.io, img, .{ .area = area }, options);
        defer part.deinit(gpa);
        for (0..area.height) |y| {
            const want = whole.row(@intCast(area.y + y))[area.x..][0..area.width];
            for (want, part.row(@intCast(y))) |a, b| {
                const d: [4]f32 = @abs(a - b);
                try testing.expect(@max(d[0], d[1], d[2]) <= 1e-5);
            }
        }
    }
}

test "clipped lights: rebuilt, and a part developed alone is still that part of the whole" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 120, 96);
    defer img.deinit(gpa);
    // Lights of every size, some across the parts' borders, clipped in all three colours.
    for ([_][3]u32{ .{ 20, 15, 7 }, .{ 60, 40, 15 }, .{ 100, 80, 4 }, .{ 33, 70, 10 } }) |l| {
        for (l[1] - l[2]..l[1] + l[2]) |y| for (l[0] - l[2]..l[0] + l[2]) |x| {
            img.pixels[y * img.width + x] = 4095;
        };
    }
    var whole = try develop(gpa, testing.io, img, .{});
    defer whole.deinit(gpa);
    var clipped = try develop(gpa, testing.io, img, .{ .highlights = .clip });
    defer clipped.deinit(gpa);
    // The centre of the large light: neutral either way, not pink.
    const centre: [4]f32 = whole.pixels[(40 - 4) * whole.width + 60 - 2];
    const flat: [4]f32 = clipped.pixels[(40 - 4) * whole.width + 60 - 2];
    for ([_][4]f32{ centre, flat }, [_]f32{ 0.05, 1e-3 }) |p, spread| {
        try testing.expect(p[1] > 0.7);
        try testing.expect(@abs(p[0] - p[2]) < spread and @abs(p[0] - p[1]) < spread);
    }
    for ([_]core.Rect{
        .{ .x = 30, .y = 21, .width = 40, .height = 33 },
        .{ .x = 0, .y = 10, .width = 25, .height = 50 },
        .{ .x = 90, .y = 70, .width = 24, .height = 18 },
    }) |area| {
        var part = try developView(gpa, testing.io, img, .{ .area = area }, .{});
        defer part.deinit(gpa);
        for (0..area.height) |y| {
            const want = whole.row(@intCast(area.y + y))[area.x..][0..area.width];
            try testing.expectEqualSlices(core.Pixel, want, part.row(@intCast(y)));
        }
    }
}

test "a smaller view: superpixels at half size or less, the demosaic above" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 120, 96);
    defer img.deinit(gpa);
    const crop = img.crop;
    const half = try (View{ .width = crop.width / 3, .height = crop.height / 3 }).resolve(img);
    try testing.expect(half.half);
    const near = try (View{ .width = crop.width - 10, .height = crop.height - 10 }).resolve(img);
    try testing.expect(!near.half);
    for ([_]View{ .{ .width = 30, .height = 21 }, .{ .width = crop.width - 10, .height = crop.height - 10 } }) |v| {
        var small = try developView(gpa, testing.io, img, v, .{});
        defer small.deinit(gpa);
        try testing.expectEqual(v.width, small.width);
        try testing.expectEqual(v.height, small.height);
        for (small.pixels) |px| for (@as([4]f32, px)[0..3]) |c| try testing.expect(c >= 0 and c <= 1);
    }
    // Out of the picture, or larger than the area.
    for ([_]View{
        .{ .area = .{ .x = 100, .y = 0, .width = 20, .height = 10 } },
        .{ .area = .{ .x = 0, .y = 0, .width = 10, .height = 10 }, .width = 11 },
        .{ .width = crop.width + 1 },
    }) |v| try testing.expectError(error.OutOfBounds, v.resolve(img));
}

test "a part shown at half its size is the whole's, denoised to its edges" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 480, 400);
    defer img.deinit(gpa);
    // Noise for the denoise to take out.
    var prng: std.Random.DefaultPrng = .init(7);
    for (img.pixels) |*px| px.* +|= prng.random().uintLessThan(u16, 60);
    const c = img.crop;
    const w = c.width / 4 * 2;
    const h = c.height / 4 * 2;
    const made: Making = .{ .denoise = .{} };
    var whole = try base(gpa, testing.io, img, .{ .area = .sized(2 * w, 2 * h), .width = w, .height = h }, made);
    defer whole.deinit(gpa);
    const at: core.Rect = .{ .x = 180, .y = 140, .width = 80, .height = 60 };
    const view: View = .{ .area = at, .width = 40, .height = 30 };
    const r = try view.resolve(img);
    try testing.expect(r.half and r.developed.x < r.area.x and r.developed.bottom() > r.area.bottom());
    try testing.expect((r.area.x - r.developed.x) % 2 == 0 and (r.area.y - r.developed.y) % 2 == 0);
    var part = try base(gpa, testing.io, img, view, made);
    defer part.deinit(gpa);
    for (0..30) |y| for (0..40) |x| {
        const want: [4]f32 = whole.pixels[(y + 70) * whole.width + x + 90];
        const got: [4]f32 = part.pixels[y * part.width + x];
        for (want, got) |a, b| try testing.expectApproxEqAbs(a, b, 1e-5);
    };
}

test "base then finish is develop, and finish leaves the base as it was" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 64, 48);
    defer img.deinit(gpa);
    var b = try base(gpa, testing.io, img, .{}, .{ .highlights = .reconstruct });
    defer b.deinit(gpa);
    const copy = try gpa.dupe(core.Pixel, b.pixels);
    defer gpa.free(copy);
    var once = try develop(gpa, testing.io, img, .{ .ev = -1 });
    defer once.deinit(gpa);
    var a = try finish(gpa, testing.io, img, b, try (View{}).resolve(img), .{ .ev = -1 });
    defer a.deinit(gpa);
    try testing.expectEqualSlices(core.Pixel, once.pixels, a.pixels);
    try testing.expectEqualSlices(core.Pixel, copy, b.pixels);
}

test "a view's place: each pixel where the upright picture has it, every orientation and view" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 40, 30);
    defer img.deinit(gpa);
    const crop = img.crop;
    for (std.enums.values(core.Orientation)) |o| {
        img.orientation = o;
        // The whole picture: pixel (x, y)'s centre lands on that of the pixel `map` gives.
        const p = (try (View{}).resolve(img)).place(img);
        const up = o.size(crop.width, crop.height);
        try testing.expectEqual([2]f64{ @floatFromInt(up[0]), @floatFromInt(up[1]) }, p.size);
        for (0..crop.height) |y| for (0..crop.width) |x| {
            const want = o.map(@intCast(x), @intCast(y), crop.width, crop.height);
            const fx: f64 = @floatFromInt(x);
            const fy: f64 = @floatFromInt(y);
            try testing.expectApproxEqAbs(@as(f64, @floatFromInt(want[0])) + 0.5, p.m[0] * fx + p.m[1] * fy + p.m[2], 1e-9);
            try testing.expectApproxEqAbs(@as(f64, @floatFromInt(want[1])) + 0.5, p.m[3] * fx + p.m[4] * fy + p.m[5], 1e-9);
        };
        // A part: its pixels are the whole's, shifted.
        const area: core.Rect = .{ .x = 5, .y = 3, .width = 12, .height = 9 };
        const q = (try (View{ .area = area }).resolve(img)).place(img);
        const want = o.map(area.x + 2, area.y + 4, crop.width, crop.height);
        try testing.expectApproxEqAbs(@as(f64, @floatFromInt(want[0])) + 0.5, q.m[0] * 2 + q.m[1] * 4 + q.m[2], 1e-9);
        try testing.expectApproxEqAbs(@as(f64, @floatFromInt(want[1])) + 0.5, q.m[3] * 2 + q.m[4] * 4 + q.m[5], 1e-9);
        // Smaller: a third of the size spans the same picture (corner to corner).
        const r = try (View{ .width = crop.width / 3, .height = crop.height / 3 }).resolve(img);
        const s = r.place(img);
        const w: f64 = @floatFromInt(r.width);
        const h: f64 = @floatFromInt(r.height);
        const ends = [2][2]f64{ .{ s.m[0] * -0.5 + s.m[1] * -0.5 + s.m[2], s.m[3] * -0.5 + s.m[4] * -0.5 + s.m[5] }, .{ s.m[0] * (w - 0.5) + s.m[1] * (h - 0.5) + s.m[2], s.m[3] * (w - 0.5) + s.m[4] * (h - 0.5) + s.m[5] } };
        for (0..2) |axis| {
            try testing.expectApproxEqAbs(@as(f64, 0), @min(ends[0][axis], ends[1][axis]), 1e-9);
            try testing.expectApproxEqAbs(s.size[axis], @max(ends[0][axis], ends[1][axis]), 1e-9);
        }
        try testing.expectApproxEqAbs(@as(f32, 1.0 / 3.0), s.scale, 0.01);
    }
}

test "crop: a framed view's pixels lie where the crop puts them, every orientation and angle" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 40, 30);
    defer img.deinit(gpa);
    for (std.enums.values(core.Orientation)) |o| {
        img.orientation = o;
        const up = o.size(img.crop.width, img.crop.height);
        for ([_]crop_kernel.Crop{
            .{ .x = 0.4, .y = 0.55, .width = 0.5, .height = 0.6 },
            .{ .angle = 7, .x = 0.5, .y = 0.5, .width = 0.6, .height = 0.5 },
            .{ .angle = -12, .x = 0.45, .y = 0.5, .width = 0.5, .height = 0.5 },
        }) |c0| {
            const c = c0.fitted(up[0], up[1]);
            const kept = framedSize(img, c);
            const view = try framedView(img, c, .{}, 0, 0);
            const r = try view.resolve(img);
            const sensor = o.size(kept[0], kept[1]);
            try testing.expectEqual(sensor, [2]u32{ r.width, r.height });
            const pl = r.place(img);
            for ([_][2]u32{ .{ 0, 0 }, .{ 3, 5 }, .{ sensor[0] - 1, sensor[1] - 1 } }) |at| {
                const u = o.map(at[0], at[1], sensor[0], sensor[1]);
                const want = c.toPicture(up[0], up[1], .{ @as(f64, @floatFromInt(u[0])) + 0.5, @as(f64, @floatFromInt(u[1])) + 0.5 });
                const fx: f64 = @floatFromInt(at[0]);
                const fy: f64 = @floatFromInt(at[1]);
                try testing.expectApproxEqAbs(want[0], pl.m[0] * fx + pl.m[1] * fy + pl.m[2], 1e-6);
                try testing.expectApproxEqAbs(want[1], pl.m[3] * fx + pl.m[4] * fy + pl.m[5], 1e-6);
            }
        }
    }
}

test "crop: unturned, the kept part is that part of the whole, to the bit; turned, it is read" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 64, 48);
    defer img.deinit(gpa);
    var whole = try develop(gpa, testing.io, img, .{});
    defer whole.deinit(gpa);
    const c: crop_kernel.Crop = .{ .x = 0.5, .y = 0.5, .width = 0.5, .height = 0.5 };
    var part = try develop(gpa, testing.io, img, .{ .crop = c });
    defer part.deinit(gpa);
    const at = c.rect(img.crop.width, img.crop.height);
    try testing.expectEqual(at[2], part.width);
    try testing.expectEqual(at[3], part.height);
    for (0..part.height) |y| {
        const want = whole.row(@intCast(at[1] + y))[at[0]..][0..part.width];
        try testing.expectEqualSlices(core.Pixel, want, part.row(@intCast(y)));
    }
    // Turned: within range, and the whole turned shows dark corners.
    var turned = try develop(gpa, testing.io, img, .{ .crop = .{ .angle = 10, .width = 0.6, .height = 0.6 } });
    defer turned.deinit(gpa);
    for (turned.pixels) |px| inline for (0..3) |ch| try testing.expect(px[ch] >= 0 and px[ch] <= 1);
    var spilled = try develop(gpa, testing.io, img, .{ .crop = crop_kernel.Crop.turned(20, img.crop.width, img.crop.height) });
    defer spilled.deinit(gpa);
    try testing.expect(spilled.width > img.crop.width and spilled.height > img.crop.height);
    const corner = spilled.row(0)[0];
    try testing.expect(corner[0] < 0.01 and corner[1] < 0.01 and corner[2] < 0.01);
    const mid = spilled.row(spilled.height / 2)[spilled.width / 2];
    try testing.expect(mid[1] > 0.05);
}

test "drawn masks: a part developed alone is that part of the whole" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 120, 96);
    defer img.deinit(gpa);
    img.orientation = .rotate_90_cw;
    const drawn = [_]Stage{
        .{ .exposure = .{ .ev = 1.5, .mask = .{ .parts = &.{
            .{ .op = .add, .source = .{ .shape = .{ .gradient = .{ .from = .{ 0.2, 0.9 }, .to = .{ 0.4, 0.1 } } } } },
            .{ .op = .subtract, .source = .{ .shape = .{ .ellipse = .{ .centre = .{ 0.5, 0.4 }, .radii = .{ 0.2, 0.1 }, .angle = 25, .feather = 0.4 } } } },
        } } } },
    };
    const options: Options = .{ .stages = &drawn };
    var whole = try develop(gpa, testing.io, img, options);
    defer whole.deinit(gpa);
    var plain = try develop(gpa, testing.io, img, .{});
    defer plain.deinit(gpa);
    var moved: usize = 0;
    for (whole.pixels, plain.pixels) |a, b| moved += @intFromBool(@reduce(.Max, @abs(a - b)) > 0.01);
    try testing.expect(moved > whole.pixels.len / 10);
    const area: core.Rect = .{ .x = 30, .y = 21, .width = 40, .height = 33 };
    var part = try developView(gpa, testing.io, img, .{ .area = area }, options);
    defer part.deinit(gpa);
    for (0..area.height) |y| {
        const want = whole.row(@intCast(area.y + y))[area.x..][0..area.width];
        for (want, part.row(@intCast(y))) |a, b| try testing.expect(@reduce(.Max, @abs(a - b)) <= 1e-5);
    }
}

/// `greyPatch` lit by `light` instead of D65; the camera still balanced it for D65.
fn litPatch(gpa: std.mem.Allocator, light: core.color.Xy) !raw.SensorImage {
    var img = try greyPatch(gpa, 600);
    const xyz = core.color.xyzOf(light, 1);
    const cfa = img.cfa.?;
    for (0..img.height) |y| for (0..img.width) |x| {
        img.pixels[y * img.width + x] = @intFromFloat(@round(xyz[cfa.at(@intCast(x), @intCast(y))] * 600));
    };
    return img;
}

fn centreOf(img: core.Image) [4]f32 {
    return img.pixels[(img.height / 2) * img.width + img.width / 2];
}

test "white balance: a grey under incandescent light comes out grey when balanced for it" {
    const gpa = testing.allocator;
    var img = try litPatch(gpa, core.color.illuminant.a);
    defer img.deinit(gpa);
    var shot = try develop(gpa, testing.io, img, .{});
    defer shot.deinit(gpa);
    const warm = centreOf(shot);
    try testing.expect(warm[0] > warm[2] + 0.1);
    for ([_]white_point.White{
        .{ .preset = .tungsten },
        .{ .custom = .{ .kelvin = 2856, .tint = 0 } },
        .auto,
    }) |white| {
        var out = try develop(gpa, testing.io, img, .{ .white = white });
        defer out.deinit(gpa);
        const p = centreOf(out);
        try testing.expectApproxEqAbs(p[0], p[1], 0.01);
        try testing.expectApproxEqAbs(p[2], p[1], 0.01);
    }
    // Not adapted at all, the light keeps its colour; half way, half of it.
    var none = try develop(gpa, testing.io, img, .{ .white = .{ .preset = .tungsten }, .adaptation = 0 });
    defer none.deinit(gpa);
    var half = try develop(gpa, testing.io, img, .{ .white = .{ .preset = .tungsten }, .adaptation = 0.5 });
    defer half.deinit(gpa);
    const n = centreOf(none);
    const h = centreOf(half);
    try testing.expect(n[0] > n[2] + 0.1);
    try testing.expect(h[0] - h[2] > 0.02 and h[0] - h[2] < n[0] - n[2]);
}

test "white balance: the shot's own white, given as a temperature, changes nothing" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 64, 48);
    defer img.deinit(gpa);
    var shot = try develop(gpa, testing.io, img, .{});
    defer shot.deinit(gpa);
    const tt = core.color.temperatureTint(try input_color.whiteOf(img.color, .{ .neutral = img.color.as_shot_neutral.? }));
    var same = try develop(gpa, testing.io, img, .{ .white = .{ .custom = .{ .kelvin = @floatCast(tt.kelvin), .tint = @floatCast(tt.tint) } } });
    defer same.deinit(gpa);
    for (shot.pixels, same.pixels) |a, b| try testing.expect(@reduce(.Max, @abs(a - b)) < 2e-3);
}

test "white balance through a mask: only its part changes, and a part developed alone matches" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 120, 96);
    defer img.deinit(gpa);
    img.orientation = .rotate_270_cw;
    const lamp = [_]Stage{.{ .white_balance = .{
        .white = .{ .preset = .tungsten },
        .mask = .{ .parts = &.{.{ .op = .add, .source = .{ .shape = .{ .ellipse = .{ .centre = .{ 0.3, 0.3 }, .radii = .{ 0.15, 0.15 }, .angle = 0, .feather = 0.2 } } } }} },
        .opacity = 0.9,
    } }};
    const options: Options = .{ .white = .auto, .stages = &lamp };
    var whole = try develop(gpa, testing.io, img, options);
    defer whole.deinit(gpa);
    var plain = try develop(gpa, testing.io, img, .{ .white = .auto });
    defer plain.deinit(gpa);
    // Some of the picture changes, bluer (the light taken as warmer is made up for); not all.
    var changed: usize = 0;
    var bluer: usize = 0;
    for (whole.pixels, plain.pixels) |a, b| {
        if (@reduce(.Max, @abs(a - b)) > 0.01) changed += 1;
        if (a[2] - a[0] > b[2] - b[0] + 0.01) bluer += 1;
    }
    try testing.expect(changed > whole.pixels.len / 50 and changed < whole.pixels.len / 2);
    try testing.expect(bluer * 10 > changed * 9);
    const area: core.Rect = .{ .x = 30, .y = 21, .width = 40, .height = 33 };
    var part = try developView(gpa, testing.io, img, .{ .area = area }, options);
    defer part.deinit(gpa);
    for (0..area.height) |y| {
        const want = whole.row(@intCast(area.y + y))[area.x..][0..area.width];
        for (want, part.row(@intCast(y))) |a, b| try testing.expect(@reduce(.Max, @abs(a - b)) <= 1e-5);
    }
}

test "black and white: grey from the mix; the finish through the mask the mix read, not one read after it" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 96, 80);
    defer img.deinit(gpa);
    const colourful: mask.Mask = .{ .parts = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .chroma, .points = .{ 1, 3, 101, 101 } } } }} };
    const mix = [_]Stage{.{ .black_white = .{ .mix = .{}, .mask = colourful } }};
    var grey = try develop(gpa, testing.io, img, .{ .stages = &mix });
    defer grey.deinit(gpa);
    var plain = try develop(gpa, testing.io, img, .{});
    defer plain.deinit(gpa);
    // The mask takes most pixels: those turn grey.
    var greyed: usize = 0;
    for (grey.pixels, plain.pixels) |a, b| {
        if (@abs(a[0] - a[1]) < 1e-3 and @abs(a[1] - a[2]) < 1e-3 and @reduce(.Max, @abs(a - b)) > 1e-3) greyed += 1;
    }
    try testing.expect(greyed > grey.pixels.len / 2);
    const fade: black_white.Finish = .{ .fade = 1 };
    const linked = [_]Post{.{ .finish = fade, .mask = colourful, .stage = 0 }};
    const after = [_]Post{.{ .finish = fade, .mask = colourful }};
    var finished = try develop(gpa, testing.io, img, .{ .stages = &mix, .post = &linked });
    defer finished.deinit(gpa);
    var unmatched = try develop(gpa, testing.io, img, .{ .stages = &mix, .post = &after });
    defer unmatched.deinit(gpa);
    // Through the mix's own mask, the blacks are lifted where it greyed the picture; read after
    // the mix, the colour range finds little colour left: little is lifted.
    var lifted: usize = 0;
    var missed: usize = 0;
    for (finished.pixels, unmatched.pixels, grey.pixels) |a, u, g| {
        if (a[1] > g[1] + 0.01) lifted += 1;
        if (u[1] > g[1] + 0.01) missed += 1;
    }
    try testing.expect(lifted > grey.pixels.len / 2);
    try testing.expect(missed * 4 < lifted);
    // A part developed alone agrees with the whole.
    const area: core.Rect = .{ .x = 20, .y = 14, .width = 40, .height = 30 };
    var part = try developView(gpa, testing.io, img, .{ .area = area }, .{ .stages = &mix, .post = &linked });
    defer part.deinit(gpa);
    for (0..area.height) |y| {
        const want = finished.row(@intCast(area.y + y))[area.x..][0..area.width];
        for (want, part.row(@intCast(y))) |a, b| try testing.expect(@reduce(.Max, @abs(a - b)) <= 1e-5);
    }
}

test "capture sharpening: sharper, and a part developed alone is the whole's away from its border" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 320, 260);
    defer img.deinit(gpa);
    const sharp = [_]Stage{.{ .sharpen = .{ .settings = .{ .threshold = 0 } } }};
    const options: Options = .{ .ev = 0.5, .stages = &sharp };
    var whole = try develop(gpa, testing.io, img, options);
    defer whole.deinit(gpa);
    var plain = try develop(gpa, testing.io, img, .{ .ev = 0.5 });
    defer plain.deinit(gpa);
    // The stripes' edges are steeper: more difference between neighbours.
    var a: f64 = 0;
    var b: f64 = 0;
    for (0..whole.height) |y| for (1..whole.width) |x| {
        a += @abs(whole.row(@intCast(y))[x][1] - whole.row(@intCast(y))[x - 1][1]);
        b += @abs(plain.row(@intCast(y))[x][1] - plain.row(@intCast(y))[x - 1][1]);
    };
    try testing.expect(a > b * 1.05);
    const area: core.Rect = .{ .x = 60, .y = 51, .width = 190, .height = 150 };
    var part = try developView(gpa, testing.io, img, .{ .area = area }, options);
    defer part.deinit(gpa);
    // The part's border reads no neighbours beyond it: the deconvolution reaches 2·10·3 + 1
    // pixels (radius 0.7: three taps), so only that far inside is it the whole's, to the bit.
    const border = 2 * (sharpen.Settings{}).iterations * 3 + 1;
    for (border..area.height - border) |y| {
        const want = whole.row(@intCast(area.y + y))[area.x..][border .. area.width - border];
        try testing.expectEqualSlices(core.Pixel, want, part.row(@intCast(y))[border .. area.width - border]);
    }
    // Nearer the border it may differ (by design, as feathered masks).
    var near: usize = 0;
    for (0..area.width) |x| near += @intFromBool(@reduce(.Max, @abs(whole.row(area.y)[area.x + x] - part.row(0)[x])) > 1e-6);
    try testing.expect(near > 0);
}

/// How much neighbouring pixels differ, along rows, in green.
fn roughness(img: core.Image) f64 {
    var sum: f64 = 0;
    for (0..img.height) |y| for (1..img.width) |x| {
        sum += @abs(img.row(@intCast(y))[x][1] - img.row(@intCast(y))[x - 1][1]);
    };
    return sum;
}

test "sharpening after AgX: through a mask read before it; shown, it only shows its mask" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 160, 120);
    defer img.deinit(gpa);
    var plain = try develop(gpa, testing.io, img, .{});
    defer plain.deinit(gpa);
    const everywhere = [_]Post{.{ .settings = .{ .amount = 2, .radius = 1.5 } }};
    var sharp = try develop(gpa, testing.io, img, .{ .post = &everywhere });
    defer sharp.deinit(gpa);
    try testing.expect(roughness(sharp) > roughness(plain) * 1.05);
    // The same through an empty mask (the top half of the picture, no light there), then
    // through a full one at half opacity: in between.
    const none: mask.Mask = .{ .parts = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 200, 200, 200, 200 } } } }} };
    const masked = [_]Post{.{ .settings = everywhere[0].settings, .mask = none }};
    var spared = try develop(gpa, testing.io, img, .{ .post = &masked });
    defer spared.deinit(gpa);
    try testing.expectEqualSlices(core.Pixel, plain.pixels, spared.pixels);
    const half = [_]Post{.{ .settings = everywhere[0].settings, .mask = .{ .parts = &.{} }, .opacity = 0.5 }};
    var between = try develop(gpa, testing.io, img, .{ .post = &half });
    defer between.deinit(gpa);
    const r = roughness(between);
    try testing.expect(r > roughness(plain) and r < roughness(sharp));
    // Shown: the overlay, no sharpening.
    var shown = try develop(gpa, testing.io, img, .{ .post = &half, .show_mask = true });
    defer shown.deinit(gpa);
    var shown_exposure = try develop(gpa, testing.io, img, .{ .stages = &.{.{ .exposure = .{ .ev = 0, .mask = .{ .parts = &.{} }, .opacity = 0.5 } }}, .show_mask = true });
    defer shown_exposure.deinit(gpa);
    try testing.expectEqualSlices(core.Pixel, shown_exposure.pixels, shown.pixels);
}

test "output sharpening in the result's own pixels: it acts on a small view, the edit's does not" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 320, 240);
    defer img.deinit(gpa);
    const small: View = .{ .width = 80, .height = 60 };
    var plain = try developView(gpa, testing.io, img, small, .{});
    defer plain.deinit(gpa);
    // A radius of 0.8 in full-size pixels is 0.2 at a quarter of the size: under the smallest.
    const edit = [_]Post{.{ .settings = .{ .amount = 2, .radius = 0.8 } }};
    var scaled = try developView(gpa, testing.io, img, small, .{ .post = &edit });
    defer scaled.deinit(gpa);
    try testing.expectEqualSlices(core.Pixel, plain.pixels, scaled.pixels);
    var output = try developView(gpa, testing.io, img, small, .{ .output = .{ .amount = 2, .radius = 0.8 } });
    defer output.deinit(gpa);
    try testing.expect(roughness(output) > roughness(plain) * 1.02);
}

test "capture sharpening's auto radius: the settings' when the photo shows no points" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 160, 120);
    defer img.deinit(gpa);
    try testing.expectEqual(@as(?f32, null), try captureRadius(gpa, testing.io, img));
    const auto = [_]Stage{.{ .sharpen = .{ .settings = .{ .radius = 0.9 }, .auto = true } }};
    const fixed = [_]Stage{.{ .sharpen = .{ .settings = .{ .radius = 0.9 } } }};
    var a = try develop(gpa, testing.io, img, .{ .stages = &auto });
    defer a.deinit(gpa);
    var b = try develop(gpa, testing.io, img, .{ .stages = &fixed });
    defer b.deinit(gpa);
    try testing.expectEqualSlices(core.Pixel, b.pixels, a.pixels);
    try testing.expect((Options{ .stages = &auto }).readsBlur() and !(Options{ .stages = &fixed }).readsBlur());
}

/// `texture` without its stripes, light from dark on the left to bright on the right, with
/// noise that grows with the light, as a sensor's does.
fn noisy(gpa: std.mem.Allocator, w: u32, h: u32) !raw.SensorImage {
    const img = try texture(gpa, w, h);
    var prng = std.Random.DefaultPrng.init(0xD1);
    for (img.pixels, 0..) |*v, i| {
        const level: f32 = 100 + 2500 * @as(f32, @floatFromInt(i % w)) / @as(f32, @floatFromInt(w));
        v.* = @intFromFloat(std.math.clamp(level + @sqrt(level) * 2 * prng.random().floatNorm(f32), 0, 4095));
    }
    return img;
}

test "masked denoise: everywhere it is the denoise, through an empty mask nothing, between in part" {
    const gpa = testing.allocator;
    var img = try noisy(gpa, 420, 300);
    defer img.deinit(gpa);
    try testing.expect(try denoise.readModel(gpa, testing.io, img) != null);
    const strong: denoise.Settings = .{ .luminance = 1, .strength = 1.5 };
    var plain = try develop(gpa, testing.io, img, .{});
    defer plain.deinit(gpa);
    var main = try develop(gpa, testing.io, img, .{ .denoise = strong });
    defer main.deinit(gpa);
    try testing.expect(roughness(main) < roughness(plain) * 0.9);
    // Everywhere, at full opacity: the denoise itself.
    var every = try develop(gpa, testing.io, img, .{ .denoised = &.{.{ .settings = strong }} });
    defer every.deinit(gpa);
    for (main.pixels, every.pixels) |a, b| try testing.expect(@reduce(.Max, @abs(a - b)) <= 1e-5);
    // Over the main denoise, it takes the place of it: from the mosaic as it was.
    var over = try develop(gpa, testing.io, img, .{ .denoise = .{ .luminance = 0.3 }, .denoised = &.{.{ .settings = strong }} });
    defer over.deinit(gpa);
    for (main.pixels, over.pixels) |a, b| try testing.expect(@reduce(.Max, @abs(a - b)) <= 1e-5);
    // Through a mask on no light: nothing.
    const none: mask.Mask = .{ .parts = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 200, 200, 200, 200 } } } }} };
    var spared = try develop(gpa, testing.io, img, .{ .denoised = &.{.{ .settings = strong, .mask = none }} });
    defer spared.deinit(gpa);
    try testing.expectEqualSlices(core.Pixel, plain.pixels, spared.pixels);
    // Through the picture's right half (a gradient), with a named mask kept apart.
    const right: mask.Mask = .{ .parts = &.{.{ .op = .add, .source = .{ .shape = .{ .gradient = .{ .from = .{ 0.45, 0 }, .to = .{ 0.55, 0 } } } } }} };
    const options: Options = .{ .denoised = &.{.{ .settings = strong, .mask = .{ .parts = &.{.{ .op = .add, .source = .{ .plane = 0 } }} } }}, .raw_named = &.{right} };
    var half = try develop(gpa, testing.io, img, options);
    defer half.deinit(gpa);
    const w = half.width;
    var left_same: usize = 0;
    var right_same: usize = 0;
    for (0..half.height) |y| for (0..w) |x| {
        const i = y * w + x;
        const near_main = @reduce(.Max, @abs(half.pixels[i] - main.pixels[i])) <= 1e-5;
        const near_plain = @reduce(.Max, @abs(half.pixels[i] - plain.pixels[i])) <= 1e-5;
        if (x < w / 3 and near_plain) left_same += 1;
        if (x > 2 * w / 3 and near_main) right_same += 1;
    };
    // The demosaic reads a few neighbours: all but the edges between.
    try testing.expect(left_same > (w / 3 - 8) * half.height and right_same > (w / 3 - 8) * half.height);
    // A part developed alone: the whole's.
    try testing.expect(marginOf(null) % 2 == 0 and marginOf(.xtrans) % 2 == 0);
    const area: core.Rect = .{ .x = 100, .y = 80, .width = 70, .height = 50 };
    var part = try developView(gpa, testing.io, img, .{ .area = area }, options);
    defer part.deinit(gpa);
    for (0..area.height) |y| {
        const want = half.row(@intCast(area.y + y))[area.x..][0..area.width];
        for (want, part.row(@intCast(y))) |a, b| try testing.expect(@reduce(.Max, @abs(a - b)) <= 1e-4);
    }
}

/// `noisy`, sixteen times darker: underexposed, nothing near white at the camera's exposure.
fn dark(gpa: std.mem.Allocator, w: u32, h: u32) !raw.SensorImage {
    const img = try noisy(gpa, w, h);
    for (img.pixels) |*v| v.* /= 16;
    return img;
}

test "masked denoise: its mask reads the picture's own exposure, as its view and share do" {
    const gpa = testing.allocator;
    var img = try dark(gpa, 420, 300);
    defer img.deinit(gpa);
    // The "Highlights" start: nothing so light at the camera's exposure, some at +4 stops.
    const light: mask.Mask = .{ .parts = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 55, 75, 100, 100 } } } }} };
    const masked = [_]MaskedDenoise{.{ .settings = .{ .luminance = 1, .strength = 1.5 }, .mask = light }};
    var shares: [1]f32 = undefined;
    // At the camera's exposure: nothing selected, nothing done.
    try maskedShares(gpa, testing.io, img, .{ .masked = &masked }, 128, &shares);
    try testing.expectEqual(@as(f32, 0), shares[0]);
    var plain = try develop(gpa, testing.io, img, .{});
    defer plain.deinit(gpa);
    var spared = try develop(gpa, testing.io, img, .{ .denoised = &masked });
    defer spared.deinit(gpa);
    try testing.expectEqualSlices(core.Pixel, plain.pixels, spared.pixels);
    // Brightened by the picture's own exposure: the light part selected and denoised; stops
    // added after it (`ev`) do not move the mask.
    const options: Options = .{ .exposure = 4, .denoised = &masked };
    try maskedShares(gpa, testing.io, img, options.making(), 128, &shares);
    try testing.expect(shares[0] > 0.05 and shares[0] < 0.95);
    var bright = try develop(gpa, testing.io, img, .{ .exposure = 4 });
    defer bright.deinit(gpa);
    var denoised = try develop(gpa, testing.io, img, options);
    defer denoised.deinit(gpa);
    try testing.expect(roughness(denoised) < roughness(bright) * 0.95);
    var moved = options;
    moved.ev = -2;
    try testing.expect(moved.making().key().eql(options.making().key()));
    // The mask view reads the same light: yellow where the denoise acts.
    var shown_options: Options = .{ .exposure = 4, .stages = &.{.{ .raw = .{ .mask = light } }}, .show_mask = true };
    try testing.expectEqual(@as(f32, 1), shown_options.prescale(img));
    var shown = try develop(gpa, testing.io, img, shown_options);
    defer shown.deinit(gpa);
    shown_options.exposure = null;
    var unseen = try develop(gpa, testing.io, img, shown_options);
    defer unseen.deinit(gpa);
    var yellow: usize = 0;
    var none: usize = 0;
    for (shown.pixels) |p| yellow += @intFromBool(p[2] < p[1] * 0.8);
    for (unseen.pixels) |p| none += @intFromBool(p[2] < p[1] * 0.8);
    try testing.expect(yellow > shown.pixels.len / 20);
    try testing.expectEqual(@as(usize, 0), none);
}

test "masked denoise: shares end cleanly when allocations fail" {
    const Run = struct {
        fn run(gpa: std.mem.Allocator, img: raw.SensorImage) !void {
            const named = [_]mask.Mask{.{ .parts = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 10, 20, 100, 100 } } } }} }};
            const m: mask.Mask = .{ .parts = &.{.{ .op = .add, .source = .{ .plane = 0 } }}, .refine = .{ .feather = 2 } };
            var shares: [2]f32 = undefined;
            try maskedShares(gpa, testing.io, img, .{ .masked = &.{ .{ .mask = m }, .{} }, .named = &named }, 40, &shares);
            try testing.expectEqual(@as(f32, 1), shares[1]);
        }
    };
    var img = try noisy(testing.allocator, 110, 100);
    defer img.deinit(testing.allocator);
    try testing.checkAllAllocationFailures(testing.allocator, Run.run, .{img});
}

test "masked denoise: the cache key tells makings apart, and holds no pointers" {
    const s: denoise.Settings = .{};
    const a: Making = .{ .masked = &.{.{ .settings = s }} };
    const copy = [_]MaskedDenoise{.{ .settings = s }};
    const b: Making = .{ .masked = &copy };
    try testing.expect(a.key().eql(b.key()));
    try testing.expect(!a.key().eql((Making{ .masked = &.{.{ .settings = s, .opacity = 0.5 }} }).key()));
    try testing.expect(!a.key().eql((Making{ .masked = a.masked, .white = .auto }).key()));
    try testing.expect(!a.key().eql((Making{ .masked = a.masked, .exposure = 1 }).key()));
    try testing.expect(!a.key().eql((Making{}).key()));
    // Without masked denoising the balance does not matter.
    try testing.expect((Making{}).key().eql((Making{ .white = .auto }).key()));
    try testing.expect((Options{ .white = .auto }).making().key().eql((Making{}).key()));
}

test "masked denoise: failing allocations end cleanly" {
    const Run = struct {
        fn run(gpa: std.mem.Allocator, img: raw.SensorImage) !void {
            const m: mask.Mask = .{ .parts = &.{.{ .op = .add, .source = .{ .plane = 0 } }}, .refine = .{ .feather = 2 } };
            const named = [_]mask.Mask{.{ .parts = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 10, 20, 100, 100 } } } }} }};
            var out = try develop(gpa, testing.io, img, .{ .denoise = .{}, .denoised = &.{ .{ .mask = m }, .{ .opacity = 0.5 } }, .raw_named = &named });
            out.deinit(gpa);
        }
    };
    var img = try noisy(testing.allocator, 110, 100);
    defer img.deinit(testing.allocator);
    try testing.checkAllAllocationFailures(testing.allocator, Run.run, .{img});
}

test "mask thumbnails: the mask shown, small and upright; the base kept while its making stays" {
    const gpa = testing.allocator;
    var img = try noisy(gpa, 240, 160);
    defer img.deinit(gpa);
    const size = thumbSize(img, .{ 44, 30 });
    try testing.expectEqual([2]u32{ 44, 29 }, size);
    // The light rises left to right: a mask of the highlights is dark at the left, light at the
    // right; one without a range is the whole picture.
    const lights: mask.Mask = .{ .parts = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 40, 60, 100, 100 } } } }} };
    const shows = [_]Options{
        .{ .stages = &.{.{ .exposure = .{ .ev = 1, .mask = lights } }}, .show_mask = true },
        .{ .stages = &.{.{ .exposure = .{ .ev = 1 } }}, .show_mask = true },
    };
    var a: [44 * 29]u8 = undefined;
    var b: [44 * 29]u8 = undefined;
    var cache: ?ThumbBase = null;
    defer if (cache) |*c| c.deinit(gpa);
    try maskThumbs(gpa, testing.io, img, size, &shows, &.{ &a, &b }, &cache);
    const row = 14 * 44;
    try testing.expect(a[row + 2] < 64 and a[row + 41] > 192);
    for (b) |v| try testing.expectEqual(@as(u8, 255), v);
    // Again: the same base, the same result.
    const kept = cache.?.rgb.pixels.ptr;
    var again: [44 * 29]u8 = undefined;
    try maskThumbs(gpa, testing.io, img, size, shows[0..1], &.{&again}, &cache);
    try testing.expectEqual(kept, cache.?.rgb.pixels.ptr);
    try testing.expectEqualSlices(u8, &a, &again);
    // Upright: turned a quarter, the dark side is at the top.
    img.orientation = .rotate_90_cw;
    const turned = thumbSize(img, .{ 44, 30 });
    try testing.expectEqual(@as(u32, 30), turned[1]);
    try testing.expect(turned[0] < 22);
    var t: [22 * 30]u8 = undefined;
    const tw = turned[0];
    try maskThumbs(gpa, testing.io, img, turned, shows[0..1], &.{t[0 .. tw * 30]}, &cache);
    try testing.expect(t[tw / 2] < 64 and t[29 * tw + tw / 2] > 192);
}

test "mask thumbnails end cleanly when allocations fail" {
    const Run = struct {
        fn run(gpa: std.mem.Allocator, img: raw.SensorImage) !void {
            const shows = [_]Options{.{ .stages = &.{.{ .exposure = .{ .ev = 1, .mask = .{ .parts = &.{} } } }}, .show_mask = true }};
            var out: [12 * 8]u8 = undefined;
            var cache: ?ThumbBase = null;
            defer if (cache) |*c| c.deinit(gpa);
            try maskThumbs(gpa, testing.io, img, .{ 12, 8 }, &shows, &.{&out}, &cache);
        }
    };
    var img = try noisy(testing.allocator, 96, 64);
    defer img.deinit(testing.allocator);
    try testing.checkAllAllocationFailures(testing.allocator, Run.run, .{img});
}

test "spots' placing: a point to the developed picture and back, every orientation, the lens's distortion undone" {
    const gpa = testing.allocator;
    var img = try texture(gpa, 120, 96);
    defer img.deinit(gpa);
    img.lens.distortion = .{ -0.05, 0.02, 0, 1 };
    for (std.enums.values(core.Orientation)) |o| {
        img.orientation = o;
        for ([_]lens.Use{ .{}, .none }) |use| {
            const p: Placing = .of(img, use);
            for ([_][2]f64{ .{ 0.5, 0.5 }, .{ 0.1, 0.2 }, .{ 0.9, 0.75 }, .{ 0.3, 0.95 } }) |at| {
                const back = p.sensor(p.upright(at));
                try testing.expectApproxEqAbs(at[0], back[0], 1e-6);
                try testing.expectApproxEqAbs(at[1], back[1], 1e-6);
            }
        }
    }
    // Turned upright: the sensor's left edge is the upright top (a quarter clockwise).
    img.orientation = .rotate_90_cw;
    const p: Placing = .of(img, .none);
    const u = p.upright(.{ 0, 0.25 });
    try testing.expectApproxEqAbs(@as(f64, 0.75), u[0], 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0), u[1], 1e-9);
}
