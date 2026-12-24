const std = @import("std");
const core = @import("bz_core");
const bz_ui = @import("bz_ui");
const settings = @import("../settings.zig");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const Diagnostic = core.Diagnostic;
const Settings = settings.Settings;

fn text(v: Settings, buf: []u8) []const u8 {
    var w: std.Io.Writer = .fixed(buf);
    settings.write(v, &w) catch unreachable;
    return w.buffered();
}

const chosen: Settings = .{ .theme = .light, .stripes = true, .backdrop = .black, .margin = 40, .frame = 0.03, .sidebar_width = 401, .scope = .vectorscope, .one_module = false, .export_profile = .adobe_rgb, .camera_previews = true, .thumb_size = 240, .language = .italian, .library_view = .columns, .library_names = false, .library_filters = false, .filmstrip = false, .strip_size = 120, .reduce_motion = true, .pinned_only = true, .detailed_log = true, .interface_size = 125, .graphics = .{ .card = .{ .vendor = 0x1002, .device = 0x73ef } }, .density = .compact, .sidebar_side = .left, .navigator = false };

test "settings written read back the same, in one canonical form" {
    var buf: [2048]u8 = undefined;
    const bytes = text(chosen, &buf);
    try testing.expectEqualStrings(
        \\.{
        \\    .schema = 18,
        \\    .theme = .light,
        \\    .clipping_marks = .stripes,
        \\    .backdrop = .black,
        \\    .margin = 40,
        \\    .frame = 3,
        \\    .sidebar_width = 401,
        \\    .scope = .vectorscope,
        \\    .modules_open = .many,
        \\    .export_profile = .adobe_rgb,
        \\    .thumbnails = .camera,
        \\    .thumbnail_size = 240,
        \\    .language = .italian,
        \\    .library_view = .columns,
        \\    .library_names = .hidden,
        \\    .library_filters = .hidden,
        \\    .filmstrip = .hidden,
        \\    .filmstrip_size = 120,
        \\    .animations = .reduced,
        \\    .folders = .pinned,
        \\    .log = .detailed,
        \\    .interface_size = 125,
        \\    .graphics_card = "1002:73ef",
        \\    .density = .compact,
        \\    .sidebar_side = .left,
        \\    .navigator = .hidden,
        \\}
        \\
    , bytes);
    const r = try settings.parse(testing.allocator, bytes, null);
    try testing.expect(r.settings.eql(chosen));
    try testing.expect(r.refused == null);
    try testing.expect(!r.newer);
    // The defaults too.
    const d = try settings.parse(testing.allocator, text(.{}, &buf), null);
    try testing.expect(d.settings.eql(.{}));
}

test "written settings are whole pixels and percents within bounds" {
    var buf: [2048]u8 = undefined;
    const odd: Settings = .{ .margin = 33.6, .frame = 0.104, .sidebar_width = 900.2, .thumb_size = 20, .strip_size = 999 };
    const r = try settings.parse(testing.allocator, text(odd, &buf), null);
    try testing.expectEqual(@as(f32, 34), r.settings.margin);
    try testing.expectEqual(@as(f32, 0.1), r.settings.frame);
    try testing.expectEqual(@as(f32, bz_ui.shell.sidebar_max), r.settings.sidebar_width);
    try testing.expectEqual(@as(f32, bz_ui.shell.thumb_min), r.settings.thumb_size);
    try testing.expectEqual(@as(f32, bz_ui.shell.strip_max), r.settings.strip_size);
    try testing.expect(r.settings.eql(odd.normal()));
}

