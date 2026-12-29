//! Measures the encoders on a real picture: reads a binary PGM/PPM (8 or 16 bits), writes it
//! with each encoder to OUTDIR, and prints the size and the median time of several runs.
//! The files are there to be opened with other tools.
//!
//! Usage: encode-eval IN.ppm OUTDIR [--reps N] [--only png,tiff,jpeg,webp,webp-lossy] [--threads N] [--quality Q]

const std = @import("std");
const core = @import("bz_core");
const codec = @import("bz_codec");

const Raster = codec.Raster;

/// Threads for the encoders; null for one per CPU.
var threads: ?usize = null;
var quality: u8 = 90;

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var buf: [4096]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buf);
    const out = &stdout.interface;
    defer out.flush() catch {};
    if (args.len < 3) {
        try out.writeAll("Usage: encode-eval IN.ppm OUTDIR [--reps N] [--only png,tiff,jpeg,webp,webp-lossy] [--threads N] [--quality Q]\n");
        return 2;
    }
    var reps: usize = 5;
    var only: []const u8 = "png,tiff,jpeg,webp";
    threads = null;
    var k: usize = 3;
    while (k + 1 < args.len) : (k += 2) {
        if (std.mem.eql(u8, args[k], "--reps")) reps = try std.fmt.parseInt(usize, args[k + 1], 10);
        if (std.mem.eql(u8, args[k], "--only")) only = args[k + 1];
        if (std.mem.eql(u8, args[k], "--quality")) quality = try std.fmt.parseInt(u8, args[k + 1], 10);
        if (std.mem.eql(u8, args[k], "--threads")) threads = try std.fmt.parseInt(usize, args[k + 1], 10);
    }

    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, args[1], gpa, .limited64(core.limits.max_file_size));
    defer gpa.free(bytes);
    var pic = try readPnm(gpa, bytes);
    defer pic.deinit(gpa);
    const raster = pic.raster();
    try out.print("{s}: {d} x {d}, {d} channels, {d} bits\n", .{ std.fs.path.basename(args[1]), raster.width, raster.height, raster.channels.count(), @backingInt(raster.depth()) });

    const dir = try std.Io.Dir.cwd().createDirPathOpen(io, args[2], .{});
    var names = std.mem.tokenizeScalar(u8, only, ',');
    while (names.next()) |name| {
        inline for (.{
            .{ "png", "png", Cases.png },
            .{ "png-fast", "png", Cases.pngFast },
            .{ "png-best", "png", Cases.pngBest },
            .{ "png-store", "png", Cases.pngStore },
            .{ "jpeg", "jpg", Cases.jpeg },
            .{ "jpeg-std", "jpg", Cases.jpegStandard },
            .{ "jpeg-420", "jpg", Cases.jpeg420 },
            .{ "webp", "webp", Cases.webp },
            .{ "webp-lossy", "webp", Cases.webpLossy },
            .{ "tiff", "tif", Cases.tiff },
            .{ "tiff-raw", "tif", Cases.tiffRaw },
        }) |entry| {
            if (std.mem.eql(u8, name, entry[0])) {
                try run(gpa, io, out, dir, entry[0], "out-" ++ entry[0] ++ "." ++ entry[1], raster, reps, entry[2]);
            }
        }
    }
    return 0;
}

const Cases = struct {
    fn png(gpa: std.mem.Allocator, io: std.Io, w: *std.Io.Writer, r: Raster) anyerror!void {
        try codec.png.encode(gpa, io, w, r, .{ .color = .srgb, .threads = threads });
    }
    fn pngFast(gpa: std.mem.Allocator, io: std.Io, w: *std.Io.Writer, r: Raster) anyerror!void {
        try codec.png.encode(gpa, io, w, r, .{ .level = .fast, .color = .srgb, .threads = threads });
    }
    fn pngStore(gpa: std.mem.Allocator, io: std.Io, w: *std.Io.Writer, r: Raster) anyerror!void {
        try codec.png.encode(gpa, io, w, r, .{ .level = .store, .color = .srgb, .threads = threads });
    }
    fn jpeg(gpa: std.mem.Allocator, io: std.Io, w: *std.Io.Writer, r: Raster) anyerror!void {
        try codec.jpeg.encode(gpa, io, w, r, .{ .quality = quality, .threads = threads });
    }
    fn jpegStandard(gpa: std.mem.Allocator, io: std.Io, w: *std.Io.Writer, r: Raster) anyerror!void {
        try codec.jpeg.encode(gpa, io, w, r, .{ .quality = quality, .optimize = false, .threads = threads });
    }
    fn jpeg420(gpa: std.mem.Allocator, io: std.Io, w: *std.Io.Writer, r: Raster) anyerror!void {
        try codec.jpeg.encode(gpa, io, w, r, .{ .quality = quality, .subsampling = .@"4:2:0", .threads = threads });
    }
    fn webp(gpa: std.mem.Allocator, io: std.Io, w: *std.Io.Writer, r: Raster) anyerror!void {
        try codec.webp.encode(gpa, io, w, r, .{ .threads = threads });
    }
    fn webpLossy(gpa: std.mem.Allocator, io: std.Io, w: *std.Io.Writer, r: Raster) anyerror!void {
        try codec.webp.encode(gpa, io, w, r, .{ .quality = quality, .threads = threads });
    }
    fn tiff(gpa: std.mem.Allocator, io: std.Io, w: *std.Io.Writer, r: Raster) anyerror!void {
        try codec.tiff.encode(gpa, io, w, r, .{ .threads = threads });
    }
    fn tiffRaw(gpa: std.mem.Allocator, io: std.Io, w: *std.Io.Writer, r: Raster) anyerror!void {
        try codec.tiff.encode(gpa, io, w, r, .{ .compression = .none, .threads = threads });
    }
    fn pngBest(gpa: std.mem.Allocator, io: std.Io, w: *std.Io.Writer, r: Raster) anyerror!void {
        try codec.png.encode(gpa, io, w, r, .{ .level = .best, .color = .srgb, .threads = threads });
    }
};

