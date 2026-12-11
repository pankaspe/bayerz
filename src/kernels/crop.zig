//! Crop and straighten: the part of the upright picture that is kept, a rectangle that may be
//! turned. The picture turned by `angle` (clockwise when positive), then cut to the rectangle:
//! seen on the picture before, the rectangle is turned the other way about its centre. Every
//! corner stays within the picture (`fitted`): nothing empty is ever shown.

const std = @import("std");
const mask = @import("mask.zig");

pub const Crop = struct {
    /// Degrees the picture is turned, clockwise when positive.
    angle: f64 = 0,
    /// The kept rectangle's centre, in fractions of the upright picture's width and height.
    x: f64 = 0.5,
    y: f64 = 0.5,
    /// Its sides, in fractions of the upright picture's width and height.
    width: f64 = 1,
    height: f64 = 1,
    /// The whole picture turned, nothing cut, what lies outside it dark (`turned`): what the
    /// crop tool shows. Never fitted.
    spill: bool = false,

    pub const whole: Crop = .{};

    /// The whole of a `uw` × `uh` picture turned by `angle`: its sides those of the box that
    /// holds it.
    pub fn turned(angle: f64, uw: u32, uh: u32) Crop {
        const a = if (std.math.isFinite(angle)) std.math.clamp(angle, -max_angle, max_angle) else 0;
        const t = std.math.degreesToRadians(a);
        const fw: f64 = @floatFromInt(@max(uw, 1));
        const fh: f64 = @floatFromInt(@max(uh, 1));
        const co = @abs(@cos(t));
        const si = @abs(@sin(t));
        return .{ .angle = a, .spill = true, .width = (fw * co + fh * si) / fw, .height = (fw * si + fh * co) / fh };
    }

    pub fn isWhole(c: Crop) bool {
        return std.meta.eql(c, whole);
    }

    /// The kept picture's size in pixels on an upright picture of `uw` × `uh` (at least 1).
    pub fn size(c: Crop, uw: u32, uh: u32) [2]u32 {
        return .{ side(c.width, uw, c.spill), side(c.height, uh, c.spill) };
    }

    fn side(f: f64, n: u32, spill: bool) u32 {
        const most: f64 = if (spill) 2 else 1;
        const v = @round(std.math.clamp(f, 0, most) * @as(f64, @floatFromInt(n)));
        return @intFromFloat(std.math.clamp(v, 1, most * @as(f64, @floatFromInt(@max(n, 1)))));
    }

    /// The map from the kept picture's points (its pixels, continuous) to the upright
    /// picture's: p ↦ (m[0]·x + m[1]·y + m[2], m[3]·x + m[4]·y + m[5]), for `uw` × `uh`.
    pub fn affine(c: Crop, uw: u32, uh: u32) [6]f64 {
        const s = c.size(uw, uh);
        const w: f64 = @floatFromInt(s[0]);
        const h: f64 = @floatFromInt(s[1]);
        const cx, const cy = c.centre(uw, uh);
        const t = std.math.degreesToRadians(c.angle);
        // Turned back: the picture's axes, seen from the rectangle, by −angle.
        const co = @cos(t);
        const si = -@sin(t);
        return .{
            co, -si, cx - co * w / 2 + si * h / 2,
            si, co,  cy - si * w / 2 - co * h / 2,
        };
    }

    /// The rectangle's centre in the upright picture's pixels. Unturned, it is placed on whole
    /// pixels within the picture, so the kept part is the same pixels as the picture's.
    pub fn centre(c: Crop, uw: u32, uh: u32) [2]f64 {
        const fw: f64 = @floatFromInt(uw);
        const fh: f64 = @floatFromInt(uh);
        if (c.angle != 0) return .{ c.x * fw, c.y * fh };
        const r = c.rect(uw, uh);
        return .{ @as(f64, @floatFromInt(r[0])) + @as(f64, @floatFromInt(r[2])) / 2, @as(f64, @floatFromInt(r[1])) + @as(f64, @floatFromInt(r[3])) / 2 };
    }

    /// Unturned: the kept part as x, y, width, height in the upright picture's pixels.
    pub fn rect(c: Crop, uw: u32, uh: u32) [4]u32 {
        const s = c.size(uw, uh);
        const fw: f64 = @floatFromInt(uw);
        const fh: f64 = @floatFromInt(uh);
        const left = std.math.clamp(@round(c.x * fw - @as(f64, @floatFromInt(s[0])) / 2), 0, @as(f64, @floatFromInt(uw - s[0])));
        const top = std.math.clamp(@round(c.y * fh - @as(f64, @floatFromInt(s[1])) / 2), 0, @as(f64, @floatFromInt(uh - s[1])));
        return .{ @intFromFloat(left), @intFromFloat(top), s[0], s[1] };
    }

    /// Point `p` of the kept picture (its pixels) on the upright picture.
    pub fn toPicture(c: Crop, uw: u32, uh: u32, p: [2]f64) [2]f64 {
        return apply(c.affine(uw, uh), p);
    }

    /// Point `p` of the upright picture on the kept picture (its pixels).
    pub fn fromPicture(c: Crop, uw: u32, uh: u32, p: [2]f64) [2]f64 {
        return apply(invert(c.affine(uw, uh)), p);
    }

    /// The rectangle's corners on the upright picture, clockwise from the top left.
    pub fn corners(c: Crop, uw: u32, uh: u32) [4][2]f64 {
        const s = c.size(uw, uh);
        const w: f64 = @floatFromInt(s[0]);
        const h: f64 = @floatFromInt(s[1]);
        const m = c.affine(uw, uh);
        return .{ apply(m, .{ 0, 0 }), apply(m, .{ w, 0 }), apply(m, .{ w, h }), apply(m, .{ 0, h }) };
    }

    /// The rectangle's corners as offsets from its centre, in the upright picture's pixels,
    /// for sides of `w` × `h` pixels.
    fn offsets(c: Crop, w: f64, h: f64) [4][2]f64 {
        const t = std.math.degreesToRadians(c.angle);
        const co = @cos(t);
        const si = -@sin(t);
        var out: [4][2]f64 = undefined;
        const signs = [4][2]f64{ .{ -1, -1 }, .{ 1, -1 }, .{ 1, 1 }, .{ -1, 1 } };
        for (signs, &out) |sg, *o| {
            const dx = sg[0] * w / 2;
            const dy = sg[1] * h / 2;
            o.* = .{ co * dx - si * dy, si * dx + co * dy };
        }
        return out;
    }

    /// The largest scale (at most `limit`) of the rectangle, about centre (`cx`, `cy`), whose
    /// corners stay within `uw` × `uh`.
    fn room(c: Crop, cx: f64, cy: f64, w: f64, h: f64, uw: f64, uh: f64, limit: f64) f64 {
        var s = limit;
        for (c.offsets(w, h)) |d| {
            if (d[0] > 1e-12) s = @min(s, (uw - cx) / d[0]);
            if (d[0] < -1e-12) s = @min(s, cx / -d[0]);
            if (d[1] > 1e-12) s = @min(s, (uh - cy) / d[1]);
            if (d[1] < -1e-12) s = @min(s, cy / -d[1]);
        }
        return @max(s, 0);
    }

    /// `c` with every corner within an upright picture of `uw` × `uh`: its centre moved
    /// within the picture and its angle within ±45°, then the rectangle made smaller about
    /// it, its shape kept, where it reaches out.
    pub fn fitted(c: Crop, uw: u32, uh: u32) Crop {
        if (c.spill) return c;
        var out = c;
        if (!std.math.isFinite(out.angle)) out.angle = 0;
        out.angle = std.math.clamp(out.angle, -max_angle, max_angle);
        inline for (.{ "x", "y" }) |f| {
            const v = @field(out, f);
            @field(out, f) = if (std.math.isFinite(v)) std.math.clamp(v, 0, 1) else 0.5;
        }
        inline for (.{ "width", "height" }) |f| {
            const v = @field(out, f);
            @field(out, f) = if (std.math.isFinite(v)) std.math.clamp(v, min_side, 1) else 1;
        }
        if (uw == 0 or uh == 0) return out;
        const fw: f64 = @floatFromInt(uw);
        const fh: f64 = @floatFromInt(uh);
        // Turned, a pixel to spare: the sides are rounded to whole pixels.
        const pad: f64 = if (out.angle != 0) 1 else 0;
        const s = out.room(out.x * fw, out.y * fh, out.width * fw + pad, out.height * fh + pad, fw, fh, 1);
        if (s >= 1 - 1e-9) return out;
        // A centre too near an edge for any of its shape: towards the picture's own.
        if (s * @min(out.width * fw, out.height * fh) < 1) {
            out.x = 0.5;
            out.y = 0.5;
            const again = out.room(fw / 2, fh / 2, out.width * fw + pad, out.height * fh + pad, fw, fh, 1);
            out.width = shrunk(out.width, fw, pad, again);
            out.height = shrunk(out.height, fh, pad, again);
            return out;
        }
        out.width = shrunk(out.width, fw, pad, s);
        out.height = shrunk(out.height, fh, pad, s);
        return out;
    }

    /// A side of `f` of `n` pixels, `pad` pixels more, scaled by `s`: less the pad again.
    fn shrunk(f: f64, n: f64, pad: f64, s: f64) f64 {
        return @max(((f * n + pad) * s - pad) / n, min_side);
    }

    /// The largest rectangle of `ratio` (its width over its height, in pixels) turned by
    /// `angle`, about the centre of `c`, within `uw` × `uh`.
    pub fn largest(c: Crop, angle: f64, ratio: f64, uw: u32, uh: u32) Crop {
        var out = c;
        out.angle = std.math.clamp(angle, -max_angle, max_angle);
        const fw: f64 = @floatFromInt(@max(uw, 1));
        const fh: f64 = @floatFromInt(@max(uh, 1));
        const r = if (std.math.isFinite(ratio) and ratio > 0) ratio else fw / fh;
        // Sides in pixels, the longer as long as the picture's diagonal: then made to fit.
        const diag = @sqrt(fw * fw + fh * fh);
        const w = if (r >= 1) diag else diag * r;
        const h = if (r >= 1) diag / r else diag;
        const s = out.room(out.x * fw, out.y * fh, w, h, fw, fh, 1);
        out.width = @min(1, w * s / fw);
        out.height = @min(1, h * s / fh);
        return out.fitted(uw, uh);
    }

    /// Whether every corner of `c` lies within an upright picture of `uw` × `uh`, a pixel to
    /// spare when turned.
    pub fn fits(c: Crop, uw: u32, uh: u32) bool {
        const fw: f64 = @floatFromInt(@max(uw, 1));
        const fh: f64 = @floatFromInt(@max(uh, 1));
        const pad: f64 = if (c.angle != 0) 1 else 0;
        return c.room(c.x * fw, c.y * fh, c.width * fw + pad, c.height * fh + pad, fw, fh, 1) >= 1 - 1e-5;
    }

    /// Whether `c` is as large as its shape allows at its angle about its centre.
    pub fn isLargest(c: Crop, uw: u32, uh: u32) bool {
        const fw: f64 = @floatFromInt(@max(uw, 1));
        const fh: f64 = @floatFromInt(@max(uh, 1));
        const pad: f64 = if (c.angle != 0) 1 else 0;
        const s = c.room(c.x * fw, c.y * fh, c.width * fw + pad, c.height * fh + pad, fw, fh, 2);
        return s < 1 + 1e-3;
    }

    /// Where pixels placed by `place` (on the upright picture) fall on the kept one: for what
    /// follows the crop, as a vignette does.
    pub fn framedPlace(c: Crop, place: mask.Place) mask.Place {
        if (c.isWhole()) return place;
        const uw: u32 = @intFromFloat(place.size[0]);
        const uh: u32 = @intFromFloat(place.size[1]);
        const k = c.fitted(uw, uh);
        const s = k.size(uw, uh);
        const inv = invert(k.affine(uw, uh));
        return .{ .m = compose(inv, place.m), .size = .{ @floatFromInt(s[0]), @floatFromInt(s[1]) }, .scale = place.scale };
    }
};

