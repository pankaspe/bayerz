const std = @import("std");
const core = @import("bz_core");
const builtin = @import("builtin");
const install = @import("../install.zig");
const release = @import("../release.zig");
const testing = std.testing;
const gpa = testing.allocator;
const io = testing.io;

test "an install is recognised by its path alone" {
    const l = install.locate("/home/u/.local/share/bayerz/versions/0.6.2/bayerz").?;
    try testing.expectEqualStrings("/home/u/.local/share/bayerz", l.root);
    try testing.expectEqualStrings("0.6.2", l.version);
    for ([_][]const u8{
        "/usr/bin/bayerz",
        "/opt/bayerz/bayerz",
        "/x/versions/0.6.2/bayerz-decode",
        "/x/versions/.0.6.2.partial/bayerz",
        "/x/version/0.6.2/bayerz",
        "versions/0.6.2/bayerz",
        "bayerz",
    }) |p| try testing.expectEqual(@as(?install.Location, null), install.locate(p));
}

/// `ROOT/versions/NAME/` with programs that say `tag`, `current` pointing at the first name.
fn makeInstall(dir: std.Io.Dir, names: []const []const u8) !void {
    try dir.createDirPath(io, "versions");
    for (names) |n| {
        var buf: [64]u8 = undefined;
        try dir.createDirPath(io, try std.fmt.bufPrint(&buf, "versions/{s}", .{n}));
        try dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&buf, "versions/{s}/bayerz", .{n}), .data = n });
    }
    var buf: [64]u8 = undefined;
    try dir.symLink(io, try std.fmt.bufPrint(&buf, "versions/{s}", .{names[0]}), "current", .{ .is_directory = true });
}

fn programs(tag: []const u8) !release.Programs {
    return .{ .bayerz = try gpa.dupe(u8, tag), .decode = try gpa.dupe(u8, "decode"), .license = try gpa.dupe(u8, "license") };
}

fn expectLink(dir: std.Io.Dir, link: install.Link, want: ?[]const u8) !void {
    var buf: install.NameBuffer = undefined;
    const got = try install.read(io, dir, link, &buf);
    if (want) |w| try testing.expectEqualStrings(w, got.?) else try testing.expectEqual(@as(?[]const u8, null), got);
}

fn expectProgram(dir: std.Io.Dir, name: []const u8, want: []const u8) !void {
    var buf: [64]u8 = undefined;
    const data = try dir.readFileAlloc(io, try std.fmt.bufPrint(&buf, "{s}/bayerz", .{name}), gpa, .limited(64));
    defer gpa.free(data);
    try testing.expectEqualStrings(want, data);
}

fn exists(dir: std.Io.Dir, sub: []const u8) bool {
    dir.access(io, sub, .{}) catch return false;
    return true;
}

test "an update switches both links; old versions go, rollback swaps back" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = tmp.dir;
    try makeInstall(root, &.{ "0.6.1", "0.5.0" });
    // A leftover of a stopped update is cleared too.
    try root.createDirPath(io, "versions/.0.7.0.partial");

    var p = try programs("seven");
    defer p.deinit(gpa);
    try install.stage(io, root, "0.7.0", &p);
    try expectLink(root, .current, "0.6.1"); // staged, not yet active
    try testing.expectEqual(@as(?anyerror, null), (try install.activate(io, root, "0.7.0")).tidy);
    try expectLink(root, .current, "0.7.0");
    try expectLink(root, .previous, "0.6.1");
    try expectProgram(root, "current", "seven");
    try expectProgram(root, "previous", "0.6.1");
    try testing.expect(!exists(root, "versions/0.5.0"));
    try testing.expect(!exists(root, "versions/.0.7.0.partial"));
    const st = try root.statFile(io, "versions/0.7.0/bayerz-decode", .{});
    try testing.expect(st.permissions.toMode() & 0o111 != 0);

    var q = try programs("eight");
    defer q.deinit(gpa);
    try install.stage(io, root, "0.8.0", &q);
    _ = try install.activate(io, root, "0.8.0");
    try expectLink(root, .previous, "0.7.0");
    try testing.expect(!exists(root, "versions/0.6.1"));

    const s = try install.rollback(io, root);
    try testing.expectEqualStrings("0.8.0", s.fromName());
    try testing.expectEqualStrings("0.7.0", s.toName());
    try expectLink(root, .current, "0.7.0");
    try expectLink(root, .previous, "0.8.0");
    try expectProgram(root, "current", "seven");
    _ = try install.rollback(io, root);
    try expectLink(root, .current, "0.8.0");

    // The current version is never staged over.
    try testing.expectError(error.AlreadyCurrent, install.stage(io, root, "0.8.0", &q));
    try expectProgram(root, "current", "eight");
}

