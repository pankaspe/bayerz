const std = @import("std");
const builtin = @import("builtin");
const launcher = @import("../launcher.zig");
const testing = std.testing;
const gpa = testing.allocator;
const io = testing.io;

const entry_path = "data/applications/bayerz.desktop";
const icon_path = "data/icons/hicolor/scalable/apps/bayerz.svg";

const types_path = "data/mime/packages/bayerz.xml";

const Home = struct {
    tmp: testing.TmpDir,
    arena: std.heap.ArenaAllocator,
    place: launcher.Place,

    fn init(h: *Home) !void {
        if (builtin.os.tag != .linux) return error.SkipZigTest;
        h.tmp = testing.tmpDir(.{});
        errdefer h.tmp.cleanup();
        h.arena = .init(gpa);
        errdefer h.arena.deinit();
        const a = h.arena.allocator();
        try h.tmp.dir.createDirPath(io, "root/versions/1.0.0");
        try h.tmp.dir.symLink(io, "versions/1.0.0", "root/current", .{ .is_directory = true });
        const base = try h.tmp.dir.realPathFileAlloc(io, ".", a);
        h.place = .{
            .location = .{ .root = try std.fs.path.join(a, &.{ base, "root" }), .version = "1.0.0" },
            .data_home = try std.fs.path.join(a, &.{ base, "data" }),
        };
    }

    fn deinit(h: *Home) void {
        h.arena.deinit();
        h.tmp.cleanup();
    }

    fn has(h: *Home, sub: []const u8) bool {
        h.tmp.dir.access(io, sub, .{}) catch return false;
        return true;
    }

    fn read(h: *Home, sub: []const u8) ![]u8 {
        return h.tmp.dir.readFileAlloc(io, sub, h.arena.allocator(), .limited(1 << 20));
    }
};

fn expectPut(written: bool, kept: bool, got: launcher.Put) !void {
    try testing.expectEqual(launcher.Put{ .written = written, .kept = kept }, got);
}

test "the menu's entry starts the current version, whatever is in its path" {
    const text = try launcher.entryText(gpa, "/home/u/.local/share/bayerz");
    defer gpa.free(text);
    try testing.expect(std.mem.indexOf(u8, text, "\nExec=\"/home/u/.local/share/bayerz/current/bayerz\" darkroom %F\n") != null);
    try testing.expect(std.mem.indexOf(u8, text, "\nTryExec=/home/u/.local/share/bayerz/current/bayerz\n") != null);
    try testing.expect(std.mem.indexOf(u8, text, "image/x-olympus-orf;") != null);
    const odd = try launcher.entryText(gpa, "/a b/$x\"%\\");
    defer gpa.free(odd);
    try testing.expect(std.mem.indexOf(u8, odd, "\nExec=\"/a b/\\\\$x\\\\\"%%\\\\\\\\/current/bayerz\" darkroom %F\n") != null);
    try testing.expect(std.mem.indexOf(u8, odd, "\nTryExec=/a b/$x\"%\\\\/current/bayerz\n") != null);
    // A line of its own would be a key of its own.
    try testing.expectError(error.BadPath, launcher.entryText(gpa, "/a\nExec=evil"));
    try testing.expectError(error.BadPath, launcher.entryText(gpa, "/a\xff"));
    try testing.checkAllAllocationFailures(gpa, struct {
        fn run(a: std.mem.Allocator) !void {
            a.free(try launcher.entryText(a, "/r"));
        }
    }.run, .{});
}