/// The steepest turn: beyond it a picture is a different picture.
pub const max_angle = 45;
/// The narrowest side, a fraction of the picture's.
pub const min_side = 0.01;

/// The angle that makes the line from `a` to `b` (upright pixels) level or plumb, whichever
/// it is nearer to, in the clockwise-positive degrees of `Crop.angle`.
pub fn levelling(a: [2]f64, b: [2]f64) f64 {
    const dx = b[0] - a[0];
    const dy = b[1] - a[1];
    if (dx == 0 and dy == 0) return 0;
    if (@abs(dx) >= @abs(dy)) {
        // Leaning down to the right by φ (clockwise): turned back by φ.
        const phi = std.math.atan2(if (dx < 0) -dy else dy, @abs(dx));
        return -std.math.radiansToDegrees(phi);
    }
    // Near plumb: its lean from the vertical, top to the right is clockwise of plumb.
    const top = if (dy < 0) [2]f64{ dx, -dy } else [2]f64{ -dx, dy };
    const lean = std.math.atan2(top[0], top[1]);
    return -std.math.radiansToDegrees(lean);
}

pub fn apply(m: [6]f64, p: [2]f64) [2]f64 {
    return .{ m[0] * p[0] + m[1] * p[1] + m[2], m[3] * p[0] + m[4] * p[1] + m[5] };
}

pub fn invert(m: [6]f64) [6]f64 {
    const det = m[0] * m[4] - m[1] * m[3];
    const a = m[4] / det;
    const b = -m[1] / det;
    const d = -m[3] / det;
    const e = m[0] / det;
    return .{ a, b, -(a * m[2] + b * m[5]), d, e, -(d * m[2] + e * m[5]) };
}

/// The map `outer` ∘ `inner`: `inner` first.
pub fn compose(outer: [6]f64, inner: [6]f64) [6]f64 {
    return .{
        outer[0] * inner[0] + outer[1] * inner[3], outer[0] * inner[1] + outer[1] * inner[4], outer[0] * inner[2] + outer[1] * inner[5] + outer[2],
        outer[3] * inner[0] + outer[4] * inner[3], outer[3] * inner[1] + outer[4] * inner[4], outer[3] * inner[2] + outer[4] * inner[5] + outer[5],
    };
}

test {
    _ = @import("tests/crop_test.zig");
}
