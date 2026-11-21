//! Corpus runner: walks a directory of real RAW files and runs Bayerz's reading code on each,
//! under a leak-checking allocator (design_doc/architecture.md §12, "Corpus" gate).
//!
//! Usage: corpus <dir> [--limit N]
//! Exit code: 0 all good, 1 a leak or an unexpected failure, 2 usage error.
//!
//! Until the decoders exist (roadmap 0.1.x) a file is only read; `checkFile` is where the
//! decoding is plugged in.

const std = @import("std");
const raw = @import("bz_raw");

const max_file_size = 1 << 30;

const Stats = struct {
    files: u32 = 0,
    failed: u32 = 0,
    bytes: u64 = 0,
};

/// What the corpus checks on one file. Grows with the roadmap.
fn checkFile(gpa: std.mem.Allocator, bytes: []const u8) !void {
    _ = gpa;
    if (bytes.len == 0) return error.EmptyFile;
}

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());

    var out_buf: [4096]u8 = undefined;
    var out_file: std.Io.File.Writer = .init(.stdout(), io, &out_buf);
    const out = &out_file.interface;
    defer out.flush() catch {};

    if (args.len != 2 and args.len != 4) return usage(out);
    var limit: u32 = std.math.maxInt(u32);
    if (args.len == 4) {
        if (!std.mem.eql(u8, args[2], "--limit")) return usage(out);
        limit = std.fmt.parseInt(u32, args[3], 10) catch return usage(out);
    }

    // The code under test always gets a leak-checking allocator, whatever the build mode.
    var debug_allocator: std.heap.DebugAllocator(.{}) = .init;
    const gpa = debug_allocator.allocator();

    var stats: [raw.file_extensions.len]Stats = @splat(.{});
    const start = std.Io.Timestamp.now(io, .awake);

    var dir = try std.Io.Dir.cwd().openDir(io, args[1], .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(init.gpa);
    defer walker.deinit();

    var seen: u32 = 0;
    var unreadable_dirs: u32 = 0;
    while (true) {
        // An unreadable directory is reported and skipped; the walk goes on with the rest.
        const next = walker.next(io) catch |err| {
            unreadable_dirs += 1;
            try out.print("FAIL walk  (a directory under {s}): {t}\n", .{ args[1], err });
            continue;
        };
        const entry = next orelse break;
        if (seen == limit) break;
        if (entry.kind != .file or !raw.hasRawExtension(entry.basename)) continue;
        seen += 1;

        const ext = std.Io.Dir.path.extension(entry.basename)[1..];
        const s = &stats[extensionIndex(ext)];
        s.files += 1;

        const bytes = entry.dir.readFileAlloc(io, entry.basename, gpa, .limited(max_file_size)) catch |err| {
            s.failed += 1;
            try out.print("FAIL read  {s}: {t}\n", .{ entry.path, err });
            continue;
        };
        defer gpa.free(bytes);
        s.bytes += bytes.len;

        checkFile(gpa, bytes) catch |err| {
            s.failed += 1;
            try out.print("FAIL check {s}: {t}\n", .{ entry.path, err });
        };
    }

    const elapsed_ns: u64 = @intCast(start.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds);
    var total: Stats = .{};
    try out.writeAll("\nformat  files  failed        MiB\n");
    for (raw.file_extensions, stats) |ext, s| {
        if (s.files == 0) continue;
        try out.print("{s:<6} {d:>6} {d:>7} {d:>10.1}\n", .{ ext, s.files, s.failed, mib(s.bytes) });
        total.files += s.files;
        total.failed += s.failed;
        total.bytes += s.bytes;
    }
    const seconds = @as(f64, @floatFromInt(elapsed_ns)) / std.time.ns_per_s;
    try out.print("total  {d:>6} {d:>7} {d:>10.1}   {d:.1} s, {d:.0} MiB/s\n", .{
        total.files, total.failed, mib(total.bytes), seconds, mib(total.bytes) / @max(seconds, 1e-9),
    });

    if (unreadable_dirs != 0) try out.print("unreadable directories: {d}\n", .{unreadable_dirs});
    const leaked = debug_allocator.deinit() == .leak;
    if (leaked) try out.writeAll("LEAK detected (details above)\n");
    const ok = !leaked and total.failed == 0 and unreadable_dirs == 0;
    try out.print("result: {s}\n", .{if (ok) "OK" else "FAIL"});
    return if (ok) 0 else 1;
}

fn extensionIndex(ext: []const u8) usize {
    for (raw.file_extensions, 0..) |known, i| {
        if (std.ascii.eqlIgnoreCase(ext, known)) return i;
    }
    unreachable; // callers filter with raw.hasRawExtension
}

fn mib(bytes: u64) f64 {
    return @as(f64, @floatFromInt(bytes)) / (1024 * 1024);
}

fn usage(out: *std.Io.Writer) !u8 {
    try out.writeAll("Usage: corpus <dir> [--limit N]\n");
    return 2;
}
