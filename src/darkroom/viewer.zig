//! The Library's viewer, a quick look over the Library: the chosen photo floating over the grid,
//! the grid fading behind it as it opens, a bar under it with the photo's histogram, shot and stars, its
//! Info beside it on `I`. With photos picked, those photos side by side, the values of their
//! shots that differ in the accent, the one the keys act on outlined. Fit or 1:1 (`Z`, the
//! wheel, a drag to move), the photos compared moved together unless asked otherwise. It
//! grows out of the photo's cell and goes back into it.
//!
//! Every picture it draws is its own, made at the size drawn (physical pixels) from Bayerz's
//! picture of the photo when made, else from the thumbnail; kept while drawn, let go of a
//! frame after it was last drawn (a frame built may still be on its way to the screen).

const std = @import("std");
const Allocator = std.mem.Allocator;
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Rect = Ui.Rect;
const Painter = Ui.Painter;
const w = bz_ui.widgets;
const scopes = bz_ui.scopes;
const Library = @import("Library.zig");
const Thumbnails = @import("Thumbnails.zig");
const grid = @import("grid.zig");
const shot = @import("shot.zig");
const days = @import("days.zig");
const photo_info = @import("photo_info.zig");
const sources = @import("sources.zig");
const Rating = @import("bz_edit").Sidecar.Rating;

const Viewer = @This();

gpa: Allocator,
/// Pictures made for frames (owned), each let go of a frame after it was last drawn.
pictures: std.ArrayList(*Picture) = .empty,
/// Frames built, for `Picture.drawn`.
frame: u64 = 0,
/// The Info column shown beside the photo (`I`).
info: bool = false,
/// 1:1 (`Z`, the wheel) and where.
zoom: Zoom = .{},
/// Compared photos all 1:1 and moved together; else only the one in the accent.
together: bool = true,
/// Opening (out of the cells) or closing (back into them).
motion: ?Motion = null,
/// What the last frame drew, for the closing: entry, where (logical), its picture.
drawn: [per_page]Drawn = undefined,
drawn_count: usize = 0,
/// The histogram and the other scopes of the photo the keys act on.
scope: ?*scopes.Data = null,
scope_from: usize = 0,
scope_kind: scopes.Kind = .histogram,
/// The photo the keys act on (its path's hash) and since when: looked at long enough, its 1:1
/// picture is made ahead.
looked: u64 = 0,
looked_since: u64 = 0,

/// Photos compared on one page; more go on further pages.
pub const per_page = 9;
/// The longest side asked for 1:1: one or two photos, more.
const full_side = 8192;
const full_side_many = 4096;
/// A photo looked at this long has its 1:1 picture made ahead (and the next one's): flicking
/// through is not held up by pictures it will not zoom into.
const dwell_ns = 400 * std.time.ns_per_ms;
/// Compared photos made ahead at 1:1 at most; more: only the one in the accent.
const ahead_most = 4;
/// Logical pixels.
const info_width = 300;
const hud_height = 64;
const cell_hud_height = 50;
const bar_height = 34;
const hints_height = 16;
const arrow_side = 40;
const veil_alpha = 0xff;
/// The quick look's panels, dark on every theme, on a backdrop near black: the photo stands
/// out, nothing else does.
pub const chrome_theme = Ui.Theme.dark;
pub const veil_color = 0xff141414;
/// The keys' line, straight on the backdrop.
pub const hint_color = chrome_theme.readable(chrome_theme.text_dim, veil_color);
const open_ns = 180 * std.time.ns_per_ms;
const close_ns = 150 * std.time.ns_per_ms;
/// How soon the next frame of a motion is asked for.
const frame_ns = 8 * std.time.ns_per_ms;

pub const Zoom = struct {
    on: bool = false,
    /// Of the photo, 0 to 1 each way: what is in the middle of the view.
    centre: [2]f32 = .{ 0.5, 0.5 },
};

const Motion = struct {
    /// When it began; null: the boxes it goes between are not known yet.
    since: ?u64 = null,
    closing: bool,
};

const Drawn = struct { at: usize, rect: Rect, picture: ?*Picture };

const Picture = struct {
    key: u64,
    words: []u32,
    width: u32,
    height: u32,
    /// The last frame that drew it.
    drawn: u64,
};

/// Words `0xFFRRGGBB`, upright.
pub const Pixels = struct { words: []const u32, width: u32, height: u32 };

/// A photo shown.
pub const Photo = struct {
    /// Its entry in the Library's list.
    at: usize,
    /// Absolute.
    path: []const u8,
    name: []const u8,
    rating: Rating = .none,
    marked: bool = false,
    /// A RAW with the JPEG of its shot.
    jpeg: bool = false,
    shot: shot.Shot = .{},
    /// Seconds by the camera's clock.
    taken: ?i64 = null,
    /// Its thumbnail, standing in until its picture is made.
    thumb: ?Pixels = null,
    /// Its cell in the grid (logical), when on screen: where it grows out of and goes back.
    cell: ?Rect = null,
};

pub const Options = struct {
    /// The Library's box (logical); null: not laid out yet.
    area: ?Rect,
    /// The photo shown, or every photo compared.
    photos: []const Photo,
    /// Of `photos`: the one the keys act on.
    focus: usize = 0,
    /// One photo: where it is in the list (from 1) and how many there are.
    position: [2]usize = .{ 0, 0 },
    previous: bool = false,
    next: bool = false,
    /// One photo: those to make next (absolute paths).
    neighbours: []const []const u8 = &.{},
    /// The photos' disk is not connected: nothing made, nothing rated.
    offline: bool = false,
    /// The Info column's photo (the one the keys act on), when shown.
    info: ?photo_info.Shown = null,
    /// No growing and shrinking (Settings, Animations reduced).
    still: bool = false,
};

pub const Action = union(enum) {
    none,
    previous,
    next,
    close,
    /// Of `photos`: the keys act on it now.
    focus: usize,
    /// Of `photos`: opened in a tab.
    open: usize,
    rate: struct { index: usize, rating: Rating },
    /// Of `photos`: marked, or its mark taken away.
    mark: usize,
};

pub fn init(gpa: Allocator) Viewer {
    return .{ .gpa = gpa };
}

pub fn deinit(v: *Viewer) void {
    v.letGo();
    v.pictures.deinit(v.gpa);
    if (v.scope) |d| v.gpa.destroy(d);
    v.* = undefined;
}

/// What it holds let go of (the viewer closed, between frames).
pub fn letGo(v: *Viewer) void {
    for (v.pictures.items) |p| v.free(p);
    v.pictures.clearRetainingCapacity();
    v.drawn_count = 0;
}

fn free(v: *Viewer, p: *Picture) void {
    v.gpa.free(p.words);
    v.gpa.destroy(p);
}

/// The pictures not drawn by the last frame nor this one let go of.
pub fn sweep(v: *Viewer) void {
    var i: usize = 0;
    while (i < v.pictures.items.len) {
        const p = v.pictures.items[i];
        if (p.drawn + 1 < v.frame) {
            v.free(p);
            _ = v.pictures.swapRemove(i);
        } else i += 1;
    }
}

/// Opening: it grows out of the cells (unless `still`); 1:1 left.
pub fn opened(v: *Viewer, still: bool) void {
    v.motion = if (still) null else .{ .closing = false };
    v.zoom = .{};
    v.looked = 0;
}

