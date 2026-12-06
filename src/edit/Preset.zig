//! A preset: part of an edit kept under a name, to give to other pictures. Its file
//! (`NAME.bzp`) is ZON like a sidecar, holding the instances of the modules chosen when it was
//! saved and the named masks they use:
//!
//! ```
//! .{
//!     .schema = 10,
//!     .edit = .{ .instances = .{ ... }, .masks = .{ ... } },
//! }
//! ```
//!
//! Presets are shared as files, so reading treats them as untrusted, as sidecars are.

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

/// The extension of a preset's file.
pub const extension = ".bzp";
/// The largest preset read or written.
pub const max_bytes = 1 << 20;

pub const Error = Variant.Error;

/// Writes `e` as a preset, in canonical form.
pub fn write(e: *const Edit, w: *Writer) Writer.Error!void {
    try w.print(".{{\n    .schema = {d},\n    .edit = ", .{Sidecar.schema});
    try Variant.writeEdit(w, e, 1);
    try w.writeAll(",\n}\n");
}

/// The canonical bytes of preset `e`, owned by the caller; `error.TooLarge` past `max_bytes`.
pub fn serialize(e: *const Edit, gpa: Allocator) error{ OutOfMemory, TooLarge }![]u8 {
    var w: Writer.Allocating = .init(gpa);
    defer w.deinit();
    write(e, &w.writer) catch return error.OutOfMemory;
    if (w.written().len > max_bytes) return error.TooLarge;
    return w.toOwnedSlice();
}

/// Reads a preset; the result owns its memory and is a checked edit with at least one instance.
pub fn parse(gpa: Allocator, bytes: []const u8, diag: ?*Diagnostic) Error!Edit {
    if (bytes.len > max_bytes) {
        Diagnostic.set(diag, .{ .reason = "preset too large", .value = bytes.len, .expected = max_bytes });
        return error.TooLarge;
    }
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const root = try zon.parse(arena.allocator(), bytes, diag);
    var r: Variant.Reader = .{ .gpa = gpa, .diag = diag };
    const top = try r.object(root, &.{ "schema", "edit" });
    const version_node = try r.need(top, root, "schema");
    const version = try r.integer(version_node);
    r.version = version;
    if (version < 4) return r.fail(version_node.offset, "presets start at schema 4", error.Schema);
    if (version > Sidecar.schema) {
        Diagnostic.set(diag, .{ .reason = "written by a newer Bayerz", .offset = version_node.offset, .value = version, .expected = Sidecar.schema });
        return error.NewerSchema;
    }
    const edit_node = try r.need(top, root, "edit");
    var e = try r.edit(edit_node);
    errdefer e.deinit(gpa);
    if (e.instances.items.len == 0) return r.fail(edit_node.offset, "a preset with no instances", error.InvalidEdit);
    return e;
}

/// Whether `name` may name a preset: as a variant's or an instance's.
pub fn validName(name: []const u8) bool {
    return pipe.validName(name);
}

const testing = std.testing;

fn sample(gpa: Allocator) !Edit {
    var e: Edit = .{};
    errdefer e.deinit(gpa);
    try e.setMask(gpa, "sky", &.{.{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0.5, 0.6 }, .to = .{ 0.5, 0.2 } } } }}, .{}, null);
    try e.setMask(gpa, "unused", &.{.{ .op = .add, .source = .{ .range = .{ .channel = .red, .points = .{ 0, 10, 20, 30 } } } }}, .{}, null);
    try e.set(gpa, "exposure.ev", "0.5", null);
    try e.set(gpa, "exposure:sky.ev", "-1", null);
    try e.setInstanceMask(gpa, "exposure:sky", &.{.{ .op = .add, .source = .{ .named = "sky" } }}, .{ .feather = 4 }, 0.8, null);
    try e.set(gpa, "exposure:sky.enabled", "false", null);
    return e;
}

test "a preset keeps the instances chosen and the named masks they use, and reads back the same" {
    const gpa = testing.allocator;
    var e = try sample(gpa);
    defer e.deinit(gpa);
    var p = try e.extract(gpa, null);
    defer p.deinit(gpa);
    try testing.expectEqual(@as(usize, 2), p.instances.items.len);
    try testing.expectEqual(@as(usize, 1), p.masks.items.len);
    try testing.expectEqualStrings("sky", p.masks.items[0].name);
    const bytes = try serialize(&p, gpa);
    defer gpa.free(bytes);
    var back = try parse(gpa, bytes, null);
    defer back.deinit(gpa);
    try testing.expect(try Variant.same(gpa, &p, &back));
    try testing.expect(!back.instances.items[1].enabled);
    // Only some modules: nothing of exposure, so nothing at all.
    var none = try e.extract(gpa, &.{.agx});
    defer none.deinit(gpa);
    try testing.expectEqual(@as(usize, 0), none.instances.items.len);
    try testing.expectEqual(@as(usize, 0), none.masks.items.len);
}

