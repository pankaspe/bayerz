//! The exports waiting their turn: batches of photos, each batch one recipe and the space it is
//! written in. Kept in `export-queue.txt` in Bayerz's data folder while anything waits, so that
//! what a quit left is exported at the next start:
//!
//!     bayerz-export-queue 1
//!     batch<TAB>space<TAB>the recipe on one line (`presets.writeRecipe`)
//!     photo<TAB>absolute path
//!
//! A line that does not read is left out, the rest kept; photos of a batch refused go nowhere.

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const Recipe = @import("Recipe.zig");
pub const Space = @import("space.zig").Space;
const presets = @import("presets.zig");

pub const file_name = "export-queue.txt";
const first_line = "bayerz-export-queue 1";
/// Batches at most.
pub const max_batches = 1024;
/// Photos at most, all batches together.
pub const max_photos = 200_000;
pub const max_path = 4096;
pub const max_bytes = 256 << 20;

pub const Batch = struct {
    recipe: Recipe,
    /// The space written in: the recipe's, or the one Settings named when it was asked.
    space: Space,
    /// Absolute paths still to export, the next first (owned).
    photos: std.ArrayList([]u8) = .empty,
    /// How many of `photos` were taken from the front (`pop`): they are kept until the batch
    /// ends, so that a slice of the front is never moved.
    taken: usize = 0,

    /// The photos still to export.
    pub fn left(b: *const Batch) []const []u8 {
        return b.photos.items[b.taken..];
    }

    fn deinit(b: *Batch, gpa: Allocator) void {
        for (b.photos.items) |p| gpa.free(p);
        b.photos.deinit(gpa);
    }
};

pub const Queue = struct {
    batches: std.ArrayList(Batch) = .empty,

    pub fn deinit(q: *Queue, gpa: Allocator) void {
        for (q.batches.items) |*b| b.deinit(gpa);
        q.batches.deinit(gpa);
        q.* = undefined;
    }

    /// Photos still to export.
    pub fn count(q: *const Queue) usize {
        var n: usize = 0;
        for (q.batches.items) |*b| n += b.left().len;
        return n;
    }

    /// `paths` to export with `recipe` written in `space`, after everything waiting (in the
    /// last batch when it has the same recipe). Paths not absolute, or holding a new line, are
    /// left out, and those past `max_photos`. Returns how many were added.
    pub fn add(q: *Queue, gpa: Allocator, recipe: Recipe, space: Space, paths: []const []const u8) Allocator.Error!usize {
        var room = max_photos -| q.count();
        const same = if (q.batches.items.len > 0) blk: {
            const last = &q.batches.items[q.batches.items.len - 1];
            break :blk last.space == space and last.recipe.eql(recipe);
        } else false;
        if (!same) {
            if (q.batches.items.len >= max_batches) return 0;
            try q.batches.append(gpa, .{ .recipe = recipe, .space = space });
        }
        const b = &q.batches.items[q.batches.items.len - 1];
        var added: usize = 0;
        for (paths) |p| {
            if (room == 0) break;
            if (!validPath(p)) continue;
            const owned = try gpa.dupe(u8, p);
            errdefer gpa.free(owned);
            try b.photos.append(gpa, owned);
            added += 1;
            room -= 1;
        }
        if (b.left().len == 0) {
            var x = q.batches.pop().?;
            x.deinit(gpa);
        }
        return added;
    }

    /// The photo to export next, and its batch.
    pub fn next(q: *const Queue) ?struct { batch: *const Batch, path: []const u8 } {
        for (q.batches.items) |*b| if (b.left().len > 0) return .{ .batch = b, .path = b.left()[0] };
        return null;
    }

    /// The photo `next` gave taken off the queue; its batch dropped once it has none left.
    pub fn pop(q: *Queue, gpa: Allocator) void {
        while (q.batches.items.len > 0) {
            const b = &q.batches.items[0];
            if (b.left().len > 0) b.taken += 1;
            if (b.left().len > 0) return;
            var x = q.batches.orderedRemove(0);
            x.deinit(gpa);
            return;
        }
    }

    /// Nothing left to export.
    pub fn clear(q: *Queue, gpa: Allocator) void {
        for (q.batches.items) |*b| b.deinit(gpa);
        q.batches.clearRetainingCapacity();
    }
};

