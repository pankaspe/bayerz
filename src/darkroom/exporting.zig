//! The export window over the darkroom (Ctrl+E): presets, size (long edge, a box whose sides
//! are linked by a chain, full size, percent), file (format, quality or bits, colour profile,
//! sharpening for the medium), metadata, name and folder, and a line saying what will be
//! written. The recipe is `bz_export`'s, the same `bayerz render --export-preset` reads.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const bz_ui = @import("bz_ui");
const exporting = @import("bz_export");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Rect = Ui.Rect;
const Painter = Ui.Painter;
const w = bz_ui.widgets;
const kernels = @import("bz_kernels");
const raw = @import("bz_raw");
const modules = @import("bz_modules");
const Developer = @import("Developer.zig");
const Recipe = exporting.Recipe;
const Space = exporting.Space;
const Format = exporting.Format;

/// What the window keeps while the program runs (the recipe also between runs, in the presets
/// file).
pub const Window = struct {
    open: bool = false,
    recipe: Recipe = Recipe.builtins[0].recipe,
    /// The preset the recipe is, until it is changed: the built-ins first, then the saved.
    chosen: ?usize = 0,
    /// The presets saved (owned).
    saved: std.ArrayList(Recipe.Preset) = .empty,
    /// A preset's title being typed, to save the recipe under it.
    saving: bool = false,
    focus_title: bool = false,
    title: w.Edit = .{ .limit = 40 },
    long: w.Edit = .{},
    width: w.Edit = .{},
    height: w.Edit = .{},
    percent: w.Edit = .{},
    name: w.Edit = .{ .limit = Recipe.Text.max },
    folder: w.Edit = .{ .limit = Recipe.Text.max },
    /// The user's pictures folder (`user-dirs.dirs`), offered in the folder's menu.
    pictures: Recipe.Text = .of(exporting.user_dirs.fallback),

    pub fn deinit(win: *Window, gpa: Allocator) void {
        win.saved.deinit(gpa);
        win.* = undefined;
    }

    pub fn presetCount(win: *const Window) usize {
        return Recipe.builtins.len + win.saved.items.len;
    }

    pub fn presetAt(win: *const Window, i: usize) Recipe.Preset {
        return if (i < Recipe.builtins.len) Recipe.builtins[i] else win.saved.items[i - Recipe.builtins.len];
    }

    /// The preset `i` taken up.
    pub fn choose(win: *Window, i: usize) void {
        win.recipe = win.presetAt(i).recipe;
        win.chosen = i;
    }

    /// The preset the recipe is, if any.
    pub fn match(win: *Window) void {
        if (win.chosen) |c| if (c < win.presetCount() and win.presetAt(c).recipe.eql(win.recipe)) return;
        win.chosen = null;
        for (0..win.presetCount()) |i| if (win.presetAt(i).recipe.eql(win.recipe)) {
            win.chosen = i;
            return;
        };
    }

    /// The recipe kept under `title` (replacing a saved one of that title); false when the title
    /// is a built-in's or there is no room.
    pub fn save(win: *Window, gpa: Allocator, title: []const u8) Allocator.Error!bool {
        const t = std.mem.trim(u8, title, " ");
        if (t.len == 0) return false;
        for (Recipe.builtins) |b| if (std.ascii.eqlIgnoreCase(b.title.slice(), t)) return false;
        for (win.saved.items, 0..) |*p, i| if (std.ascii.eqlIgnoreCase(p.title.slice(), t)) {
            p.recipe = win.recipe;
            win.chosen = Recipe.builtins.len + i;
            return true;
        };
        if (win.saved.items.len >= exporting.presets.max_presets) return false;
        try win.saved.append(gpa, .{ .title = .of(t), .recipe = win.recipe });
        win.chosen = Recipe.builtins.len + win.saved.items.len - 1;
        return true;
    }

    /// The saved preset `i` (of all) forgotten.
    pub fn forget(win: *Window, i: usize) void {
        if (i < Recipe.builtins.len) return;
        _ = win.saved.orderedRemove(i - Recipe.builtins.len);
        win.chosen = null;
        win.match();
    }
};

