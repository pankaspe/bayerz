//! bz_kernels: the pixel math of the pipeline, written as plain functions on arrays and
//! vectors, with a CPU driver (bands of rows over `core.parallel`) that is the reference
//! every other backend is tested against.

/// From the sensor's samples to normalised light: black and white levels.
pub const prepare = @import("prepare.zig");
/// The sensor's colour filter pattern made neutral: per-colour multipliers.
pub const white_balance = @import("white_balance.zig");
/// The colours of a mosaic's sites, as the kernels read them.
pub const colors = @import("colors.zig");
/// Clipped highlights given back a likely colour, on the balanced mosaic.
pub const highlights = @import("highlights.zig");

/// From the balanced camera's RGB to the working space.
pub const input_color = @import("input_color.zig");
/// The light a picture is balanced for: presets, temperature and tint, auto, picked.
pub const white_point = @import("white_point.zig");
/// AgX tone mapping and the output transform to sRGB.
pub const agx = @import("agx.zig");
/// The encoding for an output space other than sRGB, as a table AgX reads.
pub const output = @import("output.zig");
/// Rec. 2020 encoded values to a device of lookup tables (CMYK, or RGB) through a cube.
pub const cube = @import("cube.zig");
/// Linear light times 2^EV.
pub const exposure = @import("exposure.zig");
/// Where a module acts: masks evaluated, refined, applied.
pub const mask = @import("mask.zig");
/// From the mosaic to RGB.
pub const demosaic = @import("demosaic.zig");
/// The same from an X-Trans mosaic.
pub const xtrans = @import("xtrans.zig");
/// The same from linear raw: no mosaic to begin with.
pub const linear = @import("linear.zig");
/// The capture blur undone: a deconvolution of the luminance.
pub const sharpen = @import("sharpen.zig");
/// The capture blur read from the photo, for capture sharpening's radius.
pub const capture_blur = @import("capture_blur.zig");
/// Lateral chromatic aberration read from the photo and taken out of the mosaic.
pub const chromatic = @import("chromatic.zig");
/// Purple fringes taken out near strong edges.
pub const fringe = @import("fringe.zig");
/// Hue, saturation and brightness by hue, in Oklab.
pub const colour_equalizer = @import("colour_equalizer.zig");
/// Shadows, midtones and highlights tinted, saturated, brightened, in Oklab.
pub const colour_grading = @import("colour_grading.zig");
/// A photo's zones measured as shown, and the grading that matches another's.
pub const colour_match = @import("colour_match.zig");
/// Black and white: a grey mixed from the colours, then contrast, fade, toning and grain.
pub const black_white = @import("black_white.zig");
/// Film grain fixed to the photo.
pub const grain = @import("grain.zig");
/// One side of a line darkened or lightened, eased across a band: a graduated ND filter.
pub const graduated = @import("graduated.zig");
/// The light darkened or lightened towards the edges, eased between two ovals.
pub const vignette = @import("vignette.zig");
/// Spots covered with the picture from nearby: heal and clone.
pub const retouch = @import("retouch.zig");
/// The lens's distortion and falloff undone, and the picture cut and turned on the way.
pub const lens = @import("lens.zig");
/// The part of the picture kept: a rectangle that may be turned.
pub const crop = @import("crop.zig");
/// Detail of the light made stronger or softer at three sizes, edges kept.
pub const local_contrast = @import("local_contrast.zig");
/// The formed picture sharpened: an unsharp mask on its luminance.
pub const unsharp = @import("unsharp.zig");
/// The sensor's noise taken out of the mosaic, before the demosaic.
pub const denoise = @import("denoise.zig");
pub const hot_pixels = @import("hot_pixels.zig");
/// The demosaic's false colours taken out: medians of the colour differences.
pub const false_colour = @import("false_colour.zig");
/// A part of a picture at a smaller size.
pub const scale = @import("scale.zig");

/// A moving test picture, for showing frames.
pub const pattern = @import("pattern.zig");
/// The interface drawn into a frame: shapes, glyphs and images in tiles.
pub const ui = @import("ui.zig");
/// A window's rounded corners over its shadow.
pub const window = @import("window.zig");

/// The GPU entry points compiled to SPIR-V, as aligned bytes (built by `build.zig`).
pub const spirv = @import("bz_spirv");

/// A developed picture as words for the screen, with clipping marks.
pub const display = @import("display.zig");

/// Output quantisation on the GPU.
pub const quantize = @import("quantize.zig");

/// The whole chain on one image.
pub const develop = @import("develop.zig");

/// Invocations in a workgroup of every GPU entry point (one dimension).
pub const workgroup = 64;

/// The most pixels a picture may have on the GPU: what the entry points' buffers are declared
/// to hold (a larger one would index past them), 2^27 (every High Res mode, 100 MP at most).
/// Above it, or above what a device dispatches or allocates, a picture is developed on the CPU.
pub const gpu_max_pixels: u32 = 1 << 27;

/// The workgroups that cover `count` items.
pub fn groupsFor(count: u32) u32 {
    return (count + workgroup - 1) / workgroup;
}

pub const Mosaic = prepare.Mosaic;
pub const normalize = prepare.normalize;
pub const normalizeInto = prepare.normalizeInto;
pub const Multipliers = white_balance.Multipliers;

test {
    @import("std").testing.refAllDecls(@This());
    _ = @import("tests/spirv_test.zig");
    _ = @import("tests/ui_test.zig");
    _ = @import("tests/window_test.zig");
}
