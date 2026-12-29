const std = @import("std");
const core = @import("bz_core");
const logging = @import("../logging.zig");
const log_copy = @import("../log_copy.zig");
const testing = std.testing;
const io = testing.io;
const gpa = testing.allocator;
const Allocator = std.mem.Allocator;

fn scratch(tmp: *std.testing.TmpDir) ![:0]u8 {
    return tmp.dir.realPathFileAlloc(io, ".", gpa);
}

fn read(dir: std.Io.Dir, name: []const u8) ![]u8 {
    return dir.readFileAlloc(io, name, gpa, .limited(1 << 20));
}

/// The message of a line: what follows the time.
fn message(line: []const u8) []const u8 {
    return line[25..];
}

test "one line a message, names between quotes, control characters gone, over an older log" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const folder = try scratch(&tmp);
    defer gpa.free(folder);
    const sub = try std.fs.path.join(gpa, &.{ folder, "state", "bayerz" });
    defer gpa.free(sub);
    for (0..2) |_| {
        var l = try logging.Log.open(io, sub);
        defer l.close();
        // Known only at run time, as the program's are.
        var path: []const u8 = "/home/me/two words/a\"b\n.ORF";
        var name: [:0]const u8 = "_1010001.ORF.bz";
        var reason: []const u8 = "not a sidecar";
        _ = .{ &path, &name, &reason };
        l.line(.err, "{s}: cannot open ({s}, {d})", .{ path, reason, 7 });
        l.line(.warn, "{s} and {s}", .{ name, "a literal.ORF" });
    }
    const bytes = try read(tmp.dir, "state/bayerz/" ++ logging.file_name);
    defer gpa.free(bytes);
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    for (0..2) |_| {
        const first = lines.next().?;
        try testing.expectEqual('Z', first[23]);
        try testing.expectEqualStrings("error: \"/home/me/two words/a'b .ORF\": cannot open (not a sidecar, 7)", message(first));
        try testing.expectEqualStrings("warning: \"_1010001.ORF.bz\" and a literal.ORF", message(lines.next().?));
    }
    try testing.expectEqualStrings("", lines.next().?);
    if (@import("builtin").os.tag != .windows) {
        const stat = try tmp.dir.statFile(io, "state/bayerz/" ++ logging.file_name, .{});
        try testing.expectEqual(0o600, stat.permissions.toMode() & 0o777);
    }
}

test "the time in UTC" {
    var buf: [32]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try logging.writeTime(&w, 1798059909120);
    try testing.expectEqualStrings("2026-12-23 21:05:09.120Z", w.buffered());
    w.end = 0;
    try logging.writeTime(&w, -5);
    try testing.expectEqualStrings("1970-01-01 00:00:00.000Z", w.buffered());
}

test "a message too long is cut to one line of whole characters" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const folder = try scratch(&tmp);
    defer gpa.free(folder);
    var l = try logging.Log.open(io, folder);
    defer l.close();
    const long: []const u8 = comptime blk: {
        @setEvalBranchQuota(10_000);
        var s: [6000]u8 = undefined;
        for (0..3000) |i| s[2 * i ..][0..2].* = "è".*;
        const all = s;
        break :blk &all;
    };
    const path: []const u8 = try std.mem.concat(gpa, u8, &.{ "/", long });
    defer gpa.free(path);
    l.line(.err, "x{s}", .{long});
    l.line(.err, "{s} gone", .{path});
    l.line(.err, "after", .{});
    const bytes = try read(tmp.dir, logging.file_name);
    defer gpa.free(bytes);
    try testing.expect(std.unicode.utf8ValidateSlice(bytes));
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    try testing.expect(lines.next().?.len > 2000);
    // No room for the name: never written without its quotes.
    try testing.expectEqualStrings("error: \"?\" gone", message(lines.next().?));
    try testing.expectEqualStrings("error: after", message(lines.next().?));
}

