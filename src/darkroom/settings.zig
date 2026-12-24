//! The darkroom's settings, kept between runs in `settings.zon` in Bayerz's folder
//! (`$XDG_CONFIG_HOME/bayerz`, else `~/.config/bayerz`):
//!
//! ```
//! .{
//!     .schema = 2,
//!     .theme = .dark,
//!     .clipping_marks = .colour,
//!     .backdrop = .grey,
//!     .margin = 24,
//!     .frame = 10,
//!     .sidebar_width = 320,
//!     .scope = .histogram,
//!     .modules_open = .one,
//!     .export_profile = .srgb,
//!     .thumbnails = .bayerz,
//!     .thumbnail_size = 172,
//!     .language = .automatic,
//!     .library_view = .rows,
//!     .library_names = .shown,
//!     .library_filters = .shown,
//!     .filmstrip = .shown,
//!     .filmstrip_size = 54,
//!     .animations = .shown,
//!     .folders = .tree,
//!     .log = .errors,
//!     .interface_size = 100,
//!     .density = .normal,
//!     .sidebar_side = .right,
//!     .navigator = .shown,
//!     .graphics_card = .automatic,
//! }
//! ```
//!
//! The file may be edited by hand, so it is read as untrusted bytes. A value refused leaves
//! that setting at its default and the rest read; a file that cannot be read at all gives the
//! defaults. Neither stops the window. A file written by a newer Bayerz is read for what this
//! one knows and never written over.

const std = @import("std");
const core = @import("bz_core");
const bz_ui = @import("bz_ui");
const zon = @import("bz_edit").zon;
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const Diagnostic = core.Diagnostic;
const Shell = bz_ui.shell.Shell;
const Backdrop = bz_ui.canvas.Backdrop;
const Kind = bz_ui.Theme.Kind;
const Scope = bz_ui.scopes.Kind;
const ExportProfile = bz_ui.shell.ExportProfile;
const LanguageChoice = bz_ui.shell.LanguageChoice;
const LibraryView = bz_ui.shell.LibraryView;
const Graphics = bz_ui.shell.Graphics;

/// The file's name in Bayerz's folder.
pub const file_name = "settings.zon";
/// The version of the format this code writes.
pub const schema = 18;
/// The largest file read.
pub const max_bytes = 64 << 10;
/// The space round the photo, logical pixels, a file may ask for.
pub const max_margin = 100;
/// The assessment frame's width, in percent of the canvas's shorter side.
pub const min_frame = 1;
pub const max_frame = 20;

pub const Marks = enum { colour, stripes };
pub const Opening = enum { one, many };
/// What the Library's thumbnails are: Bayerz's own pictures, or the camera's previews.
pub const Thumbs = enum { bayerz, camera };
/// Whether the Library writes each photo's name under it.
pub const Names = enum { shown, hidden };
/// Things that move: as they are, or kept still.
pub const Motion = enum { shown, reduced };
/// The Library's Folders: a tree, or the pinned folders alone.
pub const Folders = enum { tree, pinned };
/// What the log on this computer takes: errors, or what the program does too.
pub const LogLevel = enum { errors, detailed };

