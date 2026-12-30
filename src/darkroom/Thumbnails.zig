//! The Library's thumbnails, made in the background on a lane of their own: for each photo of
//! the folder shown, first what the disk cache holds (`bz_library.thumbs`), then the camera's
//! own JPEG made small (a stand-in, marked as such), then Bayerz's own picture: the photo
//! developed small with its edit, or its neutral start when it has none. Photos on screen come
//! first; nothing but the cache is read while the darkroom works (`paused`). A thumbnail is made
//! again when its photo's sidecar changes. Everything here belongs to the window's thread but
//! the tasks, which touch only what they were given.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const bz_ui = @import("bz_ui");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");
const gpu = @import("bz_gpu");
const isolate = @import("bz_isolate");
const library = @import("bz_library");
const bz_edit = @import("bz_edit");
const modules = @import("bz_modules");
const Developer = @import("Developer.zig");
const Lane = @import("Lane.zig").Lane;
const Library = @import("Library.zig");
const thumbs = library.thumbs;
const Index = library.Index;
const Rating = bz_edit.Sidecar.Rating;

const Thumbnails = @This();

gpa: Allocator,
io: std.Io,
/// The cache's thumbnail folder (owned); null: none kept between runs.
dir: ?[]const u8,
/// Who reads the files; set by `start`.
reader: Reader = .in_process,
/// Develops Bayerz's own thumbnails (owned); null until `start`.
developer: ?*Developer = null,
/// The camera's previews are the thumbnails: nothing is developed (Settings).
camera_only: bool = false,
/// The darkroom is working: only the cache is read.
paused: bool = false,
/// Every photo met, by absolute path (the entry owns the key).
entries: std.StringHashMapUnmanaged(*Entry) = .empty,
/// The folder's photos, in the grid's order.
folder: std.ArrayList(*Entry) = .empty,
/// Those of `folder` Bayerz reads: the filmstrip's.
strip: std.ArrayList(*Entry) = .empty,
/// Grows at each frame of the grid: an entry drawn in the last one is on screen.
round: u64 = 1,
/// When the folder was shown, until all its thumbnails are there (for the log).
since: ?std.Io.Timestamp = null,
/// Photos of the folder made by Bayerz since it was shown.
developed: usize = 0,
/// The viewer's pictures: the photo shown first, then its neighbours (owned).
larges: std.ArrayList(*Large) = .empty,
lane: Lane(Task),

/// Who reads the files: the helpers, or (tests) this process.
pub const Reader = union(enum) {
    pool: *isolate.Pool,
    in_process,
};

/// Thumbnails kept in memory at most (about 0.4 MB each); the rest come back from the disk.
pub const max_kept = 240;
/// Photos given to one task: files looked at, previews read, photos developed.
pub const batch: std.EnumArray(Work, u8) = .init(.{ .look = 32, .camera = 8, .render = 6, .large = chunk });
/// RAWs decoded at once, by as many helpers, while those before them are developed.
pub const chunk = 3;

/// What a photo's index entry says when its file cannot be read (its disk not connected).
pub const Hint = struct { size: u64, head: u64 };

