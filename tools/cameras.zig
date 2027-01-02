//! The wiki's page of supported cameras, made from what real files gave, never by hand.
//!
//! Usage: cameras survey [--per-camera N] [--part I/N] [--reference FILE] DIR...
//!        cameras page
//! `survey` reads up to N (3) files of every camera under the folders and prints
//! `tools/cameras_tested.zon`: per camera, how many were read, how many samples came out
//! identical to the reference decoder's (FILE, lines "path width height fnv1a64 …" as
//! `tools/references/libraw_fingerprint.c` prints), and where its colours come from. The files
//! taken are listed on stderr. `page` prints `wiki/file-formats/supported-cameras.md`.
//! Exit code: 0 done, 1 a file could not be read back, 2 usage error.

const std = @import("std");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

/// What the sample files of one camera, in one format, gave.
pub const Tested = struct {
    make: []const u8,
    model: []const u8,
    /// The files' extension, in capitals.
    format: []const u8,
    /// Files tried.
    files: u32 = 0,
    /// Those read.
    read: u32 = 0,
    /// Those developed.
    developed: u32 = 0,
    /// Those whose samples are the reference decoder's.
    identical: u32 = 0,
    /// Small raws: pixels, already balanced, which decoders scale and share out each in its own
    /// way. Tried by developing them; not compared here.
    small: u32 = 0,
    /// Where the colours come from.
    colour: raw.SensorImage.Color.Source = .none,
};

pub const Status = enum {
    verified,
    /// As verified, for those of its files that are read; it writes others that are not.
    some,
    opens,
    no,

    pub fn of(t: Tested) Status {
        if (t.read == 0 or t.developed < t.read) return .no;
        if (t.identical + t.small < t.read or t.identical == 0) return .opens;
        return if (t.read == t.files) .verified else .some;
    }

    fn words(s: Status, t: Tested) []const u8 {
        return switch (s) {
            .verified => "Verified",
            .some => if (std.ascii.startsWithIgnoreCase(t.make, "NIKON"))
                "Verified, except High Efficiency files"
            else if (std.ascii.startsWithIgnoreCase(t.make, "SONY"))
                "Verified, except its new compressed files"
            else
                "Verified, but not every kind of its files opens",
            .opens => "Opens, not verified",
            .no => "Not supported",
        };
    }
};

const tested: []const Tested = @import("cameras_tested.zon");

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var buf: [4096]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buf);
    const out = &stdout.interface;
    defer out.flush() catch {};
    if (args.len == 2 and std.mem.eql(u8, args[1], "page")) {
        try page(init.arena.allocator(), out, tested);
        return 0;
    }
    if (args.len < 3 or !std.mem.eql(u8, args[1], "survey")) return usage(out);
    var s: Survey = .{ .gpa = gpa, .arena = init.arena.allocator(), .io = io };
    defer s.found.deinit(gpa);
    var folders: std.ArrayList([]const u8) = .empty;
    var a: usize = 2;
    while (a < args.len) : (a += 1) {
        if (std.mem.eql(u8, args[a], "--per-camera") and a + 1 < args.len) {
            a += 1;
            s.most = std.fmt.parseInt(u32, args[a], 10) catch return usage(out);
        } else if (std.mem.eql(u8, args[a], "--part") and a + 1 < args.len) {
            a += 1;
            const cut = std.mem.cutScalar(u8, args[a], '/') orelse return usage(out);
            s.part = std.fmt.parseInt(u32, cut[0], 10) catch return usage(out);
            s.parts = std.fmt.parseInt(u32, cut[1], 10) catch return usage(out);
            if (s.part >= s.parts) return usage(out);
        } else if (std.mem.eql(u8, args[a], "--reference") and a + 1 < args.len) {
            a += 1;
            s.reference = try std.Io.Dir.cwd().readFileAlloc(io, args[a], s.arena, .limited(16 << 20));
        } else try folders.append(s.arena, args[a]);
    }
    for (folders.items) |f| try s.walk(f);
    std.mem.sort(Tested, s.found.items, {}, before);
    try out.writeAll("// What sample files gave, by `zig build cameras -- survey`: not written by hand.\n.{\n");
    for (s.found.items) |t| {
        try out.print("    .{{ .make = \"{f}\", .model = \"{f}\", .format = \"{f}\", .files = {d}, .read = {d}, .developed = {d}, .identical = {d},", .{
            zon(t.make), zon(t.model), zon(t.format), t.files, t.read, t.developed, t.identical,
        });
        if (t.small != 0) try out.print(" .small = {d},", .{t.small});
        try out.print(" .colour = .{t} }},\n", .{t.colour});
    }
    try out.writeAll("}\n");
    return if (s.failed) 1 else 0;
}