/// The photo the window exports.
pub const Photo = struct {
    /// The RAW's file name, for the title.
    file: []const u8,
    fields: Recipe.Fields,
    /// The RAW's folder, absolute.
    folder: []const u8,
    home: ?[]const u8 = null,
    /// The picture as developed (upright, cropped).
    size: [2]u32,
    /// The space Settings names.
    settings_space: Space,
    /// Photos exported together (the Library's picked): `file`, `fields` and `folder` are the
    /// first's.
    count: u32 = 1,
    /// `size` is known (a photo open in the darkroom); else no sizes are said.
    sized: bool = true,
};

/// What the window asks of the program.
pub const Ask = enum { none, run, save_presets };

/// What an export of `photo` with `r` writes, in `a`: the file's whole path; or why it cannot.
pub const Target = union(enum) {
    path: struct { folder: []u8, name: []u8 },
    bad_field: []const u8,
    /// The format holds no CMYK.
    no_cmyk,
    /// A side longer than the format holds.
    too_long,
};

pub fn target(a: Allocator, r: *const Recipe, photo: Photo, settings_space: Space) Allocator.Error!Target {
    const space = r.space orelse settings_space;
    if (!r.format.holdsCmyk() and space == .cmyk) return .no_cmyk;
    if (photo.sized) {
        const size = r.pixels(photo.size);
        if (@max(size[0], size[1]) > r.format.maxSide()) return .too_long;
    }
    var at: usize = 0;
    const name = r.fileName(a, photo.fields, &at) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.UnknownField => {
            const t = r.name.slice()[at..];
            const end = if (std.mem.indexOfScalar(u8, t, '}')) |e| e + 1 else t.len;
            return .{ .bad_field = t[0..end] };
        },
    };
    return .{ .path = .{ .folder = try r.folderFor(a, photo.folder, photo.home), .name = name } };
}

/// A photo exported: developed whole as its recipe says (the size, the colour space, the
/// sharpening after the resize), then written with what the RAW says about itself, never over
/// another file. On the developing lane.
pub const Job = struct {
    gpa: Allocator,
    io: std.Io,
    /// The photo's tab.
    key: u64,
    recipe: exporting.Recipe,
    space: exporting.Space,
    /// The edit as it was when asked (owned).
    edit: modules.Edit,
    /// Where it goes, and its name (owned; the name made free when written).
    folder: []u8,
    name: []u8,
    /// What the RAW says about itself, as JSON (owned), when known.
    summary: ?[]u8 = null,
    size: [2]u32 = .{ 0, 0 },
    bytes: u64 = 0,
    result: Error!void = error.Canceled,
    why: exporting.write.Failure = .{},

    const Error = Developer.Error || modules.plan.Error || error{ InvalidImage, Failed };

    pub fn destroy(job: *Job) void {
        job.edit.deinit(job.gpa);
        job.gpa.free(job.folder);
        job.gpa.free(job.name);
        if (job.summary) |m| job.gpa.free(m);
        job.gpa.destroy(job);
    }

    pub fn run(job: *Job, d: *Developer, image: raw.SensorImage) void {
        job.result = job.write(d, image);
    }

    fn write(job: *Job, d: *Developer, image: raw.SensorImage) Error!void {
        const gpa = job.gpa;
        var space = try job.space.output(gpa, job.io);
        defer space.deinit(gpa);
        var plan = try modules.plan.make(gpa, &job.edit);
        defer plan.deinit();
        var options = plan.options;
        options.output = job.recipe.sharpening();
        options.target = space.table;
        options.device = space.cube;
        const upright = kernels.develop.framedSize(image, options.crop);
        const size = job.recipe.pixels(upright);
        const view = try kernels.develop.framedView(image, options.crop, .sized(upright[0], upright[1]), size[0], size[1]);
        var picture = try d.renderPicture(image, view, options, job.recipe.bits(job.space), space.channels);
        defer picture.deinit(gpa);
        job.size = .{ picture.width, picture.height };
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        const fields = try exporting.metadata.fields(arena.allocator(), job.summary, job.recipe.metadataChoice(), space.builtin == .srgb);
        std.Io.Dir.cwd().createDirPath(job.io, job.folder) catch |err| {
            job.why = .{ .step = .create, .err = err };
            return error.Failed;
        };
        // The name claimed only once the picture is complete, the next free if it was taken.
        const path = try std.fs.path.join(arena.allocator(), &.{ job.folder, job.name });
        const written = try exporting.write.fileBeside(gpa, job.io, std.Io.Dir.cwd(), path, picture.raster(), .{
            .format = job.recipe.format,
            .quality = job.recipe.lossy(),
            .color = space.color(job.recipe.format == .png),
            .metadata = if (fields) |*f| f else null,
        }, &job.why);
        defer gpa.free(written.path);
        const name = try gpa.dupe(u8, std.fs.path.basename(written.path));
        gpa.free(job.name);
        job.name = name;
        job.bytes = written.bytes;
    }
};