pub const Settings = struct {
    theme: Kind = .dark,
    stripes: bool = false,
    backdrop: Backdrop = .grey,
    /// Logical pixels.
    margin: f32 = bz_ui.shell.margins[1],
    /// A share of the canvas's shorter side.
    frame: f32 = bz_ui.shell.frames[2],
    sidebar_width: f32 = bz_ui.shell.sidebar_default,
    /// Atop the sidebar (since schema 2).
    scope: Scope = .histogram,
    /// The sidebar's modules open one at a time (since schema 3).
    one_module: bool = true,
    /// Since schema 4.
    export_profile: ExportProfile = .srgb,
    /// The Library shows the camera's previews, not Bayerz's own (since schema 5).
    camera_previews: bool = false,
    /// The Library's thumbnail width, logical pixels (since schema 6).
    thumb_size: f32 = bz_ui.shell.thumb_default,
    /// The interface's language (since schema 7).
    language: LanguageChoice = .automatic,
    /// How the Library lays its photos out, and whether it names them (since schema 8).
    library_view: LibraryView = .rows,
    library_names: bool = true,
    /// The Library's filter bar shown (since schema 9).
    library_filters: bool = true,
    /// The darkroom's filmstrip shown (since schema 10).
    filmstrip: bool = true,
    /// Its pictures' height, logical pixels (since schema 12).
    strip_size: f32 = bz_ui.shell.strip_default,
    /// Things that move kept still (since schema 11).
    reduce_motion: bool = false,
    /// The Folders tab shows the pinned folders alone (since schema 13).
    pinned_only: bool = false,
    /// The log takes what the program does too (since schema 14).
    detailed_log: bool = false,
    /// Percent, one of `shell.interface_sizes` (since schema 15).
    interface_size: u32 = 100,
    /// `.automatic`, `.off`, or a card's numbers as `lspci -n` writes them, "1002:73ef" (since
    /// schema 16).
    graphics: Graphics = .automatic,
    /// How close the sidebar's rows are, and the side it is on (since schema 17).
    density: bz_ui.Theme.Density = .normal,
    sidebar_side: bz_ui.shell.Side = .right,
    /// The navigator over a photo zoomed in (since schema 18).
    navigator: bool = true,

    pub fn of(s: *const Shell) Settings {
        return .{ .theme = s.theme, .stripes = s.stripes, .backdrop = s.backdrop, .margin = s.margin, .frame = s.frame, .sidebar_width = s.sidebar_width, .scope = s.scope, .one_module = s.one_module, .export_profile = s.export_profile, .camera_previews = s.camera_previews, .thumb_size = s.thumb_size, .language = s.language, .library_view = s.library_view, .library_names = s.library_names, .library_filters = s.library_filters, .filmstrip = s.filmstrip, .strip_size = s.strip_size, .reduce_motion = s.reduce_motion, .pinned_only = s.pinned_only, .detailed_log = s.detailed_log, .interface_size = s.interface_size, .graphics = s.graphics, .density = s.density, .sidebar_side = s.sidebar_side, .navigator = s.navigator };
    }

    pub fn apply(v: Settings, s: *Shell) void {
        s.setTheme(v.theme);
        s.stripes = v.stripes;
        s.backdrop = v.backdrop;
        s.margin = v.margin;
        s.frame = v.frame;
        s.sidebar_width = v.sidebar_width;
        s.scope = v.scope;
        s.one_module = v.one_module;
        s.export_profile = v.export_profile;
        s.camera_previews = v.camera_previews;
        s.thumb_size = v.thumb_size;
        s.language = v.language;
        s.library_view = v.library_view;
        s.library_names = v.library_names;
        s.library_filters = v.library_filters;
        s.filmstrip = v.filmstrip;
        s.strip_size = v.strip_size;
        s.reduce_motion = v.reduce_motion;
        s.pinned_only = v.pinned_only;
        s.detailed_log = v.detailed_log;
        s.interface_size = v.interface_size;
        s.graphics = v.graphics;
        s.density = v.density;
        s.sidebar_side = v.sidebar_side;
        s.navigator = v.navigator;
    }

    /// As the file holds it: whole pixels, whole percents, within the bounds.
    pub fn normal(v: Settings) Settings {
        var n = v;
        n.margin = std.math.clamp(@round(v.margin), 0, max_margin);
        n.frame = std.math.clamp(@round(v.frame * 100), min_frame, max_frame) / 100;
        n.sidebar_width = std.math.clamp(@round(v.sidebar_width), bz_ui.shell.sidebar_min, bz_ui.shell.sidebar_max);
        n.thumb_size = std.math.clamp(@round(v.thumb_size), bz_ui.shell.thumb_min, bz_ui.shell.thumb_max);
        n.strip_size = std.math.clamp(@round(v.strip_size), bz_ui.shell.strip_min, bz_ui.shell.strip_max);
        return n;
    }

    pub fn eql(a: Settings, b: Settings) bool {
        return std.meta.eql(a, b);
    }
};

