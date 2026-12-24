//! The presets a person saved for single modules, by name, kept in `module-presets.zon` in
//! Bayerz's folder (`$XDG_CONFIG_HOME/bayerz`, else `~/.config/bayerz`):
//!
//! ```
//! .{
//!     .schema = 16,
//!     .presets = .{
//!         .{ .title = "Mountain sun", .edit = .{ .instances = .{ .{ .module = .agx, .params = .{ ... } } }, .masks = .{} } },
//!     },
//! }
//! ```
//!
//! Each holds the values of one module's own instance, written and checked as a sidecar's are
//! (`.schema` is the sidecars'), so values of an older Bayerz read as its sidecars do. The file
//! may be edited by hand or come from others: untrusted bytes. A preset refused is left out and
//! the rest read.

const std = @import("std");
const core = @import("bz_core");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const zon = @import("zon.zig");
const Sidecar = @import("Sidecar.zig");
const Variant = Sidecar.Variant;
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const Diagnostic = core.Diagnostic;
const Edit = modules.Edit;

const ModulePresets = @This();

pub const file_name = "module-presets.zon";
pub const max_bytes = 1 << 20;
/// The most presets of one module.
pub const max_each = 20;
const max_all = max_each * std.enums.values(modules.Id).len;

/// A preset's name: a label (`pipe.validLabel`), any script.
pub const Title = struct {
    buf: [4 * pipe.max_label]u8 = undefined,
    len: u8 = 0,

    /// Null when `s` cannot be one.
    pub fn of(s: []const u8) ?Title {
        if (!pipe.validLabel(s)) return null;
        var t: Title = .{ .len = @intCast(s.len) };
        @memcpy(t.buf[0..s.len], s);
        return t;
    }

    pub fn slice(t: *const Title) []const u8 {
        return t.buf[0..t.len];
    }
};

pub const Preset = struct {
    title: Title,
    params: modules.Params,

    pub fn module(p: *const Preset) modules.Id {
        return std.meta.activeTag(p.params);
    }
};

/// Whether module `id` takes presets: not what belongs to one photo (its crop, its spots), nor
/// the sensor's repairs, a choice or a switch each.
pub fn holds(id: modules.Id) bool {
    return switch (id) {
        .crop, .retouch, .hot_pixels, .highlights, .chromatic_aberration, .demosaic => false,
        else => true,
    };
}

/// In the file's order, the titles of one module all different.
items: std.ArrayList(Preset) = .empty,
/// The first preset left out when read, and why.
refused: ?Diagnostic = null,

pub fn deinit(m: *ModulePresets, gpa: Allocator) void {
    m.items.deinit(gpa);
    m.* = undefined;
}

/// The place of module `id`'s preset called `title`.
pub fn find(m: *const ModulePresets, id: modules.Id, title: []const u8) ?usize {
    for (m.items.items, 0..) |*p, i| if (p.module() == id and std.mem.eql(u8, p.title.slice(), title)) return i;
    return null;
}

/// The first preset whose values are `params`.
pub fn matching(m: *const ModulePresets, params: modules.Params) ?*const Preset {
    for (m.items.items) |*p| if (std.meta.eql(p.params, params)) return p;
    return null;
}

pub fn count(m: *const ModulePresets, id: modules.Id) usize {
    var n: usize = 0;
    for (m.items.items) |*p| n += @intFromBool(p.module() == id);
    return n;
}

/// A change of the list.
pub const Change = union(enum) {
    /// Added under a name the module has not.
    put: Preset,
    /// Put in place of the module's preset of that name; added when it is gone.
    replace: Preset,
    rename: struct { module: modules.Id, title: Title, to: Title },
    delete: struct { module: modules.Id, title: Title },
};

pub const ChangeError = error{ OutOfMemory, NoSuchPreset, NameTaken, TooMany, NotHeld };

pub fn apply(m: *ModulePresets, gpa: Allocator, change: Change) ChangeError!void {
    switch (change) {
        .put, .replace => |p| {
            if (!holds(p.module())) return error.NotHeld;
            if (m.find(p.module(), p.title.slice())) |i| {
                if (change == .put) return error.NameTaken;
                m.items.items[i] = p;
                return;
            }
            if (m.count(p.module()) >= max_each) return error.TooMany;
            try m.items.append(gpa, p);
        },
        .rename => |r| {
            const i = m.find(r.module, r.title.slice()) orelse return error.NoSuchPreset;
            if (m.find(r.module, r.to.slice())) |j| if (j != i) return error.NameTaken;
            m.items.items[i].title = r.to;
        },
        .delete => |d| _ = m.items.orderedRemove(m.find(d.module, d.title.slice()) orelse return error.NoSuchPreset),
    }
}

pub const Error = Variant.Error;

