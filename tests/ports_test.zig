//! The sources keep to what lets Bayerz be built for other systems, where the compiler cannot
//! say so by itself.

const std = @import("std");
const testing = std.testing;

// Every system's std has Linux's system calls, and they compile: on another system they would
// ask its kernel something else. `core.linux` exists on Linux alone.
test "Linux's system calls are taken from core.linux only" {
    const io = testing.io;
    const gpa = testing.allocator;
    var found: usize = 0;
    var read: usize = 0;
    for ([_][]const u8{ "src", "tools", "bench", "tests" }) |top| {
        var dir = try std.Io.Dir.cwd().openDir(io, top, .{ .iterate = true });
        defer dir.close(io);
        var walker = try dir.walk(gpa);
        defer walker.deinit();
        while (try walker.next(io)) |e| {
            if (e.kind != .file or !std.mem.endsWith(u8, e.basename, ".zig")) continue;
            if (std.mem.eql(u8, e.basename, "linux.zig") and std.mem.eql(u8, top, "src") and std.mem.endsWith(u8, std.fs.path.dirname(e.path) orelse "", "core")) continue;
            const bytes = try dir.readFileAlloc(io, e.path, gpa, .limited(4 << 20));
            defer gpa.free(bytes);
            read += 1;
            if (std.mem.find(u8, bytes, "os." ++ "linux") != null) {
                std.debug.print("{s}/{s}: use core.linux\n", .{ top, e.path });
                found += 1;
            }
        }
    }
    try testing.expect(read > 300);
    try testing.expectEqual(0, found);
}
