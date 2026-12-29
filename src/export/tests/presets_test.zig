//! Tests of `presets`: the file read back, values refused, hostile bytes.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const presets = @import("../presets.zig");
const Recipe = @import("../Recipe.zig");

test "written, then read back the same" {
    const gpa = testing.allocator;
    const list = [_]Recipe.Preset{
        .{ .title = .of("Blog"), .recipe = .{ .long_edge = 1600, .quality = 80, .name = .of("{name}_blog"), .folder = .of("export") } },
        .{ .title = .of("Città è là"), .recipe = .{ .name = .of("{name} – àèìòù"), .folder = .of("Esportazioni/Città") } },
        .{ .title = .of("Archive"), .recipe = .{ .size = .percent, .percent = 50, .format = .tiff, .depth = .@"8", .space = null, .sharpen = .off, .gps = true, .software = false } },
        .{ .title = .of("Site"), .recipe = .{ .format = .webp, .lossless = false, .quality = 82 } },
        .{ .title = .of("Box"), .recipe = .{ .size = .box, .width = 1000, .height = 700, .linked = false, .typed = .height, .format = .png, .depth = .@"16", .space = .prophoto, .shooting = false } },
    };
    var w: std.Io.Writer.Allocating = .init(gpa);
    defer w.deinit();
    const last: Recipe = .{ .size = .percent, .percent = 30, .format = .png, .folder = .of("~/out") };
    try presets.write(&list, last, &w.writer);
    var r = try presets.parse(gpa, w.written(), null);
    defer r.deinit(gpa);
    try testing.expectEqual(null, r.refused);
    try testing.expect(r.last.?.eql(last));
    try testing.expectEqual(list.len, r.presets.len);
    for (list, r.presets) |a, b| {
        try testing.expect(a.title.eql(b.title));
        try testing.expect(a.recipe.eql(b.recipe));
    }
}

test "a preset refused is left out, the rest read" {
    const gpa = testing.allocator;
    const bytes =
        \\.{ .schema = 1, .presets = .{
        \\    .{ .title = "A", .quality = 101 },
        \\    .{ .title = "B", .format = .png, .space = .cmyk },
        \\    .{ .quality = 80 },
        \\    .{ .title = "C", .bogus = 1 },
        \\    .{ .title = "D", .size = .full, .depth = 16 },
        \\} }
    ;
    var why: core.Diagnostic = .{ .reason = "" };
    var r = try presets.parse(gpa, bytes, &why);
    defer r.deinit(gpa);
    try testing.expectEqual(1, r.presets.len);
    try testing.expectEqualStrings("D", r.presets[0].title.slice());
    try testing.expectEqual(.@"16", r.presets[0].recipe.depth.?);
    try testing.expectEqualStrings("quality not 1 to 100", r.refused.?.reason);
    // A newer file: its fields unknown here are let be.
    var n = try presets.parse(gpa, ".{ .schema = 9, .presets = .{ .{ .title = \"E\", .future = 1 } } }", null);
    defer n.deinit(gpa);
    try testing.expect(n.newer);
    try testing.expectEqual(1, n.presets.len);
    // Not presets at all.
    for ([_][]const u8{ "1", ".{}", ".{ .schema = 0 }", ".{ .schema = 1, .presets = 3 }", "garbage" }) |b|
        try testing.expect(std.meta.isError(presets.parse(gpa, b, null)));
    var empty = try presets.parse(gpa, ".{ .schema = 1, .presets = .{} }", null);
    defer empty.deinit(gpa);
    try testing.expectEqual(0, empty.presets.len);
}

test "a WebP preset that says nothing of a quality is lossless, as when there was no other" {
    const gpa = testing.allocator;
    var r = try presets.parse(gpa, ".{ .schema = 1, .presets = .{ .{ .title = \"Old\", .format = .webp, .quality = 90 }, .{ .title = \"New\", .format = .webp, .quality = 90, .lossless = false } } }", null);
    defer r.deinit(gpa);
    try testing.expectEqual(null, r.presets[0].recipe.lossy());
    try testing.expectEqual(90, r.presets[1].recipe.lossy().?);
    // Of no matter to the others.
    r.presets[0].recipe.format = .jpeg;
    try testing.expectEqual(90, r.presets[0].recipe.lossy().?);
    r.presets[1].recipe.format = .tiff;
    try testing.expectEqual(null, r.presets[1].recipe.lossy());
}

test "save and load" {
    const gpa = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try testing.expectEqual(.none, std.meta.activeTag(try presets.load(gpa, testing.io, tmp.dir, "bayerz/" ++ presets.file_name)));
    const list = [_]Recipe.Preset{.{ .title = .of("Blog"), .recipe = .{ .long_edge = 1600 } }};
    try presets.save(gpa, testing.io, tmp.dir, "bayerz/" ++ presets.file_name, &list, null);
    var l = try presets.load(gpa, testing.io, tmp.dir, "bayerz/" ++ presets.file_name);
    defer if (l == .read) l.read.deinit(gpa);
    try testing.expectEqual(1600, l.read.presets[0].recipe.long_edge);
}

fn readAny(gpa: std.mem.Allocator, bytes: []const u8) !void {
    var r = try presets.parse(gpa, bytes, null);
    defer r.deinit(gpa);
    // What is read writes and reads back the same.
    var w: std.Io.Writer.Allocating = .init(gpa);
    defer w.deinit();
    presets.write(r.presets, r.last, &w.writer) catch return error.OutOfMemory;
    var again = presets.parse(gpa, w.written(), null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => @panic("a preset read does not read back"),
    };
    defer again.deinit(gpa);
    if (again.presets.len != r.presets.len) @panic("presets lost on the way back");
    if ((again.last == null) != (r.last == null) or (r.last != null and !r.last.?.eql(again.last.?))) @panic("the last recipe changed on the way back");
    for (r.presets, again.presets) |a, b| if (!a.recipe.eql(b.recipe) or !a.title.eql(b.title)) @panic("a preset changed on the way back");
}

test "fuzz: any bytes are read or refused, and what is read reads back" {
    try core.testing.fuzzParser(readAny, &.{
        ".{ .schema = 1, .presets = .{ .{ .title = \"A\", .size = .box, .width = 10, .depth = 8, .space = .settings } } }",
        ".{ .schema = 2, .presets = .{} }",
        ".{ .schema = 1, .last = .{ .title = \"\", .format = .tiff }, .presets = .{} }",
    });
}

test "allocation failures are clean" {
    try core.testing.expectAllocationFailureSafe(readAny, ".{ .schema = 1, .presets = .{ .{ .title = \"A\" }, .{ .title = \"B\", .quality = 0 }, .{ .title = \"C\", .size = .full } } }");
}