test "rollback needs a previous version that is there" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try makeInstall(tmp.dir, &.{"0.6.1"});
    try testing.expectError(error.NoPrevious, install.rollback(io, tmp.dir));
    try tmp.dir.symLink(io, "versions/0.5.0", "previous", .{ .is_directory = true });
    try testing.expectError(error.NoPrevious, install.rollback(io, tmp.dir));
    try expectLink(tmp.dir, .current, "0.6.1");
}

test "links that are not ours are refused" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: install.NameBuffer = undefined;
    try expectLink(tmp.dir, .current, null);
    try tmp.dir.createDirPath(io, "current");
    try testing.expectError(error.NotManaged, install.read(io, tmp.dir, .current, &buf));
    for ([_][]const u8{ "/usr/lib/bayerz", "versions/../../etc", "versions/a/b", "versions/.hidden", "versions/" }) |target| {
        tmp.dir.deleteFile(io, "previous") catch {};
        try tmp.dir.symLink(io, target, "previous", .{ .is_directory = true });
        try testing.expectError(error.NotManaged, install.read(io, tmp.dir, .previous, &buf));
    }
}

test "a stale folder that cannot be removed leaves the new version current" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = tmp.dir;
    try makeInstall(root, &.{"0.6.1"});
    // A folder whose contents cannot be removed: pruning it fails.
    try root.createDirPath(io, "versions/0.0.9/inner");
    try root.setFilePermissions(io, "versions/0.0.9", core.permissions(0o500), .{});
    defer root.setFilePermissions(io, "versions/0.0.9", core.permissions(0o755), .{}) catch {};
    if (core.testing.isRoot()) return error.SkipZigTest; // root removes it all the same

    var p = try programs("seven");
    defer p.deinit(gpa);
    try install.stage(io, root, "0.7.0", &p);
    const a = try install.activate(io, root, "0.7.0");
    try testing.expect(a.tidy != null);
    try expectLink(root, .current, "0.7.0");
    try expectLink(root, .previous, "0.6.1");
    // What an update does on any error: never the version that is now current.
    install.unstage(io, root, "0.7.0");
    try expectProgram(root, "current", "seven");
}

test "an update that fails after a rollback keeps the version rolled back from" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = tmp.dir;
    try makeInstall(root, &.{"0.6.1"});
    var p = try programs("seven");
    defer p.deinit(gpa);
    try install.stage(io, root, "0.7.0", &p);
    _ = try install.activate(io, root, "0.7.0");
    _ = try install.rollback(io, root);
    try expectLink(root, .previous, "0.7.0");

    // 0.7.0 again, but a copy that is not to be used: the kept one comes back.
    var q = try programs("broken");
    defer q.deinit(gpa);
    try install.stage(io, root, "0.7.0", &q);
    try expectProgram(root, "previous", "broken");
    install.unstage(io, root, "0.7.0");
    try expectProgram(root, "previous", "seven");
    _ = try install.rollback(io, root);
    try expectProgram(root, "current", "seven");
}

test "a link too long for a version name is not ours" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: install.NameBuffer = undefined;
    const long = "versions/" ++ @as([install.max_name + 6]u8, @splat('a'));
    try tmp.dir.symLink(io, long, "current", .{ .is_directory = true });
    try testing.expectError(error.NotManaged, install.read(io, tmp.dir, .current, &buf));
    tmp.dir.deleteFile(io, "current") catch {};
    const longest = "versions/" ++ @as([install.max_name]u8, @splat('a'));
    try tmp.dir.symLink(io, longest, "current", .{ .is_directory = true });
    try testing.expectEqualStrings(longest["versions/".len..], (try install.read(io, tmp.dir, .current, &buf)).?);
}

test "one update at a time" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const first = try install.lock(io, tmp.dir);
    try testing.expectError(error.Busy, install.lock(io, tmp.dir));
    install.unlock(io, first);
    install.unlock(io, try install.lock(io, tmp.dir));
}

test "a version that runs keeps its folder through later updates" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = tmp.dir;
    try makeInstall(root, &.{ "0.6.1", "0.5.0" });
    const exe = try root.realPathFileAlloc(io, "versions/0.5.0/bayerz", gpa);
    defer gpa.free(exe);
    const running = install.occupy(io, exe).?;
    var p = try programs("seven");
    defer p.deinit(gpa);
    try install.stage(io, root, "0.7.0", &p);
    try testing.expectEqual(null, (try install.activate(io, root, "0.7.0")).tidy);
    try root.access(io, "versions/0.5.0/bayerz", .{});
    // Closed: the next update takes it away.
    running.close(io);
    var q = try programs("eight");
    defer q.deinit(gpa);
    try install.stage(io, root, "0.8.0", &q);
    _ = try install.activate(io, root, "0.8.0");
    try testing.expectError(error.FileNotFound, root.access(io, "versions/0.5.0/bayerz", .{}));
    try testing.expectEqual(null, install.occupy(io, "/usr/bin/bayerz"));
}