const sheet_width = 540;
const label_width = 108;

/// The window, when open, over `area`: Escape, Cancel, the × or a press outside close it.
pub fn window(ui: *Ui, id: Id, win: *Window, photo: Photo, area: Rect) Ui.Error!Ask {
    if (!win.open) return .none;
    const t = &ui.theme;
    var ask: Ask = .none;
    const opened = try w.sheet(ui, id, &win.open, .{ .str = .sheet_export }, .{ .area = area, .width = sheet_width, .note = if (photo.count > 1) try ui.format(.export_photos_n, &.{try ui.print("{d}", .{photo.count})}) else .{ .data = photo.file } }) orelse return .none;
    defer opened.end();
    const before = win.recipe;
    const r = &win.recipe;
    const dim: Ui.TextStyle = .{ .size = t.small_size, .color = t.text_dim };
    const sc = try w.scroll(ui, Id.from(id, @src(), 0), .{ .height = .{ .fit = .{ .max = @max(area.h - 190, 160) } }, .gap = 8, .padding = .{ .right = 8 } });

    // Presets: the built-ins side by side, then the saved in a list.
    try heading(ui, .export_preset);
    try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
    // The built-ins' titles name them on the command line too: shown in the language.
    const labels = [Recipe.builtins.len]Ui.Label{ .{ .str = .preset_web }, .{ .str = .preset_instagram }, .{ .str = .preset_full }, .{ .str = .preset_print } };
    var chosen: usize = win.chosen orelse labels.len;
    if (chosen >= labels.len) chosen = labels.len;
    if (try w.segmented(ui, Id.from(id, @src(), 0), &labels, &chosen, .{ .width = .fill })) {
        win.choose(chosen);
        ui.requestFrame();
    }
    const save_id = Id.from(id, @src(), 0);
    if (try w.button(ui, save_id, .{ .str = .export_save }, .{ .kind = .ghost })) {
        win.saving = !win.saving;
        win.focus_title = win.saving;
        win.title = .{ .limit = 40 };
        if (win.chosen) |c| if (c >= Recipe.builtins.len) win.title.set(win.presetAt(c).title.slice());
        ui.requestFrame();
    }
    try w.tooltip(ui, save_id, .{ .str = .tip_export_save });
    ui.close();
    if (win.saving) {
        try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
        try ui.textIn(.none, .{ .str = .export_save_title }, .{ .size = t.text_size, .color = t.text }, .{ .width = .px(label_width) });
        const fid = Id.from(id, @src(), 0);
        if (win.focus_title) {
            ui.setFocus(fid);
            win.focus_title = false;
        }
        const done = try w.textField(ui, fid, &win.title, .{ .accept = w.labelChar, .height = 26 });
        const sid = Id.from(id, @src(), 0);
        const save_now = try w.button(ui, sid, .{ .str = .export_save_do }, .{ .kind = .primary, .enabled = std.mem.trim(u8, win.title.slice(), " ").len > 0 });
        ui.close();
        if (save_now or (done orelse false)) {
            if (try win.save(ui.gpa, win.title.slice())) ask = .save_presets;
            win.saving = false;
            ui.requestFrame();
        } else if (done) |d| if (!d and ui.interaction(sid).hovered == false and !ui.interaction(sid).held) {
            // Escape, or the field left: nothing saved.
            win.saving = false;
        };
    }
    if (win.saved.items.len > 0) {
        try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
        try ui.textIn(.none, .{ .str = .export_yours }, .{ .size = t.text_size, .color = t.text }, .{ .width = .px(label_width) });
        const names = try ui.arena().alloc(Ui.Label, win.saved.items.len + 1);
        for (win.saved.items, names[0..win.saved.items.len]) |*p, *l| l.* = .{ .data = p.title.slice() };
        names[win.saved.items.len] = .{ .str = .export_custom };
        var pick: usize = if (win.chosen) |c| (if (c >= Recipe.builtins.len) c - Recipe.builtins.len else win.saved.items.len) else win.saved.items.len;
        if (try w.dropdown(ui, Id.from(id, @src(), 0), names, &pick, .{ .width = .fill })) {
            if (pick < win.saved.items.len) win.choose(Recipe.builtins.len + pick);
            ui.requestFrame();
        }
        const did = Id.from(id, @src(), 0);
        const mine = if (win.chosen) |c| c >= Recipe.builtins.len else false;
        if (try w.button(ui, did, .{ .str = .export_delete_preset }, .{ .enabled = mine })) {
            win.forget(win.chosen.?);
            ask = .save_presets;
            ui.requestFrame();
        }
        try w.tooltip(ui, did, .{ .str = .tip_export_delete_preset });
        ui.close();
    }

    // Size.
    try heading(ui, .export_size);
    var size: usize = @backingInt(r.size);
    const sizes = [_]Ui.Label{ .{ .str = .export_long_edge }, .{ .str = .export_box }, .{ .str = .export_full }, .{ .str = .export_percent } };
    if (try w.segmented(ui, Id.from(id, @src(), 0), &sizes, &size, .{})) {
        r.size = @fromBackingInt(@intCast(size));
        ui.requestFrame();
    }
    const out = r.pixels(photo.size);
    const mp = try ui.number("{d:.1}", .{@as(f64, @floatFromInt(@as(u64, out[0]) * out[1])) / 1e6});
    switch (r.size) {
        .long_edge => {
            try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
            try ui.textIn(.none, .{ .str = .export_long_edge }, .{ .size = t.text_size, .color = t.text }, .{ .width = .px(label_width) });
            _ = try number(ui, Id.from(id, @src(), 0), &win.long, &r.long_edge, 1, core.limits.max_dimension, .export_px);
            try ui.leaf(.none, .{ .width = .fill });
            if (photo.sized) try ui.text(.none, try ui.format(.export_megapixels, &.{mp}), dim);
            ui.close();
            if (photo.sized) try w.paragraph(ui, Id.from(id, @src(), 0), try ui.format(.export_long_hint, &.{ try ui.print("{d}", .{photo.size[0]}), try ui.print("{d}", .{photo.size[1]}) }), dim, .{});
        },
        .box => {
            try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
            try ui.textIn(.none, .{ .str = .export_width }, .{ .size = t.text_size, .color = t.text }, .{});
            const wid = Id.from(id, @src(), 0);
            if (try number(ui, wid, &win.width, &r.width, 1, core.limits.max_dimension, .export_px)) {
                r.typed = .width;
                if (photo.sized) r.follow(photo.size);
            }
            const lid = Id.from(id, @src(), 0);
            if (try w.iconSwitch(ui, lid, &r.linked, paintLink, .{ .tip = .{ .str = .tip_export_link } })) {
                if (photo.sized) r.follow(photo.size);
                ui.requestFrame();
            }
            try ui.textIn(.none, .{ .str = .export_height }, .{ .size = t.text_size, .color = t.text }, .{});
            const hid = Id.from(id, @src(), 0);
            if (try number(ui, hid, &win.height, &r.height, 1, core.limits.max_dimension, .export_px)) {
                r.typed = .height;
                if (photo.sized) r.follow(photo.size);
            }
            try ui.leaf(.none, .{ .width = .fill });
            if (photo.sized) try ui.text(.none, try ui.format(.export_megapixels, &.{mp}), dim);
            ui.close();
            if (photo.sized) {
                const hint: Ui.Label = if (r.linked) try ui.format(.export_linked_hint, &.{ try ui.print("{d}", .{photo.size[0]}), try ui.print("{d}", .{photo.size[1]}), try ratio(ui, photo.size) }) else .{ .str = .export_unlinked_hint };
                try w.paragraph(ui, Id.from(id, @src(), 0), hint, dim, .{});
            }
        },
        .full => if (photo.sized) try w.paragraph(ui, Id.from(id, @src(), 0), try ui.format(.export_full_hint, &.{ try ui.print("{d}", .{out[0]}), try ui.print("{d}", .{out[1]}), try ui.resolve(try ui.format(.export_megapixels, &.{mp})) }), dim, .{}),
        .percent => {
            try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
            try ui.textIn(.none, .{ .str = .export_percent }, .{ .size = t.text_size, .color = t.text }, .{ .width = .px(label_width) });
            var pct: u32 = r.percent;
            if (try number(ui, Id.from(id, @src(), 0), &win.percent, &pct, 1, 100, .value_percent)) r.percent = @intCast(pct);
            try ui.leaf(.none, .{ .width = .fill });
            if (photo.sized) try ui.text(.none, try ui.format(.export_percent_hint, &.{ try ui.print("{d}", .{out[0]}), try ui.print("{d}", .{out[1]}), try ui.resolve(try ui.format(.export_megapixels, &.{mp})) }), dim);
            ui.close();
        },
    }

    if (!photo.sized) try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .export_batch_hint }, dim, .{});

    // File.
    try heading(ui, .export_file);
    try ui.open(.none, .{ .width = .fill, .gap = 16, .align_y = .center });
    var fmt: usize = switch (r.format) {
        .jpeg => 0,
        .tiff => 1,
        .png => 2,
        .webp => 3,
    };
    const formats = [_]Ui.Label{ .{ .data = "JPEG" }, .{ .data = "TIFF" }, .{ .data = "PNG" }, .{ .data = "WebP" } };
    if (try w.segmented(ui, Id.from(id, @src(), 0), &formats, &fmt, .{ .width = .flex(1) })) {
        r.format = switch (fmt) {
            0 => .jpeg,
            1 => .tiff,
            2 => .png,
            else => .webp,
        };
        ui.requestFrame();
    }
    const space = r.space orelse photo.settings_space;
    if (r.format == .jpeg) {
        try qualitySlider(ui, Id.from(id, @src(), 0), r);
    } else if (r.format == .webp) {
        var lossy: usize = @intFromBool(!r.lossless);
        const kinds = [_]Ui.Label{ .{ .str = .export_webp_lossless }, .{ .str = .export_webp_lossy } };
        if (try w.segmented(ui, Id.from(id, @src(), 0), &kinds, &lossy, .{ .width = .flex(1) })) {
            r.lossless = lossy == 0;
            ui.requestFrame();
        }
    } else {
        var bits: usize = if (r.bits(space) == .@"8") 0 else 1;
        const depths = [_]Ui.Label{ .{ .str = .export_bits_8 }, .{ .str = .export_bits_16 } };
        if (try w.segmented(ui, Id.from(id, @src(), 0), &depths, &bits, .{ .width = .flex(1) })) {
            r.depth = if (bits == 0) .@"8" else .@"16";
            ui.requestFrame();
        }
    }
    ui.close();
    if (r.format == .webp and !r.lossless) try qualitySlider(ui, Id.from(id, @src(), 0), r);
    try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
    try ui.textIn(.none, .{ .str = .export_profile }, .{ .size = t.text_size, .color = t.text }, .{ .width = .px(label_width) });
    // From Settings first, then each space.
    const spaces = std.enums.values(Space);
    var profile_names: [1 + spaces.len]Ui.Label = undefined;
    profile_names[0] = try ui.format(.export_profile_settings, &.{try ui.resolve(.{ .str = spaceName(photo.settings_space) })});
    for (spaces, profile_names[1..]) |sp, *n| n.* = if (sp == .srgb) .{ .str = .export_profile_web } else .{ .str = spaceName(sp) };
    var profile: usize = if (r.space) |sp| 1 + @as(usize, @backingInt(sp)) else 0;
    if (try w.dropdown(ui, Id.from(id, @src(), 0), &profile_names, &profile, .{ .width = .fill })) {
        r.space = if (profile == 0) null else spaces[profile - 1];
        ui.requestFrame();
    }
    ui.close();
    try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
    try ui.textIn(.none, .{ .str = .export_sharpen }, .{ .size = t.text_size, .color = t.text }, .{ .width = .px(label_width) });
    var sharpen: usize = @backingInt(r.sharpen);
    const sharpens = [_]Ui.Label{ .{ .str = .export_sharpen_off }, .{ .str = .export_sharpen_screen }, .{ .str = .export_sharpen_print } };
    if (try w.segmented(ui, Id.from(id, @src(), 0), &sharpens, &sharpen, .{})) {
        r.sharpen = @fromBackingInt(@intCast(sharpen));
        ui.requestFrame();
    }
    ui.close();

    // Metadata.
    try heading(ui, .export_metadata);
    if (try w.toggle(ui, Id.from(id, @src(), 0), &r.shooting, .{ .str = .export_shooting })) ui.requestFrame();
    if (try w.toggle(ui, Id.from(id, @src(), 0), &r.gps, .{ .str = .export_gps })) ui.requestFrame();
    if (try w.toggle(ui, Id.from(id, @src(), 0), &r.software, try ui.format(.export_software, &.{exporting.metadata.software}))) ui.requestFrame();

    // Where.
    try heading(ui, .export_where);
    try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
    try ui.textIn(.none, .{ .str = .export_name }, .{ .size = t.text_size, .color = t.text }, .{ .width = .px(label_width) });
    try text(ui, Id.from(id, @src(), 0), &win.name, &r.name);
    try ui.textIn(.none, .{ .data = r.format.extension() }, dim, .{ .width = .px(40) });
    ui.close();
    try w.paragraph(ui, Id.from(id, @src(), 0), try ui.format(.export_name_hint, &.{}), dim, .{ .left = label_width + 8 });
    try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
    try ui.textIn(.none, .{ .str = .export_folder }, .{ .size = t.text_size, .color = t.text }, .{ .width = .px(label_width) });
    const folder_id = Id.from(id, @src(), 0);
    try text(ui, folder_id, &win.folder, &r.folder);
    try w.tooltip(ui, folder_id, .{ .str = .tip_export_folder });
    const fm = Id.from(id, @src(), 0);
    if (try w.button(ui, fm, .{ .data = "" }, .{ .chevron = true })) try w.openMenu(ui, fm);
    if (try w.menu(ui, fm, .{ .anchor = if (ui.interaction(fm).rect) |rr| .{ .rect = rr } else .window, .at = .{ .end, .end }, .pivot = .{ .end, .start } })) |opened_menu| {
        var m = opened_menu;
        defer m.end();
        if (try m.item(.{ .str = .export_folder_beside }, .{})) r.folder = .{};
        if (try m.item(.{ .str = .export_folder_sub }, .{})) r.folder = .of("export");
        const pictures = win.pictures.slice();
        const home_needed = std.mem.startsWith(u8, pictures, "~/");
        if (try m.item(try ui.format(.export_folder_pictures, &.{pictures}), .{ .enabled = photo.home != null or !home_needed })) r.folder = win.pictures;
    }
    ui.close();
    const where = try target(ui.arena(), r, photo, photo.settings_space);
    switch (where) {
        .path => |p| try w.pathParagraph(ui, Id.from(id, @src(), 0), try ui.format(.export_writes_to, &.{p.folder}), dim, .{ .left = label_width + 8 }),
        else => {},
    }
    try sc.end();

    // What will be written, and the buttons.
    try ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = t.divider });
    try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
    const line: Ui.Label = switch (where) {
        .path => |p| if (photo.sized)
            try ui.format(.export_summary, &.{ try ui.print("{d}", .{out[0]}), try ui.print("{d}", .{out[1]}), try formatWord(ui, r, space), p.name })
        else
            try ui.format(.export_batch_summary, &.{ try ui.resolve(try ui.format(.export_photos_n, &.{try ui.print("{d}", .{photo.count})})), try formatWord(ui, r, space), p.name }),
        .bad_field => |f| try ui.format(.export_bad_field, &.{f}),
        .no_cmyk => try ui.format(.export_no_cmyk, &.{r.format.word()}),
        .too_long => try ui.format(.export_too_long, &.{ r.format.word(), try ui.print("{d}", .{r.format.maxSide()}) }),
    };
    const ok = where == .path;
    try ui.textIn(.none, line, .{ .size = t.small_size, .color = if (ok) t.text_dim else t.text }, .{ .width = .fill, .clip = true });
    if (try w.button(ui, Id.from(id, @src(), 0), .{ .str = .export_cancel }, .{})) {
        win.open = false;
        ui.requestFrame();
    }
    if (try w.button(ui, Id.from(id, @src(), 0), .{ .str = .export_do }, .{ .kind = .primary, .enabled = ok })) {
        win.open = false;
        ask = .run;
        ui.requestFrame();
    }
    ui.close();
    if (!before.eql(win.recipe)) {
        win.match();
        ui.requestFrame();
    }
    return ask;
}