test "a value refused leaves that setting at its default and the rest read" {
    const cases = [_]struct { text: []const u8, reason: []const u8 }{
        .{ .text = ".{ .schema = 1, .theme = .light, .backdrop = .purple }", .reason = "backdrop" },
        .{ .text = ".{ .schema = 1, .theme = .light, .margin = 101 }", .reason = "margin" },
        .{ .text = ".{ .schema = 1, .theme = .light, .frame = 0 }", .reason = "frame" },
        .{ .text = ".{ .schema = 1, .theme = .light, .sidebar_width = 239 }", .reason = "sidebar" },
        .{ .text = ".{ .schema = 1, .theme = .light, .clipping_marks = true }", .reason = "clipping" },
        .{ .text = ".{ .schema = 1, .theme = .light, .thumbnail_size = 400 }", .reason = "thumbnail size" },
        .{ .text = ".{ .schema = 1, .theme = .light, .language = .german }", .reason = "language" },
        .{ .text = ".{ .schema = 8, .theme = .light, .library_view = .list }", .reason = "library view" },
        .{ .text = ".{ .schema = 12, .theme = .light, .filmstrip_size = 39 }", .reason = "filmstrip size" },
        .{ .text = ".{ .schema = 8, .theme = .light, .library_names = true }", .reason = "library names" },
        .{ .text = ".{ .schema = 9, .theme = .light, .library_filters = .yes }", .reason = "library filters" },
        .{ .text = ".{ .schema = 10, .theme = .light, .filmstrip = true }", .reason = "filmstrip" },
        .{ .text = ".{ .schema = 11, .theme = .light, .animations = .off }", .reason = "animations" },
        .{ .text = ".{ .schema = 13, .theme = .light, .folders = .flat }", .reason = "folders" },
        .{ .text = ".{ .schema = 14, .theme = .light, .log = .all }", .reason = "log" },
        .{ .text = ".{ .schema = 15, .theme = .light, .interface_size = 130 }", .reason = "interface size" },
        .{ .text = ".{ .schema = 16, .theme = .light, .graphics_card = .fast }", .reason = "graphics card" },
        .{ .text = ".{ .schema = 16, .theme = .light, .graphics_card = \"1002\" }", .reason = "graphics card" },
        .{ .text = ".{ .schema = 16, .theme = .light, .graphics_card = \"+1:2\" }", .reason = "graphics card" },
        .{ .text = ".{ .schema = 16, .theme = .light, .graphics_card = \"123456789:2\" }", .reason = "graphics card" },
        .{ .text = ".{ .schema = 16, .theme = .light, .graphics_card = \":\" }", .reason = "graphics card" },
        .{ .text = ".{ .schema = 17, .theme = .light, .density = .tight }", .reason = "density" },
        .{ .text = ".{ .schema = 17, .theme = .light, .sidebar_side = true }", .reason = "sidebar side" },
        .{ .text = ".{ .schema = 18, .theme = .light, .navigator = .off }", .reason = "navigator" },
        .{ .text = ".{ .schema = 1, .theme = .light, .margin = -4 }", .reason = "margin" },
        .{ .text = ".{ .schema = 1, .theme = .light, .margin = \"24\" }", .reason = "margin" },
        .{ .text = ".{ .schema = 1, .theme = .light, .colour = .red }", .reason = "unknown field" },
        .{ .text = ".{ .schema = 1, .theme = .light, .theme = .dark }", .reason = "given twice" },
        .{ .text = ".{ .schema = 2, .theme = .light, .scope = .loupe }", .reason = "scope" },
        .{ .text = ".{ .schema = 2, .theme = .light, .scope = 1 }", .reason = "scope" },
        .{ .text = ".{ .schema = 3, .theme = .light, .modules_open = .two }", .reason = "modules open" },
        .{ .text = ".{ .schema = 3, .theme = .light, .modules_open = true }", .reason = "modules open" },
        .{ .text = ".{ .schema = 4, .theme = .light, .export_profile = .adobe }", .reason = "export profile" },
        .{ .text = ".{ .schema = 4, .theme = .light, .export_profile = \"srgb\" }", .reason = "export profile" },
        .{ .text = ".{ .schema = 5, .theme = .light, .thumbnails = .jpeg }", .reason = "thumbnails" },
    };
    for (cases) |c| {
        const r = try settings.parse(testing.allocator, c.text, null);
        const why = r.refused orelse return error.TestUnexpectedResult;
        if (std.mem.indexOf(u8, why.reason, c.reason) == null) {
            std.log.err("{s}: {s}", .{ c.text, why.reason });
            return error.TestUnexpectedResult;
        }
        try testing.expectEqual(bz_ui.Theme.Kind.light, r.settings.theme);
        var rest = r.settings;
        rest.theme = .dark;
        try testing.expect(rest.eql(.{}));
    }
}

