//! The Library's viewer: the chosen photo filling the Library, with ← and → to the photo before
//! and after. It shows Bayerz's picture made at the view's size (the photo and its neighbours
//! are made first, so the next one is there when asked); until it is, the thumbnail made large.

const std = @import("std");
const Allocator = std.mem.Allocator;
const bz_ui = @import("bz_ui");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Rect = Ui.Rect;
const Painter = Ui.Painter;
const w = bz_ui.widgets;
const Library = @import("Library.zig");
const Thumbnails = @import("Thumbnails.zig");
const grid = @import("grid.zig");
const Rating = @import("bz_edit").Sidecar.Rating;

const Viewer = @This();

gpa: Allocator,
/// The thumbnail made large (owned), standing in until the picture is made.
stand_in: ?StandIn = null,

const StandIn = struct {
    /// What it was made from: the thumbnail's words and the size asked.
    from: [*]const u32,
    words: []u32,
    width: u32,
    height: u32,
};

pub const Action = union(enum) { none, previous, next, open, close, rate: Rating };

/// The bar under the photo, and the air around it, logical pixels.
pub const bar_height = 36;
const margin = 12;

pub fn init(gpa: Allocator) Viewer {
    return .{ .gpa = gpa };
}

pub fn deinit(v: *Viewer) void {
    v.letGo();
    v.* = undefined;
}

/// What it holds let go of (the viewer closed).
pub fn letGo(v: *Viewer) void {
    if (v.stand_in) |s| v.gpa.free(s.words);
    v.stand_in = null;
}

/// The photos of the list, by index of `lib`'s entries: `at`'s neighbours, the next first.
pub fn neighbours(lib: *const Library, at: usize) struct { next: ?usize, previous: ?usize } {
    const entries = lib.entries.items;
    var next: ?usize = null;
    var i = at + 1;
    while (i < entries.len) : (i += 1) if (!entries[i].folder) {
        next = i;
        break;
    };
    var previous: ?usize = null;
    i = at;
    while (i > 0) {
        i -= 1;
        if (!entries[i].folder) {
            previous = i;
            break;
        }
    }
    return .{ .next = next, .previous = previous };
}

/// The first or the last photo of the list.
pub fn end(lib: *const Library, last: bool) ?usize {
    const entries = lib.entries.items;
    if (last) {
        var i = entries.len;
        while (i > 0) {
            i -= 1;
            if (!entries[i].folder) return i;
        }
        return null;
    }
    for (entries, 0..) |e, i| if (!e.folder) return i;
    return null;
}