fn heading(ui: *Ui, s: bz_ui.strings.Str) Ui.Error!void {
    const t = &ui.theme;
    try ui.textIn(.none, .{ .str = s }, .{ .size = t.small_size - 1, .weight = .semibold, .color = t.text_dim }, .{ .padding = .{ .top = 6 } });
}

/// A whole number typed in `e`, shown from `value` while it does not have the focus, then `unit`;
/// true when a number typed (within `min`…`max`) changed `value`.
fn number(ui: *Ui, id: Id, e: *w.Edit, value: *u32, min: u32, max: u32, unit: bz_ui.strings.Str) Ui.Error!bool {
    const t = &ui.theme;
    const focused = ui.interaction(id).focused;
    if (!focused) e.set(try ui.print("{d}", .{value.*}));
    _ = try w.textField(ui, id, e, .{ .accept = digit, .width = .px(84), .quiet = true });
    const shown = try ui.format(if (unit == .value_percent) .value_percent else .unit_px, &.{""});
    try ui.textIn(.none, .{ .data = std.mem.trim(u8, try ui.resolve(shown), " ") }, .{ .size = t.small_size, .color = t.text_dim }, .{});
    if (!focused) return false;
    const v = std.fmt.parseInt(u32, e.slice(), 10) catch return false;
    if (v < min or v > max or v == value.*) return false;
    value.* = v;
    ui.requestFrame();
    return true;
}

