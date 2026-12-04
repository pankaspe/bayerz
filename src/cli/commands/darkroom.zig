//! `bayerz darkroom`: the photos in a window, to develop by eye.

const std = @import("std");
const cli = @import("../root.zig");

/// The `darkroom` command.
pub const command: cli.commands.Command = .{
    .name = "darkroom",
    .summary = "open photos in the darkroom, a window to develop them by eye",
    .usage = "[FILE...] [--cpu] [--timings] [--memory MIB] [--theme light|medium|dark] [--stripes] [--history | --info] [--tour MS] [--drag MS [--drag-sweep KEY=FROM..TO]] [--png OUT | --png-100 OUT | --png-library OUT | --png-opening OUT | --png-cold OUT]",
    .description =
    \\Opens each FILE in a tab (none: the Library, the current folder's RAW photos); the photos
    \\are read one after another while the window answers. Ctrl+O shows the desktop's file
    \\dialog; a double click in the Library opens a photo or goes into a folder. Every change is
    \\saved in the photo's sidecar as it is made. Only the photo shown and the last three seen
    \\keep their RAW in memory; another shows its last preview at once while it is read again.
    \\Ctrl+Shift+C copies a photo's edit, Ctrl+Shift+V pastes it on the photo shown (one change,
    \\undone by Ctrl+Z). Press ? in the window for every key.
    \\
    \\--cpu develops and draws on the CPU; --timings logs each develop's phases;
    \\--memory caps the RAWs kept in memory (MiB, 1024 by default); --theme picks the
    \\grey; --stripes shows clipping as stripes; --history opens the sidebar's History
    \\tab, --info its Info tab (the camera, the lens, the shot); --tour shows each tab
    \\in turn, twice, MS apart, then ends; --drag zooms the first photo to 100 % and
    \\moves its exposure (or --drag-sweep's KEY) as a slider held, a step every MS,
    \\then lets go and ends, saying how soon each step was shown (with --timings).
    \\--png, --png-100, --png-library, --png-opening and --png-cold write one frame
    \\(fitted, at 100 %, the Library, the last file's tab while it is read, the first
    \\file's tab from its thumbnail after all were let go) to a PNG instead of opening
    \\a window.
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
