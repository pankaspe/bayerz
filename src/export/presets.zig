//! The export presets a person saved, kept in `export-presets.zon` in Bayerz's folder
//! (`$XDG_CONFIG_HOME/bayerz`, else `~/.config/bayerz`):
//!
//! ```
//! .{
//!     .schema = 1,
//!     .presets = .{
//!         .{
//!             .title = "Blog",
//!             .size = .long_edge,
//!             .long_edge = 1600,
//!             .format = .jpeg,
//!             .quality = 85,
//!             .space = .srgb,
//!             .name = "{name}_blog",
//!         },
//!     },
//! }
//! ```
//!
//! `.last` (optional, a preset without a title) is the recipe the window last exported with.
//! A field left out keeps the recipe's default (`.space = .settings`: the one Settings names;
//! `.depth = .auto`: the format's own). The file may be edited by hand, so it is read as
//! untrusted bytes: a preset with a value refused is left out and the rest read.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const core = @import("bz_core");
const zon = @import("bz_edit").zon;
const Diagnostic = core.Diagnostic;
const Recipe = @import("Recipe.zig");
const Format = @import("write.zig").Format;
const Space = @import("space.zig").Space;
const Preset = Recipe.Preset;

pub const file_name = "export-presets.zon";
pub const schema = 1;
pub const max_bytes = 256 << 10;
/// The most presets kept.
pub const max_presets = 64;

const Depth = enum { auto, @"8", @"16" };
const SpaceWord = enum { settings, srgb, display_p3, adobe_rgb, prophoto, rec2020, cmyk };

pub const Read = struct {
    /// Owned by the caller (`gpa`).
    presets: []Preset,
    /// The recipe last exported with, when kept.
    last: ?Recipe = null,
    /// The first preset left out, and why.
    refused: ?Diagnostic = null,
    /// Written by a newer Bayerz: never write over it.
    newer: bool = false,

    pub fn deinit(r: *Read, gpa: Allocator) void {
        gpa.free(r.presets);
        r.* = undefined;
    }
};

pub const Error = error{ OutOfMemory, Syntax, TooLarge, Schema };

/// Reads a presets file; fails only when nothing can be read.
pub fn parse(gpa: Allocator, bytes: []const u8, diag: ?*Diagnostic) Error!Read {
    if (bytes.len > max_bytes) {
        Diagnostic.set(diag, .{ .reason = "presets file too large", .value = bytes.len, .expected = max_bytes });
        return error.TooLarge;
    }
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const root = try zon.parse(arena.allocator(), bytes, diag);
    const fields = switch (root.value) {
        .fields => |f| f,
        else => {
            Diagnostic.set(diag, .{ .reason = "not an object of presets", .offset = root.offset });
            return error.Schema;
        },
    };
    var version: ?u64 = null;
    var list: []const zon.Node = &.{};
    var last_node: ?zon.Node = null;
    for (fields) |f| {
        if (std.mem.eql(u8, f.name, "schema")) {
            version = integer(f.node, 1, std.math.maxInt(u32)) orelse {
                Diagnostic.set(diag, .{ .reason = "schema not a whole number from 1", .offset = f.node.offset });
                return error.Schema;
            };
        } else if (std.mem.eql(u8, f.name, "last")) {
            last_node = f.node;
        } else if (std.mem.eql(u8, f.name, "presets")) {
            list = switch (f.node.value) {
                .items => |i| i,
                .fields => |x| if (x.len == 0) &.{} else {
                    Diagnostic.set(diag, .{ .reason = "presets not a list", .offset = f.node.offset });
                    return error.Schema;
                },
                else => {
                    Diagnostic.set(diag, .{ .reason = "presets not a list", .offset = f.node.offset });
                    return error.Schema;
                },
            };
        }
    }
    const v = version orelse {
        Diagnostic.set(diag, .{ .reason = "missing field .schema", .offset = root.offset });
        return error.Schema;
    };
    var out: std.ArrayList(Preset) = .empty;
    errdefer out.deinit(gpa);
    var refused: ?Diagnostic = null;
    for (list) |node| {
        if (out.items.len == max_presets) {
            if (refused == null) refused = .{ .reason = "more than 64 presets", .offset = node.offset };
            break;
        }
        var why: Diagnostic = .{ .reason = "" };
        const p = preset(node, v > schema, true, &why) orelse {
            if (refused == null) refused = why;
            continue;
        };
        try out.append(gpa, p);
    }
    var last: ?Recipe = null;
    if (last_node) |n| {
        var why: Diagnostic = .{ .reason = "" };
        if (preset(n, v > schema, false, &why)) |p| last = p.recipe else if (refused == null) {
            refused = why;
        }
    }
    return .{ .presets = try out.toOwnedSlice(gpa), .last = last, .refused = refused, .newer = v > schema };
}