/// A line of the recipe typed in `e`, shown from `value` while it does not have the focus.
fn text(ui: *Ui, id: Id, e: *w.Edit, value: *Recipe.Text) Ui.Error!void {
    if (!ui.interaction(id).focused) e.set(value.slice());
    _ = try w.textField(ui, id, e, .{ .accept = w.labelChar, .quiet = true });
    if (ui.interaction(id).focused and !std.mem.eql(u8, e.slice(), value.slice())) {
        value.set(e.slice());
        ui.requestFrame();
    }
}

fn digit(c: u21) ?u21 {
    return if (c >= '0' and c <= '9') c else null;
}

fn spaceName(s: Space) bz_ui.strings.Str {
    return switch (s) {
        .srgb => .profile_srgb,
        .display_p3 => .profile_display_p3,
        .adobe_rgb => .profile_adobe_rgb,
        .prophoto => .profile_prophoto,
        .rec2020 => .profile_rec2020,
        .cmyk => .profile_cmyk,
    };
}

fn qualitySlider(ui: *Ui, id: Id, r: *Recipe) Ui.Error!void {
    var q: f32 = @floatFromInt(r.quality);
    try ui.open(.none, .{ .width = .flex(1) });
    if (try w.slider(ui, id, &q, .{ .min = 1, .max = 100, .default = 90, .step = 1, .precision = 0, .label = .{ .str = .export_quality } })) r.quality = @intFromFloat(std.math.clamp(@round(q), 1, 100));
    ui.close();
}

