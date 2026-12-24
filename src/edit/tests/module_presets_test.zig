//! Tests of `ModulePresets`: the file read back, presets refused, hostile bytes, changes.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const modules = @import("bz_modules");
const ModulePresets = @import("../ModulePresets.zig");
const Sidecar = @import("../Sidecar.zig");
const Title = ModulePresets.Title;

fn put(m: *ModulePresets, title: []const u8, params: modules.Params) !void {
    const p: ModulePresets.Preset = .{ .title = Title.of(title).?, .params = params };
    try m.apply(testing.allocator, if (m.find(p.module(), title) != null) .{ .replace = p } else .{ .put = p });
}

test "a preset of every module that takes them is written, and read back the same" {
    const gpa = testing.allocator;
    var m: ModulePresets = .{};
    defer m.deinit(gpa);
    for (std.enums.values(modules.Id)) |id| if (ModulePresets.holds(id)) try put(&m, "Città al sole", modules.defaults(id));
    try put(&m, "Brighter", .{ .exposure = .{ .ev = 0.1 } });
    var w: std.Io.Writer.Allocating = .init(gpa);
    defer w.deinit();
    try m.write(&w.writer);
    var why: core.Diagnostic = .{ .reason = "" };
    var back = try ModulePresets.parse(gpa, w.written(), &why);
    defer back.deinit(gpa);
    try testing.expectEqual(null, back.refused);
    try testing.expectEqual(m.items.items.len, back.items.items.len);
    for (m.items.items, back.items.items) |*a, *b| {
        try testing.expectEqualStrings(a.title.slice(), b.title.slice());
        try testing.expect(std.meta.eql(a.params, b.params));
    }
    try testing.expectEqualStrings("Brighter", back.matching(.{ .exposure = .{ .ev = 0.1 } }).?.title.slice());
    try testing.expectEqual(null, back.matching(.{ .exposure = .{ .ev = 0.2 } }));
}

test "changes: put replaces, names stay apart, a module holds so many" {
    const gpa = testing.allocator;
    var m: ModulePresets = .{};
    defer m.deinit(gpa);
    const a = Title.of("a").?;
    const b = Title.of("b").?;
    try put(&m, "a", .{ .exposure = .{ .ev = 1 } });
    try put(&m, "a", .{ .exposure = .{ .ev = 2 } });
    try put(&m, "b", .{ .exposure = .{ .ev = 3 } });
    try put(&m, "a", modules.defaults(.agx));
    try testing.expectEqual(3, m.items.items.len);
    try testing.expectEqual(2, m.items.items[m.find(.exposure, "a").?].params.exposure.ev);
    try testing.expectError(error.NameTaken, m.apply(gpa, .{ .rename = .{ .module = .exposure, .title = a, .to = b } }));
    try testing.expectError(error.NotHeld, m.apply(gpa, .{ .put = .{ .title = a, .params = modules.defaults(.crop) } }));
    try m.apply(gpa, .{ .delete = .{ .module = .exposure, .title = b } });
    try testing.expectError(error.NoSuchPreset, m.apply(gpa, .{ .delete = .{ .module = .exposure, .title = b } }));
    try m.apply(gpa, .{ .rename = .{ .module = .exposure, .title = a, .to = b } });
    try testing.expect(m.find(.exposure, "a") == null and m.find(.agx, "a") != null);
    for (m.count(.exposure)..ModulePresets.max_each) |i| {
        var buf: [8]u8 = undefined;
        try put(&m, try std.fmt.bufPrint(&buf, "n{d}", .{i}), .{ .exposure = .{} });
    }
    try testing.expectError(error.TooMany, put(&m, "one more", .{ .exposure = .{} }));
    try testing.expect(Title.of("") == null and Title.of("a\"b") == null and Title.of("a\nb") == null);
}

const good = std.fmt.comptimePrint(".{{ .schema = {d}, .presets = .{{ ", .{Sidecar.schema});
const one = ".{ .title = \"A\", .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 0.5 } } }, .masks = .{} } }";

