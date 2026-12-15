//! Tests of `Recipe`: sizes, names, folders, presets found.

const std = @import("std");
const testing = std.testing;
const Recipe = @import("../Recipe.zig");

test "pixels: each size, never enlarged" {
    const photo = [2]u32{ 5184, 3888 };
    var r: Recipe = .{ .size = .long_edge, .long_edge = 2048 };
    try testing.expectEqual([2]u32{ 2048, 1536 }, r.pixels(photo));
    try testing.expectEqual([2]u32{ 1536, 2048 }, r.pixels(.{ 3888, 5184 }));
    r.long_edge = 9000;
    try testing.expectEqual(photo, r.pixels(photo));
    r = .{ .size = .full };
    try testing.expectEqual(photo, r.pixels(photo));
    try testing.expectEqual(0, r.longSide(photo));
    r = .{ .size = .percent, .percent = 25 };
    try testing.expectEqual([2]u32{ 1296, 972 }, r.pixels(photo));
    // A box: within both sides; linked, the side typed rules.
    r = .{ .size = .box, .width = 1080, .height = 1350, .linked = false };
    try testing.expectEqual([2]u32{ 1080, 810 }, r.pixels(photo));
    try testing.expectEqual([2]u32{ 1013, 1350 }, r.pixels(.{ 3888, 5184 }));
    r = .{ .size = .box, .width = 1000, .linked = true, .typed = .width };
    try testing.expectEqual([2]u32{ 1000, 750 }, r.pixels(photo));
    r.follow(photo);
    try testing.expectEqual(750, r.height);
    r.typed = .height;
    r.height = 300;
    r.follow(photo);
    try testing.expectEqual(400, r.width);
    try testing.expectEqual([2]u32{ 400, 300 }, r.pixels(photo));
    // Tiny: never 0.
    r = .{ .size = .long_edge, .long_edge = 1 };
    try testing.expectEqual([2]u32{ 1, 1 }, r.pixels(.{ 1000, 10 }));
}

test "bits: the format's own unless said" {
    var r: Recipe = .{ .format = .jpeg, .depth = .@"16" };
    try testing.expectEqual(.@"8", r.bits(.srgb));
    r.format = .tiff;
    r.depth = null;
    try testing.expectEqual(.@"16", r.bits(.srgb));
    r.format = .png;
    try testing.expectEqual(.@"8", r.bits(.srgb));
    try testing.expectEqual(.@"16", r.bits(.prophoto));
    r.depth = .@"8";
    try testing.expectEqual(.@"8", r.bits(.rec2020));
}

test "fileName: fields filled, a name and not a path" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const f: Recipe.Fields = .{ .name = "_C110003", .variant = "bw", .taken = "2026:12:01 09:05:30" };
    var r: Recipe = .{ .name = .of("{name}_web") };
    try testing.expectEqualStrings("_C110003_web.jpg", try r.fileName(a, f, null));
    r = .{ .format = .tiff, .name = .of("{date} {name} {variant}") };
    try testing.expectEqualStrings("2026-12-01 _C110003 bw.tif", try r.fileName(a, f, null));
    r = .{ .name = .of("../a/b:c") };
    try testing.expectEqualStrings("_a_b_c.jpg", try r.fileName(a, f, null));
    r = .{ .name = .of("...") };
    try testing.expectEqualStrings("_C110003.jpg", try r.fileName(a, f, null));
    r = .{ .name = .of("{date}") };
    try testing.expectEqualStrings("_C110003.jpg", try r.fileName(a, .{ .name = "_C110003" }, null));
    var at: usize = 0;
    r = .{ .name = .of("x{nme}") };
    try testing.expectError(error.UnknownField, r.fileName(a, f, &at));
    try testing.expectEqual(1, at);
    r = .{ .name = .of("x{name") };
    try testing.expectError(error.UnknownField, r.fileName(a, f, &at));
    // Text keeps what a name may hold: any script, no quote, backslash, control, invisible
    // override or byte that is not UTF-8.
    try testing.expectEqualStrings("ab", Recipe.Text.of("a\"\\\x01b").slice());
    try testing.expectEqualStrings("Città_è", Recipe.Text.of("Città\u{202e}_\xc3è\xff").slice());
    try testing.expect(Recipe.Text.valid("Città è là"));
    try testing.expect(!Recipe.Text.valid("a\u{200b}b"));
    // Accented names as they are; a long one cut between characters, the extension kept.
    r = .{ .name = .of("Città {name}") };
    try testing.expectEqualStrings("Città _C110003.jpg", try r.fileName(a, f, null));
    var long: [300]u8 = undefined;
    @memset(&long, 'a');
    @memcpy(long[246..248], "è");
    r = .{ .name = .of("{name}") };
    const cut = try r.fileName(a, .{ .name = &long }, null);
    try testing.expectEqual(@as(usize, 246 + 4), cut.len);
    try testing.expect(std.unicode.utf8ValidateSlice(cut));
}

test "folderFor and freeName" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var r: Recipe = .{};
    try testing.expectEqualStrings("/p/raw", try r.folderFor(a, "/p/raw", "/home/x"));
    r.folder = .of("export");
    try testing.expectEqualStrings("/p/raw/export", try r.folderFor(a, "/p/raw", "/home/x"));
    r.folder = .of("~/Pictures");
    try testing.expectEqualStrings("/home/x/Pictures", try r.folderFor(a, "/p/raw", "/home/x"));
    r.folder = .of("/out");
    try testing.expectEqualStrings("/out", try r.folderFor(a, "/p/raw", null));

    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(testing.io, ".", a);
    try testing.expectEqualStrings("a.jpg", try Recipe.freeName(a, testing.io, dir, "a.jpg"));
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "a.jpg", .data = "" });
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "a_2.jpg", .data = "" });
    try testing.expectEqualStrings("a_3.jpg", try Recipe.freeName(a, testing.io, dir, "a.jpg"));
}

test "find: by title, or a built-in's first word" {
    const saved = [_]Recipe.Preset{.{ .title = .of("Blog"), .recipe = .{ .long_edge = 1600 } }};
    try testing.expectEqual(1600, Recipe.find(&saved, "blog").?.recipe.long_edge);
    try testing.expectEqual(2048, Recipe.find(&saved, "web").?.recipe.long_edge);
    try testing.expectEqual(.tiff, Recipe.find(&saved, "Print TIFF").?.recipe.format);
    try testing.expectEqual(null, Recipe.find(&saved, "nope"));
    try testing.expect(Recipe.builtins[0].recipe.eql(Recipe.builtins[0].recipe));
    try testing.expect(!Recipe.builtins[0].recipe.eql(Recipe.builtins[1].recipe));
}