/// Closing: true when it goes back into the cells, drawn by `ghost` until it is done.
pub fn closing(v: *Viewer, still: bool) bool {
    if (still or v.drawn_count == 0) {
        v.motion = null;
        return false;
    }
    v.motion = .{ .closing = true };
    return true;
}

/// Going back into the cells (drawn by `ghost`).
pub fn ghosting(v: *const Viewer) bool {
    return if (v.motion) |m| m.closing else false;
}

/// The entries of the photos going back, for their cells.
pub fn ghostEntries(v: *const Viewer, out: []usize) []usize {
    const n = @min(out.len, v.drawn_count);
    for (v.drawn[0..n], out[0..n]) |d, *o| o.* = d.at;
    return out[0..n];
}

/// How far a motion is (0 to 1, eased); 1 when none. Asks for frames while it goes on.
fn progress(v: *Viewer, ui: *Ui, ready: bool) f32 {
    const m = if (v.motion) |*m| m else return 1;
    if (!ready) {
        ui.requestFrame();
        return if (m.closing) 1 else 0;
    }
    const since = m.since orelse blk: {
        m.since = ui.now;
        break :blk ui.now;
    };
    const length: u64 = if (m.closing) close_ns else open_ns;
    const f = @min(1, @as(f32, @floatFromInt(ui.now -| since)) / @as(f32, @floatFromInt(length)));
    // The next frame when the screen can take one: never asked at once, or the window would
    // build frame after frame without showing them.
    if (f < 1) ui.wakeAt(ui.now + frame_ns);
    const e = ease(f);
    return if (m.closing) 1 - e else e;
}

/// Fast out, slow in.
pub fn ease(f: f32) f32 {
    const g = 1 - std.math.clamp(f, 0, 1);
    return 1 - g * g * g;
}

/// The photos of the list, by index of `lib`'s entries: `at`'s neighbours, the next first.
pub fn neighbours(lib: *const Library, at: usize) struct { next: ?usize, previous: ?usize } {
    const entries = lib.entries.items;
    var next: ?usize = null;
    var i = at + 1;
    while (i < entries.len) : (i += 1) if (entries[i].shows()) {
        next = i;
        break;
    };
    var previous: ?usize = null;
    i = at;
    while (i > 0) {
        i -= 1;
        if (entries[i].shows()) {
            previous = i;
            break;
        }
    }
    return .{ .next = next, .previous = previous };
}

/// `at`'s place among the photos shown, from 1, and how many they are.
pub fn position(lib: *const Library, at: usize) [2]usize {
    var out: [2]usize = .{ 0, 0 };
    for (lib.entries.items, 0..) |e, i| if (e.shows()) {
        out[1] += 1;
        if (i <= at) out[0] += 1;
    };
    return out;
}

/// The first or the last photo of the list.
pub fn end(lib: *const Library, last: bool) ?usize {
    const entries = lib.entries.items;
    if (last) {
        var i = entries.len;
        while (i > 0) {
            i -= 1;
            if (entries[i].shows()) return i;
        }
        return null;
    }
    for (entries, 0..) |e, i| if (e.shows()) return i;
    return null;
}

/// How `n` photos of a page are laid out: columns and rows.
pub fn arrangement(n: usize) struct { columns: usize, rows: usize } {
    return switch (n) {
        0, 1 => .{ .columns = 1, .rows = 1 },
        2 => .{ .columns = 2, .rows = 1 },
        3 => .{ .columns = 3, .rows = 1 },
        4 => .{ .columns = 2, .rows = 2 },
        5, 6 => .{ .columns = 3, .rows = 2 },
        else => .{ .columns = 3, .rows = 3 },
    };
}

/// One axis of a photo `length` pixels shown 1:1 in a view `view` pixels long, its point
/// `centre` (0 to 1) in the middle when it can be: the first pixel shown, how many, and how far
/// into the view they begin.
pub fn window(length: u32, span: u32, centre: f32) struct { from: u32, count: u32, at: u32 } {
    if (length <= span) return .{ .from = 0, .count = length, .at = (span - length) / 2 };
    const c = if (std.math.isFinite(centre)) std.math.clamp(centre, 0, 1) else 0.5;
    const want = @round(c * @as(f32, @floatFromInt(length)) - @as(f32, @floatFromInt(span)) / 2);
    const most: f32 = @floatFromInt(length - span);
    return .{ .from = @intFromFloat(std.math.clamp(want, 0, most)), .count = span, .at = 0 };
}

/// The 1:1 picture's centre moved by `by` pixels along a side of `length`, `span` of it seen:
/// at the photo's edge it stays there, so the way back begins at once.
pub fn movedCentre(centre: f32, by: f32, length: u32, span: f32) f32 {
    const l: f32 = @floatFromInt(@max(length, 1));
    if (l <= span) return centre;
    const half = span / 2 / l;
    const c = std.math.clamp(centre, half, 1 - half) + by / l;
    return if (std.math.isFinite(c)) std.math.clamp(c, half, 1 - half) else centre;
}

/// The shot's values a compare shows, in its order.
pub const Field = enum { shutter, aperture, iso, focal };

fn known(s: shot.Shot, f: Field) bool {
    return switch (f) {
        .shutter => s.exposure > 0 and std.math.isFinite(s.exposure),
        .aperture => s.aperture > 0,
        .iso => s.iso > 0,
        .focal => s.focal > 0,
    };
}

fn same(a: shot.Shot, b: shot.Shot, f: Field) bool {
    return switch (f) {
        .shutter => @abs(a.exposure - b.exposure) <= 1e-3 * @max(a.exposure, b.exposure),
        .aperture => a.aperture == b.aperture,
        .iso => a.iso == b.iso,
        .focal => a.focal == b.focal,
    };
}

/// `shots[i]`'s value `f` is known and another photo's known one is not the same.
pub fn differs(shots: []const shot.Shot, i: usize, f: Field) bool {
    if (i >= shots.len or !known(shots[i], f)) return false;
    for (shots, 0..) |s, k| if (k != i and known(s, f) and !same(s, shots[i], f)) return true;
    return false;
}

/// `f` of `s` as written, or null when not known.
fn written(ui: *Ui, s: shot.Shot, f: Field) Ui.Error!?[]const u8 {
    if (!known(s, f)) return null;
    var out: std.Io.Writer.Allocating = .init(ui.arena());
    const dec = ui.options.language.decimal();
    (switch (f) {
        .shutter => shot.seconds(&out.writer, s.exposure, dec),
        .aperture => blk: {
            out.writer.writeAll("f/") catch |e| break :blk e;
            break :blk shot.tenths(&out.writer, s.aperture, dec);
        },
        .iso => out.writer.print("ISO {d}", .{s.iso}),
        .focal => blk: {
            shot.tenths(&out.writer, s.focal, dec) catch |e| break :blk e;
            break :blk out.writer.writeAll(" mm");
        },
    }) catch return error.OutOfMemory;
    return out.written();
}

