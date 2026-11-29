//! A window's rounded corners over what lies behind them (its shadow): each corner square's
//! pixels keep the content where the arc covers them and show the pixel under it elsewhere.
//! Integers only: the device and the CPU make the same bits.

/// The content is `width` × `height` pixels from pixel `offset` of the buffer, in rows of
/// `stride`; its four corners are rounded with `radius` physical pixels.
pub const Push = extern struct {
    offset: u32,
    stride: u32,
    width: u32,
    height: u32,
    radius: u32,
};

/// The largest radius drawn (a larger one is taken as this).
pub const max_radius = 64;

/// The radius that fits a `width` × `height` content.
pub fn radiusFor(radius: u32, width: u32, height: u32) u32 {
    return @min(radius, max_radius, width / 2, height / 2);
}

/// Pixels the four corners hold: what a dispatch covers.
pub fn count(radius: u32) u32 {
    return 4 * radius * radius;
}

/// How much of pixel (`x`, `y`) of the top-left corner square of side `r` the content
/// covers, 0-255: 4 × 4 samples inside the arc of centre (`r`, `r`). The other corners are
/// its mirrors.
pub inline fn coverage(x: u32, y: u32, r: u32) u32 {
    const c = 8 * r;
    var n: u32 = 0;
    inline for (0..4) |i| inline for (0..4) |j| {
        const sx = 8 * x + 2 * i + 1;
        const sy = 8 * y + 2 * j + 1;
        if (sx >= c or sy >= c) {
            n += 1;
        } else {
            const dx = c - sx;
            const dy = c - sy;
            if (dx * dx + dy * dy <= c * c) n += 1;
        }
    };
    return (n * 255 + 8) / 16;
}

pub inline fn div255(v: u32) u32 {
    const t = v + 128;
    return (t + (t >> 8)) >> 8;
}

/// `content` where `cov` of the pixel is covered, `under` elsewhere: premultiplied, so every
/// channel, alpha too, mixes the same way.
pub inline fn mix(content: u32, under: u32, cov: u32) u32 {
    const k = 255 - cov;
    var out: u32 = 0;
    inline for (0..4) |c| {
        const s: u5 = @intCast(8 * c);
        out |= div255(((content >> s) & 0xff) * cov + ((under >> s) & 0xff) * k) << s;
    }
    return out;
}

/// Where the `i`-th pixel of the corners lies in the content, and its place in its square.
pub const Place = struct { x: u32, y: u32, cx: u32, cy: u32 };

pub inline fn place(i: u32, width: u32, height: u32, r: u32) Place {
    const area = r * r;
    const k = i / area;
    const j = i % area;
    const cx = j % r;
    const cy = j / r;
    const right = k == 1 or k == 3;
    const bottom = k >= 2;
    return .{
        .x = if (right) width - 1 - cx else cx,
        .y = if (bottom) height - 1 - cy else cy,
        .cx = cx,
        .cy = cy,
    };
}

/// The corners of the content in `out`, `under` laid out as `out` (only the corners' pixels
/// are read).
pub fn round(out: []u32, under: []const u32, p: Push) void {
    const r = radiusFor(p.radius, p.width, p.height);
    if (r == 0) return;
    for (0..count(r)) |i| {
        const at = place(@intCast(i), p.width, p.height, r);
        const idx = p.offset + at.y * p.stride + at.x;
        out[idx] = mix(out[idx], under[idx], coverage(at.cx, at.cy, r));
    }
}