test "a full log becomes the old one; two windows on the same file lose nothing" {
    var tmp = testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const folder = try scratch(&tmp);
    defer gpa.free(folder);
    var a = try logging.Log.open(io, folder);
    defer a.close();
    var b = try logging.Log.open(io, folder);
    defer b.close();
    a.max = 400;
    b.max = 400;
    // Fewer lines than two files hold: all of them are there.
    for (0..8) |i| {
        a.line(.info, "a {d}", .{i});
        b.line(.info, "b {d}", .{i});
    }
    const new = try read(tmp.dir, logging.file_name);
    defer gpa.free(new);
    const old = try read(tmp.dir, logging.old_name);
    defer gpa.free(old);
    try testing.expect(old.len >= 400 and old.len < 500);
    try testing.expectEqual(@as(usize, 16), std.mem.count(u8, old, "\n") + std.mem.count(u8, new, "\n"));
    // Over and over: never more than two files' worth.
    for (0..100) |i| a.line(.info, "again {d}", .{i});
    var it = tmp.dir.iterate();
    var files: usize = 0;
    while (try it.next(io)) |e| : (files += 1) {
        try testing.expect((try tmp.dir.statFile(io, e.name, .{})).size < 500);
    }
    try testing.expectEqual(@as(usize, 2), files);
}

test "what is a name" {
    for ([_][]const u8{ "/a", "~/x", "./a", "a.ORF", "two words.rw2", "x.icc", "../a", "file:///a", "a.b.tiff", "Anna .ORF" }) |s| try testing.expect(logging.isName(s));
    for ([_][]const u8{ "", "not a sidecar", "v1.4", "AMD Radeon RX 6650 XT (RADV NAVI23)", "agx.white=2.5", "end.", "e. g", "and/or" }) |s| try testing.expect(!logging.isName(s));
}

test "the distribution's name" {
    try testing.expectEqualStrings("Fedora Linux 43", logging.prettyName("NAME=x\nPRETTY_NAME=\"Fedora Linux 43\"\n"));
    try testing.expectEqualStrings("unknown distribution", logging.prettyName("NAME=x\n"));
}

fn copied(bytes: []const u8, home: ?[]const u8, user: ?[]const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try log_copy.anonymous(gpa, bytes, home, user, &out.writer);
    return out.toOwnedSlice();
}

test "the copy leaves out names, folders and the user, the same photo always the same" {
    const got = try copied(
        \\error: "/home/ada/Foto estate/_1010001.ORF": cannot open (FileNotFound)
        \\info: "_1010002.RW2": read in 90 ms
        \\info: "_1010001.ORF.bz": cannot be read
        \\info: exported "/home/ada/out"/"_1010001.jpg" (10 × 20, 5 bytes)
        \\info: library: "/home/ada/out" listed; "/mnt/x/Foto estate" listed
        \\warning: "/home/ada/.config/bayerz/settings.zon", line 3: theme
        \\warning: home is /home/ada/x y, also /mnt/disk/z and:/etc/a by ada, not adamant 1/2 a / b
        \\info: cut "/home/ada/Foto est
        \\
    , "/home/ada/", "ada");
    defer gpa.free(got);
    try testing.expectEqualStrings(
        \\error: photo-1.ORF: cannot open (FileNotFound)
        \\info: photo-2.RW2: read in 90 ms
        \\info: photo-1.ORF.bz: cannot be read
        \\info: exported folder-1/photo-3.jpg (10 × 20, 5 bytes)
        \\info: library: folder-1 listed; folder-2 listed
        \\warning: settings.zon, line 3: theme
        \\warning: home is (path) y, also (path) and:(path) by (user), not adamant 1/2 a / b
        \\info: cut folder-3
        \\
    , got);
}

test "the copy without a home or a user; a root home takes nothing apart" {
    for ([_]?[]const u8{ null, "", "/" }) |home| {
        const got = try copied("error: a / b by me\n", home, null);
        defer gpa.free(got);
        try testing.expectEqualStrings("error: a / b by me\n", got);
    }
}