/// A photo listed: its file's key, its edit, and the thumbnail it has.
pub const Entry = struct {
    /// Absolute (owned; the map's key).
    path: []u8,
    hint: ?Hint = null,
    /// Its key, its sidecar and the cache were looked at.
    looked: bool = false,
    key: u64 = 0,
    /// The key of the edit its sidecar holds now (`thumbs.none`: no sidecar).
    edit: u64 = thumbs.none,
    /// Its sidecar's rating, as last read.
    rating: Rating = .none,
    /// A rating being written: shown in place of `rating` until the sidecar is read again.
    wanted: ?Rating = null,
    /// Its sidecar's tags, as last read or as given since (`core.tags`; owned).
    tags: []u8 = &.{},
    /// The file could not be read: what the cache had stays.
    offline: bool = false,
    /// Its file key is not known (unreadable, and not in the index).
    unknown: bool = false,
    camera_failed: bool = false,
    render_failed: bool = false,
    /// In a task: neither changed nor freed until it comes back.
    busy: bool = false,
    /// Changed while busy: looked at again once back.
    stale: bool = false,
    in_folder: bool = false,
    /// Of a format Bayerz does not read yet: nothing is ever made of it.
    unread: bool = false,
    /// A picture that is not a RAW: read as it is, never developed.
    picture: bool = false,
    /// The round it was last drawn in.
    seen: u64 = 0,
    /// What its thumbnail is, in memory or only in the cache.
    have: ?Have = null,
    /// Its thumbnail in memory (owned): words `0xFFRRGGBB`, upright, `have`'s size.
    words: ?[]u32 = null,
    /// `words` made to the size they were last drawn at (owned).
    scaled: ?Scaled = null,

    /// The rating it shows.
    pub fn shownRating(e: *const Entry) Rating {
        return e.wanted orelse e.rating;
    }

    /// Has a sidecar with an edit.
    pub fn edited(e: *const Entry) bool {
        return e.edit != thumbs.none;
    }

    /// Shows the camera's preview, standing in for Bayerz's own.
    pub fn provisional(e: *const Entry, camera_only: bool) bool {
        const h = e.have orelse return false;
        return h.kind == .camera and !camera_only and !e.picture;
    }

    /// Nothing can be made of it: the file cannot be read.
    pub fn unreadable(e: *const Entry, camera_only: bool) bool {
        if (!e.looked or e.have != null or e.offline) return false;
        if (e.picture) return e.unknown or e.render_failed;
        return e.unknown or e.camera_failed and (e.render_failed or camera_only);
    }

    fn needsCamera(e: *const Entry) bool {
        return e.looked and !e.offline and !e.unknown and e.have == null and !e.camera_failed and !e.picture;
    }

    fn needsRender(e: *const Entry, camera_only: bool) bool {
        if (!e.looked or e.offline or e.unknown or e.render_failed or (camera_only and !e.picture)) return false;
        const h = e.have orelse return true;
        return h.kind != .render or h.edit != e.edit;
    }

    /// Nothing more to make of it.
    fn done(e: *const Entry, camera_only: bool) bool {
        return e.unread or e.looked and !e.needsRender(camera_only) and !e.needsCamera();
    }

    /// Its thumbnail as `width` × `height` words (made now when the size changed); null when
    /// none is in memory.
    pub fn at(e: *Entry, gpa: Allocator, width: u32, height: u32) Allocator.Error!?[]const u32 {
        const words = e.words orelse return null;
        const h = e.have.?;
        if (width == 0 or height == 0) return null;
        if (width == h.width and height == h.height) return words;
        if (e.scaled) |s| if (s.width == width and s.height == height) return s.words;
        const out = try gpa.alloc(u32, @as(usize, width) * height);
        resample(words, h.width, h.height, out, width, height);
        if (e.scaled) |s| gpa.free(s.words);
        e.scaled = .{ .words = out, .width = width, .height = height };
        return out;
    }

    fn letGo(e: *Entry, gpa: Allocator) void {
        if (e.words) |w| gpa.free(w);
        if (e.scaled) |s| gpa.free(s.words);
        e.words = null;
        e.scaled = null;
    }

    fn take(e: *Entry, gpa: Allocator, p: Picture) void {
        e.letGo(gpa);
        e.have = .{ .kind = p.kind, .edit = p.edit, .width = p.width, .height = p.height };
        e.words = p.words;
    }
};

/// What a thumbnail is.
pub const Have = struct { kind: thumbs.Kind, edit: u64, width: u32, height: u32 };

/// A thumbnail in memory: words `0xFFRRGGBB`, upright.
pub const Picture = struct {
    words: []u32,
    width: u32,
    height: u32,
    kind: thumbs.Kind,
    edit: u64,
};

pub const Scaled = struct { words: []u32, width: u32, height: u32 };

/// A photo the viewer shows or will show next, made to fill its view (or at 1:1): kept in
/// memory only.
pub const Large = struct {
    /// Absolute (owned).
    path: []u8,
    /// The box it is wanted in, physical pixels.
    box: [2]u32,
    /// Made for 1:1: a photo may have one of each, so going in and out of 1:1 makes nothing.
    full: bool = false,
    /// The box `words` were made for; {0, 0}: to be made (again).
    made: [2]u32 = .{ 0, 0 },
    /// The viewer still wants it: let go of once back otherwise.
    wanted: bool = true,
    busy: bool = false,
    failed: bool = false,
    /// Words `0xFFRRGGBB`, upright, fitted in `made` (owned); the last made, while the next is.
    words: ?[]u32 = null,
    width: u32 = 0,
    height: u32 = 0,

    fn needed(l: *const Large) bool {
        return !l.busy and !l.failed and (l.words == null or l.made[0] != l.box[0] or l.made[1] != l.box[1]);
    }
};

/// `width` × `height` fitted in `box`, never made larger.
pub fn fitIn(width: u32, height: u32, box: [2]u32) [2]u32 {
    const f = @min(1, @as(f64, @floatFromInt(box[0])) / @as(f64, @floatFromInt(@max(width, 1))), @as(f64, @floatFromInt(box[1])) / @as(f64, @floatFromInt(@max(height, 1))));
    return .{
        @max(1, @as(u32, @intFromFloat(@round(@as(f64, @floatFromInt(width)) * f)))),
        @max(1, @as(u32, @intFromFloat(@round(@as(f64, @floatFromInt(height)) * f)))),
    };
}

pub const Work = enum { look, camera, render, large };

