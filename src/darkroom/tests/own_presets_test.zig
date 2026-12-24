//! Tests of `own_presets`: the names its history entries take (the menu and the sheets are driven
//! in `sidebar_test`).

const std = @import("std");
const testing = std.testing;
const pipe = @import("bz_pipe");
const ModulePresets = @import("bz_edit").ModulePresets;
const own = @import("../own_presets.zig");

test "a preset's title makes a name the history can hold" {
    const cases = [_][2][]const u8{
        .{ "Montagna al sole", "own-montagna-al-sole" },
        .{ "Città è là", "own-citta-e-la" },
        .{ "B&W  -- 2", "own-bw-2" },
        .{ "日本", "own" },
        .{ "- low -", "own-low" },
        .{ "abcdefghijklmnopqrstuvwxyz012345", "own-abcdefghijklmnopqrstuvwxyz01" },
    };
    for (cases) |c| {
        var buf: [pipe.max_name]u8 = undefined;
        const name = own.entryName(c[0], &buf);
        try testing.expectEqualStrings(c[1], name);
        try testing.expect(pipe.validName(name));
    }
}

test "two windows: what the other one changed is taken in, nothing of it lost" {
    const gpa = testing.allocator;
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const Title = ModulePresets.Title;
    const sun: ModulePresets.Preset = .{ .title = Title.of("Sun").?, .params = .{ .exposure = .{ .ev = 1 } } };
    var a: own.State = .{};
    defer a.deinit(gpa);
    var b: own.State = .{};
    defer b.deinit(gpa);
    a.ask = .{ .put = sun };
    try a.save(gpa, io, tmp.dir, "p.zon");
    try testing.expectEqual(null, a.ask);

    // The same name here, not known to be taken: said, and known from now on.
    b.naming = .{ .params = .{ .exposure = .{ .ev = 2 } } };
    b.ask = .{ .put = .{ .title = sun.title, .params = b.naming.?.params } };
    try b.save(gpa, io, tmp.dir, "p.zon");
    try testing.expectEqual(.own_presets_taken, b.naming.?.problem.?);
    try testing.expectEqual(1, b.list.items.items[b.list.find(.exposure, "Sun").?].params.exposure.ev);
    b.naming = null;

    // Deleted there: here a rename says it is gone, a delete is done.
    a.ask = .{ .delete = .{ .module = .exposure, .title = sun.title } };
    try a.save(gpa, io, tmp.dir, "p.zon");
    var stale = b.list;
    b.list = .{};
    defer stale.deinit(gpa);
    b.managing = .{ .module = .exposure, .at = sun.title };
    b.ask = .{ .rename = .{ .module = .exposure, .title = sun.title, .to = Title.of("Moon").? } };
    try b.save(gpa, io, tmp.dir, "p.zon");
    try testing.expectEqual(.own_presets_gone, b.managing.?.problem.?);
    try testing.expectEqual(null, b.managing.?.at);
    try testing.expectEqual(0, b.list.items.items.len);
    b.ask = .{ .delete = .{ .module = .exposure, .title = sun.title } };
    try b.save(gpa, io, tmp.dir, "p.zon");
    try testing.expectEqual(null, b.managing.?.problem);
}