fn target(a: Allocator, bytes: []const u8) !void {
    var out: std.Io.Writer.Allocating = .init(a);
    defer out.deinit();
    log_copy.anonymous(a, bytes, "/home/ada", "ada", &out.writer) catch |err| switch (err) {
        error.OutOfMemory, error.WriteFailed => return error.OutOfMemory,
    };
    if (std.mem.indexOf(u8, out.written(), "/home/ada") != null) @panic("the home folder is in the copy");
    if (std.mem.count(u8, out.written(), "\n") > std.mem.count(u8, bytes, "\n") + 1) @panic("lines made up");
}

const sample = "error: \"/home/ada/a b.ORF\": x\ninfo: /home/ada/c by ada \"cut";

test "the copy when memory runs out" {
    try core.testing.expectAllocationFailureSafe(target, sample);
}

test "fuzz: the copy never holds the home folder" {
    try core.testing.fuzzParser(target, &.{ sample, "\"\"\"", "/home/ada/home/ada", "/home/home/ada/ada" });
}

test "a copy saved: both files, the old one first, never over another" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const folder = try scratch(&tmp);
    defer gpa.free(folder);
    try tmp.dir.writeFile(io, .{ .sub_path = logging.old_name, .data = "info: older\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = logging.file_name, .data = "info: \"/home/ada/a.ORF\"\n" });
    var buf: [64]u8 = undefined;
    try testing.expectEqualStrings("bayerz-log-2026-12-23.txt", try log_copy.save(gpa, io, tmp.dir, folder, "/home/ada", "ada", "opening a photo", 1798059909120, &buf));
    try testing.expectEqualStrings("bayerz-log-2026-12-23-2.txt", try log_copy.save(gpa, io, tmp.dir, folder, null, null, "", 1798059909120, &buf));
    const bytes = try read(tmp.dir, "bayerz-log-2026-12-23.txt");
    defer gpa.free(bytes);
    try testing.expect(std.mem.startsWith(u8, bytes, "Bayerz log, saved by Bayerz " ++ core.version ++ ".\n"));
    try testing.expect(std.mem.endsWith(u8, bytes, "\n\nWhat was being done: opening a photo\n\ninfo: older\ninfo: photo-1.ORF\n"));
    try testing.expectError(error.FileNotFound, log_copy.save(gpa, io, tmp.dir, "/nowhere/at/all", null, null, "", 0, &buf));
}

test "a cut in the middle of a character of three bytes" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const folder = try scratch(&tmp);
    defer gpa.free(folder);
    var l = try logging.Log.open(io, folder);
    defer l.close();
    const arrows: []const u8 = try gpa.alloc(u8, 9000);
    defer gpa.free(arrows);
    for (0..3000) |i| @memcpy(@constCast(arrows)[3 * i ..][0..3], "→");
    inline for (.{ "", "x", "xx" }) |pad| l.line(.err, pad ++ "{s}", .{arrows});
    const bytes = try read(tmp.dir, logging.file_name);
    defer gpa.free(bytes);
    try testing.expect(std.unicode.utf8ValidateSlice(bytes));
}

test "two windows finding the log full at once: it is turned once" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const folder = try scratch(&tmp);
    defer gpa.free(folder);
    const Window = struct {
        fn write(l: *logging.Log, go: *std.atomic.Value(bool)) void {
            while (!go.load(.acquire)) std.atomic.spinLoopHint();
            for (0..8) |i| l.line(.info, "line {d}", .{i});
        }
    };
    for (0..50) |_| {
        tmp.dir.deleteFile(io, logging.file_name) catch {};
        tmp.dir.deleteFile(io, logging.old_name) catch {};
        var a = try logging.Log.open(io, folder);
        defer a.close();
        var b = try logging.Log.open(io, folder);
        defer b.close();
        a.max = 500;
        b.max = 500;
        var go: std.atomic.Value(bool) = .init(false);
        var t = try std.Thread.spawn(.{}, Window.write, .{ &a, &go });
        go.store(true, .release);
        Window.write(&b, &go);
        t.join();
        const old = try read(tmp.dir, logging.old_name);
        defer gpa.free(old);
        // The full one kept, not a new one turned over it.
        try testing.expect(old.len >= 500);
    }
}
