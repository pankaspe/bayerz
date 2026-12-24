const std = @import("std");
const testing = std.testing;
const app = @import("../app.zig");
const bz_ui = @import("bz_ui");

const Calls = struct {
    gpu: u32 = 0,
    cpu: u32 = 0,
    gpu_fails: ?anyerror = null,
    cpu_fails: ?anyerror = null,

    fn run(c: *Calls, cpu: bool) !u8 {
        if (cpu) {
            c.cpu += 1;
            if (c.cpu_fails) |e| return e;
            return 2;
        }
        c.gpu += 1;
        if (c.gpu_fails) |e| return e;
        return 1;
    }
};

test "a lost device: the same session again on the CPU, once; other failures as they are" {
    var ok: Calls = .{};
    try testing.expectEqual(@as(u8, 1), try app.fallBack(&ok, Calls.run));
    try testing.expectEqual(Calls{ .gpu = 1 }, ok);

    var lost: Calls = .{ .gpu_fails = error.DeviceLost };
    try testing.expectEqual(@as(u8, 2), try app.fallBack(&lost, Calls.run));
    try testing.expectEqual(@as(u32, 1), lost.cpu);

    var other: Calls = .{ .gpu_fails = error.OutOfMemory };
    try testing.expectError(error.OutOfMemory, app.fallBack(&other, Calls.run));
    try testing.expectEqual(@as(u32, 0), other.cpu);

    // The CPU's own failure is the answer: no third try.
    var both: Calls = .{ .gpu_fails = error.DeviceLost, .cpu_fails = error.DeviceLost };
    try testing.expectError(error.DeviceLost, app.fallBack(&both, Calls.run));
    try testing.expectEqual(Calls{ .gpu = 1, .cpu = 1, .gpu_fails = error.DeviceLost, .cpu_fails = error.DeviceLost }, both);
}

test "the scopes read the picture: a preview, not a mask shown over it, not a sharp view" {
    try testing.expect(app.readsPicture(.preview, .{}));
    try testing.expect(!app.readsPicture(.preview, .{ .show_mask = true }));
    try testing.expect(!app.readsPicture(.sharp, .{}));
    try testing.expect(!app.readsPicture(.before_preview, .{}));
    // A view that starts in the mask reads the picture plain once.
    try testing.expect(app.readsPlainFirst(.preview, .{ .show_mask = true }, false));
    try testing.expect(!app.readsPlainFirst(.preview, .{ .show_mask = true }, true));
    try testing.expect(!app.readsPlainFirst(.preview, .{}, false));
    try testing.expect(!app.readsPlainFirst(.sharp, .{ .show_mask = true }, false));
}

test "the mark of the CPU: the window's reason when no card is in use, else the photo's own" {
    var sh: bz_ui.shell.Shell = .init(testing.allocator);
    defer sh.deinit();
    var c: bz_ui.canvas.Canvas = .{};
    sh.backend = .cpu;
    sh.cpu_why = .off;
    try testing.expectEqual(.off, app.cpuWhy(&sh, &c).?);
    sh.backend = .gpu;
    try testing.expectEqual(null, app.cpuWhy(&sh, &c));
    const layer: bz_ui.canvas.Layer = .{ .offset = 0, .want = .{ .region = .{ .width = 1, .height = 1 }, .width = 1, .height = 1 }, .stamp = 1 };
    c.after.preview = layer;
    try testing.expectEqual(null, app.cpuWhy(&sh, &c));
    c.after.preview.?.cpu = true;
    try testing.expectEqual(.too_large, app.cpuWhy(&sh, &c).?);
    // The sharp view in front of the preview is the one in sight.
    c.after.sharp = layer;
    try testing.expectEqual(null, app.cpuWhy(&sh, &c));
}

test "a folder given opens in the Library: told apart from a photo" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDir(testing.io, "shots", .default_dir);
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "a.ORF", .data = "x" });
    const base = try tmp.dir.realPathFileAlloc(testing.io, ".", testing.allocator);
    defer testing.allocator.free(base);
    const folder = try std.fs.path.join(testing.allocator, &.{ base, "shots" });
    defer testing.allocator.free(folder);
    const file = try std.fs.path.join(testing.allocator, &.{ base, "a.ORF" });
    defer testing.allocator.free(file);
    const missing = try std.fs.path.join(testing.allocator, &.{ base, "none" });
    defer testing.allocator.free(missing);
    try testing.expect(app.isFolder(testing.io, folder));
    try testing.expect(!app.isFolder(testing.io, file));
    try testing.expect(!app.isFolder(testing.io, missing));
}

test "a photo with an export waiting keeps its RAW" {
    var a: app.ExportJob = undefined;
    a.key = 3;
    var b: app.ExportJob = undefined;
    b.key = 7;
    const waiting = [_]*const app.ExportJob{ &a, &b };
    try testing.expect(app.exportWaits(&waiting, 7));
    try testing.expect(!app.exportWaits(&waiting, 4));
    try testing.expect(!app.exportWaits(&.{}, 3));
}