test "merging a preset replaces its instances and masks and keeps the rest" {
    const gpa = testing.allocator;
    var src = try sample(gpa);
    defer src.deinit(gpa);
    var p = try src.extract(gpa, null);
    defer p.deinit(gpa);
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "exposure.ev", "2", null);
    try e.set(gpa, "exposure:face.ev", "0.3", null);
    try e.merge(gpa, &p, null);
    try testing.expectEqual(@as(f32, 0.5), e.find(.exposure, "").?.params.exposure.ev);
    try testing.expectEqual(@as(f32, 0.3), e.find(.exposure, "face").?.params.exposure.ev);
    const sky = e.find(.exposure, "sky").?;
    try testing.expectEqual(@as(f32, -1), sky.params.exposure.ev);
    try testing.expectEqual(@as(f32, 0.8), sky.opacity);
    try testing.expect(!sky.enabled);
    try testing.expect(e.findMask("sky") != null);
    try e.check(null);
}

test "what is not a preset says why" {
    const gpa = testing.allocator;
    const cases = [_]struct { text: []const u8, err: anyerror, reason: []const u8 }{
        .{ .text = ".{ .schema = 3, .edit = .{} }", .err = error.Schema, .reason = "presets start at schema 4" },
        .{ .text = ".{ .schema = 99, .edit = .{} }", .err = error.NewerSchema, .reason = "newer" },
        .{ .text = ".{ .schema = 4, .edit = .{} }", .err = error.InvalidEdit, .reason = "no instances" },
        .{ .text = ".{ .schema = 4 }", .err = error.Schema, .reason = "missing field .edit" },
        .{ .text = ".{ .schema = 4, .edit = .{ .instances = .{ .{ .module = .agx, .enabled = false } } } }", .err = error.InvalidEdit, .reason = "always on" },
        .{ .text = ".{ .schema = 4, .edit = .{ .instances = .{ .{ .module = .exposure, .name = \"a\", .mask = .{ .{ .op = .add, .named = \"gone\" } } } } } }", .err = error.InvalidEdit, .reason = "no named mask" },
        .{ .text = ".{ .schema = 4, .edit = .{ .instances = .{ .{ .module = .exposure, .mask = .{ .{ .op = .add, .gradient = .{ .from = .{ 0, 0 }, .to = .{ 0, 1 } } } } } } } }", .err = error.InvalidEdit, .reason = "takes no mask" },
        .{ .text = ".{ .schema = 4, .edit = .{}, .extra = 1 }", .err = error.Schema, .reason = "unknown field" },
    };
    for (cases) |c| {
        var why: Diagnostic = .{ .reason = "" };
        try testing.expectError(c.err, parse(gpa, c.text, &why));
        if (std.mem.indexOf(u8, why.reason, c.reason) == null) {
            std.log.err("{s}: {s}", .{ c.text, why.reason });
            return error.TestUnexpectedResult;
        }
    }
}

test "reading a preset fails cleanly when memory runs out" {
    const gpa = testing.allocator;
    var e = try sample(gpa);
    defer e.deinit(gpa);
    const bytes = try serialize(&e, gpa);
    defer gpa.free(bytes);
    const Run = struct {
        fn run(a: Allocator, text: []const u8) !void {
            var p = try parse(a, text, null);
            p.deinit(a);
        }
    };
    try testing.checkAllAllocationFailures(gpa, Run.run, .{bytes});
}

fn parseAny(gpa: Allocator, bytes: []const u8) anyerror!void {
    var p = try parse(gpa, bytes, null);
    defer p.deinit(gpa);
    // What reads, writes, and reads back the same.
    const again = serialize(&p, gpa) catch |err| switch (err) {
        error.TooLarge => return,
        else => |e| return e,
    };
    defer gpa.free(again);
    var q = parse(gpa, again, null) catch @panic("a preset written does not read back");
    defer q.deinit(gpa);
    if (!try Variant.same(gpa, &p, &q)) @panic("a preset read back is another");
}

test "fuzz presets" {
    try core.testing.fuzzParser(parseAny, &.{
        ".{ .schema = 4, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 0.5 } } }, .masks = .{} } }",
        ".{ .schema = 4, .edit = .{ .instances = .{ .{ .module = .exposure, .name = \"sky\", .enabled = false, .mask = .{ .{ .op = .add, .named = \"s\" } } } }, .masks = .{ .{ .name = \"s\", .components = .{ .{ .op = .add, .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.1, 0.1 } } } } } } } }",
    });
}