/// Writes `v` (made `normal`) in canonical form.
pub fn write(v: Settings, w: *Writer) Writer.Error!void {
    const n = v.normal();
    try w.print(
        \\.{{
        \\    .schema = {d},
        \\    .theme = .{t},
        \\    .clipping_marks = .{t},
        \\    .backdrop = .{t},
        \\    .margin = {d:.0},
        \\    .frame = {d:.0},
        \\    .sidebar_width = {d:.0},
        \\    .scope = .{t},
        \\    .modules_open = .{t},
        \\    .export_profile = .{t},
        \\    .thumbnails = .{t},
        \\    .thumbnail_size = {d:.0},
        \\    .language = .{t},
        \\    .library_view = .{t},
        \\    .library_names = .{t},
        \\    .library_filters = .{t},
        \\    .filmstrip = .{t},
        \\    .filmstrip_size = {d:.0},
        \\    .animations = .{t},
        \\    .folders = .{t},
        \\    .log = .{t},
        \\    .interface_size = {d},
        \\    .graphics_card = {f},
        \\    .density = .{t},
        \\    .sidebar_side = .{t},
        \\    .navigator = .{t},
        \\}}
        \\
    , .{ schema, n.theme, if (n.stripes) Marks.stripes else Marks.colour, n.backdrop, n.margin, n.frame * 100, n.sidebar_width, n.scope, if (n.one_module) Opening.one else Opening.many, n.export_profile, if (n.camera_previews) Thumbs.camera else Thumbs.bayerz, n.thumb_size, n.language, n.library_view, if (n.library_names) Names.shown else Names.hidden, if (n.library_filters) Names.shown else Names.hidden, if (n.filmstrip) Names.shown else Names.hidden, n.strip_size, if (n.reduce_motion) Motion.reduced else Motion.shown, if (n.pinned_only) Folders.pinned else Folders.tree, if (n.detailed_log) LogLevel.detailed else LogLevel.errors, n.interface_size, @as(std.fmt.Alt(Graphics, writeCard), .{ .data = n.graphics }), n.density, n.sidebar_side, if (n.navigator) Names.shown else Names.hidden });
}

fn writeCard(g: Graphics, w: *Writer) Writer.Error!void {
    switch (g) {
        .automatic, .off => try w.print(".{t}", .{g}),
        .card => |c| try w.print("\"{x:0>4}:{x:0>4}\"", .{ c.vendor, c.device }),
    }
}

/// `writeCard` read back.
fn readCard(node: zon.Node) ?Graphics {
    switch (node.value) {
        .literal => |l| {
            if (std.mem.eql(u8, l, "automatic")) return .automatic;
            return if (std.mem.eql(u8, l, "off")) .off else null;
        },
        .string => |s| {
            const colon = std.mem.indexOfScalar(u8, s, ':') orelse return null;
            return .{ .card = .{ .vendor = hex(s[0..colon]) orelse return null, .device = hex(s[colon + 1 ..]) orelse return null } };
        },
        else => return null,
    }
}

fn hex(s: []const u8) ?u32 {
    if (s.len < 1 or s.len > 8) return null;
    for (s) |c| if (!std.ascii.isHex(c)) return null;
    return std.fmt.parseInt(u32, s, 16) catch null;
}

pub const Read = struct {
    settings: Settings = .{},
    /// The first value refused or field not known (that setting left at its default, the rest
    /// read).
    refused: ?Diagnostic = null,
    /// Written by a newer Bayerz: what this one knows was read; never write over it.
    newer: bool = false,
};

pub const Error = error{ OutOfMemory, Syntax, TooLarge, Schema };

