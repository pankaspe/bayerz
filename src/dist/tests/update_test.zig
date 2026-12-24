const std = @import("std");
const core = @import("bz_core");
const release = @import("../release.zig");
const update = @import("../update.zig");
const t = @import("../testing.zig");
const testing = std.testing;
const gpa = testing.allocator;
const io = testing.io;

test "an update step by step: looked at, its changes, installed, gone back from" {
    if (release.platform == null) return error.SkipZigTest;
    var buf: [32]u8 = undefined;
    const next = try t.nextVersion(&buf);
    var w: t.World = undefined;
    try w.init(next, next);
    defer w.deinit();
    const source = w.source();
    var s: update.Session = .init(gpa, io, source);
    defer s.deinit();
    var l = try s.latest();
    defer l.deinit(gpa);
    try testing.expectEqual(std.math.Order.gt, l.order);
    const text = (try s.changes(&l)).?;
    defer gpa.free(text);
    try testing.expectEqualStrings(t.World.changelog, text);

    const loc = source.location().?;
    const before = update.Installed.read(io, loc).?;
    try testing.expectEqualStrings(core.version, before.current());
    try testing.expectEqual(null, before.previous());
    var programs = try s.programs(&l);
    defer programs.deinit(gpa);
    var why: ?anyerror = null;
    _ = try update.apply(gpa, io, loc, &before, l.archive.version, &programs, &why);
    const after = update.Installed.read(io, loc).?;
    try testing.expectEqualStrings(next, after.current());
    try testing.expectEqualStrings(core.version, after.previous().?);
    // Again, as a window still running the old version might ask.
    try testing.expectError(error.AlreadyCurrent, update.apply(gpa, io, loc, &before, l.archive.version, &programs, &why));
    try testing.expectEqualStrings(next, update.Installed.read(io, loc).?.current());

    _ = try update.back(io, loc, &after, &why);
    try testing.expectEqualStrings(core.version, update.Installed.read(io, loc).?.current());
}

test "a list of changes other than the one signed for is refused; none published is none" {
    if (release.platform == null) return error.SkipZigTest;
    var buf: [32]u8 = undefined;
    const next = try t.nextVersion(&buf);
    var w: t.World = undefined;
    try w.init(next, next);
    defer w.deinit();
    var s: update.Session = .init(gpa, io, w.source());
    defer s.deinit();
    var l = try s.latest();
    defer l.deinit(gpa);
    w.files[3][1] = "## [999.0.0]\n\n- Something else.\n";
    try testing.expectError(error.WrongChecksum, s.changes(&l));
    // A release from before the list was published.
    const at = std.mem.indexOf(u8, l.sums_text, update.changes_file).?;
    l.sums_text[at] = 'X';
    try testing.expectEqual(null, try s.changes(&l));
}

test "another version installed or gone back to meanwhile is left alone" {
    if (release.platform == null) return error.SkipZigTest;
    var buf: [32]u8 = undefined;
    const next = try t.nextVersion(&buf);
    var w: t.World = undefined;
    try w.init(next, next);
    defer w.deinit();
    var s: update.Session = .init(gpa, io, w.source());
    defer s.deinit();
    var l = try s.latest();
    defer l.deinit(gpa);
    const loc = w.source().location().?;
    const shown = update.Installed.read(io, loc).?;
    var programs = try s.programs(&l);
    defer programs.deinit(gpa);
    var why: ?anyerror = null;
    // A terminal installed a later one.
    try w.tmp.dir.createDirPath(io, "versions/9999.0.0");
    try w.tmp.dir.symLinkAtomic(io, "versions/9999.0.0", "current", .{ .is_directory = true });
    try w.tmp.dir.symLinkAtomic(io, "versions/" ++ core.version, "previous", .{ .is_directory = true });
    try testing.expectError(error.Changed, update.apply(gpa, io, loc, &shown, l.archive.version, &programs, &why));
    // Known, but later than the one offered.
    const now = update.Installed.read(io, loc).?;
    try testing.expectError(error.Changed, update.apply(gpa, io, loc, &now, l.archive.version, &programs, &why));
    try testing.expectError(error.Changed, update.back(io, loc, &shown, &why));
    try testing.expect(now.eql(&update.Installed.read(io, loc).?));
}