/// "JPEG 90 · sRGB", "TIFF 16-bit · Adobe RGB (1998)".
fn formatWord(ui: *Ui, r: *const Recipe, space: Space) Ui.Error![]const u8 {
    const name = try ui.resolve(.{ .str = spaceName(space) });
    return switch (r.format) {
        .jpeg => ui.print("JPEG {d} · {s}", .{ r.quality, name }),
        .tiff => ui.print("TIFF {d}-bit · {s}", .{ @backingInt(r.bits(space)), name }),
        .png => ui.print("PNG {d}-bit · {s}", .{ @backingInt(r.bits(space)), name }),
        .webp => if (r.lossless) ui.print("WebP · {s}", .{name}) else ui.print("WebP {d} · {s}", .{ r.quality, name }),
    };
}

/// "4:3", "3:2", or the ratio to two decimals.
fn ratio(ui: *Ui, size: [2]u32) Ui.Error![]const u8 {
    const long = @max(size[0], size[1], 1);
    const short = @max(@min(size[0], size[1]), 1);
    const known = [_][2]u32{ .{ 4, 3 }, .{ 3, 2 }, .{ 16, 9 }, .{ 1, 1 }, .{ 5, 4 }, .{ 7, 5 } };
    const r = @as(f64, @floatFromInt(long)) / @as(f64, @floatFromInt(short));
    for (known) |k| if (@abs(r - @as(f64, @floatFromInt(k[0])) / @as(f64, @floatFromInt(k[1]))) < 0.01) {
        return if (size[0] >= size[1]) ui.print("{d}:{d}", .{ k[0], k[1] }) else ui.print("{d}:{d}", .{ k[1], k[0] });
    };
    return ui.number("{d:.2}:1", .{r});
}

/// Two links of a chain, side by side.
fn paintLink(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    try p.rect(.{ .x = cx - 8, .y = cy - 3.5, .w = 9, .h = 7 }, color, 3.5, 1.5);
    try p.rect(.{ .x = cx - 1, .y = cy - 3.5, .w = 9, .h = 7 }, color, 3.5, 1.5);
}