/// A batch of photos on the lane.
pub const Task = struct {
    gpa: Allocator,
    io: std.Io,
    reader: Reader,
    /// The cache folder (the owner's: it outlives the task).
    dir: ?[]const u8,
    developer: *Developer,
    work: Work,
    /// `large`: the box the pictures fill, and whether they are the camera's previews.
    box: [2]u32 = .{ 0, 0 },
    preview: bool = false,
    /// When it was given (the log).
    given: ?std.Io.Timestamp = null,
    /// Owned.
    items: []Item,

    pub const Item = struct {
        /// The entry's (immutable while it is busy).
        path: []const u8,
        hint: ?Hint,
        /// Given for `camera` and `render`; found by `look`.
        key: u64,
        edit: u64 = thumbs.none,
        rating: Rating = .none,
        /// Owned until its entry takes them.
        tags: []u8 = &.{},
        offline: bool = false,
        unknown: bool = false,
        failed: bool = false,
        /// The GPU stopped: the next renders go to the CPU.
        lost_device: bool = false,
        picture: ?Picture = null,
        /// A RAW decoded for `render` (between the two halves of the task).
        decoded: ?isolate.Isolation.Decoded = null,
    };

    pub fn run(t: *Task) void {
        switch (t.work) {
            .look => for (t.items) |*it| t.look(it) catch {
                it.failed = true;
            },
            .camera => for (t.items) |*it| t.camera(it) catch |err| {
                std.log.info("thumbnails: {s}: the camera's preview not read ({t})", .{ it.path, err });
                it.failed = true;
            },
            .large => if (t.preview) {
                for (t.items) |*it| if (Library.isPicture(it.path)) t.showOne(it) else t.camera(it) catch |err| {
                    std.log.info("viewer: {s}: the camera's preview not read ({t})", .{ it.path, err });
                    it.failed = true;
                };
            } else t.renderAll(),
            .render => t.renderAll(),
        }
    }

    /// A chunk's RAWs decoded at once, by as many helpers, while the chunk before is developed.
    fn renderAll(t: *Task) void {
        var group: std.Io.Group = .init;
        t.decodeChunk(&group, 0);
        var at: usize = 0;
        while (at < t.items.len) : (at += chunk) {
            group.await(t.io) catch {};
            t.decodeChunk(&group, at + chunk);
            for (t.items[at..@min(at + chunk, t.items.len)]) |*it| t.developOne(it);
        }
        group.await(t.io) catch {};
        t.developer.forget();
    }

    /// The size a picture `width` × `height` (upright) is made at.
    fn sizeFor(t: *const Task, width: u32, height: u32) [2]u32 {
        return if (t.work == .large) fitIn(width, height, t.box) else thumbs.fit(width, height);
    }

    fn decodeChunk(t: *Task, group: *std.Io.Group, from: usize) void {
        if (from >= t.items.len) return;
        for (t.items[from..@min(from + chunk, t.items.len)]) |*it| group.concurrent(t.io, decodeOne, .{ t, it }) catch decodeOne(t, it);
    }

    fn developOne(t: *Task, it: *Item) void {
        // Done where RAWs are decoded.
        if (Library.isPicture(it.path)) return;
        if (it.decoded == null) {
            it.failed = true;
            return;
        }
        defer {
            it.decoded.?.deinit(t.gpa);
            it.decoded = null;
        }
        t.render(it) catch |err| {
            if (err == error.DeviceLost) it.lost_device = true;
            std.log.info("thumbnails: {s}: not developed ({t})", .{ it.path, err });
            it.failed = true;
        };
    }

    fn deinit(t: *Task) void {
        for (t.items) |*it| {
            t.gpa.free(it.tags);
            if (it.picture) |p| t.gpa.free(p.words);
            if (it.decoded) |*d| d.deinit(t.gpa);
        }
        t.gpa.free(t.items);
    }

    /// The file's key, its edit's, and the cache's thumbnail.
    fn look(t: *Task, it: *Item) !void {
        if (std.Io.Dir.openFileAbsolute(t.io, it.path, .{})) |file| {
            defer file.close(t.io);
            const st = try file.stat(t.io);
            var head: [Index.head_bytes]u8 = undefined;
            const n = try file.readPositionalAll(t.io, &head, 0);
            it.key = thumbs.key(st.size, Index.headHash(head[0..n]));
            const bytes = try sidecarOf(t.gpa, t.io, it.path);
            defer if (bytes) |b| t.gpa.free(b);
            it.edit = editKeyOf(bytes);
            const said: bz_edit.Sidecar.Said = if (bytes) |b| try bz_edit.Sidecar.saidOf(t.gpa, b) else .{};
            it.rating = said.rating;
            it.tags = said.tags;
        } else |_| {
            const h = it.hint orelse {
                it.unknown = true;
                return;
            };
            it.key = thumbs.key(h.size, h.head);
            it.offline = true;
        }
        const dir = t.dir orelse return;
        var got = (try thumbs.load(t.gpa, t.io, dir, it.key)) orelse return;
        defer got.deinit(t.gpa);
        const th = got.thumb;
        it.picture = .{
            .words = try wordsOf(t.gpa, th.pixels, th.width, th.height),
            .width = th.width,
            .height = th.height,
            .kind = th.kind,
            .edit = th.edit,
        };
    }

    /// The camera's JPEG made small, upright.
    fn camera(t: *Task, it: *Item) !void {
        const file = try std.Io.Dir.openFileAbsolute(t.io, it.path, .{});
        defer file.close(t.io);
        var small = switch (t.reader) {
            .pool => |pool| try pool.small(t.gpa, file, null),
            .in_process => blk: {
                var iso: isolate.Isolation = .init(.in_process);
                break :blk try iso.small(t.gpa, t.io, file, null);
            },
        };
        defer small.deinit(t.gpa);
        const up = small.orientation.size(small.width, small.height);
        const size = t.sizeFor(up[0], up[1]);
        const rgb = try t.gpa.alloc(u8, @as(usize, size[0]) * size[1] * 3);
        defer t.gpa.free(rgb);
        shrinkUpright(small.pixels, small.width, small.height, small.orientation, rgb, size[0], size[1]);
        try t.keep(it, rgb, size, .camera, thumbs.none);
    }

    fn showOne(t: *Task, it: *Item) void {
        t.show(it) catch |err| {
            std.log.info("thumbnails: {s}: not read ({t})", .{ it.path, err });
            it.failed = true;
        };
    }

    /// A picture that is not a RAW, upright, made small.
    fn show(t: *Task, it: *Item) !void {
        const file = try std.Io.Dir.openFileAbsolute(t.io, it.path, .{});
        defer file.close(t.io);
        // Twice the size where the file has it, so that no pixel is made of one and a bit.
        const box = 2 * if (t.work == .large) @max(t.box[0], t.box[1]) else @as(u32, thumbs.side);
        var p = switch (t.reader) {
            .pool => |pool| try pool.picture(t.gpa, file, box, null),
            .in_process => blk: {
                var iso: isolate.Isolation = .init(.in_process);
                break :blk try iso.picture(t.gpa, t.io, file, box, null);
            },
        };
        defer p.deinit(t.gpa);
        // Never larger than the file, whatever it was read at.
        const up = p.orientation.size(p.full_width, p.full_height);
        const size = t.sizeFor(up[0], up[1]);
        const rgb = try t.gpa.alloc(u8, @as(usize, size[0]) * size[1] * 3);
        defer t.gpa.free(rgb);
        shrinkUpright(p.pixels, p.width, p.height, p.orientation, rgb, size[0], size[1]);
        try t.keep(it, rgb, size, .render, it.edit);
    }

    /// The RAW developed small with its edit.
    fn render(t: *Task, it: *Item) !void {
        const image = it.decoded.?.image;
        const bytes = try sidecarOf(t.gpa, t.io, it.path);
        defer if (bytes) |b| t.gpa.free(b);
        var edit: modules.Edit = .{};
        defer edit.deinit(t.gpa);
        if (bytes) |b| {
            if (bz_edit.Sidecar.parse(t.gpa, b, null)) |s| {
                var sidecar = s;
                defer sidecar.deinit(t.gpa);
                edit = try sidecar.active().edit.clone(t.gpa);
            } else |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                // One the darkroom cannot read opens unedited there too.
                else => {},
            }
        }
        var plan = try modules.plan.make(t.gpa, &edit);
        defer plan.deinit();
        const options = thumbOptions(plan.options);
        const upright = kernels.develop.framedSize(image, options.crop);
        const size = t.sizeFor(upright[0], upright[1]);
        const view = try kernels.develop.framedView(image, options.crop, .sized(upright[0], upright[1]), size[0], size[1]);
        var picture = try t.developer.renderPicture(image, view, options, .@"8", .rgb);
        defer picture.deinit(t.gpa);
        try t.keep(it, picture.samples.@"8", .{ picture.width, picture.height }, .render, editKeyOf(bytes));
    }

    /// `rgb` as the item's picture, and in the cache.
    fn keep(t: *Task, it: *Item, rgb: []const u8, size: [2]u32, kind: thumbs.Kind, edit: u64) !void {
        const th: thumbs.Thumb = .{ .kind = kind, .width = @intCast(size[0]), .height = @intCast(size[1]), .edit = edit, .pixels = rgb };
        // The viewer's pictures are not kept.
        if (t.work != .large) if (t.dir) |dir| thumbs.save(t.gpa, t.io, dir, it.key, th) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => std.log.info("thumbnails: {s}: not kept in the cache ({t})", .{ it.path, err }),
        };
        it.picture = .{ .words = try wordsOf(t.gpa, rgb, size[0], size[1]), .width = size[0], .height = size[1], .kind = kind, .edit = edit };
    }
};