fn preset(node: zon.Node, newer: bool, titled: bool, why: *Diagnostic) ?Preset {
    const fields = switch (node.value) {
        .fields => |f| f,
        else => {
            why.* = .{ .reason = "a preset not an object", .offset = node.offset };
            return null;
        },
    };
    var p: Preset = .{ .title = .{}, .recipe = .{} };
    const r = &p.recipe;
    const known = comptime blk: {
        const names = std.meta.fieldNames(Recipe);
        var all: [names.len + 1][]const u8 = undefined;
        for (names, 0..) |n, i| all[i] = n;
        all[names.len] = "title";
        break :blk all;
    };
    var seen: [known.len]bool = @splat(false);
    for (fields) |f| {
        const reason: ?[]const u8 = blk: {
            const i = for (known, 0..) |k, i| {
                if (std.mem.eql(u8, k, f.name)) break i;
            } else break :blk if (newer) null else "unknown field";
            if (seen[i]) break :blk "field given twice";
            seen[i] = true;
            const n = f.node;
            if (std.mem.eql(u8, f.name, "title")) {
                const s = text(n) orelse break :blk "title not a text";
                p.title.set(std.mem.trim(u8, s, " "));
                if (titled and p.title.len == 0) break :blk "title empty";
            } else if (std.mem.eql(u8, f.name, "size")) {
                r.size = literal(Recipe.Size, n) orelse break :blk "size not long_edge, box, full or percent";
            } else if (std.mem.eql(u8, f.name, "long_edge")) {
                r.long_edge = integer(n, 1, core.limits.max_dimension) orelse break :blk "long edge not whole pixels";
            } else if (std.mem.eql(u8, f.name, "width")) {
                r.width = integer(n, 1, core.limits.max_dimension) orelse break :blk "width not whole pixels";
            } else if (std.mem.eql(u8, f.name, "height")) {
                r.height = integer(n, 1, core.limits.max_dimension) orelse break :blk "height not whole pixels";
            } else if (std.mem.eql(u8, f.name, "linked")) {
                r.linked = boolean(n) orelse break :blk "linked not true or false";
            } else if (std.mem.eql(u8, f.name, "typed")) {
                r.typed = literal(Recipe.Side, n) orelse break :blk "typed not width or height";
            } else if (std.mem.eql(u8, f.name, "percent")) {
                r.percent = @intCast(integer(n, 1, 100) orelse break :blk "percent not 1 to 100");
            } else if (std.mem.eql(u8, f.name, "format")) {
                r.format = literal(Format, n) orelse break :blk "format not jpeg, tiff, png or webp";
            } else if (std.mem.eql(u8, f.name, "quality")) {
                r.quality = @intCast(integer(n, 1, 100) orelse break :blk "quality not 1 to 100");
            } else if (std.mem.eql(u8, f.name, "lossless")) {
                r.lossless = boolean(n) orelse break :blk "lossless not true or false";
            } else if (std.mem.eql(u8, f.name, "depth")) {
                r.depth = switch (literal(Depth, n) orelse break :blk "depth not auto, 8 or 16") {
                    .auto => null,
                    .@"8" => .@"8",
                    .@"16" => .@"16",
                };
            } else if (std.mem.eql(u8, f.name, "space")) {
                const w = literal(SpaceWord, n) orelse break :blk "space not settings, srgb, display_p3, adobe_rgb, prophoto, rec2020 or cmyk";
                r.space = if (w == .settings) null else std.meta.stringToEnum(Space, @tagName(w)).?;
            } else if (std.mem.eql(u8, f.name, "sharpen")) {
                r.sharpen = literal(Recipe.Sharpen, n) orelse break :blk "sharpen not off, screen or print";
            } else if (std.mem.eql(u8, f.name, "shooting")) {
                r.shooting = boolean(n) orelse break :blk "shooting not true or false";
            } else if (std.mem.eql(u8, f.name, "gps")) {
                r.gps = boolean(n) orelse break :blk "gps not true or false";
            } else if (std.mem.eql(u8, f.name, "software")) {
                r.software = boolean(n) orelse break :blk "software not true or false";
            } else if (std.mem.eql(u8, f.name, "name")) {
                r.name.set(text(n) orelse break :blk "name not a text");
            } else if (std.mem.eql(u8, f.name, "folder")) {
                r.folder.set(text(n) orelse break :blk "folder not a text");
            }
            break :blk null;
        };
        if (reason) |rs| {
            why.* = .{ .reason = rs, .offset = f.offset };
            return null;
        }
    }
    if (titled and p.title.len == 0) {
        why.* = .{ .reason = "a preset without a title", .offset = node.offset };
        return null;
    }
    if (!r.format.holdsCmyk() and r.space == .cmyk) {
        why.* = .{ .reason = "PNG and WebP hold no CMYK", .offset = node.offset };
        return null;
    }
    return p;
}