/// The part `part` (source pixels: x, y, width, height) of `src` into `out`: each pixel the
/// mean of those under it when made smaller by two or more, else between its four nearest;
/// the same size at whole pixels, copied.
pub fn resample(src: []const u32, width: u32, height: u32, part: [4]f32, out: []u32, out_w: u32, out_h: u32) void {
    std.debug.assert(src.len == @as(usize, width) * height and out.len == @as(usize, out_w) * out_h);
    const sx = part[2] / @as(f32, @floatFromInt(out_w));
    const sy = part[3] / @as(f32, @floatFromInt(out_h));
    if (sx == 1 and sy == 1 and @floor(part[0]) == part[0] and @floor(part[1]) == part[1] and part[0] >= 0 and part[1] >= 0 and
        part[0] + part[2] <= @as(f32, @floatFromInt(width)) and part[1] + part[3] <= @as(f32, @floatFromInt(height)))
    {
        const x0: usize = @intFromFloat(part[0]);
        const y0: usize = @intFromFloat(part[1]);
        for (0..out_h) |y| @memcpy(out[y * out_w ..][0..out_w], src[(y0 + y) * width + x0 ..][0..out_w]);
        return;
    }
    if (sx >= 2 and sy >= 2) return boxed(src, width, height, part, out, out_w, out_h, sx, sy);
    between(src, width, height, part, out, out_w, out_h);
}

/// Made smaller: each pixel the mean of the source pixels it covers.
fn boxed(src: []const u32, width: u32, height: u32, part: [4]f32, out: []u32, out_w: u32, out_h: u32, sx: f32, sy: f32) void {
    for (0..out_h) |y| {
        const fy0 = part[1] + @as(f32, @floatFromInt(y)) * sy;
        const ya: usize = @intFromFloat(std.math.clamp(@floor(fy0), 0, @as(f32, @floatFromInt(height - 1))));
        const yb: usize = @intFromFloat(std.math.clamp(@floor(fy0 + sy), @as(f32, @floatFromInt(ya + 1)), @as(f32, @floatFromInt(height))));
        for (0..out_w) |x| {
            const fx0 = part[0] + @as(f32, @floatFromInt(x)) * sx;
            const xa: usize = @intFromFloat(std.math.clamp(@floor(fx0), 0, @as(f32, @floatFromInt(width - 1))));
            const xb: usize = @intFromFloat(std.math.clamp(@floor(fx0 + sx), @as(f32, @floatFromInt(xa + 1)), @as(f32, @floatFromInt(width))));
            var sum: [3]u32 = .{ 0, 0, 0 };
            for (ya..yb) |yy| for (src[yy * width + xa .. yy * width + xb]) |px| {
                sum[0] += px >> 16 & 0xff;
                sum[1] += px >> 8 & 0xff;
                sum[2] += px & 0xff;
            };
            const n: u32 = @intCast((yb - ya) * (xb - xa));
            out[y * out_w + x] = 0xff000000 | (sum[0] + n / 2) / n << 16 | (sum[1] + n / 2) / n << 8 | (sum[2] + n / 2) / n;
        }
    }
}

/// `src` (words, `width` × `height`) into `out` (`out_w` × `out_h`), each pixel between its
/// four nearest.
pub fn bilinear(src: []const u32, width: u32, height: u32, out: []u32, out_w: u32, out_h: u32) void {
    std.debug.assert(src.len == @as(usize, width) * height and out.len == @as(usize, out_w) * out_h);
    between(src, width, height, .{ 0, 0, @floatFromInt(width), @floatFromInt(height) }, out, out_w, out_h);
}

/// The part of `src` into `out`, each pixel between its four nearest.
fn between(src: []const u32, width: u32, height: u32, part: [4]f32, out: []u32, out_w: u32, out_h: u32) void {
    const sx = part[2] / @as(f32, @floatFromInt(out_w));
    const sy = part[3] / @as(f32, @floatFromInt(out_h));
    const max_x: f32 = @floatFromInt(width - 1);
    const max_y: f32 = @floatFromInt(height - 1);
    for (0..out_h) |y| {
        const fy = std.math.clamp(part[1] + (@as(f32, @floatFromInt(y)) + 0.5) * sy - 0.5, 0, max_y);
        const y0: usize = @intFromFloat(@floor(fy));
        const y1 = @min(y0 + 1, height - 1);
        const ty = fy - @as(f32, @floatFromInt(y0));
        for (0..out_w) |x| {
            const fx = std.math.clamp(part[0] + (@as(f32, @floatFromInt(x)) + 0.5) * sx - 0.5, 0, max_x);
            const x0: usize = @intFromFloat(@floor(fx));
            const x1 = @min(x0 + 1, width - 1);
            const tx = fx - @as(f32, @floatFromInt(x0));
            const a = src[y0 * width + x0];
            const b = src[y0 * width + x1];
            const c = src[y1 * width + x0];
            const d = src[y1 * width + x1];
            var word: u32 = 0xff000000;
            inline for (.{ 16, 8, 0 }) |shift| {
                const top = lerp(channel(a, shift), channel(b, shift), tx);
                const bottom = lerp(channel(c, shift), channel(d, shift), tx);
                const value: u32 = @intFromFloat(@round(std.math.clamp(lerp(top, bottom, ty), 0, 255)));
                word |= value << shift;
            }
            out[y * out_w + x] = word;
        }
    }
}

fn channel(word: u32, comptime shift: u5) f32 {
    return @floatFromInt(word >> shift & 0xff);
}

fn lerp(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}

fn lerpRect(a: Rect, b: Rect, t: f32) Rect {
    return .{ .x = lerp(a.x, b.x, t), .y = lerp(a.y, b.y, t), .w = lerp(a.w, b.w, t), .h = lerp(a.h, b.h, t) };
}

/// `width` × `height` as large as fits in `box` (logical), centred.
fn fitted(width: u32, height: u32, box: Rect) Rect {
    const sw: f32 = @floatFromInt(@max(width, 1));
    const sh: f32 = @floatFromInt(@max(height, 1));
    const f = @min(box.w / sw, box.h / sh);
    const fw = @max(1, sw * f);
    const fh = @max(1, sh * f);
    return .{ .x = box.x + @round((box.w - fw) / 2), .y = box.y + @round((box.h - fh) / 2), .w = fw, .h = fh };
}

/// A picture made `width` × `height` from `key`'s source: the one made already for that key,
/// else a new one (`fresh`, to be filled).
pub fn pictureOf(v: *Viewer, key: u64, width: u32, height: u32) Allocator.Error!struct { p: *Picture, fresh: bool } {
    for (v.pictures.items) |p| if (p.key == key and p.width == width and p.height == height) {
        p.drawn = v.frame;
        return .{ .p = p, .fresh = false };
    };
    try v.pictures.ensureUnusedCapacity(v.gpa, 1);
    const p = try v.gpa.create(Picture);
    errdefer v.gpa.destroy(p);
    p.* = .{ .key = key, .words = try v.gpa.alloc(u32, @as(usize, width) * height), .width = width, .height = height, .drawn = v.frame };
    v.pictures.appendAssumeCapacity(p);
    return .{ .p = p, .fresh = true };
}

fn keyOf(src: []const u32, parts: anytype) u64 {
    var h: std.hash.Wyhash = .init(0);
    h.update(std.mem.asBytes(&@intFromPtr(src.ptr)));
    h.update(std.mem.asBytes(&src.len));
    h.update(std.mem.asBytes(&parts));
    return h.final();
}

