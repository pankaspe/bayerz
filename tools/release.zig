//! Packs the release: one `.tar.gz` per platform, each holding one folder named like the
//! archive, and `SHA256SUMS` over them in `sha256sum` format. The same inputs give the same
//! bytes: fixed time, owner and modes, files in the order given.
//!
//! Usage: release OUTDIR --mtime SECONDS (--file NAME=PATH)... (--archive NAME ([-x] FILE=PATH)...)...
//! `--file` publishes a file as it is, listed in `SHA256SUMS` too; `-x` marks the next file
//! executable (mode 755, else 644).
//! Or: release --strip PROGRAM OUT, the program without its symbols: what is loaded is the same
//! byte for byte, so that a crash of the one shipped is read with the symbols of the one kept.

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

/// The 64-bit little-endian ELF `file` (one just built here) without the sections that are not
/// loaded: symbols and debug information, which the linker writes after all the others. The
/// loaded ones keep their bytes, places and headers.
pub fn strip(gpa: std.mem.Allocator, file: []const u8) ![]u8 {
    if (file.len < 64 or !std.mem.eql(u8, file[0..6], "\x7fELF\x02\x01")) return error.NotElf;
    const table = std.math.cast(usize, std.mem.readInt(u64, file[0x28..0x30], .little)) orelse return error.NotElf;
    const count: usize = std.mem.readInt(u16, file[0x3c..0x3e], .little);
    const names_at: usize = std.mem.readInt(u16, file[0x3e..0x40], .little);
    if (names_at >= count or table > file.len or (file.len - table) / 64 < count) return error.NotElf;
    const headers = file[table..][0 .. count * 64];

    var kept: usize = 1;
    var end: usize = 64;
    while (kept < count) : (kept += 1) {
        const h = headers[kept * 64 ..][0..64];
        if (!loaded(h)) break;
        // `.bss` takes no room in the file.
        const size = if (std.mem.readInt(u32, h[4..8], .little) == 8) 0 else std.mem.readInt(u64, h[0x20..0x28], .little);
        const offset = std.mem.readInt(u64, h[0x18..0x20], .little);
        if (offset > file.len or size > file.len - offset) return error.NotElf;
        if (size > 0) end = @max(end, @as(usize, @intCast(offset + size)));
    }
    // Were a loaded section after one that is not, cutting there would lose it.
    for (kept..count) |i| {
        const h = headers[i * 64 ..][0..64];
        if (loaded(h) or std.mem.readInt(u64, h[0x18..0x20], .little) < end) return error.UnexpectedOrder;
    }

    const names = headers[names_at * 64 ..][0..64];
    const names_from = std.mem.readInt(u64, names[0x18..0x20], .little);
    const names_size = std.mem.readInt(u64, names[0x20..0x28], .little);
    if (names_from > file.len or names_size > file.len - names_from) return error.NotElf;
    const at = std.mem.alignForward(usize, end + @as(usize, @intCast(names_size)), 8);
    const out = try gpa.alloc(u8, at + (kept + 1) * 64);
    @memset(out, 0);
    @memcpy(out[0..end], file[0..end]);
    @memcpy(out[end..][0..@intCast(names_size)], file[@intCast(names_from)..][0..@intCast(names_size)]);
    @memcpy(out[at..][0 .. kept * 64], headers[0 .. kept * 64]);
    const last = out[at + kept * 64 ..][0..64];
    last.* = names.*;
    std.mem.writeInt(u64, last[0x18..0x20], end, .little);
    std.mem.writeInt(u64, out[0x28..0x30], at, .little);
    std.mem.writeInt(u16, out[0x3c..0x3e], @intCast(kept + 1), .little);
    std.mem.writeInt(u16, out[0x3e..0x40], @intCast(kept), .little);
    return out;
}