fn literal(comptime E: type, node: zon.Node) ?E {
    return switch (node.value) {
        .literal => |l| std.meta.stringToEnum(E, l),
        // `.@"8"` is read as the literal 8 by no reader of ours: accept the number too.
        .number => |n| std.meta.stringToEnum(E, n),
        else => null,
    };
}

fn integer(node: zon.Node, min: u32, max: u32) ?u32 {
    const t = switch (node.value) {
        .number => |n| n,
        else => return null,
    };
    const v = std.fmt.parseInt(u32, t, 10) catch return null;
    return if (v < min or v > max) null else v;
}

fn boolean(node: zon.Node) ?bool {
    return switch (node.value) {
        .boolean => |b| b,
        else => null,
    };
}

fn text(node: zon.Node) ?[]const u8 {
    const s = switch (node.value) {
        .string => |s| s,
        else => return null,
    };
    return if (Recipe.Text.valid(s)) s else null;
}

/// Writes `presets` and `last` in canonical form (every field).
pub fn write(presets: []const Preset, last: ?Recipe, w: *Writer) Writer.Error!void {
    try w.print(".{{\n    .schema = {d},\n", .{schema});
    if (last) |l| {
        try w.writeAll("    .last = ");
        try one(.{ .title = .{}, .recipe = l }, w);
    }
    try w.writeAll("    .presets = .{\n");
    for (presets) |p| {
        try w.writeAll("        ");
        try one(p, w);
    }
    try w.writeAll("    },\n}\n");
}

fn one(p: Preset, w: *Writer) Writer.Error!void {
    {
        const r = &p.recipe;
        // Said only when it is not so: a Bayerz before it reads the rest.
        const lossless = if (r.lossless) "" else "            .lossless = false,\n";
        const depth: Depth = if (r.depth) |d| (if (d == .@"8") .@"8" else .@"16") else .auto;
        try w.print(
            \\.{{
            \\            .title = "{s}",
            \\            .size = .{t},
            \\            .long_edge = {d},
            \\            .width = {d},
            \\            .height = {d},
            \\            .linked = {},
            \\            .typed = .{t},
            \\            .percent = {d},
            \\            .format = .{t},
            \\            .quality = {d},
            \\{s}            .depth = {s},
            \\            .space = .{s},
            \\            .sharpen = .{t},
            \\            .shooting = {},
            \\            .gps = {},
            \\            .software = {},
            \\            .name = "{s}",
            \\            .folder = "{s}",
            \\        }},
            \\
        , .{
            p.title.slice(),                              r.size,    r.long_edge, r.width,  r.height,   r.linked,       r.typed,
            r.percent,                                    r.format,  r.quality,   lossless,
            switch (depth) {
                .auto => ".auto",
                .@"8" => "8",
                .@"16" => "16",
            },
            if (r.space) |s| @tagName(s) else "settings", r.sharpen, r.shooting,  r.gps,    r.software, r.name.slice(), r.folder.slice(),
        });
    }
}