fn decodeOne(t: *Task, it: *Task.Item) void {
    if (Library.isPicture(it.path)) return t.showOne(it);
    const file = std.Io.Dir.openFileAbsolute(t.io, it.path, .{}) catch return;
    defer file.close(t.io);
    var report: isolate.Pool.Report = .{};
    it.decoded = switch (t.reader) {
        .pool => |pool| pool.decode(t.gpa, file, &report),
        .in_process => blk: {
            var iso: isolate.Isolation = .init(.in_process);
            break :blk iso.decode(t.gpa, t.io, file, &report);
        },
    } catch |err| {
        std.log.info("thumbnails: {s}: not decoded ({t}{s}{s})", .{ it.path, err, if (report.diagnostic.reason.len > 0) ": " else "", report.diagnostic.reason });
        return;
    };
}

/// The edit key of a photo whose sidecar has these bytes (null: none): its rating and tags left out, and
/// `thumbs.none` when it holds nothing but them.
pub fn editKeyOf(sidecar: ?[]const u8) u64 {
    const bytes = sidecar orelse return thumbs.none;
    return thumbs.editKey(bz_edit.Sidecar.editPart(bytes));
}

/// The bytes of `photo`'s sidecar (owned); null when it has none or it cannot be read.
fn sidecarOf(gpa: Allocator, io: std.Io, photo: []const u8) Allocator.Error!?[]u8 {
    const path = try std.mem.concat(gpa, u8, &.{ photo, bz_edit.extension });
    defer gpa.free(path);
    return std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(bz_edit.Sidecar.max_bytes)) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => null,
    };
}