fn loaded(h: *const [64]u8) bool {
    return std.mem.readInt(u64, h[8..16], .little) & 2 != 0;
}

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len == 4 and std.mem.eql(u8, args[1], "--strip")) {
        const dir = std.Io.Dir.cwd();
        const program = try dir.readFileAlloc(io, args[2], arena, .limited64(256 << 20));
        try dir.writeFile(io, .{ .sub_path = args[3], .data = try strip(arena, program), .flags = .{ .permissions = .executable_file } });
        return 0;
    }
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
    while (i + 1 < args.len and std.mem.eql(u8, args[i], "--file")) : (i += 2) {
        const eq = std.mem.indexOfScalar(u8, args[i + 1], '=') orelse return usage();
        const name = args[i + 1][0..eq];
        const data = try cwd.readFileAlloc(io, args[i + 1][eq + 1 ..], arena, .limited64(256 << 20));
        try out_dir.writeFile(io, .{ .sub_path = name, .data = data });
        try sumLine(&sums.writer, name, data);
    }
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
    std.log.err("usage: release OUTDIR --mtime SECONDS (--file NAME=PATH)... (--archive NAME ([-x] FILE=PATH)...)...", .{});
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

/// A small ELF whose sections are `sections`, their names a byte each.
fn elfOf(gpa: std.mem.Allocator, sections: []const struct { bytes: []const u8, loaded: bool }) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendNTimes(gpa, 0, 64);
    out.items[0..6].* = "\x7fELF\x02\x01".*;
    var table: std.ArrayList(u8) = .empty;
    defer table.deinit(gpa);
    try table.appendNTimes(gpa, 0, 64);
    for (sections) |x| {
        var h: [64]u8 = @splat(0);
        std.mem.writeInt(u64, h[8..16], if (x.loaded) 2 else 0, .little);
        std.mem.writeInt(u64, h[0x18..0x20], out.items.len, .little);
        std.mem.writeInt(u64, h[0x20..0x28], x.bytes.len, .little);
        try out.appendSlice(gpa, x.bytes);
        try table.appendSlice(gpa, &h);
    }
    std.mem.writeInt(u64, out.items[0x28..0x30], out.items.len, .little);
    std.mem.writeInt(u16, out.items[0x3c..0x3e], @intCast(sections.len + 1), .little);
    std.mem.writeInt(u16, out.items[0x3e..0x40], @intCast(sections.len), .little);
    try out.appendSlice(gpa, table.items);
    return out.toOwnedSlice(gpa);
}

test "stripped: what is loaded the same, symbols gone, names kept" {
    const gpa = std.testing.allocator;
    const file = try elfOf(gpa, &.{ .{ .bytes = "code", .loaded = true }, .{ .bytes = "tables", .loaded = true }, .{ .bytes = "secret paths", .loaded = false }, .{ .bytes = "names", .loaded = false } });
    defer gpa.free(file);
    const out = try strip(gpa, file);
    defer gpa.free(out);
    try std.testing.expectEqualStrings("codetablesnames", out[64..][0..15]);
    try std.testing.expect(std.mem.indexOf(u8, out, "secret") == null);
    try std.testing.expectEqual(@as(u16, 4), std.mem.readInt(u16, out[0x3c..0x3e], .little));
    try std.testing.expectEqual(@as(u16, 3), std.mem.readInt(u16, out[0x3e..0x40], .little));
    // Again: nothing more to take away.
    const again = try strip(gpa, out);
    defer gpa.free(again);
    try std.testing.expectEqualSlices(u8, out, again);

    const mixed = try elfOf(gpa, &.{ .{ .bytes = "a", .loaded = true }, .{ .bytes = "b", .loaded = false }, .{ .bytes = "c", .loaded = true }, .{ .bytes = "n", .loaded = false } });
    defer gpa.free(mixed);
    try std.testing.expectError(error.UnexpectedOrder, strip(gpa, mixed));
    try std.testing.expectError(error.NotElf, strip(gpa, "not a program"));
    try std.testing.expectError(error.NotElf, strip(gpa, file[0..100]));
}
