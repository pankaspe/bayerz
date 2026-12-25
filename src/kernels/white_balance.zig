//! White balance: the camera's neutral grey made neutral, by one multiplier per colour of the
//! filter array. Applied to the mosaic before demosaicing, as the pipeline does.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const Mosaic = @import("prepare.zig").Mosaic;
const Colors = @import("colors.zig").Colors;

/// Multipliers for red, green and blue; green is 1.
pub const Multipliers = struct {
    rgb: [3]f32,

    pub const identity: Multipliers = .{ .rgb = .{ 1, 1, 1 } };

    /// The multipliers that make the shot's neutral grey (`color.as_shot_neutral`, the camera
    /// values of a grey patch under the shot's light) come out grey: green over each. Null
    /// when the file gives no neutral (only a white point, which needs the colour matrices).
    pub fn asShot(color: raw.SensorImage.Color) ?Multipliers {
        const n = color.as_shot_neutral orelse return null;
        var m: Multipliers = undefined;
        for (&m.rgb, n) |*o, v| {
            const f: f32 = @floatCast(n[1] / v);
            if (!(f > 0 and std.math.isFinite(f))) return null;
            o.* = f;
        }
        return m;
    }

    /// Multiplies every site of `mosaic` by its colour's multiplier. Sites of other colours
    /// (cyan, magenta, yellow, white) are left alone.
    pub fn apply(m: Multipliers, io: std.Io, mosaic: *Mosaic) error{Canceled}!void {
        const ctx: Context = .{ .mosaic = mosaic, .rgb = m.rgb };
        const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), mosaic.height, 16);
        try core.parallel.forRange(io, mosaic.height, grain, &ctx, band);
    }
};

/// What the GPU entry point receives as push constants: the multipliers, the mosaic's size and
/// the colours of its sites (red, green and blue only).
pub const Push = extern struct {
    factors: [3]f32,
    width: u32,
    height: u32,
    colors: Colors,

    pub fn init(m: Multipliers, cfa: raw.SensorImage.Cfa, width: u32, height: u32) Push {
        return .{ .factors = m.rgb, .width = width, .height = height, .colors = .init(cfa) };
    }
};

const Context = struct {
    mosaic: *const Mosaic,
    rgb: [3]f32,
};

fn band(c: *const Context, begin: usize, end: usize) void {
    const cfa = c.mosaic.cfa;
    const cw: usize = cfa.width;
    const ch: usize = cfa.height;
    var factor: [raw.SensorImage.Cfa.max_sites]f32 = undefined;
    for (factor[0 .. cw * ch], cfa.colors[0 .. cw * ch]) |*f, color| f.* = if (color < 3) c.rgb[color] else 1;
    for (begin..end) |y| {
        const row = c.mosaic.row(@intCast(y));
        const base = (y % ch) * cw;
        var phase: usize = 0;
        for (row) |*v| {
            v.* *= factor[base + phase];
            phase += 1;
            if (phase == cw) phase = 0;
        }
    }
}

test {
    _ = @import("tests/white_balance_test.zig");
}