test "a newer file is read for what is known, unknown fields allowed" {
    const r = try settings.parse(testing.allocator, ".{ .schema = 99, .margin = 12, .loupe = .on }", null);
    try testing.expect(r.newer);
    try testing.expect(r.refused == null);
    try testing.expectEqual(@as(f32, 12), r.settings.margin);
}

test "a file of the first schema reads, the scope at its default" {
    const r = try settings.parse(testing.allocator, ".{ .schema = 1, .margin = 12 }", null);
    try testing.expect(!r.newer and r.refused == null);
    try testing.expectEqual(bz_ui.scopes.Kind.histogram, r.settings.scope);
    try testing.expectEqual(@as(f32, 12), r.settings.margin);
}

test "what is not a settings file says why" {
    const cases = [_]struct { text: []const u8, err: anyerror, reason: []const u8 }{
        .{ .text = "", .err = error.Syntax, .reason = "" },
        .{ .text = ".{ .schema = 1", .err = error.Syntax, .reason = "" },
        .{ .text = ".{ .margin = 12 }", .err = error.Schema, .reason = "missing field .schema" },
        .{ .text = ".{ .schema = .one }", .err = error.Schema, .reason = "whole number" },
        .{ .text = ".{ .schema = 0 }", .err = error.Schema, .reason = "schema 0" },
        .{ .text = ".{ 1, 2 }", .err = error.Schema, .reason = "not an object" },
        .{ .text = "true", .err = error.Schema, .reason = "not an object" },
    };
    for (cases) |c| {
        var why: Diagnostic = .{ .reason = "" };
        try testing.expectError(c.err, settings.parse(testing.allocator, c.text, &why));
        if (std.mem.indexOf(u8, why.reason, c.reason) == null) {
            std.log.err("{s}: {s}", .{ c.text, why.reason });
            return error.TestUnexpectedResult;
        }
    }
    const big = try testing.allocator.alloc(u8, settings.max_bytes + 1);
    defer testing.allocator.free(big);
    @memset(big, ' ');
    try testing.expectError(error.TooLarge, settings.parse(testing.allocator, big, null));
}

fn parseAny(gpa: Allocator, bytes: []const u8) anyerror!void {
    const r = try settings.parse(gpa, bytes, null);
    // What reads, written, reads back the same (made whole and within bounds already).
    var buf: [2048]u8 = undefined;
    const back = settings.parse(gpa, text(r.settings, &buf), null) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => @panic("settings written do not read back"),
    };
    if (!back.settings.eql(r.settings.normal())) @panic("settings read back are others");
    if (!r.settings.eql(r.settings.normal())) @panic("settings read are not whole");
}

test "a field given many times: the first kept" {
    const gpa = testing.allocator;
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try file.appendSlice(gpa, ".{ .schema = 2, .margin = 7,");
    for (0..60) |_| try file.appendSlice(gpa, " .margin = 9,");
    try file.appendSlice(gpa, " }");
    const r = try settings.parse(gpa, file.items, null);
    try testing.expectEqual(@as(f32, 7), r.settings.margin);
    try testing.expectEqualStrings("field given twice", r.refused.?.reason);
}

test "reading settings fails cleanly when memory runs out" {
    var buf: [2048]u8 = undefined;
    try core.testing.expectAllocationFailureSafe(parseAny, text(chosen, &buf));
    try core.testing.expectAllocationFailureSafe(parseAny, ".{ .schema = 1, .margin = 999, .x = .{ .{ 1 }, \"s\" } }");
    try core.testing.expectAllocationFailureSafe(parseAny, ".{ .schema = 1,");
}

test "fuzz settings" {
    var buf: [2048]u8 = undefined;
    try core.testing.fuzzParser(parseAny, &.{
        text(chosen, &buf),
        ".{ .schema = 2, .theme = .medium, .margin = 0, .frame = 20, .other = .{ 1, 2 } }",
    });
}