/// Reads a settings file. Fails only when nothing can be read: not ZON, not an object, too
/// large, or no schema this code understands.
pub fn parse(gpa: Allocator, bytes: []const u8, diag: ?*Diagnostic) Error!Read {
    if (bytes.len > max_bytes) {
        Diagnostic.set(diag, .{ .reason = "settings file too large", .value = bytes.len, .expected = max_bytes });
        return error.TooLarge;
    }
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const root = try zon.parse(arena.allocator(), bytes, diag);
    const fields = switch (root.value) {
        .fields => |f| f,
        else => {
            Diagnostic.set(diag, .{ .reason = "not an object of settings", .offset = root.offset });
            return error.Schema;
        },
    };
    var out: Read = .{};
    const version: u64 = for (fields) |f| {
        if (!std.mem.eql(u8, f.name, "schema")) continue;
        break integer(f.node, 0, std.math.maxInt(u32)) orelse {
            Diagnostic.set(diag, .{ .reason = "schema not a whole number", .offset = f.node.offset });
            return error.Schema;
        };
    } else {
        Diagnostic.set(diag, .{ .reason = "missing field .schema", .offset = root.offset });
        return error.Schema;
    };
    if (version < 1) {
        Diagnostic.set(diag, .{ .reason = "schema 0 is not a settings file", .offset = root.offset });
        return error.Schema;
    }
    out.newer = version > schema;
    const s = &out.settings;
    // Each known field once, the first kept (a set, so a file of thousands of fields reads in
    // time linear in its length).
    const known = [_][]const u8{ "schema", "theme", "clipping_marks", "backdrop", "margin", "frame", "sidebar_width", "scope", "modules_open", "export_profile", "thumbnails", "thumbnail_size", "language", "library_view", "library_names", "library_filters", "filmstrip", "filmstrip_size", "animations", "folders", "log", "interface_size", "graphics_card", "density", "sidebar_side", "navigator" };
    var seen: [known.len]bool = @splat(false);
    for (fields) |f| {
        const refused: ?[]const u8 = blk: {
            for (known, &seen) |name, *was| if (std.mem.eql(u8, name, f.name)) {
                if (was.*) break :blk "field given twice";
                was.* = true;
            };
            if (std.mem.eql(u8, f.name, "schema")) break :blk null;
            if (std.mem.eql(u8, f.name, "theme")) {
                s.theme = literal(Kind, f.node) orelse break :blk "theme not light, medium or dark";
            } else if (std.mem.eql(u8, f.name, "clipping_marks")) {
                s.stripes = (literal(Marks, f.node) orelse break :blk "clipping marks not colour or stripes") == .stripes;
            } else if (std.mem.eql(u8, f.name, "backdrop")) {
                s.backdrop = literal(Backdrop, f.node) orelse break :blk "backdrop not grey, theme, black or white";
            } else if (std.mem.eql(u8, f.name, "margin")) {
                s.margin = @floatFromInt(integer(f.node, 0, max_margin) orelse break :blk "margin not a whole number of pixels from 0 to 100");
            } else if (std.mem.eql(u8, f.name, "frame")) {
                const pct = integer(f.node, min_frame, max_frame) orelse break :blk "frame not a whole percent from 1 to 20";
                s.frame = @as(f32, @floatFromInt(pct)) / 100;
            } else if (std.mem.eql(u8, f.name, "sidebar_width")) {
                s.sidebar_width = @floatFromInt(integer(f.node, bz_ui.shell.sidebar_min, bz_ui.shell.sidebar_max) orelse break :blk "sidebar width not whole pixels from 240 to 560");
            } else if (std.mem.eql(u8, f.name, "scope")) {
                s.scope = literal(Scope, f.node) orelse break :blk "scope not histogram, waveform, parade or vectorscope";
            } else if (std.mem.eql(u8, f.name, "modules_open")) {
                s.one_module = (literal(Opening, f.node) orelse break :blk "modules open not one or many") == .one;
            } else if (std.mem.eql(u8, f.name, "export_profile")) {
                s.export_profile = literal(ExportProfile, f.node) orelse break :blk "export profile not srgb, display_p3, adobe_rgb, prophoto, rec2020 or cmyk";
            } else if (std.mem.eql(u8, f.name, "thumbnails")) {
                s.camera_previews = (literal(Thumbs, f.node) orelse break :blk "thumbnails not bayerz or camera") == .camera;
            } else if (std.mem.eql(u8, f.name, "thumbnail_size")) {
                s.thumb_size = @floatFromInt(integer(f.node, bz_ui.shell.thumb_min, bz_ui.shell.thumb_max) orelse break :blk "thumbnail size not whole pixels from 96 to 320");
            } else if (std.mem.eql(u8, f.name, "language")) {
                s.language = literal(LanguageChoice, f.node) orelse break :blk "language not automatic, english or italian";
            } else if (std.mem.eql(u8, f.name, "library_view")) {
                s.library_view = literal(LibraryView, f.node) orelse break :blk "library view not grid, rows or columns";
            } else if (std.mem.eql(u8, f.name, "library_names")) {
                s.library_names = (literal(Names, f.node) orelse break :blk "library names not shown or hidden") == .shown;
            } else if (std.mem.eql(u8, f.name, "library_filters")) {
                s.library_filters = (literal(Names, f.node) orelse break :blk "library filters not shown or hidden") == .shown;
            } else if (std.mem.eql(u8, f.name, "filmstrip")) {
                s.filmstrip = (literal(Names, f.node) orelse break :blk "filmstrip not shown or hidden") == .shown;
            } else if (std.mem.eql(u8, f.name, "filmstrip_size")) {
                s.strip_size = @floatFromInt(integer(f.node, bz_ui.shell.strip_min, bz_ui.shell.strip_max) orelse break :blk "filmstrip size not whole pixels from 40 to 200");
            } else if (std.mem.eql(u8, f.name, "animations")) {
                s.reduce_motion = (literal(Motion, f.node) orelse break :blk "animations not shown or reduced") == .reduced;
            } else if (std.mem.eql(u8, f.name, "folders")) {
                s.pinned_only = (literal(Folders, f.node) orelse break :blk "folders not tree or pinned") == .pinned;
            } else if (std.mem.eql(u8, f.name, "log")) {
                s.detailed_log = (literal(LogLevel, f.node) orelse break :blk "log not errors or detailed") == .detailed;
            } else if (std.mem.eql(u8, f.name, "interface_size")) {
                const v = integer(f.node, 0, 1000) orelse 0;
                if (std.mem.indexOfScalar(u32, &bz_ui.shell.interface_sizes, v) == null) break :blk "interface size not 90, 100, 110, 125 or 150";
                s.interface_size = v;
            } else if (std.mem.eql(u8, f.name, "graphics_card")) {
                s.graphics = readCard(f.node) orelse break :blk "graphics card not automatic, off or numbers like \"1002:73ef\"";
            } else if (std.mem.eql(u8, f.name, "density")) {
                s.density = literal(bz_ui.Theme.Density, f.node) orelse break :blk "density not normal or compact";
            } else if (std.mem.eql(u8, f.name, "sidebar_side")) {
                s.sidebar_side = literal(bz_ui.shell.Side, f.node) orelse break :blk "sidebar side not right or left";
            } else if (std.mem.eql(u8, f.name, "navigator")) {
                s.navigator = (literal(Names, f.node) orelse break :blk "navigator not shown or hidden") == .shown;
            } else if (!out.newer) break :blk "unknown field";
            break :blk null;
        };
        if (refused) |reason| if (out.refused == null) {
            out.refused = .{ .reason = reason, .offset = f.offset };
        };
    }
    return out;
}