/// What a thumbnail is developed with: the edit, without what cannot be seen at its size and
/// costs the most (the sensor's noise taken out, the lens's lateral chromatic aberration read).
pub fn thumbOptions(o: kernels.develop.Options) kernels.develop.Options {
    var t = o;
    t.denoise = null;
    t.denoised = &.{};
    t.raw_named = &.{};
    t.lateral_ca = false;
    t.output = null;
    t.show_mask = false;
    return t;
}

/// RGB bytes as words `0xFFRRGGBB` (owned).
pub fn wordsOf(gpa: Allocator, rgb: []const u8, width: u32, height: u32) Allocator.Error![]u32 {
    const n = @as(usize, width) * height;
    std.debug.assert(rgb.len == n * 3);
    const out = try gpa.alloc(u32, n);
    for (out, 0..) |*w, i| {
        const p = rgb[i * 3 ..][0..3];
        w.* = 0xff000000 | @as(u32, p[0]) << 16 | @as(u32, p[1]) << 8 | p[2];
    }
    return out;
}

/// `src` (RGB, `width` × `height`, turned by `o` to stand upright) into `out` (RGB,
/// `out_w` × `out_h`, upright): each pixel the mean of those it covers, or the nearest when
/// made larger.
pub fn shrinkUpright(src: []const u8, width: u32, height: u32, o: core.Orientation, out: []u8, out_w: u32, out_h: u32) void {
    const up = o.size(width, height);
    // The size it has: only turned.
    if (out_w == up[0] and out_h == up[1]) {
        if (o == .normal) return @memcpy(out[0..src.len], src);
        for (0..out_h) |y| for (0..out_w) |x| {
            const s = o.unmap(@intCast(x), @intCast(y), width, height);
            out[(y * out_w + x) * 3 ..][0..3].* = src[(@as(usize, s[1]) * width + s[0]) * 3 ..][0..3].*;
        };
        return;
    }
    for (0..out_h) |y| {
        const y0: u32 = @intCast(y * up[1] / out_h);
        const y1: u32 = @max(y0 + 1, @as(u32, @intCast((y + 1) * up[1] / out_h)));
        for (0..out_w) |x| {
            const x0: u32 = @intCast(x * up[0] / out_w);
            const x1: u32 = @max(x0 + 1, @as(u32, @intCast((x + 1) * up[0] / out_w)));
            var sum: [3]u32 = .{ 0, 0, 0 };
            for (y0..y1) |uy| for (x0..x1) |ux| {
                const s = o.unmap(@intCast(ux), @intCast(uy), width, height);
                const p = src[(@as(usize, s[1]) * width + s[0]) * 3 ..][0..3];
                for (&sum, p) |*a, b| a.* += b;
            };
            const count = (y1 - y0) * (x1 - x0);
            const q = out[(y * out_w + x) * 3 ..][0..3];
            for (q, sum) |*a, b| a.* = @intCast((b + count / 2) / count);
        }
    }
}

pub const resample = bz_ui.draw.resample;

/// Thumbnails kept in `dir` (absolute, copied; null: none kept).
pub fn init(gpa: Allocator, io: std.Io, dir: ?[]const u8) Allocator.Error!Thumbnails {
    return .{ .gpa = gpa, .io = io, .dir = if (dir) |d| try gpa.dupe(u8, d) else null, .lane = .{ .io = io } };
}

/// Starts the lane: files read by `reader`, photos developed on `context`'s device (the CPU
/// when null).
pub fn start(th: *Thumbnails, reader: Reader, context: ?*gpu.Context) !void {
    th.reader = reader;
    const d = try th.gpa.create(Developer);
    errdefer th.gpa.destroy(d);
    d.* = Developer.init(th.gpa, th.io, context) catch try Developer.init(th.gpa, th.io, null);
    // One photo at a time: nothing kept for the next.
    if (d.device) |*v| v.pipeline.keep = 1;
    th.developer = d;
    try th.lane.start();
}

/// Waits for the task running, if any, and ends the lane.
pub fn stop(th: *Thumbnails) void {
    if (th.lane.stop()) |t| th.apply(t) catch {
        var x = t;
        x.deinit();
    };
}

