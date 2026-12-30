//! `bayerz darkroom`: the photos in a window, to develop by eye.

const std = @import("std");
const cli = @import("../root.zig");

/// The `darkroom` command.
pub const command: cli.commands.Command = .{
    .name = "darkroom",
    .summary = "open photos in the darkroom, a window to develop them by eye",
    .usage = "[FILE...] [--cpu] [--timings] [--memory MIB] [--language auto|en|it] [--theme light|medium|dark] [--library-view grid|rows|columns] [--no-names] [--zoom] [--section look|darkroom|library|exports|log] [--folders tree|pinned] [--filter LINE] [--stripes] [--assess] [--frame PCT] [--margin PX] [--interface-size PCT] [--density normal|compact] [--sidebar-side right|left] [--filmstrip-size PX] [--backdrop grey|theme|black|white] [--history | --info | --masks] [--compare vertical|horizontal|side_by_side] [--scope histogram|waveform|parade|vectorscope] [--mask INSTANCE] [--open INSTANCE[,INSTANCE] [--shape N] [--panel]] [--tool crop|straighten|retouch] [--export] [--place FOLDER] [--timeline] [--tour MS] [--drag MS [--drag-sweep KEY=FROM..TO]] [--png[-plain|-100|-library|-viewer|-compare|-menu|-rename|-tags|-settings|-opening|-cold|-filmstrip|-exports|-export-batch|-commands|-history|-updates|-report] OUT] [--find TEXT]",
    .description =
    \\Opens each FILE in a tab (none: the Library, the current folder's RAW photos);
    \\the photos are read one after another while the window answers. Ctrl+O shows
    \\the desktop's file dialog; a double click in the Library opens a photo or goes
    \\into a folder. Every change is saved in the photo's sidecar as it is made.
    \\Only the photo shown and the last three seen keep their RAW in memory; another
    \\shows its last preview at once while it is read again. Ctrl+Shift+C copies a
    \\photo's edit, Ctrl+Shift+V pastes it on the photo shown (one change, undone by
    \\Ctrl+Z). Ctrl+E exports the photo shown: a preset, its size, file, colour
    \\profile, sharpening, metadata, name and folder. Press ? for every key.
    \\
    \\--cpu develops and draws on the CPU; --timings logs each develop's phases;
    \\--memory caps the RAWs kept in memory (MiB, 1024 by default); --language picks
    \\the interface's language (auto: the system's); --theme picks the grey;
    \\--stripes shows clipping as stripes; --assess shows the photo in a white
    \\frame on 18 % grey (--frame its width, 1 to 20 % of the shorter side); --margin
    \\sets the space round the photo (in px); --backdrop the colour behind it;
    \\--interface-size how large text and buttons are (90, 100, 110, 125 or 150 %);
    \\--density compact sets the sidebar's rows closer; --sidebar-side is its side;
    \\--history opens the sidebar's History tab, --info its Info tab (the camera, the
    \\lens, the shot), --masks its Masks tab; --compare shows before and after: split
    \\down the photo (vertical), split across it (horizontal) or as two photos
    \\(side_by_side); --scope picks the scope atop the sidebar; --mask shows an
    \\instance's mask over the photo (as M does); --open opens an instance in the
    \\sidebar, in focus, and a second one beside it (--shape N: shape N of the first
    \\one's mask edited on the photo; --panel: its mask panel open); --tool takes up
    \\the crop, straightening or retouching tool on each photo opened; --export opens
    \\the export window (Ctrl+E) on the first photo; --place adds FOLDER to the
    \\Library's places (kept in its index, scanned in the background) and shows it;
    \\--timeline opens the Library on every place's photos by date, in outings;
    \\--library-view lays the Library out as cells of one size, rows of one height
    \\or columns of one width (rows by default), --no-names leaves the photos'
    \\names out; --folders pinned shows only the pinned folders in the Library's
    \\Folders tab, not the tree of the folders inside them; --filter narrows the
    \\Library as its filter bar would (LINE as a
    \\saved filter: "stars>=3 -rejected mode=high_res iso=..800 alpi"). --tour shows
    \\each tab in turn, twice, MS apart, then ends; --drag zooms the first photo to
    \\100 % and moves its exposure (or --drag-sweep's KEY) as a slider held, a step
    \\every MS, then lets go and ends, saying how soon each step was shown (with
    \\--timings). --png, --png-plain, --png-100, --png-library, --png-viewer,
    \\--png-compare, --png-menu, --png-rename, --png-tags, --png-settings,
    \\--png-opening, --png-cold, --png-exports, --png-export-batch, --png-commands,
    \\--png-updates (the updates' sheet, a version made up),
    \\--png-report (the report on a crash, made up) and
    \\--png-history (the photo as it was two changes ago) write one
    \\frame to a PNG
    \\instead of opening a window: fitted, before and after split down the photo (or
    \\as --compare says) and the clipping shown;
    \\fitted and nothing more; at 100 %; the Library, its first photo chosen; that
    \\photo shown large over it (with --info, its Info beside it); its first four
    \\photos compared (with --zoom, either at 1:1 around the middle); the menu of
    \\its first photos; the rename sheet of its first photo; the Settings' tab (at
    \\--section, else its first); the last file's tab while it is read; the first
    \\file's tab from its thumbnail after all were let go; exports part way with
    \\their panel open; the export window on the Library's first three photos; the
    \\commands' search (Ctrl+K) with --find's TEXT typed in it.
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
