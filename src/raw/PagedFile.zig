//! A file read on demand. Its bytes live in a region of memory as large as the file, reserved
//! but untouched (it costs no RAM until written); the blocks covering a range are read into
//! it, with positional reads, the first time the range is asked for. So a parser that needs a
//! few kilobytes of a large file reads a few kilobytes, and slices of it stay valid for the
//! life of the `PagedFile`, as with a file read whole.
//!
//! Not a memory map of the file: a file truncated while mapped kills the process with SIGBUS;
//! here a short read is an error.
//!
//! Not thread-safe: load the ranges a parallel job needs before it starts (a slice of an
//! already loaded range only reads the block table).

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const ByteSource = @import("ByteSource.zig");
const PagedFile = @This();

io: std.Io,
file: std.Io.File,
/// The file's bytes; only the loaded blocks are meaningful.
region: []u8,
/// One bit per block: set once read.
loaded: std.DynamicBitSetUnmanaged,
/// Bytes read from the file so far.
bytes_read: u64 = 0,
/// Positional reads made so far.
reads: u32 = 0,
/// Whether a read failed (I/O error, or the file got shorter): the parser saw it as missing
/// bytes, the caller can tell it apart from damage.
read_failed: bool = false,

/// Bytes per block: what one read fetches at least.
pub const block_size = 64 * 1024;

pub const InitError = error{FileTooLarge} || std.Io.File.LengthError || Allocator.Error;

/// A `PagedFile` over `file`. The region the size of the file comes from `gpa`, which should
/// hand large allocations straight to the system (every `std.heap` allocator does), or the
/// whole file's worth of memory is touched. (open for reading; still owned by the caller, who closes it
/// after `deinit`). Nothing is read yet.
pub fn init(gpa: Allocator, io: std.Io, file: std.Io.File) InitError!PagedFile {
    return initSized(gpa, io, file, try file.length(io));
}

/// `init`, for a file whose length the caller found (`size`); reads past the real end fail.
pub fn initSized(gpa: Allocator, io: std.Io, file: std.Io.File, size: u64) (error{FileTooLarge} || Allocator.Error)!PagedFile {
    if (size > core.limits.max_file_size) return error.FileTooLarge;
    const n: usize = @intCast(size);
    // A large allocation: allocators map it from the system, untouched until it is read into.
    const region = try gpa.alloc(u8, n);
    errdefer gpa.free(region);
    const loaded: std.DynamicBitSetUnmanaged = try .initEmpty(gpa, std.math.divCeil(usize, n, block_size) catch unreachable);
    return .{ .io = io, .file = file, .region = region, .loaded = loaded };
}

/// Frees the region and the block table; the file stays open.
pub fn deinit(p: *PagedFile, gpa: Allocator) void {
    gpa.free(p.region);
    p.loaded.deinit(gpa);
    p.* = undefined;
}

/// A source over the whole file, reading through `p`.
pub fn source(p: *PagedFile) ByteSource {
    return .{ .bytes = p.region, .pager = p };
}

/// Reads the blocks covering `region[offset..][0..length]` that are not loaded yet, runs of
/// missing blocks in one read each. The range must lie within the file.
pub fn load(p: *PagedFile, offset: usize, length: usize) error{ReadFailed}!void {
    if (length == 0) return;
    const last = (offset + length - 1) / block_size;
    var b = offset / block_size;
    while (b <= last) {
        if (p.loaded.isSet(b)) {
            b += 1;
            continue;
        }
        var end = b + 1;
        while (end <= last and !p.loaded.isSet(end)) end += 1;
        const from = b * block_size;
        const to = @min(end * block_size, p.region.len);
        const got = p.file.readPositionalAll(p.io, p.region[from..to], from) catch 0;
        p.reads += 1;
        p.bytes_read += got;
        if (got != to - from) {
            p.read_failed = true;
            return error.ReadFailed;
        }
        p.loaded.setRangeValue(.{ .start = b, .end = end }, true);
        b = end;
    }
}

const testing = std.testing;

const Fixture = struct {
    tmp: testing.TmpDir,
    file: std.Io.File,
    paged: PagedFile,

    fn init(f: *Fixture, bytes: []const u8) !void {
        f.tmp = testing.tmpDir(.{});
        errdefer f.tmp.cleanup();
        try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "f", .data = bytes });
        f.file = try f.tmp.dir.openFile(testing.io, "f", .{});
        errdefer f.file.close(testing.io);
        f.paged = try .init(testing.allocator, testing.io, f.file);
    }

    fn deinit(f: *Fixture) void {
        f.paged.deinit(testing.allocator);
        f.file.close(testing.io);
        f.tmp.cleanup();
    }
};

fn pattern(gpa: Allocator, n: usize) ![]u8 {
    const b = try gpa.alloc(u8, n);
    for (b, 0..) |*x, k| x.* = @truncate(k *% 2654435761 >> 7);
    return b;
}