fn literal(comptime E: type, node: zon.Node) ?E {
    return switch (node.value) {
        .literal => |l| std.meta.stringToEnum(E, l),
        else => null,
    };
}

fn integer(node: zon.Node, min: u32, max: u32) ?u32 {
    const text = switch (node.value) {
        .number => |n| n,
        else => return null,
    };
    const v = std.fmt.parseInt(u32, text, 10) catch return null;
    return if (v < min or v > max) null else v;
}

/// Whether a file that failed with `err` may be replaced by the window's settings: only one
/// read and found not to be settings, never one too large or unreadable (perhaps a newer
/// Bayerz's, or for now).
pub fn replaceable(err: anyerror) bool {
    return err == error.Syntax or err == error.Schema;
}

/// What `load` found.
pub const Loaded = union(enum) {
    /// No file: the defaults.
    none,
    /// `line`: where `refused` is, when it is.
    read: struct { read: Read, line: usize = 0 },
    /// The file could not be read: the defaults. `err` is the file system's or `parse`'s,
    /// `line` where the parse stopped (0: not known).
    failed: struct { err: anyerror, why: Diagnostic, line: usize = 0 },
};

/// Reads the file at `path` (from `dir`); never fails but for memory.
pub fn load(gpa: Allocator, io: std.Io, dir: std.Io.Dir, path: []const u8) Allocator.Error!Loaded {
    const bytes = dir.readFileAlloc(io, path, gpa, .limited(max_bytes + 1)) catch |err| switch (err) {
        error.FileNotFound => return .none,
        error.OutOfMemory => return error.OutOfMemory,
        error.StreamTooLong => return .{ .failed = .{ .err = error.TooLarge, .why = .{ .reason = "settings file too large", .expected = max_bytes } } },
        else => return .{ .failed = .{ .err = err, .why = .{ .reason = "cannot read" } } },
    };
    defer gpa.free(bytes);
    var why: Diagnostic = .{ .reason = "" };
    const r = parse(gpa, bytes, &why) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return .{ .failed = .{ .err = err, .why = why, .line = lineOf(bytes, why.offset) } },
    };
    return .{ .read = .{ .read = r, .line = lineOf(bytes, if (r.refused) |x| x.offset else null) } };
}

