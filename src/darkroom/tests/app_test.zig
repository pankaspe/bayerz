const std = @import("std");
const testing = std.testing;
const app = @import("../app.zig");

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
