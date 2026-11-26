//! `bayerz preview`: `render` at a small size, for a quick look and for programs that look at
//! pictures (AI models with vision read about 1568 pixels on the longest side).

const std = @import("std");
const cli = @import("../root.zig");
const render = @import("render.zig");

/// The `preview` command.
pub const command: cli.commands.Command = .{
    .name = "preview",
    .summary = "develop a small picture of a RAW file, quickly",
    .usage = render.usage,
    .description = "render with a longest side of 1568 pixels by default (--size N for another) " ++
        "and JPEG quality 85. At half the picture's size or less, each 2 × 2 cell of the sensor " ++
        "becomes one pixel instead of going through the full demosaic: far quicker, and as sharp " ++
        "as the size can show. Every option of render works the same way (bayerz help render).",
    .run = run,
};

pub const long_side = 1568;

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    return render.runAs(ctx, "preview", .{ .long_side = long_side, .quality = 85 });
}

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;
const cli_testing = @import("../testing.zig");

test "preview: small by default, --size, --region, and its own name in messages" {
    var f: cli_testing.Fixture = .{ .tmp = undefined };
    try cli_testing.developableFile(&f);
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const out = try cli_testing.sibling(&f, &buf, "p.png");
    // The test picture (24 × 16) is under the default: kept at its size.
    {
        var r = try cli_testing.runCli(&.{ "preview", f.path, "-o", out, "--backend", "cpu" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try cli_testing.expectContains(r.out.written(), ": png, 24 × 16, 8-bit, ");
    }
    for ([_]struct { args: []const []const u8, says: []const u8 }{
        .{ .args = &.{ "--size", "12" }, .says = ": png, 12 × 8, " },
        .{ .args = &.{ "--size", "10" }, .says = ": png, 10 × 7, " },
        .{ .args = &.{ "--region", "4,2,10,6" }, .says = ": png, 10 × 6, " },
        .{ .args = &.{ "--region", "4,2,10,6", "--size", "5" }, .says = ": png, 5 × 3, " },
    }) |c| {
        var args: std.ArrayList([]const u8) = .empty;
        defer args.deinit(testing.allocator);
        try args.appendSlice(testing.allocator, &.{ "preview", f.path, "-o", out, "--backend", "cpu" });
        try args.appendSlice(testing.allocator, c.args);
        var r = try cli_testing.runCli(args.items);
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try cli_testing.expectContains(r.out.written(), c.says);
    }
    for ([_]struct { args: []const []const u8, says: []const u8 }{
        .{ .args = &.{ "--size", "0" }, .says = "preview: --size is the longest side in pixels" },
        .{ .args = &.{ "--region", "1,2,3" }, .says = "preview: --region is X,Y,W,H" },
        .{ .args = &.{ "--region", "20,0,10,6" }, .says = "preview: --region 20,0,10,6 is outside the 24 × 16 picture" },
    }) |c| {
        var args: std.ArrayList([]const u8) = .empty;
        defer args.deinit(testing.allocator);
        try args.appendSlice(testing.allocator, &.{ "preview", f.path, "-o", out, "--backend", "cpu" });
        try args.appendSlice(testing.allocator, c.args);
        var r = try cli_testing.runCli(args.items);
        defer r.deinit();
        try testing.expectEqual(.usage, r.code);
        try cli_testing.expectContains(r.err.written(), c.says);
    }
}
