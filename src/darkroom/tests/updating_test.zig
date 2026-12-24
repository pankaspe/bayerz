//! Tests of `updating`: the sheet driven by clicks against a made-up release, in an install in a
//! temporary folder.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const dist = @import("bz_dist");
const font = @import("bz_font");
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const updating = @import("../updating.zig");

const Scene = struct {
    regular: font.Font,
    semibold: font.Font,
    ui: Ui = undefined,
    world: dist.testing.World = undefined,
    state: updating.State = undefined,
    id: bz_ui.Id = .none,
    open: bool = true,
    asked: updating.Asked = .none,
    now: u64 = 0,

    fn init(s: *Scene, next: []const u8) !void {
        s.* = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold) };
        try s.world.init(next, next);
        errdefer s.world.deinit();
        s.ui = .init(testing.allocator, .{ .regular = &s.regular, .semibold = &s.semibold }, try .fromLogical(900, 700, .one), .{});
        errdefer s.ui.deinit();
        s.state = .init(testing.allocator, testing.io, s.world.source(), core.version);
        try s.state.lane.start();
    }

    fn deinit(s: *Scene) void {
        s.state.deinit();
        s.ui.deinit();
        s.world.deinit();
    }

    fn frame(s: *Scene) !void {
        const ui = &s.ui;
        s.now += 20 * std.time.ns_per_ms;
        try ui.begin(s.now);
        try ui.open(.none, .{ .width = .fill, .height = .fill });
        ui.close();
        s.id = ui.id(@src());
        const asked = try updating.sheet(ui, &s.state, s.id, &s.open, .{ .w = 900, .h = 700 });
        if (asked != .none) s.asked = asked;
        _ = try ui.end();
    }

    fn settle(s: *Scene) !void {
        for (0..20) |_| try s.frame();
    }

    /// Until the lane is done.
    fn wait(s: *Scene) !updating.Done {
        for (0..10_000) |_| {
            if (s.state.step()) |d| {
                try s.settle();
                return d;
            }
            try s.frame();
            try std.Io.sleep(testing.io, .fromMilliseconds(1), .awake);
        }
        return error.NeverDone;
    }

    fn click(s: *Scene, id: bz_ui.Id) !void {
        const r = s.ui.interaction(id).rect orelse return error.NotShown;
        const at: Ui.Point = .{ .x = r.x + r.w / 2, .y = r.y + r.h / 2 };
        try s.ui.feed(&.{.{ .time = s.now, .kind = .{ .pointer_motion = .{ .pos = .{ .x = at.x, .y = at.y } } } }});
        try s.frame();
        for ([_]bool{ true, false }) |down| {
            try s.ui.feed(&.{.{ .time = s.now, .kind = .{ .pointer_button = .{ .button = .left, .pressed = down, .pos = .{ .x = at.x, .y = at.y } } } }});
            try s.frame();
        }
    }

    fn says(s: *Scene, words: []const u8) bool {
        for (s.ui.packet()) |d| if (d == .text and std.mem.indexOf(u8, d.text.s, words) != null) return true;
        return false;
    }
};

test "a newer version found, installed, restarted into, and gone back from" {
    if (dist.release.platform == null) return error.SkipZigTest;
    var buf: [32]u8 = undefined;
    const next = try dist.testing.nextVersion(&buf);
    var s: Scene = undefined;
    try s.init(next);
    defer s.deinit();

    // Nothing is asked of the network until the sheet is.
    try s.settle();
    try testing.expectEqual(0, s.world.server.asked);
    s.state.look();
    try testing.expectEqual(updating.Done.nothing, try s.wait());
    try testing.expect(s.says("is available"));
    try testing.expectEqual(null, s.state.waiting());

    try s.click(updating.mainId(s.id));
    try testing.expectEqual(updating.Kind.install, s.state.doing.?);
    try testing.expectEqual(updating.Done.installed, try s.wait());
    try testing.expectEqualStrings(next, s.state.waiting().?);
    try testing.expect(s.says("is ready"));
    // Looked for again while it waits: still that, nothing downloaded.
    const asked = s.world.server.asked;
    s.state.look();
    try testing.expectEqual(null, s.state.doing);
    try testing.expectEqual(asked, s.world.server.asked);
    try s.settle();
    try testing.expectEqual(updating.Asked.none, s.asked);
    try s.click(updating.mainId(s.id));
    try testing.expectEqual(updating.Asked.restart, s.asked);

    // The new version running, the one before one click away.
    s.state.source.exe = null;
    const exe = try std.fmt.allocPrint(testing.allocator, "{s}/versions/{s}/bayerz", .{ s.world.root, next });
    defer testing.allocator.free(exe);
    s.state.source.exe = exe;
    s.state.look();
    _ = try s.wait();
    try s.click(updating.backId(s.id));
    try testing.expectEqual(updating.Done.went_back, try s.wait());
    try testing.expectEqualStrings(core.version, s.state.waiting().?);
}

test "a release that does not check out changes nothing, and says why" {
    if (dist.release.platform == null) return error.SkipZigTest;
    var buf: [32]u8 = undefined;
    const next = try dist.testing.nextVersion(&buf);
    var s: Scene = undefined;
    try s.init(next);
    defer s.deinit();
    s.world.archive[s.world.archive.len / 2] ^= 1;
    s.state.look();
    _ = try s.wait();
    try s.click(updating.mainId(s.id));
    try testing.expectEqual(updating.Done.nothing, try s.wait());
    try testing.expect(s.says("Nothing was changed"));
    try testing.expectEqual(null, s.state.waiting());

    // Signed by another key.
    s.state.source.key = dist.testing.key(testing.io).publicKey();
    s.state.look();
    _ = try s.wait();
    try testing.expect(s.says("not signed"));
    // No release there at all.
    s.world.server.files = &.{};
    s.state.look();
    _ = try s.wait();
    try testing.expect(s.says("No version is published"));
}

test "a copy not laid out by the install script is told of a version, not offered it" {
    if (dist.release.platform == null) return error.SkipZigTest;
    var buf: [32]u8 = undefined;
    const next = try dist.testing.nextVersion(&buf);
    var s: Scene = undefined;
    try s.init(next);
    defer s.deinit();
    s.state.source.exe = "/usr/bin/bayerz";
    s.state.look();
    _ = try s.wait();
    try testing.expect(s.says("is available"));
    try testing.expect(s.says("install script"));
    try testing.expectError(error.NotShown, s.click(updating.mainId(s.id)));
}
