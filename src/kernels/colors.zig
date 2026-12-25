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
    if (p.six == 0) {
        const shift: u5 = @intCast(((y & 1) * 2 + (x & 1)) * 2);
        return (p.a >> shift) & 3;
    }
    const row = y % 6;
    const word = if (row < 2) p.a else if (row < 4) p.b else p.c;
    const shift: u5 = @intCast(((row & 1) * 6 + x % 6) * 2);
    return (word >> shift) & 3;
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