pub fn deinit(th: *Thumbnails) void {
    var it = th.entries.valueIterator();
    while (it.next()) |e| th.free(e.*);
    th.entries.deinit(th.gpa);
    th.folder.deinit(th.gpa);
    th.strip.deinit(th.gpa);
    for (th.larges.items) |l| th.freeLarge(l);
    th.larges.deinit(th.gpa);
    if (th.developer) |d| {
        d.deinit();
        th.gpa.destroy(d);
    }
    if (th.dir) |d| th.gpa.free(d);
    th.* = undefined;
}

fn free(th: *Thumbnails, e: *Entry) void {
    e.letGo(th.gpa);
    th.gpa.free(e.path);
    th.gpa.free(e.tags);
    th.gpa.destroy(e);
}

fn freeLarge(th: *Thumbnails, l: *Large) void {
    if (l.words) |x| th.gpa.free(x);
    th.gpa.free(l.path);
    th.gpa.destroy(l);
}

/// The viewer shows `paths[0]` (absolute) and may show the rest next, each fitted in `box`
/// (physical pixels): made in this order before any thumbnail. Those not asked for any more
/// are let go of (once back from the lane).
pub fn wantLarge(th: *Thumbnails, paths: []const []const u8, box: [2]u32) Allocator.Error!void {
    const wants = try th.gpa.alloc(Want, paths.len);
    defer th.gpa.free(wants);
    for (paths, wants) |p, *x| x.* = .{ .path = p, .box = box };
    return th.wantLarges(wants);
}

/// A picture the viewer wants: of `path` (absolute), fitted in `box` (physical pixels); `full`:
/// the one for 1:1 (kept apart from the one fitting the view).
pub const Want = struct { path: []const u8, box: [2]u32, full: bool = false };

/// The viewer shows the first of `wants` (and those after it) and may show the rest next,
/// each at its own size: made in this order before any thumbnail. Those not asked for any
/// more are let go of (once back from the lane).
pub fn wantLarges(th: *Thumbnails, wants: []const Want) Allocator.Error!void {
    for (th.larges.items) |l| l.wanted = false;
    try th.larges.ensureUnusedCapacity(th.gpa, wants.len);
    for (wants, 0..) |want, at| {
        const p = want.path;
        const box = want.box;
        const found = for (th.larges.items, 0..) |l, i| {
            if (l.full == want.full and std.mem.eql(u8, l.path, p)) break i;
        } else null;
        // Asked twice: the first asking stands.
        if (found) |i| if (th.larges.items[i].wanted and i < at) continue;
        const l = if (found) |i| th.larges.orderedRemove(i) else blk: {
            const l = try th.gpa.create(Large);
            errdefer th.gpa.destroy(l);
            l.* = .{ .path = try th.gpa.dupe(u8, p), .box = box, .full = want.full };
            break :blk l;
        };
        l.wanted = true;
        if (l.box[0] != box[0] or l.box[1] != box[1]) {
            l.box = box;
            l.failed = false;
        }
        th.larges.insertAssumeCapacity(@min(at, th.larges.items.len), l);
    }
    th.dropLarges();
}

/// The viewer closed: none of its pictures wanted any more. Their words stay until the next
/// `step`, as the frame being built may still paint them.
pub fn letGoLarges(th: *Thumbnails) void {
    for (th.larges.items) |l| l.wanted = false;
}

/// Lets go of the viewer's pictures not wanted and not on the lane.
fn dropLarges(th: *Thumbnails) void {
    var i: usize = 0;
    while (i < th.larges.items.len) {
        const l = th.larges.items[i];
        if (!l.wanted and !l.busy) {
            th.freeLarge(th.larges.orderedRemove(i));
        } else i += 1;
    }
}

/// The viewer's picture of `path`, if one is made: the one fitting the view, else the 1:1 one.
pub fn large(th: *const Thumbnails, path: []const u8) ?*const Large {
    return th.largeOf(path, false) orelse th.largeOf(path, true);
}

/// The viewer's picture of `path` made for 1:1 (`full`) or for the view, if made.
pub fn largeOf(th: *const Thumbnails, path: []const u8, full: bool) ?*const Large {
    for (th.larges.items) |l| if (l.full == full and l.words != null and std.mem.eql(u8, l.path, path)) return l;
    return null;
}

/// A photo of the folder shown: its absolute path, and its index entry's size and head.
pub const Shown = struct { path: []const u8, hint: ?Hint = null };

/// The folder's photos, in the grid's order (copied).
pub fn show(th: *Thumbnails, photos: []const Shown) Allocator.Error!void {
    for (th.folder.items) |e| e.in_folder = false;
    th.folder.clearRetainingCapacity();
    th.strip.clearRetainingCapacity();
    try th.folder.ensureTotalCapacity(th.gpa, photos.len);
    try th.strip.ensureTotalCapacity(th.gpa, photos.len);
    for (photos) |p| {
        const e = try th.entryOf(p.path);
        e.hint = p.hint;
        e.in_folder = true;
        th.folder.appendAssumeCapacity(e);
        if (!e.unread and !e.picture) th.strip.appendAssumeCapacity(e);
    }
    th.since = .now(th.io, .awake);
    th.developed = 0;
}