/// What a photo's box shows: a picture of ours and where in the box (logical).
const Shown = struct { picture: *Picture, at: Rect, full: ?[2]u32 = null };

/// Which side of its box a photo compared keeps to: towards the page's middle.
const Lean = enum { start, middle, end };

/// The side the photo at `k` of `n` (columns or rows) keeps to: the first half towards the
/// end, the second towards the start, the middle one centred.
pub fn leanOf(k: usize, n: usize) Lean {
    if (n < 2 or 2 * k + 1 == n) return .middle;
    return if (2 * k + 1 < n) .end else .start;
}

/// The 1:1 box asked for when `count` photos are shown.
fn fullBox(count: usize) [2]u32 {
    const side: u32 = if (count <= 2) full_side else full_side_many;
    return .{ side, side };
}

/// The picture for `ph` in `box` (logical, last frame's): 1:1 around the zoom's centre when
/// `zoomed` and the picture made for that is there, else the whole photo fitted.
fn shownIn(v: *Viewer, th: *Thumbnails, ph: Photo, box: Rect, scale: f32, zoomed: bool, full: [2]u32, lean: [2]Lean) Allocator.Error!?Shown {
    var src: Pixels = undefined;
    var is_full = false;
    const big = th.largeOf(ph.path, true);
    if (zoomed and big != null and big.?.made[0] == full[0] and big.?.made[1] == full[1]) {
        src = pixelsOf(big.?);
        is_full = true;
    } else if (th.large(ph.path)) |l| {
        src = pixelsOf(l);
    } else if (ph.thumb) |t| {
        src = t;
    } else return null;
    if (src.width == 0 or src.height == 0 or src.words.len != @as(usize, src.width) * src.height) return null;
    const vw: u32 = @intFromFloat(@max(1, @round(box.w * scale)));
    const vh: u32 = @intFromFloat(@max(1, @round(box.h * scale)));
    if (is_full) {
        const wx = window(src.width, vw, v.zoom.centre[0]);
        const wy = window(src.height, vh, v.zoom.centre[1]);
        const got = try v.pictureOf(keyOf(src.words, [4]u32{ wx.from, wy.from, 1, 0 }), wx.count, wy.count);
        if (got.fresh) resample(src.words, src.width, src.height, .{ @floatFromInt(wx.from), @floatFromInt(wy.from), @floatFromInt(wx.count), @floatFromInt(wy.count) }, got.p.words, wx.count, wy.count);
        return .{
            .picture = got.p,
            .at = .{ .x = @as(f32, @floatFromInt(wx.at)) / scale, .y = @as(f32, @floatFromInt(wy.at)) / scale, .w = @as(f32, @floatFromInt(wx.count)) / scale, .h = @as(f32, @floatFromInt(wy.count)) / scale },
            .full = .{ src.width, src.height },
        };
    }
    var at = fitted(src.width, src.height, .{ .w = box.w, .h = box.h });
    at.x = switch (lean[0]) {
        .start => 0,
        .middle => at.x,
        .end => box.w - at.w,
    };
    at.y = switch (lean[1]) {
        .start => 0,
        .middle => at.y,
        .end => box.h - at.h,
    };
    const tw: u32 = @intFromFloat(@max(1, @round(at.w * scale)));
    const tht: u32 = @intFromFloat(@max(1, @round(at.h * scale)));
    const got = try v.pictureOf(keyOf(src.words, [4]u32{ src.width, src.height, 0, 0 }), tw, tht);
    if (got.fresh) resample(src.words, src.width, src.height, .{ 0, 0, @floatFromInt(src.width), @floatFromInt(src.height) }, got.p.words, tw, tht);
    return .{ .picture = got.p, .at = at };
}

fn pixelsOf(l: *const Thumbnails.Large) Pixels {
    return .{ .words = l.words.?, .width = l.width, .height = l.height };
}

/// Null when the photo the keys act on (`path`) has been looked at long enough, at `now`, for
/// its 1:1 picture to be made ahead; else when it will have been.
pub fn lookedAt(v: *Viewer, now: u64, path: []const u8) ?u64 {
    const key = std.hash.Wyhash.hash(0, path) | 1;
    if (key != v.looked) {
        v.looked = key;
        v.looked_since = now;
    }
    const at = v.looked_since + dwell_ns;
    return if (now >= at) null else at;
}

/// The scopes of `px`, counted again only for other pixels.
fn countScopes(v: *Viewer, px: Pixels) Allocator.Error!void {
    if (px.words.len != @as(usize, px.width) * px.height or px.width == 0 or px.width >= 1 << 16) return;
    const from = @intFromPtr(px.words.ptr) ^ px.words.len;
    if (v.scope != null and v.scope_from == from) return;
    const d = v.scope orelse try v.gpa.create(scopes.Data);
    v.scope = d;
    d.count(px.words, px.width, px.height);
    v.scope_from = from;
}

fn photoId(id: Id, k: usize) Id {
    return Id.from(id, @src(), k);
}