/// The photo at `at` of `lib`'s list (not a folder) over the Library; `th`'s folder holds the
/// list's photos in order, after its `folders` folders.
pub fn view(v: *Viewer, ui: *Ui, id: Id, lib: *const Library, th: *Thumbnails, at: usize, folders: usize) Ui.Error!Action {
    const t = &ui.theme;
    const e = lib.entries.items[at];
    var action: Action = .none;
    const photo_id = Id.from(id, @src(), 0);
    const scale = ui.geometry.scale.factor();
    const area = ui.interaction(photo_id).rect;
    const path = try lib.pathOf(ui.arena(), at);
    // The photo and its neighbours, made at the view's size.
    if (area) |r| {
        const box: [2]u32 = .{ @intFromFloat(@max(1, @round(r.w * scale))), @intFromFloat(@max(1, @round(r.h * scale))) };
        var paths: [3][]const u8 = undefined;
        paths[0] = path;
        var n: usize = 1;
        const near = neighbours(lib, at);
        for ([_]?usize{ near.next, near.previous }) |x| if (x) |i| {
            paths[n] = try lib.pathOf(ui.arena(), i);
            n += 1;
        };
        if (!lib.offline) try th.wantLarge(paths[0..n], box);
    } else ui.requestFrame();

    var paint: PhotoPaint = .{ .back = t.panel };
    if (area) |r| {
        if (th.large(path)) |l| {
            paint.set(l.words.?, l.width, l.height, r, scale);
        } else if (th.drawn(at - folders)) |entry| if (entry.words) |words| {
            const h = entry.have.?;
            const size = upTo(h.width, h.height, r, scale);
            if (try v.standIn(words, h.width, h.height, size[0], size[1])) |s| paint.set(s.words, s.width, s.height, r, scale);
        };
    }
    try ui.open(id, .{ .width = .fill, .height = .fill, .direction = .column, .fill = t.workspace });
    const in = ui.interaction(photo_id);
    if (in.clicks == 2 and in.button == .left) action = .open;
    try ui.open(.none, .{ .width = .fill, .height = .fill, .padding = .{ .left = margin, .right = margin, .top = margin } });
    try ui.leaf(photo_id, .{ .width = .fill, .height = .fill, .hit = true, .paint = try ui.paintWith(PhotoPaint, paint, paintPhoto) });
    ui.close();
    try w.tooltip(ui, photo_id, .{ .str = .viewer_tip });

    // Under it: before and after, the photo's name and where it is in the folder.
    try ui.open(.none, .{ .width = .fill, .height = .px(bar_height), .direction = .row, .gap = 8, .align_y = .center, .padding = .{ .left = 12, .right = 12 } });
    const near = neighbours(lib, at);
    if (try w.iconButton(ui, Id.from(id, @src(), 0), paintBefore, .{ .tip = try w.withKey(ui, .{ .str = .viewer_previous }, .{ .str = .key_left }), .enabled = near.previous != null })) action = .previous;
    if (try w.iconButton(ui, Id.from(id, @src(), 0), paintAfter, .{ .tip = try w.withKey(ui, .{ .str = .viewer_next }, .{ .str = .key_right }), .enabled = near.next != null })) action = .next;
    try ui.text(.none, .{ .data = lib.shownName(e) }, .{ .size = t.text_size, .weight = .semibold, .color = t.text });
    const photos = lib.entries.items.len - folders;
    try ui.text(.none, try ui.format(.viewer_position, &.{ try ui.print("{d}", .{at - folders + 1}), try ui.print("{d}", .{photos}) }), .{ .size = t.text_size, .color = t.text_dim });
    // Its rating: five stars to click (the one given again takes it away), lit up to the one
    // pointed at; the crossed circle and the word when rejected.
    const r = if (th.entries.get(path)) |x| x.shownRating() else .none;
    try ui.open(.none, .{ .direction = .row, .gap = grid.Stars.spacing, .align_y = .center });
    if (try grid.starRow(ui, Id.from(id, @src(), 0), r, t.text_dim)) |given| if (!lib.offline) {
        action = .{ .rate = given };
    };
    ui.close();
    if (r == .rejected) {
        try ui.leaf(.none, .{ .width = .px(grid.Stars.side), .height = .px(grid.Stars.side), .paint = try ui.paintWith(grid.Stars, .{ .rating = r, .color = t.text, .faint = t.text_dim }, grid.paintStars) });
        try ui.text(.none, .{ .str = .rating_rejected }, .{ .size = t.text_size, .color = t.text });
    }
    if (th.large(path) == null and !lib.offline) try ui.text(.none, .{ .str = .viewer_making }, .{ .size = t.text_size, .color = t.text_dim });
    try ui.leaf(.none, .{ .width = .fill });
    try ui.text(.none, .{ .str = .viewer_hint }, .{ .size = t.text_size, .color = t.text_dim });
    if (try w.button(ui, Id.from(id, @src(), 0), .{ .str = .viewer_back }, .{ .kind = .ghost })) action = .close;
    ui.close();
    ui.close();
    return action;
}

/// The size a thumbnail `width` × `height` is made larger to, to fill `r` (logical) at `scale`.
fn upTo(width: u32, height: u32, r: Rect, scale: f32) [2]u32 {
    const bw = @max(1, r.w * scale);
    const bh = @max(1, r.h * scale);
    const f = @min(bw / @as(f32, @floatFromInt(width)), bh / @as(f32, @floatFromInt(height)));
    return .{
        @max(1, @as(u32, @intFromFloat(@round(@as(f32, @floatFromInt(width)) * f)))),
        @max(1, @as(u32, @intFromFloat(@round(@as(f32, @floatFromInt(height)) * f)))),
    };
}

