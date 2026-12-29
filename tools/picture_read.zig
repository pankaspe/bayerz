//! Reads finished pictures (JPEG, PNG, WebP, TIFF) with Bayerz's readers and says how long each
//! takes; with `--out FILE` writes the (last) picture as a PPM, to compare with another
//! decoder's. `--box N` reads it small, `--srgb` turns its colours into sRGB as the helper does.

const std = @import("std");
const raw = @import("bz_raw");
const picture = @import("bz_isolate").picture;

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var box: u32 = 0;
    var srgb = false;
    var out: ?[]const u8 = null;
    var failed = false;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--box") and i + 1 < args.len) {
            i += 1;
            box = try std.fmt.parseInt(u32, args[i], 10);
            continue;
        }
        if (std.mem.eql(u8, args[i], "--srgb")) {
            srgb = true;
            continue;
        }
        if (std.mem.eql(u8, args[i], "--out") and i + 1 < args.len) {
            i += 1;
            out = args[i];
            continue;
        }
        const bytes = try std.Io.Dir.cwd().readFileAlloc(io, args[i], gpa, .limited(1 << 30));
        defer gpa.free(bytes);
        const start = std.Io.Clock.awake.now(io);
        var p = read(gpa, bytes, box, srgb) catch |err| {
            std.debug.print("{s}: {t}\n", .{ args[i], err });
            failed = true;
            continue;
        };
        defer p.deinit(gpa);
        const took = start.durationTo(std.Io.Clock.awake.now(io)).toNanoseconds();
        std.debug.print("{s}: {d} x {d}, {d:.1} ms\n", .{ args[i], p.width, p.height, @as(f64, @floatFromInt(took)) / 1e6 });
        if (out) |path| {
            const f = try std.Io.Dir.cwd().createFile(io, path, .{});
            defer f.close(io);
            var buf: [1 << 16]u8 = undefined;
            var w = f.writer(io, &buf);
            try w.interface.print("P6\n{d} {d}\n{d}\n", .{ p.width, p.height, @as(u32, if (p.samples == .words) 65535 else 255) });
            switch (p.samples) {
                .bytes => |b| try w.interface.writeAll(b),
                .words => |s| for (s) |v| try w.interface.writeInt(u16, v, .big),
            }
            try w.interface.flush();
        }
    }
    return @intFromBool(failed);
}

fn read(gpa: std.mem.Allocator, bytes: []const u8, box: u32, srgb: bool) !raw.shrink.Picture {
    const kind = picture.Kind.of(bytes) orelse return error.Unsupported;
    if (srgb) {
        const p = try picture.read(gpa, bytes, box);
        return .{ .width = p.width, .height = p.height, .full_width = p.full_width, .full_height = p.full_height, .samples = .{ .bytes = p.pixels } };
    }
    return switch (kind) {
        .jpeg => blk: {
            const info = try raw.jpeg.info(bytes);
            const p = try raw.jpeg.decode(gpa, bytes, if (box == 0) .full else .covering(info.width, info.height, box));
            break :blk .{ .width = p.width, .height = p.height, .full_width = info.width, .full_height = info.height, .samples = .{ .bytes = p.pixels } };
        },
        .png => raw.png.decode(gpa, bytes, box),
        .webp => raw.webp.decode(gpa, bytes, box),
        .tiff => raw.tiff_picture.decode(gpa, bytes, box),
    };
}
