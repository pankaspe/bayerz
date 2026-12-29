//! Tests of the export window's state: presets chosen, saved, matched; what it would write.

const std = @import("std");
const testing = std.testing;
const exporting = @import("../exporting.zig");
const Recipe = @import("bz_export").Recipe;

const photo: exporting.Photo = .{
    .file = "_C110003.ORF",
    .fields = .{ .name = "_C110003", .taken = "2026:12:01 09:05:30" },
    .folder = "/p/raw",
    .home = "/home/x",
    .size = .{ 5184, 3888 },
    .settings_space = .adobe_rgb,
};

test "presets: chosen, changed, saved, matched again, forgotten" {
    const gpa = testing.allocator;
    var win: exporting.Window = .{};
    defer win.deinit(gpa);
    win.choose(3);
    try testing.expectEqual(.tiff, win.recipe.format);
    win.recipe.quality = 50; // not used by TIFF, but changes the recipe
    win.match();
    try testing.expectEqual(null, win.chosen);
    try testing.expect(!try win.save(gpa, "web 2048")); // a built-in's title
    try testing.expect(!try win.save(gpa, "  "));
    try testing.expect(try win.save(gpa, " Mine "));
    try testing.expectEqual(Recipe.builtins.len, win.chosen.?);
    try testing.expectEqualStrings("Mine", win.presetAt(win.chosen.?).title.slice());
    // The same title again replaces it.
    win.recipe.quality = 60;
    try testing.expect(try win.save(gpa, "mine"));
    try testing.expectEqual(1, win.saved.items.len);
    try testing.expectEqual(60, win.saved.items[0].recipe.quality);
    win.choose(0);
    win.recipe.quality = 60;
    win.recipe = win.saved.items[0].recipe;
    win.match();
    try testing.expectEqual(Recipe.builtins.len, win.chosen.?);
    win.forget(win.chosen.?);
    try testing.expectEqual(0, win.saved.items.len);
    try testing.expectEqual(null, win.chosen);
}

test "target: the file written, or why not" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var r: Recipe = Recipe.builtins[0].recipe;
    const t = try exporting.target(a, &r, photo, photo.settings_space);
    try testing.expectEqualStrings("/p/raw", t.path.folder);
    try testing.expectEqualStrings("_C110003_web.jpg", t.path.name);
    r.folder = .of("export");
    r.name = .of("{date}_{name");
    try testing.expectEqualStrings("{name", (try exporting.target(a, &r, photo, .srgb)).bad_field);
    r.name = .of("{nope}x");
    try testing.expectEqualStrings("{nope}", (try exporting.target(a, &r, photo, .srgb)).bad_field);
    r = .{ .format = .png, .space = null };
    try testing.expectEqual(.no_cmyk, std.meta.activeTag(try exporting.target(a, &r, photo, .cmyk)));
    try testing.expectEqual(.path, std.meta.activeTag(try exporting.target(a, &r, photo, .srgb)));
    r.format = .webp;
    try testing.expectEqual(.no_cmyk, std.meta.activeTag(try exporting.target(a, &r, photo, .cmyk)));
    // Longer than a WebP can be, unless made smaller or not known.
    r = .{ .format = .webp, .size = .full };
    var long = photo;
    long.size = .{ 16384, 900 };
    try testing.expectEqual(.too_long, std.meta.activeTag(try exporting.target(a, &r, long, .srgb)));
    long.sized = false;
    try testing.expectEqual(.path, std.meta.activeTag(try exporting.target(a, &r, long, .srgb)));
    long.sized = true;
    r.size = .long_edge;
    try testing.expectEqualStrings("_C110003.webp", (try exporting.target(a, &r, long, .srgb)).path.name);
}

const raw = @import("bz_raw");
const gpu = @import("bz_gpu");
const modules = @import("bz_modules");
const Developer = @import("../Developer.zig");