fn zon(s: []const u8) std.fmt.Alt([]const u8, std.zig.stringEscape) {
    return .{ .data = s };
}

fn usage(out: *Writer) !u8 {
    try out.writeAll("Usage: cameras survey [--per-camera N] [--part I/N] [--reference FILE] DIR...\n       cameras page\n");
    return 2;
}

const Survey = struct {
    gpa: Allocator,
    arena: Allocator,
    io: std.Io,
    most: u32 = 3,
    /// Only the models that fall in this part of `parts`: parts run side by side.
    part: u32 = 0,
    parts: u32 = 1,
    reference: []const u8 = "",
    found: std.ArrayList(Tested) = .empty,
    failed: bool = false,

    fn walk(s: *Survey, folder: []const u8) !void {
        var dir = try std.Io.Dir.cwd().openDir(s.io, folder, .{ .iterate = true });
        defer dir.close(s.io);
        var walker = try dir.walk(s.gpa);
        defer walker.deinit();
        var paths: std.ArrayList([]const u8) = .empty;
        while (try walker.next(s.io)) |e| {
            if (e.kind == .file and raw.hasRawExtension(e.basename)) try paths.append(s.arena, try s.arena.dupe(u8, e.path));
        }
        std.mem.sort([]const u8, paths.items, {}, struct {
            fn less(_: void, x: []const u8, y: []const u8) bool {
                return std.mem.order(u8, x, y) == .lt;
            }
        }.less);
        for (paths.items) |p| s.file(dir, folder, p) catch |err| {
            if (err == error.OutOfMemory) return err;
            s.failed = true;
            std.debug.print("{s}/{s}: {t}\n", .{ folder, p, err });
        };
    }

    fn file(s: *Survey, dir: std.Io.Dir, folder: []const u8, path: []const u8) !void {
        const handle = try dir.openFile(s.io, path, .{});
        defer handle.close(s.io);
        var paged: raw.PagedFile = try .init(s.gpa, s.io, handle);
        defer paged.deinit(s.gpa);
        const src = paged.source();
        var make: ?[]const u8 = null;
        var model: ?[]const u8 = null;
        if (raw.identify.identify(src)) |i| {
            make = i.make;
            model = i.model;
        } else if (raw.Metadata.read(src, null)) |m| {
            make = m.exif.make;
            model = m.exif.model;
        } else |_| {}
        const format = try std.ascii.allocUpperString(s.arena, std.fs.path.extension(path)[1..]);
        const name = trimmed(model) orelse return;
        if (std.hash.Wyhash.hash(0, name) % s.parts != s.part) return;
        const t = try s.of(trimmed(make) orelse "", name, format);
        if (t.files == s.most) return;
        t.files += 1;
        std.debug.print("{s}/{s}\n", .{ folder, path });
        var image = raw.load(s.gpa, s.io, src, null) catch |err| {
            if (err == error.OutOfMemory) return err;
            if (paged.read_failed) return error.ReadFailed;
            return;
        };
        defer image.deinit(s.gpa);
        t.read += 1;
        t.colour = image.color.source;
        // Small: every check a develop makes is made all the same.
        const view: kernels.develop.View = .{ .width = image.crop.width / 8, .height = image.crop.height / 8 };
        if (kernels.develop.developView(s.gpa, s.io, image, view, .{})) |made| {
            var picture = made;
            picture.deinit(s.gpa);
            t.developed += 1;
        } else |err| {
            if (err == error.OutOfMemory) return err;
            std.debug.print("{s}/{s}: not developed ({t})\n", .{ folder, path, err });
        }
        if (image.channels == 3) if (raw.Metadata.read(src, null)) |m| {
            if (raw.canon.isCr2(m) or raw.sony.isArw(m) or raw.nikon.isNef(m)) {
                t.small += 1;
                return;
            }
        } else |_| {};
        const full = try std.fs.path.join(s.arena, &.{ folder, path });
        if (s.agrees(full, image.width, image.height, try s.plain(src, image))) t.identical += 1;
    }

    /// The fingerprint of the samples as the decoder alone gives them: an RW2's dead sites are
    /// filled afterwards, a DNG's corrections made, and LibRaw leaves at zero the last rows of some Sony and Nikon bodies.
    fn plain(s: *Survey, src: raw.ByteSource, image: raw.SensorImage) !u64 {
        const m = try raw.Metadata.read(src, null);
        if (raw.sony.isArw(m)) {
            const model = m.exif.model orelse "";
            const left: u32 = if (std.mem.startsWith(u8, model, "DSLR-A100")) 1 else if (std.mem.startsWith(u8, model, "DSLR-A350")) 4 else 0;
            @memset(image.pixels[(image.height - left) * image.width ..], 0);
            return image.fingerprint();
        }
        // LibRaw starts this one two samples late; Adobe's converter does not.
        if (raw.canon.isCr2(m) and std.mem.eql(u8, m.exif.model orelse "", "Canon EOS-1D Mark III")) {
            std.mem.copyForwards(u16, image.pixels[0 .. image.pixels.len - 2], image.pixels[2..]);
            @memset(image.pixels[image.pixels.len - 2 ..], 0);
        }
        if (raw.nikon.isNef(m)) {
            const model = m.exif.model orelse "";
            // LibRaw leaves these at zero.
            const left: u32 = if (std.mem.startsWith(u8, model, "NIKON 1 ") and !std.mem.startsWith(u8, model, "NIKON 1 V1")) 2 else for ([_][]const u8{ "NIKON D3000", "NIKON D40X", "NIKON D60", "NIKON D80" }) |k| {
                if (std.mem.eql(u8, std.mem.trimEnd(u8, model, " "), k)) break 3;
            } else 0;
            @memset(image.pixels[(image.height - left) * image.width ..], 0);
            // Twelve bits in the high ones: LibRaw does not bring these two down.
            if (std.mem.startsWith(u8, model, "COOLPIX P77") or std.mem.startsWith(u8, model, "COOLPIX P78")) {
                const r = try raw.nikon.open(m, raw.nikon.note(m), null);
                const bytes = try r.src.slice(r.offsets.get(0), image.pixels.len * 2);
                for (image.pixels, 0..) |*v, k| v.* = std.mem.readInt(u16, bytes[k * 2 ..][0..2], .big);
            }
        }
        if (raw.samsung.isSrw(m)) {
            // As stored: `image` has its negative samples at zero.
            const bare = try raw.samsung.decode(s.gpa, s.gpa, s.io, try raw.samsung.open(m, null), null);
            defer s.gpa.free(bare.pixels);
            // LibRaw halves this one's; Adobe's converter does not.
            if (std.mem.eql(u8, m.exif.model orelse "", "EX2F")) for (bare.pixels) |*v| {
                v.* >>= 1;
            };
            return bare.fingerprint();
        }
        // LibRaw does not make the corrections a DNG asks for (bad pixels, gains).
        if (m.ifd0.find(raw.Tiff.tag.dng_version) != null) if (raw.dng.open(m.tiff, null)) |r| {
            if (r.opcodes[0] == null and r.opcodes[1] == null) return image.fingerprint();
            var bare = r;
            bare.opcodes = .{ null, null, null };
            const stored = try raw.dng.decode(s.gpa, s.io, bare, null);
            defer s.gpa.free(stored.pixels);
            return stored.fingerprint();
        } else |_| {};
        if (m.tiff.kind != .rw2) return image.fingerprint();
        const bare = try raw.rw2.decode(s.gpa, s.io, m, null);
        defer s.gpa.free(bare.pixels);
        return bare.fingerprint();
    }

    fn of(s: *Survey, make: []const u8, model: []const u8, format: []const u8) !*Tested {
        for (s.found.items) |*t| {
            if (std.mem.eql(u8, t.make, make) and std.mem.eql(u8, t.model, model) and std.mem.eql(u8, t.format, format)) return t;
        }
        try s.found.append(s.gpa, .{ .make = try s.arena.dupe(u8, make), .model = try s.arena.dupe(u8, model), .format = format });
        return &s.found.items[s.found.items.len - 1];
    }

    /// Whether the reference has `path` with these samples.
    fn agrees(s: *const Survey, path: []const u8, width: u32, height: u32, fingerprint: u64) bool {
        var buf: [64]u8 = undefined;
        const want = std.fmt.bufPrint(&buf, " {d} {d} {x:0>16}", .{ width, height, fingerprint }) catch return false;
        var lines = std.mem.splitScalar(u8, s.reference, '\n');
        while (lines.next()) |l| {
            if (std.mem.startsWith(u8, l, path) and std.mem.startsWith(u8, l[path.len..], want)) return true;
        }
        return false;
    }
};