/// The thumbnail `words` made `out_w` × `out_h`, smoothly; kept while asked the same.
fn standIn(v: *Viewer, words: []const u32, width: u32, height: u32, out_w: u32, out_h: u32) Allocator.Error!?StandIn {
    if (v.stand_in) |s| if (s.from == words.ptr and s.width == out_w and s.height == out_h) return s;
    v.letGo();
    const out = try v.gpa.alloc(u32, @as(usize, out_w) * out_h);
    bilinear(words, width, height, out, out_w, out_h);
    v.stand_in = .{ .from = words.ptr, .words = out, .width = out_w, .height = out_h };
    return v.stand_in;
}

/// `src` (words, `width` × `height`) into `out` (`out_w` × `out_h`), each pixel between its
/// four nearest.
pub fn bilinear(src: []const u32, width: u32, height: u32, out: []u32, out_w: u32, out_h: u32) void {
    std.debug.assert(src.len == @as(usize, width) * height and out.len == @as(usize, out_w) * out_h);
    const sx = @as(f32, @floatFromInt(width)) / @as(f32, @floatFromInt(out_w));
    const sy = @as(f32, @floatFromInt(height)) / @as(f32, @floatFromInt(out_h));
    const max_x: f32 = @floatFromInt(width - 1);
    const max_y: f32 = @floatFromInt(height - 1);
    for (0..out_h) |y| {
        const fy = std.math.clamp((@as(f32, @floatFromInt(y)) + 0.5) * sy - 0.5, 0, max_y);
        const y0: usize = @intFromFloat(@floor(fy));
        const y1 = @min(y0 + 1, height - 1);
        const ty = fy - @as(f32, @floatFromInt(y0));
        for (0..out_w) |x| {
            const fx = std.math.clamp((@as(f32, @floatFromInt(x)) + 0.5) * sx - 0.5, 0, max_x);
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
                const v: u32 = @intFromFloat(@round(std.math.clamp(lerp(top, bottom, ty), 0, 255)));
                word |= v << shift;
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

const PhotoPaint = struct {
    words: ?[]const u32 = null,
    width: u32 = 0,
    height: u32 = 0,
    /// Where it lies in the box, logical pixels from its corner.
    fit: Rect = .{},
    back: u32,

    /// `words` (`width` × `height` screen pixels) centred in `r`, made smaller when it does
    /// not fit (a picture made for a larger view).
    fn set(p: *PhotoPaint, words: []const u32, width: u32, height: u32, r: Rect, scale: f32) void {
        var lw = @as(f32, @floatFromInt(width)) / scale;
        var lh = @as(f32, @floatFromInt(height)) / scale;
        const f = @min(1, r.w / lw, r.h / lh);
        lw *= f;
        lh *= f;
        p.words = words;
        p.width = width;
        p.height = height;
        p.fit = .{ .x = @round((r.w - lw) / 2), .y = @round((r.h - lh) / 2), .w = lw, .h = lh };
    }
};

fn paintPhoto(v: *const PhotoPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const words = v.words orelse return;
    try p.image(.{ .x = a.x + v.fit.x, .y = a.y + v.fit.y, .w = v.fit.w, .h = v.fit.h }, v.width, v.height, words);
}

/// ‹, the photo before.
fn paintBefore(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    try p.line(.{ .x = cx + 2, .y = cy - 5 }, .{ .x = cx - 3, .y = cy }, 1.5, color);
    try p.line(.{ .x = cx - 3, .y = cy }, .{ .x = cx + 2, .y = cy + 5 }, 1.5, color);
}

/// ›, the photo after.
fn paintAfter(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    try p.line(.{ .x = cx - 2, .y = cy - 5 }, .{ .x = cx + 3, .y = cy }, 1.5, color);
    try p.line(.{ .x = cx + 3, .y = cy }, .{ .x = cx - 2, .y = cy + 5 }, 1.5, color);
}

test {
    _ = @import("tests/viewer_test.zig");
}