test "load: no file gives none; a bad one says why; save writes it whole, folder made" {
    const gpa = testing.allocator;
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = "bayerz/" ++ settings.file_name;
    try testing.expect(try settings.load(gpa, io, tmp.dir, path) == .none);

    try settings.save(io, tmp.dir, path, chosen);
    switch (try settings.load(gpa, io, tmp.dir, path)) {
        .read => |r| try testing.expect(r.read.settings.eql(chosen)),
        else => return error.TestUnexpectedResult,
    }
    // Written again over the first.
    try settings.save(io, tmp.dir, path, .{});
    switch (try settings.load(gpa, io, tmp.dir, path)) {
        .read => |r| try testing.expect(r.read.settings.eql(.{})),
        else => return error.TestUnexpectedResult,
    }

    try tmp.dir.writeFile(io, .{ .sub_path = path, .data = ".{ .schema = 1,\n  .margin = 7,\n  .frame = 99,\n}" });
    switch (try settings.load(gpa, io, tmp.dir, path)) {
        .read => |r| {
            try testing.expectEqual(@as(usize, 3), r.line);
            try testing.expectEqual(@as(f32, 7), r.read.settings.margin);
        },
        else => return error.TestUnexpectedResult,
    }
    try tmp.dir.writeFile(io, .{ .sub_path = path, .data = ".{ .schema = 1,\n  not zon" });
    switch (try settings.load(gpa, io, tmp.dir, path)) {
        .failed => |f| {
            try testing.expectEqual(error.Syntax, f.err);
            try testing.expectEqual(@as(usize, 2), f.line);
        },
        else => return error.TestUnexpectedResult,
    }
    const big = try gpa.alloc(u8, settings.max_bytes + 1);
    defer gpa.free(big);
    @memset(big, ' ');
    try tmp.dir.writeFile(io, .{ .sub_path = path, .data = big });
    switch (try settings.load(gpa, io, tmp.dir, path)) {
        .failed => |f| {
            try testing.expectEqual(error.TooLarge, f.err);
            // Perhaps a newer Bayerz's: never replaced.
            try testing.expect(!settings.replaceable(f.err));
        },
        else => return error.TestUnexpectedResult,
    }
    try testing.expect(settings.replaceable(error.Syntax));
    try testing.expect(!settings.replaceable(error.AccessDenied));
    // A folder where the file should be.
    try tmp.dir.deleteFile(io, path);
    try tmp.dir.createDirPath(io, path);
    try testing.expect(try settings.load(gpa, io, tmp.dir, path) == .failed);
}

test "keeper: a setting goes to the file once changed in the window, options alone do not" {
    // The file says light; the command line asked for stripes.
    const file: Settings = .{ .theme = .light };
    var start = file;
    start.stripes = true;
    var k: settings.Keeper = .init(file, start);
    try testing.expect(k.due(start) == null);
    // The margin changed in the window: written, the option's stripes not.
    var now = start;
    now.margin = 40;
    const first = k.due(now) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(@as(f32, 40), first.margin);
    try testing.expect(!first.stripes);
    k.written(first);
    try testing.expect(k.due(now) == null);
    // Changed back to where the window started: still a choice, written.
    now.margin = start.margin;
    const second = k.due(now) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(start.margin, second.margin);
    k.written(second);
    // A sidebar dragged by fractions of a pixel writes once per whole pixel.
    now.sidebar_width = 330.2;
    k.written(k.due(now).?);
    now.sidebar_width = 330.4;
    try testing.expect(k.due(now) == null);
    // Frozen: never.
    k.frozen = true;
    now.theme = .dark;
    try testing.expect(k.due(now) == null);
}

test "the graphics card: automatic, off, or a card whose number may be longer than four digits" {
    var buf: [2048]u8 = undefined;
    for ([_]bz_ui.shell.Graphics{ .automatic, .off, .{ .card = .{ .vendor = 0x10005, .device = 0 } } }) |g| {
        const r = try settings.parse(testing.allocator, text(.{ .graphics = g }, &buf), null);
        try testing.expectEqual(g, r.settings.graphics);
        try testing.expect(r.refused == null);
    }
}