/// The viewer over the Library's box `o.area`: one photo, or the photos compared.
pub fn view(v: *Viewer, ui: *Ui, id: Id, th: *Thumbnails, o: Options) Ui.Error!Action {
    v.frame += 1;
    v.sweep();
    const own = ui.theme;
    ui.theme = chrome_theme;
    defer ui.theme = own;
    const t = &ui.theme;
    const area = o.area orelse {
        ui.requestFrame();
        return .none;
    };
    if (o.photos.len == 0) return .none;
    const scale = ui.geometry.scale.factor();
    const single = o.photos.len == 1;
    const focus = @min(o.focus, o.photos.len - 1);
    const page = if (single) 0 else focus / per_page;
    const pages = (o.photos.len + per_page - 1) / per_page;
    const first = page * per_page;
    const shown = o.photos[first..@min(first + per_page, o.photos.len)];
    const full = fullBox(shown.len);
    var action: Action = .none;

    // The pictures wanted: those shown at their boxes' size (the 1:1 one first when zoomed),
    // the neighbours next at the same size; then, once the photo has been looked at a while,
    // the 1:1 pictures not shown yet (the next photo's too), so 1:1 is there when asked.
    var ready = true;
    {
        const a = ui.arena();
        var wants: std.ArrayList(Thumbnails.Want) = .empty;
        var ahead: std.ArrayList(Thumbnails.Want) = .empty;
        var box: ?[2]u32 = null;
        for (shown, 0..) |ph, k| {
            const r = ui.interaction(photoId(id, first + k)).rect orelse {
                ready = false;
                continue;
            };
            const b: [2]u32 = .{ @intFromFloat(@max(1, @round(r.w * scale))), @intFromFloat(@max(1, @round(r.h * scale))) };
            box = box orelse b;
            const big: Thumbnails.Want = .{ .path = ph.path, .box = full, .full = true };
            if (v.zoomedAt(first + k, focus, single)) {
                try wants.append(a, big);
            } else if (v.wouldZoom(first + k, focus, single) and (shown.len <= ahead_most or first + k == focus)) try ahead.append(a, big);
            try wants.append(a, .{ .path = ph.path, .box = b });
        }
        if (box) |b| for (o.neighbours) |p| try wants.append(a, .{ .path = p, .box = b });
        const wait = v.lookedAt(ui.now, o.photos[focus].path);
        if (wait) |at| ui.wakeAt(at);
        if (!o.offline and v.motion == null and wait == null) {
            try wants.appendSlice(a, ahead.items);
            if (o.neighbours.len > 0) try wants.append(a, .{ .path = o.neighbours[0], .box = full, .full = true });
        }
        if (!o.offline and wants.items.len > 0) try th.wantLarges(wants.items);
    }
    // The histogram of the photo the keys act on, from its best picture (the fitted one: a
    // 1:1 one is many times the pixels to count).
    {
        const ph = o.photos[focus];
        if (th.large(ph.path)) |l| try v.countScopes(pixelsOf(l)) else if (ph.thumb) |x| try v.countScopes(x);
    }
    const p = v.progress(ui, ready);
    if (v.motion) |m| if (!m.closing and p >= 1 and m.since != null) {
        v.motion = null;
    };
    const chrome = v.motion == null;

    const veil = (veil_color & 0xffffff) | @as(u32, @intFromFloat(@round(veil_alpha * p))) << 24;
    try ui.open(id, .{
        .width = .px(area.w),
        .height = .px(area.h),
        .float = .{ .anchor = .{ .rect = area }, .at = .{ .start, .start }, .pivot = .{ .start, .start } },
        .fill = veil,
        .hit = true,
        .scrollable = true,
        .direction = .column,
        .gap = 10,
        .padding = .{ .left = 14, .right = 14, .top = 10, .bottom = 10 },
    });
    // The top line: where it is, and the close button.
    try ui.open(.none, .{ .width = .fill, .height = .px(30), .direction = .row, .align_y = .center, .gap = 8 });
    try ui.leaf(.none, .{ .width = .px(30) });
    try ui.leaf(.none, .{ .width = .fill });
    if (chrome) {
        const label = if (single)
            try ui.format(.viewer_position, &.{ try ui.print("{d}", .{o.position[0]}), try ui.print("{d}", .{o.position[1]}) })
        else if (pages > 1)
            try ui.format(.viewer_compared_page, &.{ try ui.print("{d}", .{o.photos.len}), try ui.print("{d}", .{page + 1}), try ui.print("{d}", .{pages}) })
        else
            try ui.format(.viewer_compared, &.{try ui.print("{d}", .{o.photos.len})});
        try ui.open(.none, .{ .fill = t.panel, .radius = 11, .border = 1, .border_color = t.divider, .padding = .{ .left = 12, .right = 12, .top = 3, .bottom = 3 } });
        try ui.text(.none, label, .{ .size = t.small_size, .color = t.text_dim });
        ui.close();
    }
    try ui.leaf(.none, .{ .width = .fill });
    if (chrome) {
        if (try roundButton(ui, Id.from(id, @src(), 0), paintClose, .{ .str = .viewer_close }, true, 30)) action = .close;
    } else try ui.leaf(.none, .{ .width = .px(30), .height = .px(30) });
    ui.close();

    // The photos, the arrows beside one, the Info column.
    try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .row, .gap = 12, .align_y = .center });
    if (single) {
        if (chrome) {
            if (try roundButton(ui, Id.from(id, @src(), 0), paintBefore, try w.withKey(ui, .{ .str = .viewer_previous }, .{ .str = .key_left }), o.previous, arrow_side)) action = .previous;
        } else try ui.leaf(.none, .{ .width = .px(arrow_side), .height = .px(arrow_side) });
    }
    v.drawn_count = 0;
    const arr = arrangement(shown.len);
    try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column, .gap = 18 });
    for (0..arr.rows) |row| {
        try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .row, .gap = 22 });
        for (0..arr.columns) |col| {
            const k = row * arr.columns + col;
            if (k >= shown.len) {
                try ui.leaf(.none, .{ .width = .fill, .height = .fill });
                continue;
            }
            const index = first + k;
            const lean: [2]Lean = .{ leanOf(col, arr.columns), leanOf(row, arr.rows) };
            if (try v.cell(ui, id, th, o, index, focus, single, full, p, chrome, scale, lean)) |a| action = a;
        }
        ui.close();
    }
    ui.close();
    if (single) {
        if (chrome) {
            if (try roundButton(ui, Id.from(id, @src(), 0), paintAfter, try w.withKey(ui, .{ .str = .viewer_next }, .{ .str = .key_right }), o.next, arrow_side)) action = .next;
        } else try ui.leaf(.none, .{ .width = .px(arrow_side), .height = .px(arrow_side) });
    }
    if (v.info) {
        try ui.open(.none, .{ .width = .px(info_width), .height = .fill, .direction = .column, .fill = t.panel, .radius = 10, .border = 1, .border_color = t.divider, .clip = true });
        if (chrome) {
            // Its close: a round button on the column's top corner (I and Esc close it too).
            try ui.open(.none, .{ .width = .fill, .direction = .row, .padding = .{ .top = 8, .right = 8 } });
            try ui.leaf(.none, .{ .width = .fill });
            if (try roundButton(ui, Id.from(id, @src(), 0), paintClose, .{ .str = .viewer_info_close }, true, 26)) v.info = false;
            ui.close();
        }
        if (chrome) if (try photo_info.tab(ui, Id.from(id, @src(), 0), o.info, &v.scope_kind, v.scope)) |given| if (!o.offline) {
            action = .{ .rate = .{ .index = focus, .rating = given } };
        };
        ui.close();
    }
    ui.close();

    // Under the photos: the bar of the one shown, or of the compare; the keys.
    if (single) {
        try ui.open(.none, .{ .width = .fill, .height = .px(hud_height), .direction = .row, .align_x = .center });
        if (chrome) if (try v.hud(ui, id, o.photos[0], o.offline)) |a| {
            action = switch (a) {
                .rate => |r| .{ .rate = .{ .index = 0, .rating = r.rating } },
                else => a,
            };
        };
        ui.close();
    } else {
        try ui.open(.none, .{ .width = .fill, .height = .px(bar_height), .direction = .row, .align_x = .center });
        if (chrome) try v.compareBar(ui, id);
        ui.close();
    }
    try ui.open(.none, .{ .width = .fill, .height = .px(hints_height), .direction = .row, .align_x = .center });
    if (chrome) try ui.text(.none, .{ .str = if (!single) .viewer_compare_keys else if (grid.pictureFormat(o.photos[0].name) != null) .viewer_picture_keys else .viewer_keys }, .{ .size = t.small_size, .color = hint_color });
    ui.close();
    ui.close();

    return action;
}

/// Whether the photo `index` (of the photos) is shown 1:1.
fn zoomedAt(v: *const Viewer, index: usize, focus: usize, single: bool) bool {
    return v.zoom.on and v.wouldZoom(index, focus, single);
}

/// Whether the photo `index` would be shown 1:1 were 1:1 asked for.
fn wouldZoom(v: *const Viewer, index: usize, focus: usize, single: bool) bool {
    return single or v.together or index == focus;
}