fn run(
    gpa: std.mem.Allocator,
    io: std.Io,
    out: *std.Io.Writer,
    dir: std.Io.Dir,
    label: []const u8,
    file: []const u8,
    raster: Raster,
    reps: usize,
    comptime encode: fn (std.mem.Allocator, std.Io, *std.Io.Writer, Raster) anyerror!void,
) !void {
    const times = try gpa.alloc(u64, reps);
    defer gpa.free(times);
    // Timed into a writer that drops the bytes: what is measured is the encoder.
    var size: usize = 0;
    for (times) |*t| {
        var sink: std.Io.Writer.Discarding = .init(&.{});
        const start = std.Io.Clock.awake.now(io);
        try encode(gpa, io, &sink.writer, raster);
        t.* = @intCast(start.durationTo(std.Io.Clock.awake.now(io)).toNanoseconds());
        size = @intCast(sink.fullCount());
    }
    {
        var sink: std.Io.Writer.Allocating = .init(gpa);
        defer sink.deinit();
        try encode(gpa, io, &sink.writer, raster);
        try dir.writeFile(io, .{ .sub_path = file, .data = sink.written() });
    }
    std.mem.sort(u64, times, {}, std.sort.asc(u64));
    const raw_bytes = raster.rowBytes() * raster.height;
    try out.print("{s:<10} {d:>12} bytes ({d:.1} %)  median {d:>8.1} ms  best {d:.1} ms\n", .{
        label,
        size,
        @as(f64, @floatFromInt(size)) * 100 / @as(f64, @floatFromInt(raw_bytes)),
        @as(f64, @floatFromInt(times[reps / 2])) / 1e6,
        @as(f64, @floatFromInt(times[0])) / 1e6,
    });
}

/// Reads a binary PGM (P5) or PPM (P6).
fn readPnm(gpa: std.mem.Allocator, bytes: []const u8) !Raster.Owned {
    var pos: usize = 2;
    if (bytes.len < 2 or bytes[0] != 'P') return error.NotPnm;
    const channels: Raster.Channels = switch (bytes[1]) {
        '5' => .grey,
        '6' => .rgb,
        else => return error.NotPnm,
    };
    var values: [3]u32 = undefined;
    for (&values) |*v| {
        while (true) {
            while (std.ascii.isWhitespace(bytes[pos])) pos += 1;
            if (bytes[pos] != '#') break;
            while (bytes[pos] != '\n') pos += 1;
        }
        const begin = pos;
        while (std.ascii.isDigit(bytes[pos])) pos += 1;
        v.* = try std.fmt.parseInt(u32, bytes[begin..pos], 10);
    }
    pos += 1; // the single whitespace after maxval
    const width = values[0];
    const height = values[1];
    const count = @as(usize, width) * height * channels.count();
    if (values[2] < 256) {
        const samples = try gpa.alloc(u8, count);
        @memcpy(samples, bytes[pos..][0..count]);
        return .{ .width = width, .height = height, .channels = channels, .samples = .{ .@"8" = samples } };
    }
    const samples = try gpa.alloc(u16, count);
    for (samples, 0..) |*s, i| s.* = std.mem.readInt(u16, bytes[pos + i * 2 ..][0..2], .big);
    return .{ .width = width, .height = height, .channels = channels, .samples = .{ .@"16" = samples } };
}