fn lineOf(bytes: []const u8, offset: ?u64) usize {
    const o = offset orelse return 0;
    return zon.position(bytes, @intCast(@min(o, bytes.len))).line;
}

/// Writes `v` to `path` (from `dir`) in one step, making its folder when missing.
pub fn save(io: std.Io, dir: std.Io.Dir, path: []const u8, v: Settings) !void {
    if (std.fs.path.dirname(path)) |folder| try dir.createDirPath(io, folder);
    var buf: [2048]u8 = undefined;
    var w: Writer = .fixed(&buf);
    write(v, &w) catch unreachable;
    var atomic = try dir.createFileAtomic(io, path, .{ .replace = true });
    defer atomic.deinit(io);
    var fw = atomic.file.writer(io, &.{});
    fw.interface.writeAll(w.buffered()) catch return fw.err orelse error.WriteFailed;
    try atomic.replace(io);
}

/// What the window keeps of its settings: what the file holds and what the window started
/// with (the file, then the command's options). A setting goes to the file once it is changed
/// in the window; an option given on the command line alone stays for that run.
pub const Keeper = struct {
    /// What the file holds (or will, once written).
    file: Settings,
    start: Settings,
    touched: [names.len]bool = @splat(false),
    /// Never write: the file is a newer Bayerz's, or there is no folder.
    frozen: bool = false,

    const names = std.meta.fieldNames(Settings);

    pub fn init(file: Settings, start: Settings) Keeper {
        return .{ .file = file.normal(), .start = start };
    }

    /// The settings to write now that the window shows `now`, or null when the file holds
    /// them already. `written` must follow a successful write.
    pub fn due(k: *Keeper, now: Settings) ?Settings {
        if (k.frozen) return null;
        var next = k.file;
        inline for (names, 0..) |name, i| {
            if (!std.meta.eql(@field(now, name), @field(k.start, name))) k.touched[i] = true;
            if (k.touched[i]) @field(next, name) = @field(now, name);
        }
        next = next.normal();
        return if (next.eql(k.file)) null else next;
    }

    pub fn written(k: *Keeper, v: Settings) void {
        k.file = v.normal();
    }
};