/// One photo's box: the photo (and under it, when compared, its name, stars and shot).
fn cell(v: *Viewer, ui: *Ui, id: Id, th: *Thumbnails, o: Options, index: usize, focus: usize, single: bool, full: [2]u32, p: f32, chrome: bool, scale: f32, lean: [2]Lean) Ui.Error!?Action {
    const t = &ui.theme;
    const ph = o.photos[index];
    var action: ?Action = null;
    const pid = photoId(id, index);
    const in = ui.interaction(pid);
    const zoomed = v.zoomedAt(index, focus, single);
    var paint: PhotoPaint = .{ .shadow = t.shadow, .outline = if (!single and index == focus) t.accent else 0, .t = p };
    // The bar under a photo compared as wide as the photo fitted.
    var under: ?f32 = null;
    if (in.rect) |r| {
        if (try v.shownIn(th, ph, r, scale, zoomed, full, lean)) |s| {
            paint.words = s.picture.words;
            paint.width = s.picture.width;
            paint.height = s.picture.height;
            paint.at = s.at;
            if (s.full == null) under = @max(s.at.w, 240);
            if (v.motion != null) paint.from = ph.cell;
            if (v.drawn_count < v.drawn.len) {
                v.drawn[v.drawn_count] = .{ .at = ph.at, .rect = .{ .x = r.x + s.at.x, .y = r.y + s.at.y, .w = s.at.w, .h = s.at.h }, .picture = s.picture };
                v.drawn_count += 1;
            }
            // Dragged while 1:1: moved.
            if (s.full) |f| if (in.held and (in.drag.x != 0 or in.drag.y != 0)) {
                v.zoom.centre[0] = movedCentre(v.zoom.centre[0], -in.drag.x * scale, f[0], r.w * scale);
                v.zoom.centre[1] = movedCentre(v.zoom.centre[1], -in.drag.y * scale, f[1], r.h * scale);
                ui.requestFrame();
            };
            // Two fingers on a touchpad: moved too, going on a little when they lift.
            if (in.fingers and in.steps.y == 0) if (s.full) |f| {
                const was = v.zoom.centre;
                v.zoom.centre[0] = movedCentre(was[0], in.scroll.x * scale, f[0], r.w * scale);
                v.zoom.centre[1] = movedCentre(was[1], in.scroll.y * scale, f[1], r.h * scale);
                if (std.meta.eql(was, v.zoom.centre)) ui.endCoast(pid) else ui.requestFrame();
            } else ui.endCoast(pid);
            // The wheel up, or fingers spread: 1:1 at the pointer; the other way fitted.
            var nearer = -in.steps.y;
            if (ui.zoom()) |z| if (r.contains(.{ .x = z.pos.x, .y = z.pos.y })) {
                nearer = if (z.factor > 1) 1 else if (z.factor < 1) -1 else 0;
            };
            if (chrome and nearer != 0) {
                if (nearer > 0 and !v.zoom.on) {
                    if (ui.pointerPos()) |q| v.zoom.centre = .{
                        std.math.clamp((q.x - r.x - s.at.x) / @max(1, s.at.w), 0, 1),
                        std.math.clamp((q.y - r.y - s.at.y) / @max(1, s.at.h), 0, 1),
                    };
                    v.zoom.on = true;
                    if (!single and !v.together and index != focus) action = .{ .focus = index };
                } else if (nearer < 0) v.zoom.on = false;
                ui.requestFrame();
            }
        }
    } else ui.requestFrame();
    if (chrome) {
        if (in.clicks == 2 and in.button == .left) {
            action = .{ .open = index };
        } else if (in.clicks == 1 and in.button == .left and !single and index != focus) action = .{ .focus = index };
    }

    const side: Ui.Align = switch (lean[0]) {
        .start => .start,
        .middle => .center,
        .end => .end,
    };
    try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column, .gap = 6, .align_x = if (zoomed) .center else side });
    const making = zoomed and !o.offline and blk: {
        const l = th.largeOf(ph.path, true) orelse break :blk true;
        break :blk l.made[0] != full[0] or l.made[1] != full[1];
    };
    try ui.leaf(pid, .{
        .width = .fill,
        .height = .fill,
        .hit = true,
        .scrollable = true,
        .cursor = if (zoomed and !making) (if (in.held) .grabbing else .grab) else null,
        .paint = try ui.paintWith(PhotoPaint, paint, paintPhoto),
    });
    if (chrome) try w.tooltip(ui, pid, .{ .str = if (single) .viewer_tip else .viewer_compare_tip });
    if (!single) {
        try ui.open(.none, .{ .width = if (under) |x| .px(x) else .fill, .height = .px(cell_hud_height), .direction = .column, .gap = 2, .fill = if (chrome) t.panel else 0, .radius = 6, .border = if (chrome) 1 else 0, .border_color = if (index == focus) t.accent else t.divider, .padding = .{ .left = 10, .right = 10, .top = 6, .bottom = 4 } });
        if (chrome) {
            try ui.open(.none, .{ .width = .fill, .direction = .row, .align_y = .center, .gap = 6 });
            try ui.textIn(.none, .{ .data = ph.name }, .{ .size = t.text_size, .weight = if (index == focus) .semibold else .regular, .color = t.text }, .{ .width = .fill, .clip = true });
            if (grid.pictureFormat(ph.name)) |f| try grid.formatTag(ui, f);
            if (ph.jpeg) try grid.jpegTag(ui, Id.from(pid, @src(), 0));
            if (making) try ui.text(.none, .{ .str = .viewer_making_full }, .{ .size = t.small_size, .color = t.text_dim });
            try ui.open(.none, .{ .direction = .row, .gap = grid.Stars.spacing, .align_y = .center });
            if (try grid.starRow(ui, Id.from(pid, @src(), 0), ph.rating, t.text_dim)) |given| if (!o.offline) {
                action = .{ .rate = .{ .index = index, .rating = given } };
            };
            ui.close();
            ui.close();
            try v.values(ui, o.photos, index);
        }
        ui.close();
    }
    ui.close();
    return action;
}

/// The photo `index`'s shutter, aperture, ISO and focal length, those that differ from the
/// other photos' in the accent.
fn values(v: *const Viewer, ui: *Ui, photos: []const Photo, index: usize) Ui.Error!void {
    _ = v;
    const t = &ui.theme;
    var shots: [per_page * 8]shot.Shot = undefined;
    const n = @min(photos.len, shots.len);
    for (photos[0..n], shots[0..n]) |ph, *s| s.* = ph.shot;
    try ui.open(.none, .{ .direction = .row, .gap = 0, .align_y = .center });
    var any = false;
    for (std.enums.values(Field)) |f| {
        const text = try written(ui, photos[index].shot, f) orelse continue;
        if (any) try ui.text(.none, .{ .data = "  ·  " }, .{ .size = t.small_size, .color = t.text_off });
        any = true;
        const odd = index < n and differs(shots[0..n], index, f);
        try ui.text(.none, .{ .data = text }, .{ .size = t.small_size, .weight = if (odd) .semibold else .regular, .color = if (odd) t.accent else t.text });
    }
    if (!any) try ui.text(.none, .{ .str = .viewer_no_shot }, .{ .size = t.small_size, .color = t.text_dim });
    ui.close();
}