test "the entry and its icon are put once, brought up to date, and taken away" {
    var h: Home = undefined;
    try h.init();
    defer h.deinit();
    try expectPut(true, false, try launcher.put(gpa, io, h.place, .start));
    try testing.expectEqualStrings(launcher.icon, try h.read(icon_path));
    try testing.expectEqualStrings(launcher.mime_types, try h.read(types_path));
    const first = try h.read(entry_path);
    try expectPut(false, false, try launcher.put(gpa, io, h.place, .start));

    // Written by an older version: replaced, as the stamp says it was Bayerz's.
    const old = "[Desktop Entry]\nName=Old\n";
    try h.tmp.dir.writeFile(io, .{ .sub_path = entry_path, .data = old });
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(old, &digest, .{});
    var buf: [128]u8 = undefined;
    try h.tmp.dir.writeFile(io, .{ .sub_path = "root/launcher", .data = try std.fmt.bufPrint(&buf, "entry {x}\n", .{&digest}) });
    // The icon's line and the types' are lost: what is there is taken for the person's, and left.
    try expectPut(true, true, try launcher.put(gpa, io, h.place, .start));
    try testing.expectEqualStrings(first, try h.read(entry_path));
    try h.tmp.dir.deleteFile(io, icon_path);
    try h.tmp.dir.deleteFile(io, types_path);
    try expectPut(true, false, try launcher.put(gpa, io, h.place, .start));

    try expectPut(true, false, try launcher.remove(io, h.place));
    try testing.expect(!h.has(entry_path) and !h.has(icon_path) and !h.has(types_path));
    // Taken away: a start leaves it so, the command puts it back.
    try expectPut(false, false, try launcher.put(gpa, io, h.place, .start));
    try testing.expect(!h.has(entry_path));
    try expectPut(true, false, try launcher.put(gpa, io, h.place, .asked));
    try testing.expect(h.has(entry_path) and h.has(icon_path) and h.has(types_path));

    // An install of before the types: a start adds them, but not where the entry was taken away.
    try h.tmp.dir.deleteFile(io, types_path);
    const stamp = try h.read("root/launcher");
    const at = std.mem.indexOf(u8, stamp, "types ").?;
    const end = std.mem.indexOfScalarPos(u8, stamp, at, '\n').? + 1;
    const before = try std.mem.concat(h.arena.allocator(), u8, &.{ stamp[0..at], stamp[end..] });
    try h.tmp.dir.writeFile(io, .{ .sub_path = "root/launcher", .data = before });
    try expectPut(true, false, try launcher.put(gpa, io, h.place, .start));
    try testing.expect(h.has(types_path));
    try h.tmp.dir.deleteFile(io, types_path);
    try h.tmp.dir.deleteFile(io, entry_path);
    try h.tmp.dir.writeFile(io, .{ .sub_path = "root/launcher", .data = before });
    try expectPut(false, false, try launcher.put(gpa, io, h.place, .start));
    try testing.expect(!h.has(types_path) and !h.has(entry_path));
}

test "an entry that is not Bayerz's own, or edited since, is neither written over nor removed" {
    var h: Home = undefined;
    try h.init();
    defer h.deinit();
    try h.tmp.dir.createDirPath(io, "data/applications");
    try h.tmp.dir.writeFile(io, .{ .sub_path = entry_path, .data = "mine" });
    for ([_]launcher.How{ .start, .asked }) |how| {
        try testing.expect((try launcher.put(gpa, io, h.place, how)).kept);
        try testing.expectEqualStrings("mine", try h.read(entry_path));
    }
    try expectPut(true, true, try launcher.remove(io, h.place));
    try testing.expectEqualStrings("mine", try h.read(entry_path));
    // A link somewhere else is not followed.
    try h.tmp.dir.deleteFile(io, entry_path);
    try h.tmp.dir.writeFile(io, .{ .sub_path = "elsewhere", .data = "mine too" });
    try h.tmp.dir.symLink(io, "../../elsewhere", entry_path, .{});
    try testing.expect((try launcher.put(gpa, io, h.place, .asked)).kept);
    try testing.expectEqualStrings("mine too", try h.read("elsewhere"));
}

test "a version that is not the current one writes nothing" {
    var h: Home = undefined;
    try h.init();
    defer h.deinit();
    var old = h.place;
    old.location.version = "0.9.0";
    try testing.expectError(error.NotCurrent, launcher.put(gpa, io, old, .start));
    try testing.expect(!h.has("data"));
}