fn entryOf(th: *Thumbnails, path: []const u8) Allocator.Error!*Entry {
    const gop = try th.entries.getOrPut(th.gpa, path);
    if (gop.found_existing) return gop.value_ptr.*;
    errdefer _ = th.entries.remove(path);
    const e = try th.gpa.create(Entry);
    errdefer th.gpa.destroy(e);
    e.* = .{ .path = try th.gpa.dupe(u8, path), .unread = Library.isUnread(path), .picture = Library.isPicture(path) };
    gop.key_ptr.* = e.path;
    gop.value_ptr.* = e;
    return e;
}

/// The entry of the folder's photo `i`, marked as drawn in this round.
pub fn drawn(th: *Thumbnails, i: usize) ?*Entry {
    if (i >= th.folder.items.len) return null;
    const e = th.folder.items[i];
    e.seen = th.round;
    return e;
}

/// The filmstrip's photo `i`, marked as drawn in this round.
pub fn drawnInStrip(th: *Thumbnails, i: usize) *Entry {
    const e = th.strip.items[i];
    e.seen = th.round;
    return e;
}

/// The folder's photo `i`, not marked as drawn.
pub fn peek(th: *const Thumbnails, i: usize) ?*const Entry {
    return if (i < th.folder.items.len) th.folder.items[i] else null;
}

/// A new frame of the grid begins.
pub fn nextRound(th: *Thumbnails) void {
    th.round += 1;
}

/// The photo `path` (absolute) changed (its sidecar written): looked at again.
pub fn changed(th: *Thumbnails, path: []const u8) void {
    for (th.larges.items) |l| if (std.mem.eql(u8, l.path, path)) {
        l.made = .{ 0, 0 };
        l.failed = false;
    };
    const e = th.entries.get(path) orelse return;
    if (e.busy) e.stale = true else e.looked = false;
}

/// How far the folder is: photos with nothing more to make, of all.
pub fn progress(th: *const Thumbnails) struct { done: usize, of: usize } {
    var done: usize = 0;
    for (th.folder.items) |e| done += @intFromBool(e.done(th.camera_only) or e.unknown);
    return .{ .done = done, .of = th.folder.items.len };
}

/// Work given and not yet back, or work to give.
pub fn busy(th: *Thumbnails) bool {
    if (th.lane.busy()) return true;
    for (th.larges.items) |l| if (l.wanted and l.needed()) return true;
    for (th.folder.items) |e| if (!e.done(th.camera_only)) return true;
    return false;
}

/// Takes what the lane finished and gives it the next batch; true when a thumbnail changed.
pub fn step(th: *Thumbnails) Allocator.Error!bool {
    var any = false;
    if (th.lane.take()) |t| {
        if (t.work == .render) th.developed += t.items.len;
        try th.apply(t);
        any = true;
        if (th.since) |at| if (!th.busy()) {
            const ms = @divTrunc(at.durationTo(.now(th.io, .awake)).nanoseconds, std.time.ns_per_ms);
            std.log.info("thumbnails: {d} photos ready in {d} ms, {d} developed", .{ th.folder.items.len, ms, th.developed });
            th.since = null;
        };
    }
    th.dropLarges();
    th.evict();
    if (th.developer == null or th.lane.busy()) return any;
    if (try th.nextTask()) |t| th.lane.give(t);
    return any;
}

fn apply(th: *Thumbnails, t: Task) Allocator.Error!void {
    var task = t;
    defer task.deinit();
    if (task.work == .large) {
        for (task.items) |*it| {
            const l = for (th.larges.items) |l| {
                if (l.busy and l.path.ptr == it.path.ptr) break l;
            } else unreachable;
            l.busy = false;
            if (it.picture) |p| {
                if (l.words) |x| th.gpa.free(x);
                l.words = p.words;
                l.width = p.width;
                l.height = p.height;
                l.made = task.box;
                it.picture = null;
            } else {
                l.failed = true;
                if (it.lost_device) th.toCpu();
            }
        }
        th.dropLarges();
        if (task.given) |at| std.log.info("viewer: {d} made in {d} ms", .{ task.items.len, @divTrunc(at.durationTo(.now(th.io, .awake)).nanoseconds, std.time.ns_per_ms) });
        return;
    }
    for (task.items) |*it| {
        const e = th.entries.get(it.path).?;
        e.busy = false;
        defer if (e.stale) {
            e.stale = false;
            e.looked = false;
        };
        switch (task.work) {
            .look => {
                e.looked = true;
                e.offline = it.offline;
                e.unknown = it.unknown;
                e.key = it.key;
                if (!it.offline) {
                    e.edit = it.edit;
                    e.rating = it.rating;
                    std.mem.swap([]u8, &e.tags, &it.tags);
                }
                if (it.picture) |p| {
                    e.take(th.gpa, p);
                    it.picture = null;
                    // Whatever the cache had of a photo that cannot be read is what it shows.
                    if (it.offline) e.edit = p.edit;
                } else {
                    e.letGo(th.gpa);
                    e.have = null;
                }
            },
            .camera => if (it.picture) |p| {
                if (e.have == null) {
                    e.take(th.gpa, p);
                    it.picture = null;
                }
            } else {
                e.camera_failed = it.failed;
            },
            .render => if (it.picture) |p| {
                e.take(th.gpa, p);
                it.picture = null;
            } else {
                e.render_failed = it.failed;
                if (it.lost_device) th.toCpu();
            },
            .large => unreachable,
        }
    }
}