fn trimmed(s: ?[]const u8) ?[]const u8 {
    const t = std.mem.trim(u8, s orelse return null, " ");
    return if (t.len > 0) t else null;
}

/// By maker as shown, then model, then format.
fn before(_: void, x: Tested, y: Tested) bool {
    const a = std.ascii.orderIgnoreCase(brandOf(x), brandOf(y));
    if (a != .eq) return a == .lt;
    const b = std.ascii.orderIgnoreCase(x.model, y.model);
    if (b != .eq) return b == .lt;
    return std.mem.order(u8, x.format, y.format) == .lt;
}

/// The maker as people call it, for the page's headings.
fn brandOf(t: Tested) []const u8 {
    if (std.ascii.startsWithIgnoreCase(t.model, "PENTAX")) return "Pentax"; // Ricoh's since 2011
    const make = t.make;
    const known = [_][2][]const u8{
        .{ "OM Digital", "OM System and Olympus" }, .{ "OLYMPUS", "OM System and Olympus" },
        .{ "FUJI", "Fujifilm" },                    .{ "NIKON", "Nikon" },
        .{ "SONY", "Sony" },                        .{ "LEICA", "Leica" },
        .{ "SAMSUNG", "Samsung" },                  .{ "PENTAX", "Pentax" },
        .{ "RICOH", "Ricoh" },
    };
    for (known) |k| if (std.ascii.startsWithIgnoreCase(make, k[0])) return k[1];
    return if (make.len > 0) make else "Other";
}