/// The bar under one photo: its histogram, name, day, shot, stars, mark, Info and Open.
fn hud(v: *Viewer, ui: *Ui, id: Id, ph: Photo, offline: bool) Ui.Error!?Action {
    const t = &ui.theme;
    var action: ?Action = null;
    try ui.open(.none, .{ .height = .fill, .direction = .row, .align_y = .center, .gap = 14, .fill = t.panel, .radius = 10, .border = 1, .border_color = t.divider, .padding = .{ .left = 8, .right = 14 } });
    try ui.leaf(.none, .{ .width = .px(118), .height = .px(hud_height - 16), .fill = t.workspace, .radius = t.radius_sm, .paint = try ui.paintWith(Histogram, try Histogram.of(ui, v.scope), paintHistogram) });
    // Name and day; the shot.
    try ui.open(.none, .{ .direction = .column, .gap = 4 });
    try ui.open(.none, .{ .direction = .row, .gap = 10, .align_y = .center });
    try ui.text(.none, .{ .data = ph.name }, .{ .size = t.text_size, .weight = .semibold, .color = t.text });
    const format = grid.pictureFormat(ph.name);
    if (format) |f| try grid.formatTag(ui, f);
    if (ph.jpeg) try grid.jpegTag(ui, Id.from(id, @src(), 0));
    if (ph.taken) |secs| {
        const day = @divFloor(secs, std.time.s_per_day);
        const date = try ui.resolve(try days.date(ui, day, true));
        try ui.text(.none, .{ .data = try ui.print("{s} · {s}", .{ date, try days.hours(ui, secs, secs) }) }, .{ .size = t.small_size, .color = t.text_dim });
    }
    ui.close();
    var line: std.Io.Writer.Allocating = .init(ui.arena());
    for ([_][]const u8{ ph.shot.camera, ph.shot.lens }) |s| if (s.len > 0) {
        if (line.written().len > 0) line.writer.writeAll("  ·  ") catch return error.OutOfMemory;
        line.writer.writeAll(s) catch return error.OutOfMemory;
    };
    for (std.enums.values(Field)) |f| if (try written(ui, ph.shot, f)) |s| {
        if (line.written().len > 0) line.writer.writeAll("  ·  ") catch return error.OutOfMemory;
        line.writer.writeAll(s) catch return error.OutOfMemory;
    };
    try ui.text(.none, if (line.written().len > 0) .{ .data = line.written() } else .{ .str = .viewer_no_shot }, .{ .size = t.text_size, .color = if (line.written().len > 0) t.text else t.text_dim });
    ui.close();
    try ui.leaf(.none, .{ .width = .px(8) });
    // Stars and mark; Info and Open.
    try ui.open(.none, .{ .direction = .column, .gap = 4, .align_x = .end });
    try ui.open(.none, .{ .direction = .row, .gap = 6, .align_y = .center });
    try ui.open(.none, .{ .direction = .row, .gap = grid.Stars.spacing, .align_y = .center });
    if (try grid.starRow(ui, Id.from(id, @src(), 0), ph.rating, t.text_dim)) |given| if (!offline) {
        action = .{ .rate = .{ .index = 0, .rating = given } };
    };
    ui.close();
    if (ph.rating == .rejected) try ui.text(.none, .{ .str = .rating_rejected }, .{ .size = t.small_size, .color = t.text });
    if (try w.iconButton(ui, Id.from(id, @src(), 0), if (ph.marked) sources.paintBookmarked else sources.paintBookmark, .{ .tip = .{ .str = if (ph.marked) .chosen_unmark_tip else .chosen_mark_tip }, .accent = ph.marked, .enabled = !offline })) action = .{ .mark = 0 };
    ui.close();
    try ui.open(.none, .{ .direction = .row, .gap = 4, .align_y = .center });
    if (try w.iconButton(ui, Id.from(id, @src(), 0), grid.paintInfo, .{ .tip = .{ .str = .viewer_info }, .accent = v.info })) {
        v.info = !v.info;
        ui.requestFrame();
    }
    if (try w.iconButton(ui, Id.from(id, @src(), 0), paintZoom, .{ .tip = .{ .str = .viewer_zoom }, .accent = v.zoom.on })) {
        v.zoom.on = !v.zoom.on;
        ui.requestFrame();
    }
    // Nothing to develop in a picture that is not a RAW.
    if (format == null) {
        const open_id = Id.from(id, @src(), 0);
        if (try w.button(ui, open_id, .{ .str = .viewer_open }, .{ .kind = .ghost })) action = .{ .open = 0 };
        try w.tooltip(ui, open_id, .{ .str = .viewer_open_tip });
    }
    ui.close();
    ui.close();
    ui.close();
    return action;
}

/// The bar under the photos compared: 1:1 together or alone, Info.
fn compareBar(v: *Viewer, ui: *Ui, id: Id) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .height = .fill, .direction = .row, .align_y = .center, .gap = 6, .fill = t.panel, .radius = bar_height / 2, .border = 1, .border_color = t.divider, .padding = .{ .left = 10, .right = 10 } });
    if (try w.iconButton(ui, Id.from(id, @src(), 0), paintZoom, .{ .tip = .{ .str = .viewer_zoom }, .accent = v.zoom.on })) {
        v.zoom.on = !v.zoom.on;
        ui.requestFrame();
    }
    const tid = Id.from(id, @src(), 0);
    if (try w.button(ui, tid, .{ .str = .viewer_together }, .{ .kind = .ghost })) {
        v.together = !v.together;
        ui.requestFrame();
    }
    try w.tooltip(ui, tid, .{ .str = .viewer_together_tip });
    try ui.leaf(.none, .{ .width = .px(18), .height = .px(18), .paint = try ui.paintWith(u32, if (v.together) t.accent else t.text_off, paintLinked) });
    if (try w.iconButton(ui, Id.from(id, @src(), 0), grid.paintInfo, .{ .tip = .{ .str = .viewer_info }, .accent = v.info })) {
        v.info = !v.info;
        ui.requestFrame();
    }
    ui.close();
}

/// The photos going back into their cells (`cells`, as `ghostEntries` gave them), the veil
/// fading; nothing to press. False once done: the viewer is closed.
pub fn ghost(v: *Viewer, ui: *Ui, id: Id, area: ?Rect, cells: []const ?Rect) Ui.Error!bool {
    if (!v.ghosting()) return false;
    v.frame += 1;
    const t = &ui.theme;
    const p = v.progress(ui, true);
    const m = v.motion.?;
    if (m.since) |since| if (ui.now -| since >= close_ns) {
        v.motion = null;
        return false;
    };
    const a = area orelse return true;
    const veil = (veil_color & 0xffffff) | @as(u32, @intFromFloat(@round(veil_alpha * p))) << 24;
    try ui.open(id, .{ .width = .px(a.w), .height = .px(a.h), .float = .{ .anchor = .{ .rect = a }, .at = .{ .start, .start }, .pivot = .{ .start, .start } }, .fill = veil });
    for (v.drawn[0..v.drawn_count], 0..) |d, k| {
        const pic = d.picture orelse continue;
        pic.drawn = v.frame;
        const to = if (k < cells.len) cells[k] else null;
        // Shrunk back into its cell, or only faded when its cell is not on screen.
        const r = if (to) |c| lerpRect(fitted(pic.width, pic.height, c), d.rect, p) else d.rect;
        if (to == null and p < 0.5) continue;
        try ui.leaf(.none, .{
            .width = .px(r.w),
            .height = .px(r.h),
            .float = .{ .anchor = .{ .rect = r }, .at = .{ .start, .start }, .pivot = .{ .start, .start } },
            .paint = try ui.paintWith(PhotoPaint, .{ .words = pic.words, .width = pic.width, .height = pic.height, .at = .{ .w = r.w, .h = r.h }, .shadow = t.shadow, .t = 1 }, paintPhoto),
        });
    }
    ui.close();
    return true;
}