/// The GPU stopped: the next thumbnails are developed on the CPU.
fn toCpu(th: *Thumbnails) void {
    const d = th.developer orelse return;
    if (d.device == null) return;
    d.deinit();
    d.* = Developer.init(th.gpa, th.io, null) catch unreachable;
    std.log.info("thumbnails: the GPU stopped, developed on the CPU from now on", .{});
}

/// The next batch: the photos on screen first, then the rest of the folder; looks first, then
/// previews, then renders.
fn nextTask(th: *Thumbnails) Allocator.Error!?Task {
    if (!th.paused) if (try th.nextLarge()) |t| return t;
    inline for (.{ Work.look, Work.camera, Work.render }) |work| {
        if (work == .look or !th.paused) {
            var picked: [32]*Entry = undefined;
            var n: usize = 0;
            const most = batch.get(work);
            for ([_]bool{ true, false }) |on_screen| for (th.folder.items) |e| {
                if (n == most) break;
                if (e.busy or (e.seen == th.round) != on_screen) continue;
                const wanted = switch (work) {
                    // A thumbnail let go of comes back from the cache once on screen again.
                    .look => !e.unread and !e.looked or on_screen and e.words == null and e.have != null,
                    .camera => e.needsCamera(),
                    .render => e.needsRender(th.camera_only),
                    .large => unreachable,
                };
                if (!wanted) continue;
                picked[n] = e;
                n += 1;
            };
            if (n > 0) return try th.taskOf(work, picked[0..n]);
        }
    }
    return null;
}

/// The viewer's photo alone when it is to be made, else its neighbours to be made, together;
/// a 1:1 picture always alone (it is long to make, and wanted as soon as it is).
fn nextLarge(th: *Thumbnails) Allocator.Error!?Task {
    var picked: [chunk]*Large = undefined;
    var n: usize = 0;
    var box: [2]u32 = .{ 0, 0 };
    for (th.larges.items, 0..) |l, i| {
        if (!l.wanted or !l.needed()) continue;
        if (n > 0 and (l.full or l.box[0] != box[0] or l.box[1] != box[1])) continue;
        box = l.box;
        picked[n] = l;
        n += 1;
        if (i == 0 or n == chunk or l.full) break;
    }
    if (n == 0) return null;
    const items = try th.gpa.alloc(Task.Item, n);
    for (picked[0..n], items) |l, *it| {
        l.busy = true;
        it.* = .{ .path = l.path, .hint = null, .key = 0 };
    }
    return .{ .gpa = th.gpa, .io = th.io, .reader = th.reader, .dir = th.dir, .developer = th.developer.?, .work = .large, .box = box, .preview = th.camera_only, .given = .now(th.io, .awake), .items = items };
}

fn taskOf(th: *Thumbnails, work: Work, picked: []const *Entry) Allocator.Error!Task {
    const items = try th.gpa.alloc(Task.Item, picked.len);
    for (picked, items) |e, *it| {
        e.busy = true;
        it.* = .{ .path = e.path, .hint = e.hint, .key = e.key, .edit = e.edit };
    }
    return .{ .gpa = th.gpa, .io = th.io, .reader = th.reader, .dir = th.dir, .developer = th.developer.?, .work = work, .items = items };
}

/// Lets go of the thumbnails least recently drawn beyond `max_kept` (they come back from the
/// cache), and of photos of other folders that have none in memory.
fn evict(th: *Thumbnails) void {
    var kept: usize = 0;
    var it = th.entries.valueIterator();
    while (it.next()) |e| kept += @intFromBool(e.*.words != null);
    while (kept > max_kept) : (kept -= 1) {
        var oldest: ?*Entry = null;
        var walk = th.entries.valueIterator();
        while (walk.next()) |e| {
            const x = e.*;
            if (x.words == null or x.busy or x.seen == th.round) continue;
            if (oldest == null or x.seen < oldest.?.seen) oldest = x;
        }
        (oldest orelse break).letGo(th.gpa);
    }
    if (th.entries.count() <= 4 * max_kept) return;
    var gone: std.ArrayList([]const u8) = .empty;
    defer gone.deinit(th.gpa);
    var walk = th.entries.valueIterator();
    while (walk.next()) |e| {
        const x = e.*;
        if (!x.in_folder and !x.busy and x.words == null) gone.append(th.gpa, x.path) catch break;
    }
    for (gone.items) |p| th.free(th.entries.fetchRemove(p).?.value);
}

test {
    _ = @import("tests/thumbnails_test.zig");
}
