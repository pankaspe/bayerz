//! Decode benchmark: how long Bayerz takes to turn a RAW file already in memory into its
//! 16-bit sensor samples (metadata read + decode), the same thing the comparison harnesses
//! time for LibRaw, rawspeed and rawler.
//!
//! Usage: decode-bench [--runs N] FILE...
//! Per file: two runs to warm up, then N timed runs (15 by default); prints
//! "name width height median_ms fastest_ms fnv1a64" with the fingerprint of the samples.

const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());

    var out_buf: [4096]u8 = undefined;
    var out_file: std.Io.File.Writer = .init(.stdout(), io, &out_buf);
    const out = &out_file.interface;
    defer out.flush() catch {};

    var debug_allocator: std.heap.DebugAllocator(.{}) = .init;
    defer _ = debug_allocator.deinit();
    const gpa = debug_allocator.allocator();

    var runs: usize = 15;
    var a: usize = 1;
    if (a + 1 < args.len and std.mem.eql(u8, args[a], "--runs")) {
        runs = std.fmt.parseInt(usize, args[a + 1], 10) catch return usage(out);
        if (runs == 0 or runs > 1000) return usage(out);
        a += 2;
    }
    if (a >= args.len) return usage(out);

    const times = try init.arena.allocator().alloc(u64, runs);
    for (args[a..]) |path| {
        const bytes = try std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited64(core.limits.max_file_size));
        defer gpa.free(bytes);

        var width: u32 = 0;
        var height: u32 = 0;
        var fingerprint: u64 = 0;
        for (0..runs + 2) |i| {
            const t0 = std.Io.Timestamp.now(io, .awake);
            var image = raw.loader.load(gpa, io, .init(bytes), null) catch |err| {
                try out.print("{s} FAIL {t}\n", .{ std.Io.Dir.path.basename(path), err });
                break;
            };
            const ns: u64 = @intCast(t0.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds);
            if (i == 0) {
                width = image.width;
                height = image.height;
                fingerprint = image.fingerprint();
            }
            image.deinit(gpa);
            if (i >= 2) times[i - 2] = ns;
        } else {
            std.mem.sort(u64, times, {}, std.sort.asc(u64));
            try out.print("{s} {d} {d} {d:.2} {d:.2} {x:0>16}\n", .{
                std.Io.Dir.path.basename(path),
                width,
                height,
                ms(times[runs / 2]),
                ms(times[0]),
                fingerprint,
            });
        }
        try out.flush();
    }
    return 0;
}

fn ms(ns: u64) f64 {
    return @as(f64, @floatFromInt(ns)) / 1e6;
}

fn usage(out: *std.Io.Writer) !u8 {
    try out.writeAll("usage: decode-bench [--runs N] FILE...\n");
    return 2;
}
