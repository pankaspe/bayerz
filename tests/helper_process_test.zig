//! `bayerz-decode --serve` as a real process: files decoded through it arrive as `raw.load`
//! reads them, its payloads cross the process boundary in sealed shared memory, and it exits
//! cleanly (no leak: exit code 0, not 70) when its channel closes.

const std = @import("std");
const testing = std.testing;
const raw = @import("bz_raw");
const isolate = @import("bz_isolate");
const options = @import("options");

const Helper = struct {
    child: std.process.Child,
    channel: isolate.Channel,

    fn start() !Helper {
        const ends = try isolate.Channel.pair();
        errdefer ends[0].close();
        defer ends[1].close(); // the child has its copy
        const child = try std.process.spawn(testing.io, .{
            .argv = &.{ options.helper, "--serve" },
            .stdin = .{ .file = .{ .handle = ends[1].fd, .flags = .{ .nonblocking = false } } },
        });
        return .{ .child = child, .channel = ends[0] };
    }

    /// Closes the channel and waits: the helper must exit with 0.
    fn stop(h: *Helper) !void {
        h.channel.close();
        const term = try h.child.wait(testing.io);
        try testing.expectEqual(std.process.Child.Term{ .exited = 0 }, term);
    }
};

fn expectSame(iso: *isolate.Isolation, bytes: []const u8) !void {
    const gpa = testing.allocator;
    var want = try raw.load(gpa, testing.io, .init(bytes), null);
    defer want.deinit(gpa);
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "f", .data = bytes });
    const file = try tmp.dir.openFile(testing.io, "f", .{});
    defer file.close(testing.io);

    var got = try iso.decode(gpa, testing.io, file, null);
    defer got.deinit(gpa);
    try testing.expect(got.memory == .mapped);
    try testing.expectEqualSlices(u16, want.pixels, got.image.pixels);
    try testing.expectEqualSlices(f32, want.black.levels, got.image.black.levels);
    try testing.expectEqual(want.crop, got.image.crop);
    try testing.expectEqualDeep(want.color, got.image.color);
}

test "decoding through bayerz-decode --serve" {
    const gpa = testing.allocator;
    var h: Helper = try .start();
    var stopped = false;
    defer if (!stopped) {
        h.child.kill(testing.io);
        h.channel.close();
    };
    var iso: isolate.Isolation = .init(.{ .helper = h.channel });

    const px = try raw.testing.sensorPattern(gpa, 64, 48, 11);
    defer gpa.free(px);
    const orf = try raw.testing.compressedOrf(gpa, px, 64, 48);
    defer gpa.free(orf);
    try expectSame(&iso, orf);
    try expectSame(&iso, orf);

    // A failure keeps its kind and reason across the process boundary.
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "bad", .data = orf[0 .. orf.len - 100] });
    const bad = try tmp.dir.openFile(testing.io, "bad", .{});
    defer bad.close(testing.io);
    var diag: @import("bz_core").Diagnostic = .{ .reason = "" };
    try testing.expectError(error.InvalidData, iso.decode(gpa, testing.io, bad, &diag));
    try testing.expect(diag.reason.len != 0);

    stopped = true;
    try h.stop();
}

test "a helper not started on a socket fails, not hangs" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "f", .data = "x" });
    const file = try tmp.dir.openFile(testing.io, "f", .{});
    defer file.close(testing.io);
    var child = try std.process.spawn(testing.io, .{ .argv = &.{ options.helper, "--serve" }, .stdin = .{ .file = file } });
    try testing.expectEqual(std.process.Child.Term{ .exited = 1 }, try child.wait(testing.io));
}