test "reads only the blocks asked for, each once, in runs" {
    const n = block_size * 5 + 123;
    const bytes = try pattern(testing.allocator, n);
    defer testing.allocator.free(bytes);
    var f: Fixture = undefined;
    try f.init(bytes);
    defer f.deinit();
    const src = f.paged.source();
    try testing.expectEqual(@as(u64, n), src.len());
    try testing.expectEqual(0, f.paged.reads);

    try testing.expectEqualSlices(u8, bytes[10..20], try src.slice(10, 10));
    try testing.expectEqual(1, f.paged.reads);
    try testing.expectEqual(@as(u64, block_size), f.paged.bytes_read);
    _ = try src.slice(100, 1000); // same block: no read
    try testing.expectEqual(1, f.paged.reads);

    // Blocks 2 to 5 (the last one short): one read.
    const tail_at = block_size * 2 + 7;
    try testing.expectEqualSlices(u8, bytes[tail_at..], try src.slice(tail_at, n - tail_at));
    try testing.expectEqual(2, f.paged.reads);
    try testing.expectEqual(@as(u64, n - block_size), f.paged.bytes_read);
    // Across block 0 (loaded), 1 (not), 2 (loaded): only block 1 read.
    try testing.expectEqualSlices(u8, bytes, try src.slice(0, n));
    try testing.expectEqual(3, f.paged.reads);
    try testing.expectEqual(@as(u64, n), f.paged.bytes_read);
    try testing.expect(!f.paged.read_failed);

    try testing.expectError(error.OutOfBounds, src.slice(n - 1, 2));
    try testing.expectEqualStrings("", try src.slice(n, 0));
}

test "a file that got shorter is a read failure, not a crash" {
    const bytes = try pattern(testing.allocator, block_size * 2);
    defer testing.allocator.free(bytes);
    var f: Fixture = undefined;
    try f.init(bytes);
    defer f.deinit();
    const src = f.paged.source();
    _ = try src.slice(0, 1);
    // Truncate behind the reader's back.
    const w = try f.tmp.dir.openFile(testing.io, "f", .{ .mode = .read_write });
    defer w.close(testing.io);
    try w.setLength(testing.io, block_size + 10);
    try testing.expectError(error.ReadFailed, src.slice(block_size, 100));
    try testing.expect(f.paged.read_failed);
    try testing.expectEqualSlices(u8, bytes[0..5], try src.slice(0, 5)); // loaded before
}

test "a sub-source reads nothing until sliced, then only its blocks" {
    const n = block_size * 4;
    const bytes = try pattern(testing.allocator, n);
    defer testing.allocator.free(bytes);
    var f: Fixture = undefined;
    try f.init(bytes);
    defer f.deinit();
    const sub = try f.paged.source().sub(block_size * 2 + 5, block_size);
    try testing.expectEqual(0, f.paged.reads);
    try testing.expect(sub.startsWith(bytes[block_size * 2 + 5 ..][0..3]));
    try testing.expectEqual(1, f.paged.reads);
    // Across the end of block 2 (loaded) into block 3 (not).
    try testing.expectEqualSlices(u8, bytes[block_size * 3 - 5 ..][0..10], try sub.slice(block_size - 10, 10));
    try testing.expectEqual(2, f.paged.reads);
    try testing.expectEqual(@as(u64, 2 * block_size), f.paged.bytes_read);
    try testing.expectError(error.OutOfBounds, sub.slice(block_size, 1));
}

test "metadata of an OM-1 file: the same as from memory, from its first block" {
    const Metadata = @import("Metadata.zig");
    const file_bytes = try @import("testing.zig").omSystemOrf(testing.allocator);
    defer testing.allocator.free(file_bytes);
    var f: Fixture = undefined;
    try f.init(file_bytes);
    defer f.deinit();
    const lazy = try Metadata.read(f.paged.source(), null);
    const whole = try Metadata.read(.init(file_bytes), null);
    try testing.expectEqualStrings(whole.exif.model.?, lazy.exif.model.?);
    const a = whole.olympus_note.?.summary();
    const b = lazy.olympus_note.?.summary();
    try testing.expectEqual(a.black_levels, b.black_levels);
    try testing.expectEqual(a.crop, b.crop);
    try testing.expectEqual(a.preview, b.preview);
    try testing.expectEqualStrings(a.lens_model.?, b.lens_model.?);
    try testing.expectEqual(1, f.paged.reads);
}

test "an empty file" {
    var f: Fixture = undefined;
    try f.init("");
    defer f.deinit();
    const src = f.paged.source();
    try testing.expectEqual(0, src.len());
    try testing.expectEqualStrings("", try src.slice(0, 0));
    try testing.expectError(error.OutOfBounds, src.slice(0, 1));
}