pub fn validPath(path: []const u8) bool {
    if (path.len < 2 or path.len > max_path or !core.path.isAbsolute(path)) return false;
    return std.mem.indexOfAny(u8, path, "\n\r\x00") == null;
}

/// The queue in a file of these bytes; lines that do not read left out.
pub fn parse(gpa: Allocator, bytes: []const u8) Allocator.Error!Queue {
    var q: Queue = .{};
    errdefer q.deinit(gpa);
    var lines = std.mem.splitScalar(u8, bytes[0..@min(bytes.len, max_bytes)], '\n');
    const head = lines.next() orelse return q;
    if (!std.mem.eql(u8, std.mem.trimEnd(u8, head, "\r"), first_line)) return q;
    // Photos before any batch, or of one refused, go nowhere.
    var into = false;
    var total: usize = 0;
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r");
        if (std.mem.startsWith(u8, line, "batch\t")) {
            into = false;
            if (q.batches.items.len >= max_batches) continue;
            var it = std.mem.splitScalar(u8, line["batch\t".len..], '\t');
            const space = std.meta.stringToEnum(Space, it.next() orelse continue) orelse continue;
            const recipe = (try presets.readRecipe(gpa, it.rest())) orelse continue;
            if (!recipe.format.holdsCmyk() and space == .cmyk) continue;
            // A batch with no photo is dropped once the next begins.
            if (q.batches.items.len > 0 and q.batches.items[q.batches.items.len - 1].photos.items.len == 0) {
                var x = q.batches.pop().?;
                x.deinit(gpa);
            }
            try q.batches.append(gpa, .{ .recipe = recipe, .space = space });
            into = true;
        } else if (std.mem.startsWith(u8, line, "photo\t")) {
            if (!into or total >= max_photos) continue;
            const path = line["photo\t".len..];
            if (!validPath(path)) continue;
            const b = &q.batches.items[q.batches.items.len - 1];
            const owned = try gpa.dupe(u8, path);
            errdefer gpa.free(owned);
            try b.photos.append(gpa, owned);
            total += 1;
        }
    }
    if (q.batches.items.len > 0 and q.batches.items[q.batches.items.len - 1].photos.items.len == 0) {
        var x = q.batches.pop().?;
        x.deinit(gpa);
    }
    return q;
}

/// The photos still to export, as `parse` reads them.
pub fn write(q: *const Queue, w: *Writer) Writer.Error!void {
    try w.print("{s}\n", .{first_line});
    for (q.batches.items) |*b| {
        if (b.left().len == 0) continue;
        try w.print("batch\t{t}\t", .{b.space});
        try presets.writeRecipe(b.recipe, w);
        try w.writeByte('\n');
        for (b.left()) |p| try w.print("photo\t{s}\n", .{p});
    }
}

/// The queue kept in `dir` (absolute) as `name` (`file_name`, or another window's); empty when the file is missing or unreadable.
pub fn load(gpa: Allocator, io: std.Io, dir: []const u8, name: []const u8) Allocator.Error!Queue {
    const path = try std.fs.path.join(gpa, &.{ dir, name });
    defer gpa.free(path);
    const bytes = std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(max_bytes)) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return .{},
    };
    defer gpa.free(bytes);
    return parse(gpa, bytes);
}

/// Writes `q` to `dir` (absolute, made when missing) as `name` in one step; with nothing left, the file
/// is removed.
pub fn save(gpa: Allocator, io: std.Io, dir: []const u8, name: []const u8, q: *const Queue) !void {
    if (q.count() == 0) {
        const path = try std.fs.path.join(gpa, &.{ dir, name });
        defer gpa.free(path);
        std.Io.Dir.cwd().deleteFile(io, path) catch |err| switch (err) {
            error.FileNotFound => {},
            else => return err,
        };
        return;
    }
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    write(q, &out.writer) catch return error.OutOfMemory;
    var folder = try std.Io.Dir.cwd().createDirPathOpen(io, dir, .{});
    defer folder.close(io);
    var atomic = try folder.createFileAtomic(io, name, .{ .replace = true });
    defer atomic.deinit(io);
    var fw = atomic.file.writer(io, &.{});
    fw.interface.writeAll(out.written()) catch return fw.err orelse error.WriteFailed;
    try atomic.replace(io);
}

test {
    _ = @import("tests/queue_test.zig");
}