const PhotoPaint = struct {
    words: ?[]const u32 = null,
    width: u32 = 0,
    height: u32 = 0,
    /// Where it lies in the box (logical, from its corner).
    at: Rect = .{},
    /// Where it grows out of (logical, the window's), `t` of the way.
    from: ?Rect = null,
    t: f32 = 1,
    shadow: u32,
    /// The accent around the photo the keys act on; 0: none.
    outline: u32 = 0,
};

fn paintPhoto(v: *const PhotoPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const words = v.words orelse return;
    var r: Rect = .{ .x = a.x + v.at.x, .y = a.y + v.at.y, .w = v.at.w, .h = v.at.h };
    if (v.from) |f| r = lerpRect(fitted(v.width, v.height, f), r, v.t);
    // A soft shadow: rings fainter outwards, a little below.
    const base = v.shadow >> 24;
    var k: f32 = 1;
    while (k <= 8) : (k += 1) {
        const alpha: u32 = @intFromFloat(@as(f32, @floatFromInt(base)) * 1.6 / k);
        try p.rect(.{ .x = r.x - k, .y = r.y - k + 3, .w = r.w + 2 * k, .h = r.h + 2 * k }, (v.shadow & 0xffffff) | @as(u32, @min(alpha, 255)) << 24, k + 2, 1);
    }
    try p.image(r, v.width, v.height, words);
    if (v.outline != 0) try p.rect(.{ .x = r.x - 3, .y = r.y - 3, .w = r.w + 6, .h = r.h + 6 }, v.outline, 3, 2);
}

/// A histogram's three channels, copied for the frame.
const Histogram = struct {
    counts: ?*const [3][256]u32,
    trace: u32,

    fn of(ui: *Ui, d: ?*const scopes.Data) Allocator.Error!Histogram {
        const t = &ui.theme;
        const data = d orelse return .{ .counts = null, .trace = t.text };
        const c = try ui.arena().create([3][256]u32);
        c.* = data.histogram;
        return .{ .counts = c, .trace = t.text };
    }
};

fn paintHistogram(v: *const Histogram, p: *Painter, a: Rect) Allocator.Error!void {
    const c = v.counts orelse return;
    // 64 bars a channel, scaled to the tallest bar but the two ends (clipped pixels), square
    // roots: a sky's peak does not flatten the rest.
    var bins: [3][64]u32 = @splat(@splat(0));
    for (0..3) |ch| for (c[ch], 0..) |n, i| {
        bins[ch][i / 4] += n;
    };
    var top: u32 = 1;
    for (bins) |b| for (b[1..63]) |n| {
        top = @max(top, n);
    };
    const colors = [3]u32{ 0x66ff4d4d, 0x664dd96b, 0x664d8cff };
    const inner: Rect = .{ .x = a.x + 3, .y = a.y + 3, .w = a.w - 6, .h = a.h - 6 };
    const bw = inner.w / 64;
    for (0..3) |ch| for (bins[ch], 0..) |n, i| {
        const h = @sqrt(@min(1, @as(f32, @floatFromInt(n)) / @as(f32, @floatFromInt(top)))) * inner.h;
        if (h < 0.5) continue;
        try p.rect(.{ .x = inner.x + @as(f32, @floatFromInt(i)) * bw, .y = inner.y + inner.h - h, .w = @max(1, bw), .h = h }, colors[ch], 0, 0);
    };
}

/// A round button with an icon; true when clicked.
fn roundButton(ui: *Ui, id: Id, paint: w.IconPaintFn, tip: Ui.Label, enabled: bool, side: f32) Ui.Error!bool {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const live = enabled and (in.hovered or in.held);
    try ui.leaf(id, .{
        .width = .px(side),
        .height = .px(side),
        .hit = true,
        .radius = side / 2,
        .fill = if (in.held and enabled) t.control_press else if (live) t.control_hover else t.panel,
        .border = 1,
        .border_color = t.divider,
        .paint = try ui.paintWith(Glyph, .{ .paint = paint, .color = if (!enabled) t.text_off else t.text }, paintGlyph),
    });
    try w.tooltip(ui, id, tip);
    return enabled and in.clicks > 0;
}

const Glyph = struct { paint: w.IconPaintFn, color: u32 };

fn paintGlyph(v: *const Glyph, p: *Painter, a: Rect) Allocator.Error!void {
    try v.paint(p, a, v.color);
}

/// ‹, the photo before.
fn paintBefore(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    try p.line(.{ .x = cx + 2, .y = cy - 6 }, .{ .x = cx - 4, .y = cy }, 1.6, color);
    try p.line(.{ .x = cx - 4, .y = cy }, .{ .x = cx + 2, .y = cy + 6 }, 1.6, color);
}

/// ›, the photo after.
fn paintAfter(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    try p.line(.{ .x = cx - 2, .y = cy - 6 }, .{ .x = cx + 4, .y = cy }, 1.6, color);
    try p.line(.{ .x = cx + 4, .y = cy }, .{ .x = cx - 2, .y = cy + 6 }, 1.6, color);
}

/// ×, close.
fn paintClose(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    try p.line(.{ .x = cx - 4.5, .y = cy - 4.5 }, .{ .x = cx + 4.5, .y = cy + 4.5 }, 1.6, color);
    try p.line(.{ .x = cx + 4.5, .y = cy - 4.5 }, .{ .x = cx - 4.5, .y = cy + 4.5 }, 1.6, color);
}

/// A magnifier with 1:1 in it.
fn paintZoom(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const cx = a.x + a.w / 2 - 1.5;
    const cy = a.y + a.h / 2 - 1.5;
    try p.rect(.{ .x = cx - 5.5, .y = cy - 5.5, .w = 11, .h = 11 }, color, 5.5, 1.3);
    try p.line(.{ .x = cx + 4, .y = cy + 4 }, .{ .x = cx + 7.5, .y = cy + 7.5 }, 1.6, color);
    try p.line(.{ .x = cx - 2, .y = cy - 2.5 }, .{ .x = cx - 2, .y = cy + 2.5 }, 1.1, color);
    try p.line(.{ .x = cx + 2, .y = cy - 2.5 }, .{ .x = cx + 2, .y = cy + 2.5 }, 1.1, color);
    try p.rect(.{ .x = cx - 0.5, .y = cy - 1.5, .w = 1, .h = 1 }, color, 0.5, 0);
    try p.rect(.{ .x = cx - 0.5, .y = cy + 0.5, .w = 1, .h = 1 }, color, 0.5, 0);
}

/// Two links of a chain: moved together.
fn paintLinked(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    try p.rect(.{ .x = cx - 8, .y = cy - 3.5, .w = 9, .h = 7 }, color.*, 3.5, 1.5);
    try p.rect(.{ .x = cx - 1, .y = cy - 3.5, .w = 9, .h = 7 }, color.*, 3.5, 1.5);
}

test {
    _ = @import("tests/viewer_test.zig");
}