/// The page. Texts from files are checked to hold nothing Markdown would take for its own.
pub fn page(arena: Allocator, w: *Writer, list: []const Tested) !void {
    try w.writeAll(
        \\# Supported cameras
        \\
        \\The cameras we have tried Bayerz with, and the result for each one.
        \\
        \\<!-- Generated by `zig build cameras -- page` from tools/cameras_tested.zon and src/raw/cameras.zon: a test keeps it in step. -->
        \\
        \\- **Verified**: we read and developed every sample file, and each value is identical to the one LibRaw
        \\  reads. The small files (Canon's sRAW and mRAW, Sony's M and S, Nikon's small raw) hold finished pixels,
        \\  which each program scales in its own way, so we compared those with the full-size photo instead.
        \\- **Verified, except…**: as above, but the camera can also write a kind of RAW that Bayerz can't open: Nikon's
        \\  [High Efficiency](supported-files.md#nikon-high-efficiency), covered by patents, or Sony's new compressed files.
        \\  Set the camera to lossless compression, and its photos open.
        \\- **Opens, not verified**: photos open and develop, but we couldn't confirm that the values are identical
        \\  to those of another program.
        \\- **Not supported**: the photo doesn't open or can't be developed. Its tab tells you why, and lets you report the camera.
        \\
        \\If a camera is not in the list, we haven't tried it. Bayerz may be able to read an ORF, RW2, ARW, CR2, CR3, NEF, PEF,
        \\SRW or RAF from another model, but it can't develop it until it has the colours of that camera. A DNG contains its own
        \\colours, so most cameras that write a DNG work, with a Bayer, an X-Trans or a monochrome sensor, and so do the linear
        \\DNGs of phones and converters. The formats are described in [Supported files](supported-files.md).
        \\
    );
    const sorted = try arena.dupe(Tested, list);
    std.mem.sort(Tested, sorted, {}, before);
    var brand: []const u8 = "";
    for (sorted) |t| {
        if (!std.mem.eql(u8, brandOf(t), brand)) {
            brand = brandOf(t);
            try w.print("\n## {s}\n\n| Camera | File | Status |\n| --- | --- | --- |\n", .{try plainText(arena, brand)});
        }
        const s = Status.of(t);
        try w.print("| {s} | {s} | {s}", .{ try plainText(arena, t.model), try plainText(arena, t.format), s.words(t) });
        if (s == .no and t.read == t.files) try w.writeAll(if (t.colour == .none) ": colours not known" else ": read, but not developed");
        try w.writeAll(" |\n");
    }
    // Known colours, no file tried.
    var any = false;
    for (raw.CameraDb.cameras) |c| {
        const seen = for (list) |t| {
            if (std.ascii.eqlIgnoreCase(t.model, std.mem.trim(u8, c.model, " "))) break true;
        } else false;
        if (seen) continue;
        try w.writeAll(if (any) ", " else "\n## Colours known, no file tried\n\n");
        try w.writeAll(try plainText(arena, c.model));
        any = true;
    }
    if (any) try w.writeAll(".\n");
    try w.writeAll(
        \\
        \\## A camera is missing
        \\
        \\1. Give a RAW file to [raw.pixls.us](https://raw.pixls.us/), the collection that all the free RAW programs
        \\   use. Everything there is public under CC0, so anyone can use it for any purpose. Choose a photo with
        \\   nothing private in it. If that site doesn't answer, use [RawDB](https://rawdb.dnglab.org/upload): it checks
        \\   every photo before publishing it, and wants them well exposed, in daylight, without people or cars.
        \\2. Open the photo in Bayerz and press **Report on GitHub**, or open an
        \\   [issue](https://github.com/pankaspe/bayerz/issues/new) by hand with the camera's name.
        \\
    );
}

fn plainText(arena: Allocator, s: []const u8) ![]const u8 {
    for (s) |c| if (c < 0x20 or c >= 0x7f or std.mem.indexOfScalar(u8, "|<>[]`\\#", c) != null) return error.OddCameraName;
    // Pentax's *ist.
    return if (std.mem.startsWith(u8, s, "PENTAX *")) try std.fmt.allocPrint(arena, "PENTAX \\*{s}", .{s[8..]}) else s;
}

test "a camera's status" {
    const all: Tested = .{ .make = "A", .model = "B", .format = "ORF", .files = 2, .read = 2, .developed = 2, .identical = 2, .colour = .database };
    try std.testing.expectEqual(.verified, Status.of(all));
    var t = all;
    t.identical = 1;
    try std.testing.expectEqual(.opens, Status.of(t));
    t.developed = 1;
    try std.testing.expectEqual(.no, Status.of(t));
    // The other one is a small raw.
    t = all;
    t.identical = 1;
    t.small = 1;
    try std.testing.expectEqual(.verified, Status.of(t));
    t.identical = 0;
    t.small = 2;
    try std.testing.expectEqual(.opens, Status.of(t));
    // One of its two files is of a kind not read.
    t = all;
    t.read = 1;
    t.developed = 1;
    try std.testing.expectEqual(.opens, Status.of(.{ .make = "A", .model = "B", .format = "ORF", .files = 2, .read = 1, .developed = 1 }));
    t.identical = 1;
    try std.testing.expectEqual(.some, Status.of(t));
    t.read = 0;
    try std.testing.expectEqual(.no, Status.of(t));
}

test "the wiki's page is this one" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var out: Writer.Allocating = .init(arena.allocator());
    try page(arena.allocator(), &out.writer, tested);
    if (!std.mem.eql(u8, out.written(), @embedFile("cameras_md"))) {
        std.debug.print("wiki/file-formats/supported-cameras.md is not what `zig build cameras -- page` writes\n", .{});
        return error.TestExpectedEqual;
    }
}
