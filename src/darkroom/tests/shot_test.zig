const std = @import("std");
const shot = @import("../shot.zig");

fn written(name: []const u8, s: shot.Shot, decimal: u8) ![]const u8 {
    const T = struct {
        var buf: [256]u8 = undefined;
    };
    var w: std.Io.Writer = .fixed(&T.buf);
    try shot.line(&w, name, s, decimal);
    return w.buffered();
}

test "line: every fact known, in the camera's words and numbers" {
    try std.testing.expectEqualStrings(
        "_7230018.ORF · OM-1 · M.12-100mm F4.0 · 35 mm · f/8 · 1/800 s · ISO 200",
        try written("_7230018.ORF", .{ .camera = "OM-1", .lens = "M.12-100mm F4.0", .focal = 350, .aperture = 80, .exposure = 1.0 / 800.0, .iso = 200 }, '.'),
    );
}

test "line: decimals take the language's point, the name keeps its own" {
    try std.testing.expectEqualStrings(
        "a.ORF · 12,5 mm · f/5,6 · 1,3 s",
        try written("a.ORF", .{ .focal = 125, .aperture = 56, .exposure = 1.3 }, ','),
    );
}

test "line: what is not known is left out; whole seconds and odd shutters" {
    try std.testing.expectEqualStrings("x.RW2", try written("x.RW2", .{}, '.'));
    try std.testing.expectEqualStrings("x · 2 s · ISO 6400", try written("x", .{ .exposure = 2, .iso = 6400 }, '.'));
    try std.testing.expectEqualStrings("x · 1/3 s", try written("x", .{ .exposure = 0.3 }, '.'));
    try std.testing.expectEqualStrings("x · 1 s", try written("x", .{ .exposure = 0.8 }, '.'));
    try std.testing.expectEqualStrings("x", try written("x", .{ .exposure = std.math.inf(f32) }, '.'));
}
