const std = @import("std");
const press = @import("../press.zig");
const profile = @import("../profile.zig");
const color = @import("../color.zig");

const testing = std.testing;
const white = profile.pcs_white;

fn deltaE(a: color.Lab, b: color.Lab) f64 {
    return std.math.sqrt((a.l - b.l) * (a.l - b.l) + (a.a - b.a) * (a.a - b.a) + (a.b - b.b) * (a.b - b.b));
}

/// The press, built once for every test here (it takes a moment in Debug).
var built: ?press.Press = null;
fn thePress() !*const press.Press {
    if (built == null) built = try press.Press.init(testing.io);
    return &built.?;
}

test "the press prints its aims: paper, solids and overprints" {
    const p = try thePress();
    const paper = press.paperWhite();
    const blank = p.lab(.{ 0, 0, 0, 0 });
    try testing.expectApproxEqAbs(@as(f64, 100), blank.l, 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0), blank.a, 1e-9);
    const aims = [_]struct { ink: [4]f64, lab: color.Lab }{
        .{ .ink = .{ 1, 0, 0, 0 }, .lab = .{ .l = 55, .a = -37, .b = -50 } },
        .{ .ink = .{ 0, 1, 1, 0 }, .lab = .{ .l = 47, .a = 68, .b = 48 } },
        .{ .ink = .{ 0, 0, 0, 1 }, .lab = .{ .l = 16, .a = 0, .b = 0 } },
    };
    for (aims) |a| {
        const rel = p.forward(a.ink);
        var abs: color.Xyz = undefined;
        for (&abs, rel, paper, white) |*o, r, pw, w| o.* = r * pw / w;
        try testing.expect(deltaE(color.xyzToLab(abs, white), a.lab) < 1e-6);
    }
    // Dot gain: half a tone of cyan prints darker than half way.
    const half = p.forward(.{ 0.5, 0, 0, 0 });
    const solid = p.forward(.{ 1, 0, 0, 0 });
    try testing.expect(half[1] < (1 + solid[1]) / 2);
}

test "the press's black is deep and near neutral, its gamut sensible" {
    const p = try thePress();
    try testing.expect(p.black_lab.l > 3 and p.black_lab.l < 14);
    try testing.expect(@abs(p.black_lab.a) < 2 and @abs(p.black_lab.b) < 2);
    // Some 60 of chroma for the solids' hues at their lightness, little near white.
    const red_hue = std.math.atan2(@as(f64, 48), 68);
    try testing.expect(p.chromaAt(47, red_hue) > 60);
    try testing.expect(p.chromaAt(99, red_hue) < 15);
}

test "a colour printed is found again, within the total ink, black as the GCR asks" {
    const p = try thePress();
    var prng = std.Random.DefaultPrng.init(11);
    const r = prng.random();
    for (0..60) |_| {
        var ink: [4]f64 = .{ r.float(f64), r.float(f64), r.float(f64), r.float(f64) * 0.6 };
        const total = ink[0] + ink[1] + ink[2] + ink[3];
        if (total > press.total_ink) for (&ink) |*v| {
            v.* *= press.total_ink / total;
        };
        const target = p.lab(ink);
        const s = p.solve(target, .{ 0.2, 0.2, 0.2, 0.2 });
        try testing.expect(s.delta_e < 0.05);
        try testing.expect(s.cmyk[0] + s.cmyk[1] + s.cmyk[2] + s.cmyk[3] <= press.total_ink + 1e-9);
    }
    // Light greys take no black; darker greys more and more.
    const light = p.solve(.{ .l = 90, .a = 0, .b = 0 }, .{ 0.2, 0.2, 0.2, 0 });
    try testing.expect(light.cmyk[3] < 0.01);
    var last: f64 = -1;
    for ([_]f64{ 70, 50, 30, 15 }) |l| {
        const s = p.solve(.{ .l = l, .a = 0, .b = 0 }, .{ 0.4, 0.4, 0.4, 0.4 });
        try testing.expect(s.delta_e < 0.05);
        try testing.expect(s.cmyk[3] > last);
        last = s.cmyk[3];
    }
}

test "colours beyond the press are pressed inside it, hue and lightness kept" {
    const p = try thePress();
    const vivid: color.Lab = .{ .l = 60, .a = -120, .b = 80 };
    const in = p.perceptual(vivid);
    try testing.expectApproxEqAbs(vivid.l, in.l, 1e-9);
    try testing.expectApproxEqAbs(std.math.atan2(vivid.b, vivid.a), std.math.atan2(in.b, in.a), 1e-9);
    const s = p.solve(in, .{ 0.5, 0.2, 0.5, 0 });
    try testing.expect(s.delta_e < 1);
    // Well inside: left alone.
    const calm: color.Lab = .{ .l = 60, .a = 5, .b = 8 };
    try testing.expect(deltaE(calm, p.perceptual(calm)) < 1e-9);
}