test "a preset refused is left out and the rest read" {
    const gpa = testing.allocator;
    const refused = [_][]const u8{
        one, // the name twice
        ".{ .title = \"\", .edit = .{ .instances = .{ .{ .module = .exposure } }, .masks = .{} } }",
        ".{ .title = \"B\", .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 99 } } }, .masks = .{} } }",
        ".{ .title = \"C\", .edit = .{ .instances = .{ .{ .module = .exposure, .name = \"sky\" } }, .masks = .{} } }",
        ".{ .title = \"D\", .edit = .{ .instances = .{}, .masks = .{} } }",
        ".{ .title = \"E\", .edit = .{ .instances = .{ .{ .module = .crop } }, .masks = .{} } }",
        "3",
    };
    inline for (refused) |r| {
        var m = try ModulePresets.parse(gpa, good ++ one ++ ", " ++ r ++ " } }", null);
        defer m.deinit(gpa);
        try testing.expectEqual(1, m.items.items.len);
        try testing.expect(m.refused != null);
    }
    try testing.expectError(error.NewerSchema, ModulePresets.parse(gpa, ".{ .schema = 9999, .presets = .{} }", null));
    for ([_][]const u8{ "", "1", ".{}", ".{ .schema = 1, .presets = .{} }", good ++ "}, .x = 1 }" }) |b|
        try testing.expect(std.meta.isError(ModulePresets.parse(gpa, b, null)));
}

test "update changes the file as it is now, and writes over nothing it cannot read" {
    const gpa = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = "bayerz/" ++ ModulePresets.file_name;
    var none = try ModulePresets.load(gpa, testing.io, tmp.dir, path, null);
    none.deinit(gpa);
    // Two windows, each saving its own.
    for ([_][]const u8{ "first", "second" }) |t| {
        var m = try ModulePresets.update(gpa, testing.io, tmp.dir, path, .{ .put = .{ .title = Title.of(t).?, .params = .{ .exposure = .{} } } }, null);
        m.deinit(gpa);
    }
    var m = try ModulePresets.load(gpa, testing.io, tmp.dir, path, null);
    defer m.deinit(gpa);
    try testing.expectEqual(2, m.items.items.len);
    const newer = ".{ .schema = 9999, .presets = .{} }";
    try tmp.dir.writeFile(testing.io, .{ .sub_path = path, .data = newer });
    try testing.expectError(error.NewerSchema, ModulePresets.update(gpa, testing.io, tmp.dir, path, .{ .put = m.items.items[0] }, null));
    const kept = try tmp.dir.readFileAlloc(testing.io, path, gpa, .limited(1024));
    defer gpa.free(kept);
    try testing.expectEqualStrings(newer, kept);
}

fn readAny(gpa: std.mem.Allocator, bytes: []const u8) anyerror!void {
    var m = try ModulePresets.parse(gpa, bytes, null);
    defer m.deinit(gpa);
    // What reads, writes, and reads back the same.
    var w: std.Io.Writer.Allocating = .init(gpa);
    defer w.deinit();
    m.write(&w.writer) catch return error.OutOfMemory;
    if (w.written().len > ModulePresets.max_bytes) return;
    var again = ModulePresets.parse(gpa, w.written(), null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => @panic("presets written do not read back"),
    };
    defer again.deinit(gpa);
    if (again.refused != null or again.items.items.len != m.items.items.len) @panic("a preset lost on the way back");
    for (m.items.items, again.items.items) |*a, *b| if (!std.meta.eql(a.params, b.params)) @panic("a preset changed on the way back");
}

test "reading fails cleanly when memory runs out" {
    try core.testing.expectAllocationFailureSafe(readAny, good ++ one ++ " } }");
}

test "fuzz module presets" {
    try core.testing.fuzzParser(readAny, &.{
        good ++ one ++ " } }",
        good ++ ".{ .title = \"K\", .edit = .{ .instances = .{ .{ .module = .white_balance, .params = .{ .preset = .custom, .temperature = 5000 } } }, .masks = .{} } } } }",
    });
}

test "a name another window took meanwhile is not written over unless it was said" {
    const gpa = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const theirs: ModulePresets.Preset = .{ .title = Title.of("Sun").?, .params = .{ .exposure = .{ .ev = 1 } } };
    const ours: ModulePresets.Preset = .{ .title = theirs.title, .params = .{ .exposure = .{ .ev = 2 } } };
    var first = try ModulePresets.update(gpa, testing.io, tmp.dir, "p.zon", .{ .put = theirs }, null);
    first.deinit(gpa);
    try testing.expectError(error.NameTaken, ModulePresets.update(gpa, testing.io, tmp.dir, "p.zon", .{ .put = ours }, null));
    var kept = try ModulePresets.load(gpa, testing.io, tmp.dir, "p.zon", null);
    defer kept.deinit(gpa);
    try testing.expectEqual(1, kept.items.items[0].params.exposure.ev);
    var now = try ModulePresets.update(gpa, testing.io, tmp.dir, "p.zon", .{ .replace = ours }, null);
    defer now.deinit(gpa);
    try testing.expectEqual(1, now.items.items.len);
    try testing.expectEqual(2, now.items.items[0].params.exposure.ev);
}
