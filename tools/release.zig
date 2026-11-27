//! Packs the release: one `.tar.gz` per platform, each holding one folder named like the
//! archive, and `SHA256SUMS` over them in `sha256sum` format. The same inputs give the same
//! bytes: fixed time, owner and modes, files in the order given.
//!
//! Usage: release OUTDIR --mtime SECONDS (--archive NAME ([-x] FILE=PATH)...)...
//! `-x` marks the next file executable (mode 755, else 644).

const std = @import("std");

pub const Entry = struct {
    /// Path inside the archive's folder.
    name: []const u8,
    data: []const u8,
    executable: bool,
};

/// A gzip-compressed tar of `entries` under the folder `root`.
pub fn archive(gpa: std.mem.Allocator, root: []const u8, mtime: u64, entries: []const Entry) ![]u8 {
    var tar_bytes: std.Io.Writer.Allocating = .init(gpa);
    defer tar_bytes.deinit();
    var tar: std.tar.Writer = .{ .underlying_writer = &tar_bytes.writer };
    try tar.writeDir(root, .{ .mode = 0o755, .mtime = mtime });
    tar.prefix = root;
    for (entries) |e| try tar.writeFileBytes(e.name, e.data, .{ .mode = if (e.executable) 0o755 else 0o644, .mtime = mtime });
    try tar.finishPedantically();

    // The compressor needs room in its output buffer.
    var gz: std.Io.Writer.Allocating = try .initCapacity(gpa, 64 << 10);
    errdefer gz.deinit();
    const window = try gpa.alloc(u8, std.compress.flate.max_window_len);
    defer gpa.free(window);
    var compress: std.compress.flate.Compress = try .init(&gz.writer, window, .gzip, .best);
    try compress.writer.writeAll(tar_bytes.written());
    try compress.finish();
    return gz.toOwnedSlice();
}

/// One `sha256sum` line: lower-case hex, two spaces, the name.
pub fn sumLine(out: *std.Io.Writer, name: []const u8, data: []const u8) !void {
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(data, &digest, .{});
    try out.print("{x}  {s}\n", .{ &digest, name });
}

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 4 or !std.mem.eql(u8, args[2], "--mtime")) return usage();
    const out_path = args[1];
    const mtime = std.fmt.parseInt(u64, args[3], 10) catch return usage();
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, out_path);
    var out_dir = try cwd.openDir(io, out_path, .{});
    defer out_dir.close(io);

    var sums: std.Io.Writer.Allocating = .init(gpa);
    defer sums.deinit();
    var i: usize = 4;
    while (i < args.len) {
        if (!std.mem.eql(u8, args[i], "--archive") or i + 1 >= args.len) return usage();
        const name = args[i + 1];
        i += 2;
        var entries: std.ArrayList(Entry) = .empty;
        while (i < args.len and !std.mem.eql(u8, args[i], "--archive")) : (i += 1) {
            const executable = std.mem.eql(u8, args[i], "-x");
            if (executable) {
                i += 1;
                if (i == args.len) return usage();
            }
            const eq = std.mem.indexOfScalar(u8, args[i], '=') orelse return usage();
            const path = args[i][eq + 1 ..];
            const data = try cwd.readFileAlloc(io, path, arena, .limited64(256 << 20));
            try entries.append(arena, .{ .name = args[i][0..eq], .data = data, .executable = executable });
        }
        const bytes = try archive(gpa, name, mtime, entries.items);
        defer gpa.free(bytes);
        const file_name = try std.fmt.allocPrint(arena, "{s}.tar.gz", .{name});
        try out_dir.writeFile(io, .{ .sub_path = file_name, .data = bytes });
        try sumLine(&sums.writer, file_name, bytes);
    }
    try out_dir.writeFile(io, .{ .sub_path = "SHA256SUMS", .data = sums.written() });
    return 0;
}

fn usage() u8 {
    std.log.err("usage: release OUTDIR --mtime SECONDS (--archive NAME ([-x] FILE=PATH)...)...", .{});
    return 2;
}

fn unpack(gpa: std.mem.Allocator, gz: []const u8) ![]u8 {
    var in: std.Io.Reader = .fixed(gz);
    const window = try gpa.alloc(u8, std.compress.flate.max_window_len);
    defer gpa.free(window);
    var decompress: std.compress.flate.Decompress = .init(&in, .gzip, window);
    var out: std.Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    _ = try decompress.reader.streamRemaining(&out.writer);
    return out.toOwnedSlice();
}

test "the same files give the same archive, which unpacks to them with their modes" {
    const gpa = std.testing.allocator;
    const entries = [_]Entry{
        .{ .name = "bayerz", .data = "\x7fELF program", .executable = true },
        .{ .name = "LICENSE", .data = "license text\n", .executable = false },
    };
    const a = try archive(gpa, "bayerz-1.2.3-linux-x86_64-v3", 1700000000, &entries);
    defer gpa.free(a);
    const b = try archive(gpa, "bayerz-1.2.3-linux-x86_64-v3", 1700000000, &entries);
    defer gpa.free(b);
    try std.testing.expectEqualSlices(u8, a, b);

    const tar = try unpack(gpa, a);
    defer gpa.free(tar);
    var in: std.Io.Reader = .fixed(tar);
    var name_buf: [std.fs.max_path_bytes]u8 = undefined;
    var link_buf: [std.fs.max_path_bytes]u8 = undefined;
    var it: std.tar.Iterator = .init(&in, .{ .file_name_buffer = &name_buf, .link_name_buffer = &link_buf });
    const dir = (try it.next()).?;
    try std.testing.expectEqualStrings("bayerz-1.2.3-linux-x86_64-v3", dir.name);
    try std.testing.expectEqual(.directory, dir.kind);
    for (entries) |e| {
        const f = (try it.next()).?;
        try std.testing.expectEqualStrings(e.name, f.name[dir.name.len + 1 ..]);
        try std.testing.expectEqual(@as(u32, if (e.executable) 0o755 else 0o644), f.mode);
        var content: [64]u8 = undefined;
        var w: std.Io.Writer = .fixed(&content);
        try it.streamRemaining(f, &w);
        try std.testing.expectEqualStrings(e.data, w.buffered());
    }
    try std.testing.expectEqual(null, try it.next());
}

test "a sum line is what sha256sum writes" {
    var buf: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try sumLine(&w, "a.tar.gz", "abc");
    try std.testing.expectEqualStrings("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  a.tar.gz\n", w.buffered());
}
