//! `bayerz darkroom`: the photos in a window, to develop by eye.

const std = @import("std");
const cli = @import("../root.zig");

/// The `darkroom` command.
pub const command: cli.commands.Command = .{
    .name = "darkroom",
    .summary = "open photos in the darkroom, a window to develop them by eye",
    .usage = "[FILE...] [--cpu] [--timings] [--theme light|medium|dark] [--stripes] [--history] [--png OUT | --png-100 OUT | --png-library OUT | --png-opening OUT]",
    .description =
    \\Opens each FILE in a tab (none: the Library, the current folder's RAW photos); the photos
    \\are read one after another while the window answers. Ctrl+O shows the desktop's file
    \\dialog; a double click in the Library opens a photo or goes into a folder. Every change is saved in the photo's sidecar as it is made. Press ? in the
    \\window for every key.
    \\
    \\--cpu develops and draws on the CPU; --timings logs each develop's phases; --theme picks
    \\the grey; --stripes shows clipping as stripes; --history opens the sidebar's History tab.
    \\--png, --png-100, --png-library and --png-opening write one frame (fitted, at 100 %, the
    \\Library, the last file's tab while it is read) to a PNG instead of opening a window.
    ,
    .run = run,
};

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    if (ctx.json) return ctx.fail(.usage, "darkroom has no JSON output", .{});
    const room = ctx.darkroom orelse return ctx.fail(.unsupported, "this build has no darkroom", .{});
    try ctx.out.flush();
    try ctx.err.flush();
    return switch (room.run(room.ctx, ctx.args)) {
        0 => .ok,
        2 => .usage,
        else => .failure,
    };
}