/// Reads a presets file; fails only when nothing can be read.
pub fn parse(gpa: Allocator, bytes: []const u8, diag: ?*Diagnostic) Error!ModulePresets {
    if (bytes.len > max_bytes) {
        Diagnostic.set(diag, .{ .reason = "presets file too large", .value = bytes.len, .expected = max_bytes });
        return error.TooLarge;
    }
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const root = try zon.parse(arena.allocator(), bytes, diag);
    var r: Variant.Reader = .{ .gpa = gpa, .diag = diag };
    const top = try r.object(root, &.{ "schema", "presets" });
    const version_node = try r.need(top, root, "schema");
    r.version = try r.integer(version_node);
    // The first schema there was such a file with.
    if (r.version < Variant.rating_schema) return r.fail(version_node.offset, "schema too old for a presets file", error.Schema);
    if (r.version > Sidecar.schema) {
        Diagnostic.set(diag, .{ .reason = "written by a newer Bayerz", .offset = version_node.offset, .value = r.version, .expected = Sidecar.schema });
        return error.NewerSchema;
    }
    const list = try r.list(try r.need(top, root, "presets"), max_all, "too many presets");
    var out: ModulePresets = .{};
    errdefer out.deinit(gpa);
    for (list) |node| {
        var why: Diagnostic = .{ .reason = "" };
        const one: Variant.Reader = .{ .gpa = gpa, .diag = &why, .version = r.version };
        const p = preset(&one, node) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                if (out.refused == null) out.refused = why;
                continue;
            },
        };
        const reason: []const u8 = if (out.find(p.module(), p.title.slice()) != null)
            "two presets of a module with one name"
        else if (out.count(p.module()) >= max_each)
            "too many presets of a module"
        else {
            try out.items.append(gpa, p);
            continue;
        };
        if (out.refused == null) out.refused = .{ .reason = reason, .offset = node.offset };
    }
    return out;
}

fn preset(r: *const Variant.Reader, node: zon.Node) Error!Preset {
    const o = try r.object(node, &.{ "title", "edit" });
    const title_node = try r.need(o, node, "title");
    const title = Title.of(try r.string(title_node)) orelse return r.fail(title_node.offset, "a title not of 1 to 32 printable characters", error.InvalidEdit);
    const edit_node = try r.need(o, node, "edit");
    var e = try r.edit(edit_node);
    defer e.deinit(r.gpa);
    if (e.instances.items.len != 1 or e.masks.items.len != 0) return r.fail(edit_node.offset, "a preset not of one module", error.InvalidEdit);
    const i = &e.instances.items[0];
    if (i.name.len != 0 or i.mask.len != 0 or !holds(i.id())) return r.fail(edit_node.offset, "a preset not of a module's own values", error.InvalidEdit);
    return .{ .title = title, .params = i.params };
}

/// Writes the list in canonical form.
pub fn write(m: *const ModulePresets, w: *Writer) Writer.Error!void {
    try w.print(".{{\n    .schema = {d},\n    .presets = .{{\n", .{Sidecar.schema});
    for (m.items.items) |*p| {
        try w.print("        .{{\n            .title = \"{s}\",\n            .edit = ", .{p.title.slice()});
        var one = [_]Edit.Instance{.{ .name = "", .params = p.params }};
        const e: Edit = .{ .instances = .fromOwnedSlice(&one) };
        try Variant.writeEdit(w, &e, 3);
        try w.writeAll(",\n        },\n");
    }
    try w.writeAll("    },\n}\n");
}

/// Reads the file at `path` (from `dir`); empty when there is none.
pub fn load(gpa: Allocator, io: std.Io, dir: std.Io.Dir, path: []const u8, diag: ?*Diagnostic) !ModulePresets {
    const bytes = dir.readFileAlloc(io, path, gpa, .limited(max_bytes + 1)) catch |err| switch (err) {
        error.FileNotFound => return .{},
        error.StreamTooLong => {
            Diagnostic.set(diag, .{ .reason = "presets file too large", .expected = max_bytes });
            return error.TooLarge;
        },
        else => |e| {
            Diagnostic.set(diag, .{ .reason = "cannot read" });
            return e;
        },
    };
    defer gpa.free(bytes);
    return parse(gpa, bytes, diag);
}

/// Makes `change` to the file at `path` as it is now (another window may have written it) and
/// returns what it holds then. A file that cannot be read, or with a preset left out, is not
/// written over.
pub fn update(gpa: Allocator, io: std.Io, dir: std.Io.Dir, path: []const u8, change: Change, diag: ?*Diagnostic) !ModulePresets {
    var m = try load(gpa, io, dir, path, diag);
    errdefer m.deinit(gpa);
    if (m.refused) |why| {
        Diagnostic.set(diag, why);
        return error.InvalidEdit;
    }
    try m.apply(gpa, change);
    if (std.fs.path.dirname(path)) |folder| try dir.createDirPath(io, folder);
    var w: Writer.Allocating = .init(gpa);
    defer w.deinit();
    m.write(&w.writer) catch return error.OutOfMemory;
    if (w.written().len > max_bytes) return error.TooLarge;
    var atomic = try dir.createFileAtomic(io, path, .{ .replace = true });
    defer atomic.deinit(io);
    var fw = atomic.file.writer(io, &.{});
    fw.interface.writeAll(w.written()) catch return fw.err orelse error.WriteFailed;
    try atomic.file.sync(io);
    try atomic.replace(io);
    return m;
}

test {
    _ = @import("tests/module_presets_test.zig");
}