/// A smooth mosaic, turned a quarter clockwise (upright: `height` × `width`).
fn sensor(gpa: std.mem.Allocator, width: u32, height: u32) !raw.SensorImage {
    const pixels = try gpa.alloc(u16, @as(usize, width) * height);
    errdefer gpa.free(pixels);
    for (0..height) |y| for (0..width) |x| {
        const v = 300 + (x * 13 + y * 7) % 3000;
        pixels[y * width + x] = @intCast(v);
    };
    const levels = try gpa.dupe(f32, &.{256});
    errdefer gpa.free(levels);
    const dh = try gpa.alloc(f32, width);
    errdefer gpa.free(dh);
    @memset(dh, 0);
    const dv = try gpa.alloc(f32, height);
    @memset(dv, 0);
    return .{
        .width = width,
        .height = height,
        .pixels = pixels,
        .cfa = .bayer("RGGB"),
        .black = .{ .rows = 1, .columns = 1, .levels = levels, .delta_h = dh, .delta_v = dv },
        .white = .{ 4095, 4095, 4095, 4095 },
        .active_area = .sized(width, height),
        .crop = .sized(width, height),
        .orientation = .rotate_90_cw,
        .color = .{
            .calibrations = .{ .{ .illuminant = .d65, .color_matrix = .{ 1.2, -0.1, -0.1, -0.2, 1.3, -0.1, 0, -0.2, 1.2 } }, null },
            .source = .file,
            .as_shot_neutral = .{ 0.55, 1, 0.7 },
        },
    };
}

/// An export of `image` by `d` with `recipe` into `folder`, as `name`: the job, done.
fn exportWith(d: *Developer, image: raw.SensorImage, recipe: Recipe, folder: []const u8, name: []const u8, summary: ?[]const u8) !*exporting.Job {
    const gpa = testing.allocator;
    const job = try gpa.create(exporting.Job);
    job.* = .{
        .gpa = gpa,
        .io = testing.io,
        .key = 1,
        .recipe = recipe,
        .space = recipe.space orelse .srgb,
        .edit = .{},
        .folder = try gpa.dupe(u8, folder),
        .name = try gpa.dupe(u8, name),
        .summary = if (summary) |m| try gpa.dupe(u8, m) else null,
    };
    job.run(d, image);
    return job;
}

test "an export: sized, written, never over another file; on the CPU and the GPU alike" {
    const gpa = testing.allocator;
    var image = try sensor(gpa, 160, 96);
    defer image.deinit(gpa);
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(testing.io, ".", gpa);
    defer gpa.free(dir);
    const folder = try std.fs.path.join(gpa, &.{ dir, "export" });
    defer gpa.free(folder);

    var cpu = try Developer.init(gpa, testing.io, null);
    defer cpu.deinit();
    const recipe: Recipe = .{ .size = .long_edge, .long_edge = 80, .format = .png, .sharpen = .screen };
    const a = try exportWith(&cpu, image, recipe, folder, "shot.png", "{\"camera\":{\"model\":\"OM-1\"}}");
    defer a.destroy();
    try a.result;
    // Upright 96 × 160, made 48 × 80.
    try testing.expectEqual([2]u32{ 48, 80 }, a.size);
    try testing.expectEqualStrings("shot.png", a.name);
    const bytes = try tmp.dir.readFileAlloc(testing.io, "export/shot.png", gpa, .unlimited);
    defer gpa.free(bytes);
    try testing.expectEqual(a.bytes, bytes.len);
    try testing.expect(std.mem.indexOf(u8, bytes, "OM-1") != null);
    // Again: beside it, not over it.
    const b = try exportWith(&cpu, image, .{ .size = .full, .format = .tiff, .space = .adobe_rgb, .shooting = false, .software = false }, folder, "shot.png", null);
    defer b.destroy();
    try b.result;
    try testing.expectEqualStrings("shot_2.png", b.name);
    try testing.expectEqual([2]u32{ 96, 160 }, b.size);

    // The GPU, when there is one: the same picture.
    var context = gpu.Context.init(gpa, .{ .validation = true }) catch |e| switch (e) {
        error.LoaderNotFound, error.NoDevice, error.IncompatibleDriver => return,
        else => return e,
    };
    defer context.deinit();
    var dev = try Developer.init(gpa, testing.io, &context);
    defer dev.deinit();
    const c = try exportWith(&dev, image, recipe, folder, "gpu.png", null);
    defer c.destroy();
    try c.result;
    try testing.expectEqual(a.size, c.size);
}

test "an export that cannot be written says where it stopped" {
    const gpa = testing.allocator;
    var image = try sensor(gpa, 32, 32);
    defer image.deinit(gpa);
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "file", .data = "" });
    const dir = try tmp.dir.realPathFileAlloc(testing.io, ".", gpa);
    defer gpa.free(dir);
    // A folder where a file is.
    const folder = try std.fs.path.join(gpa, &.{ dir, "file", "sub" });
    defer gpa.free(folder);
    var cpu = try Developer.init(gpa, testing.io, null);
    defer cpu.deinit();
    const j = try exportWith(&cpu, image, .{}, folder, "x.jpg", null);
    defer j.destroy();
    try testing.expectError(error.Failed, j.result);
    try testing.expectEqual(.create, j.why.step);
}