/// `r` on one line, as a preset without a title (the export queue's batches).
pub fn writeRecipe(r: Recipe, w: *Writer) Writer.Error!void {
    var buf: [2048]u8 = undefined;
    var one_w: Writer = .fixed(&buf);
    one(.{ .title = .{}, .recipe = r }, &one_w) catch unreachable;
    // The same fields as a preset's, its new lines and indents made single spaces (texts hold
    // no `"`, so what lies between two is a text, kept as it is), the last comma left out.
    const all = std.mem.trimEnd(u8, one_w.buffered(), "\n,");
    var quoted = false;
    var space = false;
    for (all) |c| {
        if (c == '"') quoted = !quoted;
        if (!quoted and (c == '\n' or c == ' ')) {
            space = true;
            continue;
        }
        if (space) try w.writeByte(' ');
        space = false;
        try w.writeByte(c);
    }
}

/// A recipe written by `writeRecipe` (or a preset's fields, title ignored); null when its
/// bytes do not read as one.
pub fn readRecipe(gpa: Allocator, bytes: []const u8) Allocator.Error!?Recipe {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const node = zon.parse(arena.allocator(), bytes, null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return null,
    };
    var why: Diagnostic = .{ .reason = "" };
    const p = preset(node, false, false, &why) orelse return null;
    return p.recipe;
}

/// What `load` found.
pub const Loaded = union(enum) {
    none,
    read: Read,
    failed: struct { err: anyerror, why: Diagnostic },
};

/// Reads the file at `path` (from `dir`); never fails but for memory.
pub fn load(gpa: Allocator, io: std.Io, dir: std.Io.Dir, path: []const u8) Allocator.Error!Loaded {
    const bytes = dir.readFileAlloc(io, path, gpa, .limited(max_bytes + 1)) catch |err| switch (err) {
        error.FileNotFound => return .none,
        error.OutOfMemory => return error.OutOfMemory,
        error.StreamTooLong => return .{ .failed = .{ .err = error.TooLarge, .why = .{ .reason = "presets file too large", .expected = max_bytes } } },
        else => return .{ .failed = .{ .err = err, .why = .{ .reason = "cannot read" } } },
    };
    defer gpa.free(bytes);
    var why: Diagnostic = .{ .reason = "" };
    const r = parse(gpa, bytes, &why) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return .{ .failed = .{ .err = err, .why = why } },
    };
    return .{ .read = r };
}

/// Writes `presets` and `last` to `path` (from `dir`) in one step, making its folder when
/// missing.
pub fn save(gpa: Allocator, io: std.Io, dir: std.Io.Dir, path: []const u8, presets: []const Preset, last: ?Recipe) !void {
    if (std.fs.path.dirname(path)) |folder| try dir.createDirPath(io, folder);
    var w: Writer.Allocating = .init(gpa);
    defer w.deinit();
    write(presets, last, &w.writer) catch return error.OutOfMemory;
    var atomic = try dir.createFileAtomic(io, path, .{ .replace = true });
    defer atomic.deinit(io);
    var fw = atomic.file.writer(io, &.{});
    fw.interface.writeAll(w.written()) catch return fw.err orelse error.WriteFailed;
    try atomic.replace(io);
}

test {
    _ = @import("tests/presets_test.zig");
}
