//! The colours of a mosaic's sites as the kernels read them, on the CPU and on the device: a
//! 2 × 2 Bayer pattern or a 6 × 6 X-Trans one, packed two bits a site.

const raw = @import("bz_raw");
const Cfa = raw.SensorImage.Cfa;

/// Part of a kernel's push constants.
pub const Colors = extern struct {
    /// Row by row: all of a 2 × 2 pattern in `a`; of a 6 × 6 one two rows each.
    a: u32,
    b: u32 = 0,
    c: u32 = 0,
    /// 1: 6 × 6.
    six: u32 = 0,

    pub fn init(cfa: Cfa) Colors {
        var words: [3]u32 = @splat(0);
        const n: usize = @as(usize, cfa.width) * cfa.height;
        for (cfa.colors[0..@min(n, 36)], 0..) |c, i| words[i / 12] |= @as(u32, @min(c, 2)) << @intCast(2 * (i % 12));
        return .{ .a = words[0], .b = words[1], .c = words[2], .six = @intFromBool(cfa.width == 6) };
    }
};

/// The colour (0 red, 1 green, 2 blue) of site (x, y); `p` points to a `Colors`.
pub inline fn at(p: anytype, x: u32, y: u32) u32 {
    return atIn(null, p, x, y);
}

/// `at`, where the pattern may be known when compiling: `six` true for 6 × 6, false for 2 × 2.
pub inline fn atIn(comptime six: ?bool, p: anytype, x: u32, y: u32) u32 {
    if (if (six) |s| !s else p.six == 0) {
        const shift: u5 = @intCast(((y & 1) * 2 + (x & 1)) * 2);
        return (p.a >> shift) & 3;
    }
    const row = y % 6;
    const word = if (row < 2) p.a else if (row < 4) p.b else p.c;
    const shift: u5 = @intCast(((row & 1) * 6 + x % 6) * 2);
    return (word >> shift) & 3;
}

/// Where a site of an X-Trans mosaic is in its cell of 3 × 3 (greens at the corners and the
/// centre): `u`, `v` its column and row, `red_across` whether the cell's reds are left and right
/// (else its blues are). (`px`, `py`) is the mosaic's first site in the canonical pattern.
pub const Spot = struct { u: u32, v: u32, red_across: bool };

pub inline fn spotOf(px: u32, py: u32, x: u32, y: u32) Spot {
    // Such a cell starts at (1, 1) of the canonical pattern.
    const sx = x + px + 5;
    const sy = y + py + 5;
    return .{ .u = sx % 3, .v = sy % 3, .red_across = (sx / 3 + sy / 3) % 2 == 0 };
}

const std = @import("std");

test "every site of both patterns reads as the pattern says" {
    inline for (.{ "RGGB", "GRBG", "GBRG", "BGGR" }) |name| {
        const cfa: Cfa = .bayer(name);
        const c: Colors = .init(cfa);
        for (0..5) |y| for (0..5) |x| try std.testing.expectEqual(cfa.at(@intCast(x), @intCast(y)), at(&c, @intCast(x), @intCast(y)));
    }
    for (0..6) |dy| for (0..6) |dx| {
        const cfa = Cfa.xtrans.shifted(@intCast(dx), @intCast(dy));
        const c: Colors = .init(cfa);
        for (0..13) |y| for (0..13) |x| try std.testing.expectEqual(cfa.at(@intCast(x), @intCast(y)), at(&c, @intCast(x), @intCast(y)));
    };
}

test "a site's place in its X-Trans cell tells its colour" {
    for (0..6) |py| for (0..6) |px| {
        const cfa = Cfa.xtrans.shifted(@intCast(px), @intCast(py));
        for (0..12) |y| for (0..12) |x| {
            const s = spotOf(@intCast(px), @intCast(py), @intCast(x), @intCast(y));
            const want: u8 = if ((s.u == 1) == (s.v == 1)) 1 else if ((s.v == 1) == s.red_across) 0 else 2;
            try std.testing.expectEqual(want, cfa.at(@intCast(x), @intCast(y)));
        };
    };
}
