//! The photo in the darkroom: fitted to its area or zoomed (100 % is one pixel of the picture
//! per pixel of the screen), panned by dragging, zoomed by the wheel, a pinch or the keys. The
//! canvas draws what the program developed for it (`Layer`s: a preview of the whole picture,
//! then the sharp view of what is visible, each placed where its part of the picture now
//! lies) and says what to develop next (`previewWant`, `sharpWant`) once the view has settled.
//! It also shows the clipped highlights and shadows on the photo, and the picture before the
//! edit: whole (held or toggled), on one side of a line dragged across it (down or across the
//! photo), or as a second photo beside it at the same zoom. A small bar under it holds the zoom
//! and these switches.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Ui = @import("Ui.zig");
const draw = @import("draw.zig");
const icons = @import("icons.zig");
const widgets = @import("widgets.zig");
const path = @import("path.zig");
const Id = Ui.Id;
const Rect = Ui.Rect;
const Painter = Ui.Painter;
const platform = @import("bz_platform");

/// The most a picture is enlarged.
pub const max_zoom = 16;
/// Zoomed out past Fit, the picture shrinks to this share of the fitting scale at the least.
pub const min_fit_share = 0.25;
/// The zoom steps of the keys.
pub const steps = [_]f64{ 1.0 / 16.0, 1.0 / 8.0, 1.0 / 4.0, 1.0 / 3.0, 1.0 / 2.0, 2.0 / 3.0, 1, 2, 3, 4, 8, 16 };
/// A wheel notch zooms by this much.
pub const wheel_factor = 1.25;
/// After the wheel or a pinch, a develop waits this long for the next one.
pub const settle_ns = 150 * std.time.ns_per_ms;
/// The key for "before" held this long is a peek: released, the edit comes back.
pub const hold_ns = 300 * std.time.ns_per_ms;
/// The split line is caught within this many logical pixels.
pub const split_reach = 6;
/// Between the two photos shown side by side, logical pixels of the backdrop.
pub const side_gap = 8;
pub const bar_height = 30;
/// The colour assessment's surround: 18 % grey (encoded), the same in every theme.
pub const assess_grey: u32 = 0xff767676;
/// The assessment frame's width, a share of the canvas's shorter side: the least and most.
pub const frame_min = 0.01;
pub const frame_max = 0.2;

/// What lies behind the photo. The grey keeps a photo's tones honest: a dark surround makes
/// it look lighter and harder than it is, a light one the other way.
pub const Backdrop = enum(u8) {
    grey,
    theme,
    black,
    white,

    pub fn color(b: Backdrop, theme: u32) u32 {
        return switch (b) {
            .grey => assess_grey,
            .theme => theme,
            .black => 0xff000000,
            .white => 0xffffffff,
        };
    }
};

/// How the picture before the edit is shown with it: not at all, on the left of a line down the
/// photo, above a line across it, or as a second photo (above a landscape one, left of a
/// portrait one). The bar's button and Y go through them in this order.
pub const Compare = enum(u8) {
    off,
    vertical,
    horizontal,
    side_by_side,

    pub fn next(m: Compare) Compare {
        return @fromBackingInt(@intCast((@backingInt(m) + 1) % 4));
    }

    pub fn previous(m: Compare) Compare {
        return @fromBackingInt(@intCast((@backingInt(m) + 3) % 4));
    }

    /// Split by a line.
    pub fn splits(m: Compare) bool {
        return m == .vertical or m == .horizontal;
    }
};

/// A part of the upright picture, in its pixels.
pub const Region = struct {
    x: u32 = 0,
    y: u32 = 0,
    width: u32 = 0,
    height: u32 = 0,
};

/// A develop to make: `region` of the upright picture at `width` × `height` (at most the
/// region's own size).
pub const Want = struct {
    region: Region,
    width: u32,
    height: u32,

    pub fn eql(a: Want, b: Want) bool {
        return std.meta.eql(a, b);
    }

    /// The same region in at most `max` pixels (a screen larger than the developer holds),
    /// the shape kept: drawn scaled up.
    pub fn within(w: Want, max: u64) Want {
        const n = @as(u64, w.width) * w.height;
        if (n <= max or max == 0) return w;
        const f = @sqrt(@as(f64, @floatFromInt(max)) / @as(f64, @floatFromInt(n)));
        var out = w;
        out.width = @max(1, @as(u32, @intFromFloat(@floor(@as(f64, @floatFromInt(w.width)) * f))));
        out.height = @max(1, @as(u32, @intFromFloat(@floor(@as(f64, @floatFromInt(w.height)) * f))));
        while (@as(u64, out.width) * out.height > max) {
            if (out.width >= out.height) out.width -= 1 else out.height -= 1;
        }
        return out;
    }
};

/// A developed picture the canvas can draw: where it is among the renderer's photos, what it
/// shows, and a number that changes with its pixels.
pub const Layer = struct {
    offset: u32,
    want: Want,
    stamp: u64,
    /// Which edit it shows, as the program counts them: one of another is redeveloped.
    edit: u64 = 0,
    /// The CPU developed it.
    cpu: bool = false,
};

/// The preview and the sharp view of one edit.
pub const Pair = struct {
    preview: ?Layer = null,
    sharp: ?Layer = null,
};

/// The share of the picture near white and near black (what `bayerz analyze` counts).
pub const Shares = struct {
    highlights: f64,
    shadows: f64,
};

/// What a pick marked on the photo: a point or an area (x, y, width, height) of the upright
/// picture, in fractions of its size.
pub const Pick = union(enum) { point: [2]f64, area: [4]f64 };

/// A drag shorter than this (logical pixels) marks a point.
pub const pick_reach = 4;

/// What a tool lays over the photo, each part draggable: a line (a graduated filter) or an
/// oval (a vignette).
pub const Guide = union(enum) {
    line: Line,
    oval: Oval,
    crop: CropFrame,
    path: PathGuide,

    /// Fractions of the upright picture's width and height.
    pub fn centre(g: Guide) [2]f64 {
        return switch (g) {
            .line => |v| v.centre,
            .oval => |v| v.centre,
            .crop => |v| .{ (v.rect[0] + v.rect[2]) / 2, (v.rect[1] + v.rect[3]) / 2 },
            .path => |v| v.centre(),
        };
    }
};

/// The most nodes a path guide has.
pub const max_path_nodes = 64;

/// A closed path of curves (a drawn mask's): its nodes in fractions of the picture's width and
/// height (handles too, as offsets). While drawn it is open: a click adds a corner, a drag
/// from the last node pulls its handles, a press on the first closes it; a first drag from
/// nothing draws it freehand.
pub const PathGuide = struct {
    nodes: [max_path_nodes]path.Node = undefined,
    len: u8 = 0,
    drawing: bool = false,
    /// The node whose handles show.
    chosen: ?u8 = null,

    pub fn slice(g: *const PathGuide) []const path.Node {
        return g.nodes[0..g.len];
    }

    pub fn centre(g: PathGuide) [2]f64 {
        if (g.len == 0) return .{ 0.5, 0.5 };
        var lo: [2]f64 = g.nodes[0].at;
        var hi: [2]f64 = lo;
        for (g.nodes[0..g.len]) |n| for (0..2) |j| {
            lo[j] = @min(lo[j], n.at[j]);
            hi[j] = @max(hi[j], n.at[j]);
        };
        return .{ (lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2 };
    }

    /// Appends `n` when there is room.
    pub fn push(g: *PathGuide, n: path.Node) bool {
        if (g.len == max_path_nodes) return false;
        g.nodes[g.len] = n;
        g.len += 1;
        return true;
    }

    pub fn eql(a: PathGuide, b: PathGuide) bool {
        if (a.len != b.len or a.drawing != b.drawing or a.chosen != b.chosen) return false;
        for (a.nodes[0..a.len], b.nodes[0..b.len]) |x, y| if (!std.meta.eql(x, y)) return false;
        return true;
    }
};

/// A drag shorter than this (logical pixels, along the line) is a click when drawing a path.
pub const lasso_least = 12;
/// A freehand line becomes nodes within this many logical pixels of it.
pub const lasso_tolerance = 2.5;

/// The lines over a crop's kept part while a side is dragged.
pub const CropGrid = enum { thirds, golden };

/// A crop's kept part over the picture shown whole (turned): dragged by a corner, a side or
/// from inside; or, levelling, a line drawn along the horizon.
pub const CropFrame = struct {
    /// Left, top, right, bottom, fractions of the picture's width and height.
    rect: [4]f64,
    /// Its width over its height (pixels) kept while dragged; null: free.
    ratio: ?f64 = null,
    grid: CropGrid = .thirds,
    /// A press draws a line instead (the straightening tool).
    level: bool = false,
    /// The line drawn, fractions, from the press to the pointer: while drawn and as let go.
    line: ?[2][2]f64 = null,
    /// The grid shows stronger (a side or a corner held).
    sizing: bool = false,
};

/// The smallest side a crop is dragged to, pixels of the picture.
pub const crop_min = 16;

/// A line: its centre, its angle, the band around it.
pub const Line = struct {
    /// Fractions of the upright picture's width and height.
    centre: [2]f64,
    /// Degrees clockwise from level.
    angle: f64,
    /// The band's whole width, a fraction of the picture's longer side.
    band: f64,

    /// Along the line, in pixels of the picture (and of the screen: the zoom keeps angles).
    pub fn dir(g: Line) [2]f64 {
        const a = std.math.degreesToRadians(g.angle);
        return .{ @cos(a), @sin(a) };
    }

    /// Across the line, towards the side the band reaches fully at its far edge (above, level).
    pub fn normal(g: Line) [2]f64 {
        const a = std.math.degreesToRadians(g.angle);
        return .{ @sin(a), -@cos(a) };
    }
};

/// An oval and the ramp around it: a superellipse (|u|^p + |v|^p = 1 on the oval), the
/// distance of a point 1 on it; the effect starts at distance `inner`, is half done at their
/// middle (the size) and full at `outer`.
pub const Oval = struct {
    /// Fractions of the upright picture's width and height.
    centre: [2]f64,
    /// The half axes, fractions of the picture's width and of its height.
    axes: [2]f64,
    power: f64 = 2,
    inner: f64,
    outer: f64,
    /// Degrees clockwise: the first half axis points this way.
    angle: f64 = 0,
    /// Each half axis and the angle have their own handles (a drawn mask's ellipse).
    shaped: bool = false,

    pub fn mid(o: Oval) f64 {
        return (o.inner + o.outer) / 2;
    }

    /// The distance of (`u`, `v`) (over the half axes) from the centre: 1 on the oval.
    pub fn distance(o: Oval, u: f64, v: f64) f64 {
        const au = @abs(u);
        const av = @abs(v);
        if (o.power == 2) return @sqrt(au * au + av * av);
        const m = @max(au, av);
        if (!(m > 0)) return 0;
        return m * std.math.pow(f64, std.math.pow(f64, au / m, o.power) + std.math.pow(f64, av / m, o.power), 1 / o.power);
    }
};

/// What a press on a guide took: the whole guide (by its centre, or a line by itself), a line's
/// turning handle, an edge of its band (of an oval's ramp), or an oval's size.
pub const GuidePart = enum { centre, turn, edge, size, stretch_u, stretch_v, left, top, right, bottom, top_left, top_right, bottom_right, bottom_left, inside, level, node, handle_in, handle_out, draw };

/// A guide being dragged: by which part (a path's node: which), where the press was (pixels
/// of the picture), and the guide then.
pub const GuideDrag = struct {
    part: GuidePart,
    from: [2]f64,
    start: Guide,
    index: u8 = 0,
};

/// A retouching spot laid over the photo: its outline and its source's, closed lines in
/// fractions of the picture shown.
pub const SpotMark = struct {
    outline: []const [2]f64,
    source: []const [2]f64,
    chosen: bool = false,
};

pub const SpotPart = enum { spot, source };

/// A spot (or its source) dragged, or a new one being made (`index` null): where the press was
/// and where the pointer is, pixels of the picture.
pub const SpotDrag = struct {
    index: ?usize,
    part: SpotPart = .spot,
    from: [2]f64,
    to: [2]f64,
    /// Gone farther than a click's reach since the press.
    far: bool = false,
};

/// What a press, a drag or the wheel did to the spots, for the program to take.
pub const SpotEvent = union(enum) {
    /// A spot pressed: chosen.
    pick: usize,
    /// A spot or its source let go elsewhere: moved by fractions of the picture.
    moved: struct { index: usize, part: SpotPart, by: [2]f64 },
    /// A click on nothing: a disc there (fractions).
    place: [2]f64,
    /// A line drawn around something: in `trail` (pixels of the picture).
    drawn,
    /// The wheel over a spot: grown (up) or shrunk.
    resize: struct { index: usize, steps: f32 },
};

/// A guide's parts are caught within this many logical pixels (the handles a little further).
pub const guide_reach = 6;
/// The turning handle's distance from the centre, a share of the viewport's shorter side.
pub const turn_share = 0.3;
/// With Shift, turning snaps to steps of this many degrees (level among them).
pub const turn_snap = 15;
/// A shaped oval's turning handle lies this many logical pixels beyond its outer curve.
pub const oval_turn_gap = 24;
/// The most pins (other shapes, a press selects one) laid over the photo.
pub const max_pins = 16;

/// How the picture sits in a viewport of physical pixels.
pub const View = struct {
    /// The upright picture's size.
    width: u32 = 0,
    height: u32 = 0,
    /// Physical pixels per pixel of the picture; null: fitted.
    zoom: ?f64 = null,
    /// The picture's point at the viewport's centre, when zoomed.
    cx: f64 = 0,
    cy: f64 = 0,

    fn empty(v: View, vw: f64, vh: f64) bool {
        return v.width == 0 or v.height == 0 or !(vw >= 1) or !(vh >= 1);
    }

    /// The scale that shows all of the picture, never enlarged.
    pub fn fitScale(v: View, vw: f64, vh: f64) f64 {
        if (v.empty(vw, vh)) return 1;
        const w: f64 = @floatFromInt(v.width);
        const h: f64 = @floatFromInt(v.height);
        return @min(1, @min(vw / w, vh / h));
    }

    pub fn scale(v: View, vw: f64, vh: f64) f64 {
        return v.zoom orelse v.fitScale(vw, vh);
    }

    /// Where the picture's top-left corner lies in the viewport.
    pub fn origin(v: View, vw: f64, vh: f64) [2]f64 {
        const s = v.scale(vw, vh);
        const w: f64 = @floatFromInt(v.width);
        const h: f64 = @floatFromInt(v.height);
        if (v.zoom == null) return .{ @round((vw - w * s) / 2), @round((vh - h * s) / 2) };
        return .{ vw / 2 - v.cx * s, vh / 2 - v.cy * s };
    }

    /// Keeps the picture over the viewport: centred along an axis it does not fill, else
    /// panned at most until its edge reaches the viewport's centre.
    pub fn clamp(v: *View, vw: f64, vh: f64) void {
        const s = v.zoom orelse return;
        const w: f64 = @floatFromInt(v.width);
        const h: f64 = @floatFromInt(v.height);
        v.cx = axis(v.cx, w, vw / s);
        v.cy = axis(v.cy, h, vh / s);
    }

    fn axis(c: f64, size: f64, seen: f64) f64 {
        if (size <= seen or !std.math.isFinite(c)) return size / 2;
        return std.math.clamp(c, 0, size);
    }

    /// Zooms to `s` keeping the picture's point under `at` (viewport pixels) where it is,
    /// from a `min_fit_share` of the fitting scale up; crossing the fitting scale (or
    /// reaching it), fits.
    pub fn zoomTo(v: *View, vw: f64, vh: f64, s: f64, at: [2]f64) void {
        if (v.empty(vw, vh) or !std.math.isFinite(s)) return;
        const old = v.scale(vw, vh);
        const o = v.origin(vw, vh);
        const px = (at[0] - o[0]) / old;
        const py = (at[1] - o[1]) / old;
        const fit = v.fitScale(vw, vh);
        const near = @abs(s / fit - 1) <= 1e-4;
        const crosses = (old > fit * 1.0001 and s < fit) or (old < fit / 1.0001 and s > fit);
        if (near or crosses) {
            v.zoom = null;
            return;
        }
        const new = std.math.clamp(s, fit * min_fit_share, max_zoom);
        v.zoom = new;
        v.cx = px - (at[0] - vw / 2) / new;
        v.cy = py - (at[1] - vh / 2) / new;
        v.clamp(vw, vh);
    }

    /// Whether a drag moves the picture: zoomed, and larger than the viewport along an axis.
    pub fn pannable(v: View, vw: f64, vh: f64) bool {
        const s = v.zoom orelse return false;
        return @as(f64, @floatFromInt(v.width)) * s > vw or @as(f64, @floatFromInt(v.height)) * s > vh;
    }

    /// Moves the picture by (`dx`, `dy`) viewport pixels, when zoomed.
    pub fn pan(v: *View, vw: f64, vh: f64, dx: f64, dy: f64) void {
        const s = v.zoom orelse return;
        if (!std.math.isFinite(dx) or !std.math.isFinite(dy)) return;
        v.cx -= dx / s;
        v.cy -= dy / s;
        v.clamp(vw, vh);
    }

    /// The next step of `steps` above (`dir` 1) or below (-1) the scale now.
    pub fn step(v: View, vw: f64, vh: f64, dir: i2) f64 {
        const s = v.scale(vw, vh);
        if (dir > 0) {
            for (steps) |t| if (t > s * 1.001) return t;
            return max_zoom;
        }
        var i = steps.len;
        while (i > 0) : (i -= 1) if (steps[i - 1] < s / 1.001) return steps[i - 1];
        return 0;
    }

    /// What to develop for the view as it is: the visible part of the picture (whole pixels
    /// around it) at the size it takes on screen, never enlarged; null when nothing shows.
    pub fn wanted(v: View, vw: f64, vh: f64) ?Want {
        if (v.empty(vw, vh)) return null;
        const s = v.scale(vw, vh);
        const o = v.origin(vw, vh);
        const w: f64 = @floatFromInt(v.width);
        const h: f64 = @floatFromInt(v.height);
        const x0 = std.math.clamp(@floor(-o[0] / s), 0, w);
        const y0 = std.math.clamp(@floor(-o[1] / s), 0, h);
        const x1 = std.math.clamp(@ceil((vw - o[0]) / s), 0, w);
        const y1 = std.math.clamp(@ceil((vh - o[1]) / s), 0, h);
        if (x1 <= x0 or y1 <= y0) return null;
        const region: Region = .{ .x = @intFromFloat(x0), .y = @intFromFloat(y0), .width = @intFromFloat(x1 - x0), .height = @intFromFloat(y1 - y0) };
        if (s >= 1) return .{ .region = region, .width = region.width, .height = region.height };
        // The size of the box the region takes, so the develop is drawn pixel for pixel.
        const bw = @round(o[0] + x1 * s) - @round(o[0] + x0 * s);
        const bh = @round(o[1] + y1 * s) - @round(o[1] + y0 * s);
        return .{
            .region = region,
            .width = std.math.clamp(@as(u32, @intFromFloat(@max(bw, 1))), 1, region.width),
            .height = std.math.clamp(@as(u32, @intFromFloat(@max(bh, 1))), 1, region.height),
        };
    }

    /// The whole picture at the fitting scale: the preview.
    pub fn previewWanted(v: View, vw: f64, vh: f64) ?Want {
        var fitted = v;
        fitted.zoom = null;
        return fitted.wanted(vw, vh);
    }

    /// Where `layer`'s visible pixels go in the viewport: the photo's part and its box, or
    /// null when none of it shows.
    pub fn place(v: View, vw: f64, vh: f64, want: Want) ?Placed {
        if (v.empty(vw, vh) or want.width == 0 or want.height == 0) return null;
        const s = v.scale(vw, vh);
        const o = v.origin(vw, vh);
        const r = want.region;
        const x = span(o[0] + @as(f64, @floatFromInt(r.x)) * s, @as(f64, @floatFromInt(r.width)) * s, want.width, vw) orelse return null;
        const y = span(o[1] + @as(f64, @floatFromInt(r.y)) * s, @as(f64, @floatFromInt(r.height)) * s, want.height, vh) orelse return null;
        return .{ .part_x = x.first, .part_y = y.first, .part_width = x.count, .part_height = y.count, .x = x.at, .y = y.at, .width = x.size, .height = y.size };
    }

    const Span = struct { first: u32, count: u32, at: i32, size: u32 };

    /// Along one axis: a photo of `n` pixels laid from `start` over `length`, seen in [0, `seen`).
    fn span(start: f64, length: f64, n: u32, seen: f64) ?Span {
        if (!(length > 0)) return null;
        const per = length / @as(f64, @floatFromInt(n));
        const nf: f64 = @floatFromInt(n);
        const first = std.math.clamp(@floor((0 - start) / per), 0, nf);
        const last = std.math.clamp(@ceil((seen - start) / per), 0, nf);
        if (last <= first) return null;
        const a = @round(start + first * per);
        const b = @round(start + last * per);
        if (b <= a or @abs(a) > 1 << 24 or b - a > 1 << 24) return null;
        return .{ .first = @intFromFloat(first), .count = @intFromFloat(last - first), .at = @intFromFloat(a), .size = @intFromFloat(b - a) };
    }
};

/// A photo's part and the box it fills, in viewport pixels.
pub const Placed = struct {
    part_x: u32,
    part_y: u32,
    part_width: u32,
    part_height: u32,
    x: i32,
    y: i32,
    width: u32,
    height: u32,
};

/// What the canvas keeps from frame to frame; the program owns it (one per photo shown) and
/// fills its layers.
pub const Canvas = struct {
    view: View = .{},
    /// The edit's photos, and those of the picture before it.
    after: Pair = .{},
    before: Pair = .{},
    /// Clipped highlights, clipped shadows shown on the photo (each on its own).
    highlights: bool = false,
    shadows: bool = false,
    /// The marks as diagonal stripes, not whole pixels of colour (a setting).
    stripes: bool = false,
    /// A mask is shown over the photo: no clipping marks on it (the program sets it).
    masking: bool = false,
    /// Of the edit's preview, when known.
    shares: ?Shares = null,
    /// The picture before the edit, whole.
    show_before: bool = false,
    /// What "before" is called on the photo, when not just "Before" (a snapshot, a variant):
    /// set each frame, kept by the frame's arena.
    before_label: ?[]const u8 = null,
    /// Another point of the edit is looked at (the history's row under the pointer): "before"
    /// is developed for it. Once it is there `peek` names it, and it is shown: whole, or in
    /// "before"'s place where the two are compared.
    peeking: bool = false,
    peek: ?[]const u8 = null,
    /// The navigator dragged: from the pointer to the middle of the view, fractions.
    nav_grab: [2]f64 = .{ 0, 0 },
    /// The picture before the edit with it: split by a line, or a second photo.
    compare: Compare = .off,
    /// Where the split line is, from the left (or the top), a share of the viewport.
    split_at: f32 = 0.5,
    /// Air around the photo, logical pixels, and what fills it (settings of the program's).
    margin: f32 = 0,
    backdrop: Backdrop = .theme,
    /// Colour assessment: the photo in a white frame on 18 % grey.
    assess: bool = false,
    /// The filmstrip under the bar shown; null: the bar has no switch for it.
    filmstrip: ?bool = null,
    /// Why the CPU develops the photo, a mark in the bar; null: the graphics card does. The mark
    /// pressed sets `cpu_pressed` (the program clears it).
    cpu_tip: ?Ui.Label = null,
    cpu_pressed: bool = false,
    /// The white frame's width, a share of the canvas's shorter side (a setting).
    frame: f32 = 0.06,
    /// The viewport in physical pixels, as the last frame drew it: the canvas less the margin
    /// (and the frame); side by side, one of the two.
    viewport: [2]u32 = .{ 0, 0 },
    /// The most pixels a develop may have (what the developer holds); larger views are
    /// developed smaller and drawn scaled up.
    max_pixels: u64 = std.math.maxInt(u64),
    /// Where the viewport starts within the canvas, logical pixels.
    inset: f32 = 0,
    /// A develop waits until this time (the wheel or a pinch may go on).
    quiet_from: u64 = 0,
    /// Dragging the picture, or the split line.
    dragging: bool = false,
    splitting: bool = false,
    /// `dragging` is the navigator's.
    nav_held: bool = false,
    /// A sheet of the program's lies over it: its keys wait (the program sets it each frame).
    covered: bool = false,
    /// When the "before" key went down.
    before_since: u64 = 0,
    /// Marking a part of the photo (the white balance's picker): a click marks a point, a
    /// drag an area; Esc gives up. It ends with the mark.
    picking: bool = false,
    /// What was marked, for the program to take.
    picked: ?Pick = null,
    /// While an area is dragged: where it started and where it is, in fractions.
    pick_from: ?[2]f64 = null,
    pick_to: [2]f64 = .{ 0, 0 },
    /// Adjusting a colour on the photo (the colour equalizer): a press marks a colour, a drag
    /// up or down changes it; it lasts until switched off or Esc.
    adjusting: bool = false,
    /// Where the last press was, in fractions, for the program to take (it sets it null).
    adjust_at: ?[2]f64 = null,
    /// While the press is held: logical pixels risen since it (down is less).
    adjust_rise: ?f32 = null,
    /// While the press is held: logical pixels moved right since it (left is less).
    adjust_run: f32 = 0,
    /// The press was let go in this frame.
    adjust_done: bool = false,
    /// A tool's guide over the photo (the program sets it each frame; null: none).
    guide: ?Guide = null,
    /// The guide being dragged.
    guide_drag: ?GuideDrag = null,
    /// What the drag made of the guide in this frame, for the program to take (it sets it null).
    guide_moved: ?Guide = null,
    /// The guide as the last drag found it.
    guide_start: ?Guide = null,
    /// Marks of other shapes (fractions of the picture shown), a press on one selects it.
    pins: [max_pins][2]f64 = undefined,
    pin_count: u8 = 0,
    /// The pin pressed in this frame, for the program to take (it sets it null).
    pin_pressed: ?usize = null,
    /// A path drawn freehand: the line so far, pixels of the picture.
    trail: [path.max_fit][2]f64 = undefined,
    trail_len: u16 = 0,
    /// Where the pointer is over the viewport (its pixels) while a path is drawn.
    pointer: ?[2]f64 = null,
    /// Retouching: the spots laid over the photo (the program sets them each frame, kept by
    /// the frame's arena). A press on one or its source picks it, a drag moves it; a click
    /// elsewhere places a disc, a drag draws a line around something; the wheel over a spot
    /// sizes it.
    retouching: bool = false,
    spots: []const SpotMark = &.{},
    spot_drag: ?SpotDrag = null,
    /// What happened in this frame, for the program to take (it sets it null).
    spot_event: ?SpotEvent = null,

    /// The picture shown is now `width` × `height` (cropped, or shown whole to crop): fitted.
    /// Views of a picture of another shape are let go; one of nearly the same is drawn on it
    /// until the new one lands.
    pub fn resize(c: *Canvas, width: u32, height: u32) void {
        if (c.view.width == width and c.view.height == height) return;
        const was = @as(f64, @floatFromInt(@max(c.view.width, 1))) / @as(f64, @floatFromInt(@max(c.view.height, 1)));
        const now = @as(f64, @floatFromInt(@max(width, 1))) / @as(f64, @floatFromInt(@max(height, 1)));
        if (@abs(now / was - 1) > 0.02) {
            c.after = .{};
            c.before = .{};
        }
        c.view = .{ .width = width, .height = height };
        c.guide_drag = null;
    }

    /// The picture is `width` × `height` upright: a new photo, fitted.
    pub fn reset(c: *Canvas, width: u32, height: u32) void {
        c.* = .{ .view = .{ .width = width, .height = height }, .highlights = c.highlights, .shadows = c.shadows, .stripes = c.stripes, .margin = c.margin, .backdrop = c.backdrop, .assess = c.assess, .frame = c.frame, .viewport = c.viewport, .inset = c.inset };
    }

    /// The margin and the white frame's width (0 unless assessing) in a canvas of `area`,
    /// logical pixels, leaving a pixel of photo at least.
    pub fn insets(c: *const Canvas, area: Rect) struct { margin: f32, frame: f32 } {
        const most = @max(@min(area.w, area.h) / 2 - 1, 0);
        const m = std.math.clamp(c.margin, 0, most);
        if (!c.assess) return .{ .margin = m, .frame = 0 };
        const side = @min(area.w, area.h) - 2 * m;
        const fr = @round(std.math.clamp(c.frame, frame_min, frame_max) * side);
        return .{ .margin = m, .frame = std.math.clamp(fr, 0, most - m) };
    }

    /// The canvas less the margin and the frame: where the photo is shown.
    pub fn inner(c: *const Canvas, area: Rect) Rect {
        const i = c.insets(area);
        const in = i.margin + i.frame;
        return .{ .x = area.x + in, .y = area.y + in, .w = @max(area.w - 2 * in, 0), .h = @max(area.h - 2 * in, 0) };
    }

    /// Side by side, whether the two photos lie one above the other (a landscape picture).
    pub fn stacked(c: *const Canvas) bool {
        return c.view.width >= c.view.height;
    }

    /// The canvas less the margin and the frame (`whole`), as one viewport or, side by side,
    /// two of the same size with the gap between: before, then the edit.
    pub fn panes(c: *const Canvas, whole: Rect) [2]Rect {
        if (c.compare != .side_by_side) return .{ whole, whole };
        const gap: f32 = side_gap;
        if (c.stacked()) {
            const h = @max(@floor((whole.h - gap) / 2), 0);
            return .{
                .{ .x = whole.x, .y = whole.y, .w = whole.w, .h = h },
                .{ .x = whole.x, .y = whole.y + whole.h - h, .w = whole.w, .h = h },
            };
        }
        const w = @max(@floor((whole.w - gap) / 2), 0);
        return .{
            .{ .x = whole.x, .y = whole.y, .w = w, .h = whole.h },
            .{ .x = whole.x + whole.w - w, .y = whole.y, .w = w, .h = whole.h },
        };
    }

    /// The viewport a point (logical) of `whole` is in, side by side the nearer of the two.
    pub fn paneAt(c: *const Canvas, whole: Rect, x: f32, y: f32) Rect {
        const two = c.panes(whole);
        if (c.compare != .side_by_side) return two[0];
        const second = if (c.stacked()) y >= (two[0].y + two[0].h + two[1].y) / 2 else x >= (two[0].x + two[0].w + two[1].x) / 2;
        return two[@intFromBool(second)];
    }

    fn size(c: *const Canvas) [2]f64 {
        return .{ @floatFromInt(c.viewport[0]), @floatFromInt(c.viewport[1]) };
    }

    /// The point of the picture under `at` (viewport pixels), in fractions of its size, kept
    /// within it.
    pub fn fraction(c: *const Canvas, at: [2]f64) [2]f64 {
        const sz = c.size();
        const s = c.view.scale(sz[0], sz[1]);
        const o = c.view.origin(sz[0], sz[1]);
        const w: f64 = @floatFromInt(@max(c.view.width, 1));
        const h: f64 = @floatFromInt(@max(c.view.height, 1));
        const x = (at[0] - o[0]) / s / w;
        const y = (at[1] - o[1]) / s / h;
        return .{ if (std.math.isFinite(x)) std.math.clamp(x, 0, 1) else 0.5, if (std.math.isFinite(y)) std.math.clamp(y, 0, 1) else 0.5 };
    }

    /// The area being dragged, in fractions (x, y, width, height).
    fn pickArea(c: *const Canvas) ?[4]f64 {
        const a = c.pick_from orelse return null;
        const b = c.pick_to;
        return .{ @min(a[0], b[0]), @min(a[1], b[1]), @abs(a[0] - b[0]), @abs(a[1] - b[1]) };
    }

    /// The preview to develop: the whole picture at the fitting scale.
    pub fn previewWant(c: *const Canvas) ?Want {
        const s = c.size();
        return (c.view.previewWanted(s[0], s[1]) orelse return null).within(c.max_pixels);
    }

    /// The sharp view to develop: what is visible, when zoomed in past the preview.
    pub fn sharpWant(c: *const Canvas) ?Want {
        const s = c.size();
        const want = (c.view.wanted(s[0], s[1]) orelse return null).within(c.max_pixels);
        if (c.previewWant()) |p| if (p.eql(want)) return null;
        return want;
    }

    /// Whether the view has stopped moving, so a develop is worth making.
    pub fn settled(c: *const Canvas, now: u64) bool {
        return !c.dragging and now >= c.quiet_from;
    }

    /// Whether the picture before the edit is shown.
    pub fn needsBefore(c: *const Canvas) bool {
        return c.show_before or c.peeking or c.compare != .off;
    }

    /// Whether the picture before the edit (or a point looked at) is shown whole.
    pub fn beforeWhole(c: *const Canvas) bool {
        return c.show_before or (c.peek != null and c.compare == .off);
    }

    pub fn zoomPercent(c: *const Canvas) f64 {
        const s = c.size();
        return c.view.scale(s[0], s[1]) * 100;
    }

    fn centre(c: *const Canvas) [2]f64 {
        const s = c.size();
        return .{ s[0] / 2, s[1] / 2 };
    }

    /// The picture's point (its pixels, not kept within it) under `at` (viewport pixels).
    pub fn pictureAt(c: *const Canvas, at: [2]f64) [2]f64 {
        const sz = c.size();
        const s = c.view.scale(sz[0], sz[1]);
        const o = c.view.origin(sz[0], sz[1]);
        return .{ (at[0] - o[0]) / s, (at[1] - o[1]) / s };
    }

    /// Where the picture's point `px` (its pixels) lies in the viewport (its pixels).
    pub fn viewportAt(c: *const Canvas, px: [2]f64) [2]f64 {
        const sz = c.size();
        const s = c.view.scale(sz[0], sz[1]);
        const o = c.view.origin(sz[0], sz[1]);
        return .{ o[0] + px[0] * s, o[1] + px[1] * s };
    }

    /// `g`'s centre in pixels of the picture.
    pub fn guideCentre(c: *const Canvas, g: Guide) [2]f64 {
        const m = g.centre();
        return .{ m[0] * @as(f64, @floatFromInt(c.view.width)), m[1] * @as(f64, @floatFromInt(c.view.height)) };
    }

    /// Half `g`'s band, in pixels of the picture.
    pub fn guideHalf(c: *const Canvas, g: Line) f64 {
        return g.band / 2 * @as(f64, @floatFromInt(@max(c.view.width, c.view.height)));
    }

    /// `o`'s half axes in pixels of the picture.
    pub fn ovalAxes(c: *const Canvas, o: Oval) [2]f64 {
        return .{ @max(o.axes[0] * @as(f64, @floatFromInt(c.view.width)), 1e-6), @max(o.axes[1] * @as(f64, @floatFromInt(c.view.height)), 1e-6) };
    }

    /// The distance from `o`'s centre of the picture's point `px` (its pixels): 1 on the oval.
    pub fn ovalDistance(c: *const Canvas, o: Oval, px: [2]f64) f64 {
        const q = c.ovalLocal(o, px);
        return o.distance(q[0], q[1]);
    }

    /// The picture's point `px` (its pixels) in `o`'s own frame: along its axes, over them.
    pub fn ovalLocal(c: *const Canvas, o: Oval, px: [2]f64) [2]f64 {
        const m = c.guideCentre(.{ .oval = o });
        const a = c.ovalAxes(o);
        const t = std.math.degreesToRadians(o.angle);
        const dx = px[0] - m[0];
        const dy = px[1] - m[1];
        return .{ (@cos(t) * dx + @sin(t) * dy) / a[0], (-@sin(t) * dx + @cos(t) * dy) / a[1] };
    }

    /// The point of `o`'s curve at distance `d` towards angle `t` (radians, around its centre),
    /// in pixels of the picture.
    pub fn ovalPoint(c: *const Canvas, o: Oval, d: f64, t: f64) [2]f64 {
        const m = c.guideCentre(.{ .oval = o });
        const a = c.ovalAxes(o);
        const u = @cos(t);
        const v = @sin(t);
        const k = d / @max(o.distance(u, v), 1e-9);
        const lu = a[0] * u * k;
        const lv = a[1] * v * k;
        const r = std.math.degreesToRadians(o.angle);
        return .{ m[0] + @cos(r) * lu - @sin(r) * lv, m[1] + @sin(r) * lu + @cos(r) * lv };
    }

    /// A shaped oval's turning handle, viewport pixels, `gap` (viewport pixels) beyond its
    /// outer curve along its first axis.
    pub fn ovalTurnAt(c: *const Canvas, o: Oval, gap: f64) [2]f64 {
        const e = c.viewportAt(c.ovalPoint(o, @max(o.outer, o.mid()), 0));
        const r = std.math.degreesToRadians(o.angle);
        return .{ e[0] + @cos(r) * gap, e[1] + @sin(r) * gap };
    }

    /// The turning handle's distance from the centre, viewport pixels.
    pub fn turnRadius(c: *const Canvas) f64 {
        const sz = c.size();
        return @max(@min(sz[0], sz[1]) * turn_share, 24);
    }

    /// The pin under `at` (viewport pixels), caught within `reach` of it.
    pub fn pinAt(c: *const Canvas, at: [2]f64, reach: f64) ?usize {
        var best: ?usize = null;
        var near = reach * 1.5;
        for (c.pins[0..c.pin_count], 0..) |q, i| {
            const v = c.viewportAt(.{ q[0] * @as(f64, @floatFromInt(c.view.width)), q[1] * @as(f64, @floatFromInt(c.view.height)) });
            const d = @sqrt((at[0] - v[0]) * (at[0] - v[0]) + (at[1] - v[1]) * (at[1] - v[1]));
            if (d <= near) {
                near = d;
                best = i;
            }
        }
        return best;
    }

    /// Point `q` of the picture shown (fractions) in viewport pixels.
    pub fn viewportOf(c: *const Canvas, q: [2]f64) [2]f64 {
        const sz = c.pictureSize();
        return c.viewportAt(.{ q[0] * sz[0], q[1] * sz[1] });
    }

    /// The spot (or its source) under `at` (viewport pixels): inside its outline or within
    /// `reach` of it; the chosen spot first, then the last laid.
    pub fn spotAt(c: *const Canvas, at: [2]f64, reach: f64) ?struct { index: usize, part: SpotPart } {
        var order: [2]bool = .{ true, false };
        for (&order) |chosen_pass| {
            var i = c.spots.len;
            while (i > 0) {
                i -= 1;
                const m = c.spots[i];
                if (m.chosen != chosen_pass) continue;
                if (c.nearOutline(m.outline, at, reach)) return .{ .index = i, .part = .spot };
                if (c.nearOutline(m.source, at, reach)) return .{ .index = i, .part = .source };
            }
        }
        return null;
    }

    /// Whether `at` (viewport pixels) is inside the closed line `pts` (fractions) or within
    /// `reach` of it.
    fn nearOutline(c: *const Canvas, pts: []const [2]f64, at: [2]f64, reach: f64) bool {
        if (pts.len < 2) return false;
        var inside = false;
        var prev = c.viewportOf(pts[pts.len - 1]);
        for (pts) |q| {
            const v = c.viewportOf(q);
            defer prev = v;
            if ((v[1] > at[1]) != (prev[1] > at[1])) {
                const x = v[0] + (at[1] - v[1]) * (prev[0] - v[0]) / (prev[1] - v[1]);
                if (at[0] < x) inside = !inside;
            }
            const d = [2]f64{ prev[0] - v[0], prev[1] - v[1] };
            const len2 = d[0] * d[0] + d[1] * d[1];
            const t = if (len2 > 0) std.math.clamp(((at[0] - v[0]) * d[0] + (at[1] - v[1]) * d[1]) / len2, 0, 1) else 0;
            const ex = v[0] + t * d[0] - at[0];
            const ey = v[1] + t * d[1] - at[1];
            if (ex * ex + ey * ey <= reach * reach) return true;
        }
        return inside;
    }

    /// The picture's size, pixels (at least 1 each way).
    fn pictureSize(c: *const Canvas) [2]f64 {
        return .{ @floatFromInt(@max(c.view.width, 1)), @floatFromInt(@max(c.view.height, 1)) };
    }

    /// `g`'s nodes in pixels of the picture, into `out`.
    pub fn pathPixels(c: *const Canvas, g: PathGuide, out: *[max_path_nodes]path.Node) []path.Node {
        const s = c.pictureSize();
        for (g.nodes[0..g.len], out[0..g.len]) |n, *o| o.* = .{
            .at = .{ n.at[0] * s[0], n.at[1] * s[1] },
            .in = .{ n.in[0] * s[0], n.in[1] * s[1] },
            .out = .{ n.out[0] * s[0], n.out[1] * s[1] },
        };
        return out[0..g.len];
    }

    /// Pixel nodes `nodes` back into `g`'s fractions.
    pub fn pathFromPixels(c: *const Canvas, g: *PathGuide, nodes: []const path.Node) void {
        const s = c.pictureSize();
        g.len = @intCast(nodes.len);
        for (nodes, g.nodes[0..nodes.len]) |n, *o| o.* = .{
            .at = .{ n.at[0] / s[0], n.at[1] / s[1] },
            .in = .{ n.in[0] / s[0], n.in[1] / s[1] },
            .out = .{ n.out[0] / s[0], n.out[1] / s[1] },
        };
    }

    /// The part of path `g` under `at` (viewport pixels) and the node it belongs to. Drawn:
    /// the first node (closes it) or anywhere (draws). Else the chosen node's handles, a node,
    /// the line or inside (moves it all).
    pub fn pathPartAt(c: *const Canvas, g: PathGuide, at: [2]f64, reach: f64) ?struct { part: GuidePart, index: u8 } {
        var buf: [max_path_nodes]path.Node = undefined;
        const nodes = c.pathPixels(g, &buf);
        const sz = c.size();
        const s = c.view.scale(sz[0], sz[1]);
        const close = struct {
            fn by(a: [2]f64, b: [2]f64, r: f64) bool {
                return (a[0] - b[0]) * (a[0] - b[0]) + (a[1] - b[1]) * (a[1] - b[1]) <= r * r;
            }
        }.by;
        if (g.drawing) {
            if (nodes.len >= 3 and close(at, c.viewportAt(nodes[0].at), reach * 1.5)) return .{ .part = .node, .index = 0 };
            return .{ .part = .draw, .index = 0 };
        }
        if (g.chosen) |i| if (i < nodes.len) {
            const n = nodes[i];
            if (!(n.out[0] == 0 and n.out[1] == 0) and close(at, c.viewportAt(.{ n.at[0] + n.out[0], n.at[1] + n.out[1] }), reach * 1.5)) return .{ .part = .handle_out, .index = i };
            if (!(n.in[0] == 0 and n.in[1] == 0) and close(at, c.viewportAt(.{ n.at[0] + n.in[0], n.at[1] + n.in[1] }), reach * 1.5)) return .{ .part = .handle_in, .index = i };
        };
        for (nodes, 0..) |n, i| if (close(at, c.viewportAt(n.at), reach * 1.5)) return .{ .part = .node, .index = @intCast(i) };
        const p = c.pictureAt(at);
        if (path.nearest(nodes, p)) |near| if (near.distance * s <= reach) return .{ .part = .inside, .index = 0 };
        if (path.contains(nodes, p)) return .{ .part = .inside, .index = 0 };
        return null;
    }

    /// Path `d.start` dragged by `d.part` with the pointer at `at` (viewport pixels): moved
    /// whole, a node moved, a handle pulled (the other turns with it unless `alone`), or the
    /// node just drawn given handles.
    pub fn pathDragged(c: *const Canvas, d: GuideDrag, at: [2]f64, alone: bool) PathGuide {
        var g = d.start.path;
        var buf: [max_path_nodes]path.Node = undefined;
        const nodes = c.pathPixels(g, &buf);
        const p = c.pictureAt(at);
        const dx = p[0] - d.from[0];
        const dy = p[1] - d.from[1];
        switch (d.part) {
            .inside => for (nodes) |*n| {
                n.at = .{ n.at[0] + dx, n.at[1] + dy };
            },
            .node => if (!g.drawing and d.index < nodes.len) {
                nodes[d.index].at = .{ nodes[d.index].at[0] + dx, nodes[d.index].at[1] + dy };
            },
            .handle_in, .handle_out, .draw => if (nodes.len != 0) {
                const i = if (d.part == .draw) nodes.len - 1 else d.index;
                if (i >= nodes.len) return g;
                const n = &nodes[i];
                const h: [2]f64 = .{ p[0] - n.at[0], p[1] - n.at[1] };
                const pulled_out = d.part != .handle_in;
                const other = if (pulled_out) n.in else n.out;
                const keep = @sqrt(other[0] * other[0] + other[1] * other[1]);
                const len = @sqrt(h[0] * h[0] + h[1] * h[1]);
                // Opposite the one pulled, as long as it was (a new node's: as long).
                const back_len = if (d.part == .draw or keep == 0) len else keep;
                const back: [2]f64 = if (len > 0) .{ -h[0] / len * back_len, -h[1] / len * back_len } else .{ 0, 0 };
                if (pulled_out) {
                    n.out = h;
                    if (!alone) n.in = back;
                } else {
                    n.in = h;
                    if (!alone) n.out = back;
                }
            },
            else => {},
        }
        c.pathFromPixels(&g, nodes);
        return g;
    }

    /// Path drag `d` let go (`f` physical pixels per logical): a freehand line made nodes (or,
    /// too short, a corner where it began), the drawn path closed on its first node.
    pub fn pathLetGo(c: *Canvas, d: GuideDrag, f: f64) PathGuide {
        var g = switch (c.guide orelse d.start) {
            .path => |pg| pg,
            else => d.start.path,
        };
        if (!g.drawing) return g;
        if (d.part == .node and d.index == 0 and g.len >= 3) {
            g.drawing = false;
            g.chosen = null;
            return g;
        }
        if (d.part != .draw or d.start.path.len != 0 or c.trail_len == 0) return g;
        const sz = c.size();
        const s = c.view.scale(sz[0], sz[1]);
        var run: f64 = 0;
        const trail = c.trail[0..c.trail_len];
        for (trail[1..], trail[0 .. trail.len - 1]) |b, a| run += @sqrt((b[0] - a[0]) * (b[0] - a[0]) + (b[1] - a[1]) * (b[1] - a[1])) * s;
        if (run >= lasso_least * f) {
            var nodes: [max_path_nodes]path.Node = undefined;
            const n = path.fit(trail, lasso_tolerance * f / s, &nodes);
            if (n >= 3) {
                c.pathFromPixels(&g, nodes[0..n]);
                g.drawing = false;
                g.chosen = null;
                return g;
            }
        }
        // A click: the first corner.
        const ps = c.pictureSize();
        _ = g.push(.{ .at = .{ trail[0][0] / ps[0], trail[0][1] / ps[1] } });
        return g;
    }

    /// The line drawn around something while retouching, as curves in fractions of the
    /// picture (handles as offsets), into `out`; none when it is too short (`f`: physical
    /// pixels per logical one).
    pub fn drawnNodes(c: *const Canvas, f: f64, out: *[max_path_nodes]path.Node) []path.Node {
        if (c.trail_len < 3) return out[0..0];
        const sz = c.size();
        const s = c.view.scale(sz[0], sz[1]);
        const n = path.fit(c.trail[0..c.trail_len], lasso_tolerance * f / s, out);
        if (n < 3) return out[0..0];
        const ps = c.pictureSize();
        for (out[0..n]) |*nd| nd.* = .{
            .at = .{ nd.at[0] / ps[0], nd.at[1] / ps[1] },
            .in = .{ nd.in[0] / ps[0], nd.in[1] / ps[1] },
            .out = .{ nd.out[0] / ps[0], nd.out[1] / ps[1] },
        };
        return out[0..n];
    }

    /// Path `g` double clicked at `at` (viewport pixels).
    pub fn pathDoubleClicked(c: *const Canvas, g0: PathGuide, at: [2]f64, reach: f64) PathGuide {
        var g = g0;
        var buf: [max_path_nodes]path.Node = undefined;
        const nodes = c.pathPixels(g, &buf);
        const sz = c.size();
        const s = c.view.scale(sz[0], sz[1]);
        if (g.drawing) {
            // The second click placed a node where the first did: one is enough.
            if (nodes.len >= 2) {
                const a = nodes[nodes.len - 1].at;
                const b = nodes[nodes.len - 2].at;
                if (@abs(a[0] - b[0]) * s <= reach and @abs(a[1] - b[1]) * s <= reach) g.len -= 1;
            }
            if (g.len >= 3) {
                g.drawing = false;
                g.chosen = null;
            }
            return g;
        }
        const pp = c.pathPartAt(g, at, reach) orelse return g;
        switch (pp.part) {
            .node => {
                path.setSmooth(nodes, pp.index, nodes[pp.index].isCorner());
                g.chosen = pp.index;
            },
            .inside => {
                const near = path.nearest(nodes, c.pictureAt(at)) orelse return g;
                if (near.distance * s > reach or g.len == max_path_nodes) return g;
                var more: [max_path_nodes]path.Node = undefined;
                @memcpy(more[0..nodes.len], nodes);
                path.split(&more, nodes.len, near.curve, near.t);
                c.pathFromPixels(&g, more[0 .. nodes.len + 1]);
                g.chosen = @intCast(near.curve + 1);
                return g;
            },
            else => return g,
        }
        c.pathFromPixels(&g, nodes);
        return g;
    }

    /// The part of `g` under `at` (viewport pixels), caught within `reach` of them.
    pub fn guidePartAt(c: *const Canvas, guide: Guide, at: [2]f64, reach: f64) ?GuidePart {
        const g = switch (guide) {
            .line => |l| l,
            .oval => |o| return c.ovalPartAt(o, at, reach),
            .crop => |k| return c.cropPartAt(k, at, reach),
            .path => |pg| return if (c.pathPartAt(pg, at, reach)) |pp| pp.part else null,
        };
        const mid = c.viewportAt(c.guideCentre(guide));
        const d = g.dir();
        const n = g.normal();
        const dx = at[0] - mid[0];
        const dy = at[1] - mid[1];
        if (@sqrt(dx * dx + dy * dy) <= reach * 1.5) return .centre;
        const r = c.turnRadius();
        const tx = dx - d[0] * r;
        const ty = dy - d[1] * r;
        if (@sqrt(tx * tx + ty * ty) <= reach * 1.5) return .turn;
        const across = dx * n[0] + dy * n[1];
        const sz = c.size();
        const half = c.guideHalf(g) * c.view.scale(sz[0], sz[1]);
        if (@abs(@abs(across) - half) <= reach and half > reach) return .edge;
        if (@abs(across) <= reach) return .centre;
        return null;
    }

    /// A crop's rectangle in viewport pixels: left, top, right, bottom.
    pub fn cropBox(c: *const Canvas, k: CropFrame) [4]f64 {
        const w: f64 = @floatFromInt(c.view.width);
        const h: f64 = @floatFromInt(c.view.height);
        const a = c.viewportAt(.{ k.rect[0] * w, k.rect[1] * h });
        const b = c.viewportAt(.{ k.rect[2] * w, k.rect[3] * h });
        return .{ a[0], a[1], b[0], b[1] };
    }

    /// The part of crop `k` under `at` (viewport pixels): a corner, a side, inside; levelling,
    /// anywhere on the picture.
    fn cropPartAt(c: *const Canvas, k: CropFrame, at: [2]f64, reach: f64) ?GuidePart {
        if (k.level) {
            const p = c.pictureAt(at);
            const inside = p[0] >= 0 and p[1] >= 0 and p[0] <= @as(f64, @floatFromInt(c.view.width)) and p[1] <= @as(f64, @floatFromInt(c.view.height));
            return if (inside) .level else null;
        }
        const b = c.cropBox(k);
        const r = reach * 1.5;
        const near_l = @abs(at[0] - b[0]) <= r;
        const near_r = @abs(at[0] - b[2]) <= r;
        const near_t = @abs(at[1] - b[1]) <= r;
        const near_b = @abs(at[1] - b[3]) <= r;
        const within_x = at[0] >= b[0] - r and at[0] <= b[2] + r;
        const within_y = at[1] >= b[1] - r and at[1] <= b[3] + r;
        if (near_t and near_l) return .top_left;
        if (near_t and near_r) return .top_right;
        if (near_b and near_r) return .bottom_right;
        if (near_b and near_l) return .bottom_left;
        if (near_l and within_y) return .left;
        if (near_r and within_y) return .right;
        if (near_t and within_x) return .top;
        if (near_b and within_x) return .bottom;
        if (at[0] > b[0] and at[0] < b[2] and at[1] > b[1] and at[1] < b[3]) return .inside;
        return null;
    }

    /// Crop `k` dragged by `part` from `from` to `p` (pixels of the picture): its shape kept
    /// when it has one, never smaller than `crop_min`; a line, levelling.
    pub fn cropDragged(c: *const Canvas, k: CropFrame, part_: GuidePart, from: [2]f64, p: [2]f64) CropFrame {
        const w: f64 = @floatFromInt(@max(c.view.width, 1));
        const h: f64 = @floatFromInt(@max(c.view.height, 1));
        var out = k;
        if (part_ == .level) {
            out.line = .{ .{ from[0] / w, from[1] / h }, .{ p[0] / w, p[1] / h } };
            return out;
        }
        // In pixels of the picture.
        var x0 = k.rect[0] * w;
        var y0 = k.rect[1] * h;
        var x1 = k.rect[2] * w;
        var y1 = k.rect[3] * h;
        const dx = p[0] - from[0];
        const dy = p[1] - from[1];
        const least: f64 = @min(crop_min, w, h);
        switch (part_) {
            .inside => {
                const mx = std.math.clamp(dx, -x0, w - x1);
                const my = std.math.clamp(dy, -y0, h - y1);
                x0 += mx;
                x1 += mx;
                y0 += my;
                y1 += my;
            },
            .left, .right => {
                if (part_ == .left) x0 = std.math.clamp(x0 + dx, 0, x1 - least) else x1 = std.math.clamp(x1 + dx, x0 + least, w);
                if (k.ratio) |r| {
                    const mid = (y0 + y1) / 2;
                    const half = (x1 - x0) / r / 2;
                    y0 = mid - half;
                    y1 = mid + half;
                }
            },
            .top, .bottom => {
                if (part_ == .top) y0 = std.math.clamp(y0 + dy, 0, y1 - least) else y1 = std.math.clamp(y1 + dy, y0 + least, h);
                if (k.ratio) |r| {
                    const mid = (x0 + x1) / 2;
                    const half = (y1 - y0) * r / 2;
                    x0 = mid - half;
                    x1 = mid + half;
                }
            },
            .top_left, .top_right, .bottom_right, .bottom_left => {
                // The opposite corner stays.
                const left = part_ == .top_left or part_ == .bottom_left;
                const top = part_ == .top_left or part_ == .top_right;
                const fx = if (left) x1 else x0;
                const fy = if (top) y1 else y0;
                var mx = std.math.clamp((if (left) x0 else x1) + dx, 0, w);
                var my = std.math.clamp((if (top) y0 else y1) + dy, 0, h);
                var ww = @max(@abs(mx - fx), least);
                var hh = @max(@abs(my - fy), least);
                if (k.ratio) |r| {
                    if (ww / hh > r) hh = ww / r else ww = hh * r;
                }
                mx = if (left) fx - ww else fx + ww;
                my = if (top) fy - hh else fy + hh;
                x0 = @min(fx, mx);
                x1 = @max(fx, mx);
                y0 = @min(fy, my);
                y1 = @max(fy, my);
            },
            else => {},
        }
        out.rect = .{ x0 / w, y0 / h, x1 / w, y1 / h };
        out.sizing = part_ != .inside;
        return out;
    }

    /// The part of oval `o` under `at` (viewport pixels): its centre, its curve (the size) or
    /// one of the ramp's edges, the nearest within `reach`.
    fn ovalPartAt(c: *const Canvas, o: Oval, at: [2]f64, reach: f64) ?GuidePart {
        const mid = c.viewportAt(c.guideCentre(.{ .oval = o }));
        const dx = at[0] - mid[0];
        const dy = at[1] - mid[1];
        const r = @sqrt(dx * dx + dy * dy);
        if (r <= reach * 1.5) return .centre;
        if (o.shaped) {
            const handles = [_]struct { at: [2]f64, part: GuidePart }{
                .{ .at = c.ovalTurnAt(o, reach / guide_reach * oval_turn_gap), .part = .turn },
                .{ .at = c.viewportAt(c.ovalPoint(o, o.mid(), 0)), .part = .stretch_u },
                .{ .at = c.viewportAt(c.ovalPoint(o, o.mid(), std.math.pi / 2.0)), .part = .stretch_v },
            };
            for (handles) |h| {
                const hx = at[0] - h.at[0];
                const hy = at[1] - h.at[1];
                if (@sqrt(hx * hx + hy * hy) <= reach * 1.5) return h.part;
            }
        }
        const d = c.ovalDistance(o, c.pictureAt(at));
        if (!(d > 0)) return null;
        // Along the ray from the centre, the curve at distance k lies at r · k / d.
        var best: ?GuidePart = null;
        var near = reach;
        for ([_]struct { k: f64, part: GuidePart }{
            .{ .k = o.mid(), .part = .size },
            .{ .k = o.inner, .part = .edge },
            .{ .k = o.outer, .part = .edge },
        }) |e| {
            if (!(e.k > 0)) continue;
            const off = @abs(r - r * e.k / d);
            if (off <= near) {
                near = off;
                best = e.part;
            }
        }
        return best;
    }

    /// The guide `d` makes with the pointer at `at` (viewport pixels); `snap` turns in steps.
    pub fn guideDragged(c: *const Canvas, d: GuideDrag, at: [2]f64, snap: bool) Guide {
        const p = c.pictureAt(at);
        const w: f64 = @floatFromInt(@max(c.view.width, 1));
        const h: f64 = @floatFromInt(@max(c.view.height, 1));
        const start = d.start.centre();
        const moved: [2]f64 = .{ start[0] + (p[0] - d.from[0]) / w, start[1] + (p[1] - d.from[1]) / h };
        var g = switch (d.start) {
            .line => |l| l,
            .crop => |k| return .{ .crop = c.cropDragged(k, d.part, d.from, p) },
            .path => return .{ .path = c.pathDragged(d, at, false) },
            .oval => |o| {
                var v = o;
                switch (d.part) {
                    .centre => v.centre = moved,
                    .size => {
                        // The ramp keeps its width; the oval stays a hair wide at least.
                        const half = (o.outer - o.inner) / 2;
                        const m = @max(c.ovalDistance(o, p), 0.01);
                        v.inner = m - half;
                        v.outer = m + half;
                    },
                    .edge => {
                        const half = @abs(c.ovalDistance(o, p) - o.mid());
                        v.inner = o.mid() - half;
                        v.outer = o.mid() + half;
                    },
                    .stretch_u, .stretch_v => {
                        // That half axis alone, so its handle stays under the pointer.
                        const q = c.ovalLocal(o, p);
                        const j: usize = if (d.part == .stretch_u) 0 else 1;
                        const side = if (j == 0) w else h;
                        v.axes[j] = @max(o.axes[j] * @abs(q[j]) / @max(o.mid(), 1e-6), 1.0 / side);
                    },
                    .turn => {
                        const mid = c.guideCentre(d.start);
                        const dx = p[0] - mid[0];
                        const dy = p[1] - mid[1];
                        if (dx != 0 or dy != 0) {
                            var a = std.math.radiansToDegrees(std.math.atan2(dy, dx));
                            if (snap) a = @round(a / turn_snap) * turn_snap;
                            if (a <= -180) a += 360;
                            v.angle = a;
                        }
                    },
                    else => {},
                }
                return .{ .oval = v };
            },
        };
        switch (d.part) {
            .centre => g.centre = moved,
            .size => {},
            .turn => {
                const mid = c.guideCentre(d.start);
                const dx = p[0] - mid[0];
                const dy = p[1] - mid[1];
                if (dx != 0 or dy != 0) {
                    var a = std.math.radiansToDegrees(std.math.atan2(dy, dx));
                    if (snap) a = @round(a / turn_snap) * turn_snap;
                    // −180 and 180 are one angle: the one within range.
                    if (a <= -180) a += 360;
                    g.angle = a;
                }
            },
            .edge => {
                const mid = c.guideCentre(d.start);
                const n = g.normal();
                const across = @abs((p[0] - mid[0]) * n[0] + (p[1] - mid[1]) * n[1]);
                g.band = 2 * across / @max(w, h);
            },
            else => {},
        }
        return .{ .line = g };
    }

    /// Fit, or 100 % around `at` (viewport pixels).
    pub fn toggleZoom(c: *Canvas, at: [2]f64) void {
        const s = c.size();
        if (c.view.zoom != null) {
            c.view.zoom = null;
        } else {
            c.view.zoomTo(s[0], s[1], 1, at);
            // A picture smaller than the viewport is at 100 % already.
        }
    }
};

fn part(id: Id, src: std.builtin.SourceLocation, i: u64) Id {
    return Id.from(id, src, i);
}

/// The canvas with `c`'s photos, filling the space its parent gives; it takes the pointer, the
/// wheel and the canvas's keys.
pub fn canvas(ui: *Ui, id: Id, c: *Canvas) Ui.Error!void {
    const in = ui.interaction(id);
    const f: f64 = ui.geometry.scale.factor();
    const sz = c.size();
    const whole = in.rect orelse Rect{ .x = 0, .y = 0, .w = 0, .h = 0 };
    // The photo's viewport within the canvas, as the last frame drew it.
    const rect = c.inner(whole);
    const pane = struct {
        fn at(cc: *const Canvas, r: Rect, p: anytype) Rect {
            return cc.paneAt(r, p.x, p.y);
        }
    }.at;
    const now = ui.now;
    var cursor: ?platform.Cursor = if (c.view.pannable(sz[0], sz[1])) .grab else null;
    // Viewport pixels of a point in logical window coordinates.
    const local = struct {
        fn at(r: Rect, scale: f64, x: f32, y: f32) [2]f64 {
            return .{ (@as(f64, x) - r.x) * scale, (@as(f64, y) - r.y) * scale };
        }
    }.at;
    const near_split = c.compare.splits() and !c.show_before and !c.picking and if (ui.pointerPos()) |p|
        nearLine(c, rect, p)
    else
        false;
    c.adjust_done = false;
    c.guide_moved = null;
    c.pin_pressed = null;
    // The edit's viewport: a guide lies on the edit's photo.
    const edit_pane = c.panes(rect)[1];
    const guided = c.guide != null and !c.picking and !c.adjusting and !c.show_before;
    if (!guided) c.guide_drag = null;
    const over_guide: ?GuidePart = if (guided and c.guide_drag == null) if (ui.pointerPos()) |p|
        c.guidePartAt(c.guide.?, local(edit_pane, f, p.x, p.y), guide_reach * f)
    else
        null else null;
    c.pointer = null;
    if (guided and c.guide.? == .path and c.guide.?.path.drawing) if (ui.pointerPos()) |p| {
        c.pointer = local(edit_pane, f, p.x, p.y);
    };
    if (guided and in.pressed and in.button == .left) if (c.guidePartAt(c.guide.?, local(edit_pane, f, in.press.x, in.press.y), guide_reach * f)) |gp| {
        const at = local(edit_pane, f, in.press.x, in.press.y);
        var start = c.guide.?;
        var index: u8 = 0;
        if (start == .path) {
            const pg = &start.path;
            index = (c.pathPartAt(pg.*, at, guide_reach * f) orelse unreachable).index;
            switch (gp) {
                .node, .handle_in, .handle_out => if (!pg.drawing) {
                    pg.chosen = index;
                },
                .inside => pg.chosen = null,
                .draw => {
                    // A first press may draw freehand; later ones place a node.
                    const q = c.pictureAt(at);
                    c.trail_len = 0;
                    if (pg.len == 0) {
                        c.trail[0] = q;
                        c.trail_len = 1;
                    } else {
                        const sz2 = c.pictureSize();
                        _ = pg.push(.{ .at = .{ q[0] / sz2[0], q[1] / sz2[1] } });
                    }
                },
                else => {},
            }
            c.guide = start;
        }
        c.guide_drag = .{ .part = gp, .from = c.pictureAt(at), .start = start, .index = index };
        c.guide_start = start;
    };
    const pinned = c.pin_count > 0 and !c.picking and !c.adjusting and !c.show_before;
    const over_pin: ?usize = if (pinned and c.guide_drag == null) if (ui.pointerPos()) |p| c.pinAt(local(edit_pane, f, p.x, p.y), guide_reach * f) else null else null;
    if (pinned and c.guide_drag == null and in.pressed and in.button == .left) c.pin_pressed = c.pinAt(local(edit_pane, f, in.press.x, in.press.y), guide_reach * f);
    // Retouching: spots picked and moved, placed with a click, drawn around with a drag.
    c.spot_event = null;
    const retouch_on = c.retouching and c.guide == null and !c.picking and !c.adjusting and !c.show_before;
    if (!retouch_on) c.spot_drag = null;
    var over_spot = false;
    if (retouch_on) {
        const s = c.view.scale(sz[0], sz[1]);
        if (c.spot_drag == null) if (ui.pointerPos()) |p| {
            over_spot = c.spotAt(local(edit_pane, f, p.x, p.y), guide_reach * f) != null;
        };
        if (in.pressed and in.button == .left) {
            const at = local(edit_pane, f, in.press.x, in.press.y);
            const q = c.pictureAt(at);
            if (c.spotAt(at, guide_reach * f)) |hit| {
                c.spot_drag = .{ .index = hit.index, .part = hit.part, .from = q, .to = q };
                c.spot_event = .{ .pick = hit.index };
            } else {
                c.spot_drag = .{ .index = null, .from = q, .to = q };
                c.trail[0] = q;
                c.trail_len = 1;
            }
        }
        if (c.spot_drag) |*d| {
            if (in.held or in.released) if (ui.pointerPos()) |p| {
                const q = c.pictureAt(local(edit_pane, f, p.x, p.y));
                d.to = q;
                if ((@abs(q[0] - d.from[0]) + @abs(q[1] - d.from[1])) * s >= pick_reach * f) d.far = true;
                if (d.index == null and c.trail_len > 0) {
                    const last = c.trail[c.trail_len - 1];
                    // A point every viewport pixel or so.
                    if (c.trail_len < c.trail.len and (@abs(q[0] - last[0]) + @abs(q[1] - last[1])) * s >= f) {
                        c.trail[c.trail_len] = q;
                        c.trail_len += 1;
                    }
                }
            };
            if (!in.held) {
                const ps = c.pictureSize();
                if (d.index) |i| {
                    if (d.far) c.spot_event = .{ .moved = .{ .index = i, .part = d.part, .by = .{ (d.to[0] - d.from[0]) / ps[0], (d.to[1] - d.from[1]) / ps[1] } } };
                } else if (!d.far) {
                    c.spot_event = .{ .place = .{ d.from[0] / ps[0], d.from[1] / ps[1] } };
                    c.trail_len = 0;
                } else if (c.trail_len >= 3) {
                    c.spot_event = .drawn;
                } else c.trail_len = 0;
                c.spot_drag = null;
            }
        }
        cursor = if (c.spot_drag) |d| (if (d.index != null) .grabbing else .crosshair) else if (over_spot) .grab else .crosshair;
    }
    if (c.guide_drag) |d| {
        const freehand = d.start == .path and d.part == .draw and d.start.path.len == 0;
        if (in.held or in.released) if (ui.pointerPos()) |p| {
            const at = local(edit_pane, f, p.x, p.y);
            if (freehand) {
                const q = c.pictureAt(at);
                const last = c.trail[c.trail_len - 1];
                const sz2 = c.size();
                const s = c.view.scale(sz2[0], sz2[1]);
                // A point every viewport pixel or so.
                if (c.trail_len < c.trail.len and @abs(q[0] - last[0]) * s + @abs(q[1] - last[1]) * s >= f) {
                    c.trail[c.trail_len] = q;
                    c.trail_len += 1;
                }
            } else {
                const g: Guide = if (d.start == .path) .{ .path = c.pathDragged(d, at, in.mods.alt) } else c.guideDragged(d, at, in.mods.shift);
                c.guide_moved = g;
                c.guide = g;
            }
        };
        if (!in.held) {
            c.guide_drag = null;
            // Let go: no grid.
            if (c.guide_moved) |*g| switch (g.*) {
                .crop => |*k| {
                    k.sizing = false;
                    c.guide = g.*;
                },
                else => {},
            };
            if (d.start == .path) {
                const g: PathGuide = c.pathLetGo(d, f);
                c.guide = .{ .path = g };
                c.guide_moved = c.guide;
                c.trail_len = 0;
            }
        }
        cursor = partCursor(d.part, true);
    }
    // A double click on a path: a node made smooth or a corner, a node put on the line; while
    // drawing, the path closed.
    if (guided and c.guide.? == .path and in.released and in.clicks == 2 and in.button == .left) {
        c.guide = .{ .path = c.pathDoubleClicked(c.guide.?.path, local(edit_pane, f, in.press.x, in.press.y), guide_reach * f) };
        c.guide_moved = c.guide;
    } else if (over_guide) |gp| cursor = partCursor(gp, false) else if (over_pin != null) {
        cursor = .pointer;
    }
    if (c.guide_drag != null or c.pin_pressed != null or retouch_on) {
        // Taken by the guide (or a pin, or the spots): not panned.
    } else if (c.adjusting and !c.picking) {
        cursor = if (in.held) .resize_ns else .crosshair;
        if (in.pressed and in.button == .left) {
            c.adjust_at = c.fraction(local(pane(c, rect, in.press), f, in.press.x, in.press.y));
            c.adjust_rise = 0;
            c.adjust_run = 0;
        }
        if (in.held and in.button == .left and c.adjust_rise != null) if (ui.pointerPos()) |p| {
            c.adjust_rise = in.press.y - p.y;
            c.adjust_run = p.x - in.press.x;
        };
        if (in.released and c.adjust_rise != null) {
            c.adjust_done = true;
            c.adjust_rise = null;
        }
    } else if (c.picking) {
        cursor = .crosshair;
        if (in.pressed and in.button == .left) {
            c.pick_from = c.fraction(local(pane(c, rect, in.press), f, in.press.x, in.press.y));
            c.pick_to = c.pick_from.?;
        }
        if (in.held and c.pick_from != null) if (ui.pointerPos()) |p| {
            c.pick_to = c.fraction(local(pane(c, rect, in.press), f, p.x, p.y));
        };
        if (in.released) if (c.pick_from) |from| {
            const end = ui.pointerPos() orelse in.press;
            const short = @abs(end.x - in.press.x) < pick_reach and @abs(end.y - in.press.y) < pick_reach;
            c.picked = if (short) .{ .point = from } else .{ .area = c.pickArea().? };
            c.pick_from = null;
            c.picking = false;
        };
    } else if (in.pressed and in.button == .left) {
        c.splitting = near_split;
        c.dragging = !near_split;
    }
    if (in.held and in.button == .left and !c.picking and !c.adjusting and !retouch_on and c.guide_drag == null and c.guide_moved == null) {
        if (c.splitting) {
            if (ui.pointerPos()) |p| {
                if (c.compare == .horizontal) {
                    if (rect.h > 0) c.split_at = std.math.clamp((p.y - rect.y) / rect.h, 0, 1);
                } else if (rect.w > 0) c.split_at = std.math.clamp((p.x - rect.x) / rect.w, 0, 1);
            }
        } else if (in.drag.x != 0 or in.drag.y != 0) {
            c.view.pan(sz[0], sz[1], in.drag.x * f, in.drag.y * f);
        }
    }
    if (in.released) {
        c.dragging = false;
        c.splitting = false;
    }
    if (in.clicks == 2 and in.button == .left and !retouch_on and !c.splitting and !c.picking and !c.adjusting and c.picked == null and over_guide == null and over_pin == null and c.guide_moved == null) c.toggleZoom(local(pane(c, rect, in.press), f, in.press.x, in.press.y));
    const sized: ?usize = if (retouch_on and in.steps.y != 0) if (ui.pointerPos()) |p| if (c.spotAt(local(edit_pane, f, p.x, p.y), guide_reach * f)) |hit| hit.index else null else null else null;
    if (sized) |i| {
        c.spot_event = .{ .resize = .{ .index = i, .steps = in.steps.y } };
    } else if (in.steps.y != 0) {
        const edit = c.panes(rect)[1];
        const p = ui.pointerPos() orelse Ui.Point{ .x = edit.x + edit.w / 2, .y = edit.y + edit.h / 2 };
        const s = c.view.scale(sz[0], sz[1]) * std.math.pow(f64, wheel_factor, -in.steps.y);
        c.view.zoomTo(sz[0], sz[1], s, local(pane(c, rect, p), f, p.x, p.y));
        c.quiet_from = now + settle_ns;
        ui.wakeAt(c.quiet_from);
    } else if (in.scroll.x != 0 or in.scroll.y != 0) {
        if (in.mods.ctrl) {
            // Fingers up with Ctrl: larger, as the wheel.
            const p = ui.pointerPos() orelse Ui.Point{ .x = rect.x + rect.w / 2, .y = rect.y + rect.h / 2 };
            const s = c.view.scale(sz[0], sz[1]) * std.math.pow(f64, wheel_factor, -in.pushed.y / widgets.pixels_per_step);
            c.view.zoomTo(sz[0], sz[1], s, local(pane(c, rect, p), f, p.x, p.y));
        } else {
            // Fingers on a touchpad pan, the photo going on a little when they lift.
            const was = [2]f64{ c.view.cx, c.view.cy };
            c.view.pan(sz[0], sz[1], -in.scroll.x * f, -in.scroll.y * f);
            if (was[0] == c.view.cx and was[1] == c.view.cy) ui.endCoast(id);
        }
        c.quiet_from = now + settle_ns;
        ui.wakeAt(c.quiet_from);
    }
    if (ui.zoom()) |z| if (in.hovered or in.held) {
        const s = c.view.scale(sz[0], sz[1]) * z.factor;
        c.view.zoomTo(sz[0], sz[1], s, local(pane(c, rect, z.pos), f, z.pos.x, z.pos.y));
        c.quiet_from = now + settle_ns;
        ui.wakeAt(c.quiet_from);
    };
    try keys(ui, c);
    if (c.dragging and in.held and c.guide_moved == null) cursor = if (c.view.pannable(sz[0], sz[1])) .grabbing else null;
    if (near_split or c.splitting) cursor = if (c.compare == .horizontal) .resize_ns else .resize_ew;

    try ui.open(id, .{
        .width = .fill,
        .height = .fill,
        .fill = if (c.assess) assess_grey else c.backdrop.color(ui.theme.workspace),
        .hit = true,
        .scrollable = true,
        .clip = true,
        // The split line, or a guide whose parts set the pointer's shape on hover.
        .track = c.compare.splits() or c.guide != null or c.pin_count > 0 or c.retouching,
        .cursor = cursor,
        .paint = try ui.paintWith(Paint, .{ .c = c, .theme = ui.theme, .before = c.peek orelse c.before_label orelse ui.say(.canvas_before), .after = ui.say(.canvas_after), .pick = c.pickArea() }, paint),
    });
    ui.close();
}

/// The pointer over (or holding, `held`) part `gp` of a guide.
fn partCursor(gp: GuidePart, held: bool) platform.Cursor {
    return switch (gp) {
        .centre, .inside => if (held) .grabbing else .grab,
        .left, .right => .resize_ew,
        .top, .bottom => .resize_ns,
        .top_left, .bottom_right => .resize_nwse,
        .top_right, .bottom_left => .resize_nesw,
        .node, .handle_in, .handle_out => .pointer,
        else => .crosshair,
    };
}

/// Whether `p` (logical) is on the split line of `area`.
fn nearLine(c: *const Canvas, area: Rect, p: Ui.Point) bool {
    if (c.compare == .horizontal)
        return @abs(p.y - (area.y + c.split_at * area.h)) <= split_reach and p.x >= area.x and p.x < area.x + area.w;
    return @abs(p.x - (area.x + c.split_at * area.w)) <= split_reach and p.y >= area.y and p.y < area.y + area.h;
}

/// The canvas's keys, unless something is typed: Z fit or 100 %, Ctrl+0 fit, Ctrl+= and
/// Ctrl+- the zoom steps, J the clipped highlights, Shift+J the shadows, \ before (held: a peek), Y the next way
/// of showing before and after (Shift+Y the one before), A the colour assessment.
fn keys(ui: *Ui, c: *Canvas) Allocator.Error!void {
    if (c.covered or ui.typing()) return;
    const k = ui.peekKey() orelse return;
    const m = k.mods;
    const sz = c.size();
    var used = true;
    if ((c.picking or c.adjusting) and k.key == .escape) {
        if (k.action == .press) {
            c.picking = false;
            c.pick_from = null;
            c.adjusting = false;
            c.adjust_rise = null;
        }
        ui.consumeKey();
        ui.requestFrame();
        return;
    }
    if (k.key == .backslash and !m.ctrl and !m.alt) {
        switch (k.action) {
            .press => {
                c.show_before = !c.show_before;
                c.before_since = ui.now;
            },
            .repeat => {},
            .release => if (ui.now -| c.before_since >= hold_ns) {
                c.show_before = !c.show_before;
            },
        }
    } else if (k.action == .release) {
        used = false;
    } else if (m.ctrl and !m.alt) switch (k.key) {
        .@"0" => c.view.zoom = null,
        .equal => c.view.zoomTo(sz[0], sz[1], c.view.step(sz[0], sz[1], 1), c.centre()),
        .minus => c.view.zoomTo(sz[0], sz[1], c.view.step(sz[0], sz[1], -1), c.centre()),
        else => used = false,
    } else if (k.key == .j and !m.alt) {
        if (m.shift) c.shadows = !c.shadows else c.highlights = !c.highlights;
    } else if (k.key == .y and !m.alt) {
        c.compare = if (m.shift) c.compare.previous() else c.compare.next();
    } else if (!m.alt and !m.shift) switch (k.key) {
        .z => c.toggleZoom(c.centre()),
        .a => c.assess = !c.assess,
        else => used = false,
    } else used = false;
    if (used) {
        ui.consumeKey();
        ui.requestFrame();
    }
}

const Paint = struct {
    c: *Canvas,
    theme: @import("theme.zig").Theme,
    before: []const u8,
    after: []const u8,
    /// The area being marked, in fractions.
    pick: ?[4]f64,
};

fn paint(v: *const Paint, p: *Painter, whole: Rect) Allocator.Error!void {
    const c = v.c;
    const f = p.ui.geometry.scale.factor();
    const area = c.inner(whole);
    c.inset = area.x - whole.x;
    const two = c.panes(area);
    const first = pixels(two[0], f);
    c.viewport = .{ @intCast(@max(first[2] - first[0], 0)), @intCast(@max(first[3] - first[1], 0)) };
    const label: Ui.TextStyle = .{ .size = v.theme.small_size, .color = 0xffffffff };
    const waiting = v.theme.panel;
    if (c.compare == .side_by_side) {
        for (two, 0..) |r, i| {
            const o = pixels(r, f);
            if (c.assess) try assessFrame(p, c, o[0], o[1], c.insets(whole).frame);
            try p.pushClip(r);
            defer p.popClip() catch {};
            // "Before" held or toggled: in both, at the size each half is developed at.
            const before = i == 0 or c.show_before;
            try pair(p, c, if (before) c.before else c.after, o[0], o[1], waiting);
            // On the photo's corner, which may not fill its half.
            const box = photoBox(c, r, f) orelse r;
            try tag(p, box.x + 10, box.y + 10, if (before) v.before else v.after, label);
            if (v.pick) |pick| try pickBox(p, c, r, pick);
            if (!before) {
                try pinMarks(p, c, r, r);
                try spotMarks(p, c, r, r);
                if (c.guide) |g| try guideLines(p, c, r, r, g);
            }
        }
        return;
    }
    const x0 = first[0];
    const y0 = first[1];
    if (c.assess) try assessFrame(p, c, x0, y0, c.insets(whole).frame);
    try p.pushClip(area);
    if (c.beforeWhole()) {
        try pair(p, c, c.before, x0, y0, waiting);
        try tag(p, area.x + 10, area.y + 10, v.before, label);
    } else if (c.compare.splits()) {
        const down = c.compare == .vertical;
        const at = if (down) area.x + @round(c.split_at * area.w) else area.y + @round(c.split_at * area.h);
        const sides: [2]Rect = if (down)
            .{ .{ .x = area.x, .y = area.y, .w = at - area.x, .h = area.h }, .{ .x = at, .y = area.y, .w = area.x + area.w - at, .h = area.h } }
        else
            .{ .{ .x = area.x, .y = area.y, .w = area.w, .h = at - area.y }, .{ .x = area.x, .y = at, .w = area.w, .h = area.y + area.h - at } };
        try p.pushClip(sides[0]);
        try pair(p, c, c.before, x0, y0, waiting);
        try p.popClip();
        try p.pushClip(sides[1]);
        try pair(p, c, c.after, x0, y0, waiting);
        try p.popClip();
        const line: u32 = 0xe0ffffff;
        const knob: u32 = 0xff404040;
        if (down) {
            try p.line(.{ .x = at, .y = area.y }, .{ .x = at, .y = area.y + area.h }, 1, line);
            const mid = area.y + area.h / 2;
            try p.rect(.{ .x = at - 7, .y = mid - 7, .w = 14, .h = 14 }, line, 7, 0);
            try p.rect(.{ .x = at - 1, .y = mid - 4, .w = 2, .h = 8 }, knob, 0, 0);
        } else {
            try p.line(.{ .x = area.x, .y = at }, .{ .x = area.x + area.w, .y = at }, 1, line);
            const mid = area.x + area.w / 2;
            try p.rect(.{ .x = mid - 7, .y = at - 7, .w = 14, .h = 14 }, line, 7, 0);
            try p.rect(.{ .x = mid - 4, .y = at - 1, .w = 8, .h = 2 }, knob, 0, 0);
        }
        try tag(p, area.x + 10, area.y + 10, v.before, label);
        const size = p.measure(v.after, label);
        if (down)
            try tag(p, area.x + area.w - 10 - size.x - 12, area.y + 10, v.after, label)
        else
            try tag(p, area.x + 10, area.y + area.h - 10 - size.y - 6, v.after, label);
    } else {
        try pair(p, c, c.after, x0, y0, waiting);
    }
    if (v.pick) |pick| try pickBox(p, c, area, pick);
    try p.popClip();
    // Guides and pins over the whole canvas, its margin included: a shape may reach past the
    // photo.
    if (!c.beforeWhole()) {
        try pinMarks(p, c, area, whole);
        try spotMarks(p, c, area, whole);
        if (c.guide) |g| try guideLines(p, c, area, whole, g);
    }
}

/// `room` (logical pixels) in pixels of the viewport `area`: left, top, right, bottom.
fn roomBounds(area: Rect, room: Rect, f: f64) [4]f64 {
    return .{ (room.x - area.x) * f, (room.y - area.y) * f, (room.x + room.w - area.x) * f, (room.y + room.h - area.y) * f };
}

/// The pins over the viewport `area`, within `room`: hollow rings, white over a dark shadow.
fn pinMarks(p: *Painter, c: *const Canvas, area: Rect, room: Rect) Allocator.Error!void {
    if (c.pin_count == 0) return;
    const f: f64 = p.ui.geometry.scale.factor();
    try p.pushClip(room);
    defer p.popClip() catch {};
    for (c.pins[0..c.pin_count]) |q| {
        const v = viewPoint(area, f, c.viewportAt(.{ q[0] * @as(f64, @floatFromInt(c.view.width)), q[1] * @as(f64, @floatFromInt(c.view.height)) }));
        try p.rect(.{ .x = v.x - 6, .y = v.y - 6, .w = 12, .h = 12 }, guide_shade, 6, 3);
        try p.rect(.{ .x = v.x - 5, .y = v.y - 5, .w = 10, .h = 10 }, guide_white, 5, 1.5);
    }
}

/// Retouching's spots over the viewport `area`, within `room`: each outline solid, its source
/// dashed, a line between their middles; the chosen one bolder; one being dragged where the
/// pointer takes it; a line being drawn as it goes.
fn spotMarks(p: *Painter, c: *const Canvas, area: Rect, room: Rect) Allocator.Error!void {
    if (!c.retouching) return;
    const f: f64 = p.ui.geometry.scale.factor();
    try p.pushClip(room);
    defer p.popClip() catch {};
    const seg = struct {
        fn draw(pp: *Painter, a: Rect, scale: f64, from: [2]f64, to: [2]f64, bold: bool) Allocator.Error!void {
            try pp.line(viewPoint(a, scale, from), viewPoint(a, scale, to), if (bold) 3.4 else 2.6, guide_shade);
            try pp.line(viewPoint(a, scale, from), viewPoint(a, scale, to), if (bold) 1.8 else 1.1, guide_white);
        }
    }.draw;
    const ps = c.pictureSize();
    for (c.spots, 0..) |m, i| {
        // Dragged: moved by the drag so far (fractions).
        var by_spot: [2]f64 = .{ 0, 0 };
        var by_source: [2]f64 = .{ 0, 0 };
        if (c.spot_drag) |d| if (d.index == i) {
            const by = [2]f64{ (d.to[0] - d.from[0]) / ps[0], (d.to[1] - d.from[1]) / ps[1] };
            if (d.part == .spot) by_spot = by else by_source = by;
        };
        const mids = [2][2]f64{ middle(m.outline, by_spot), middle(m.source, by_source) };
        for ([_][]const [2]f64{ m.outline, m.source }, [_][2]f64{ by_spot, by_source }, 0..) |pts, by, which| {
            if (pts.len < 2) continue;
            const dashed = which == 1;
            const on = 6 * f;
            const period = 10 * f;
            var run: f64 = 0;
            var prev = c.viewportOf(.{ pts[pts.len - 1][0] + by[0], pts[pts.len - 1][1] + by[1] });
            for (pts) |q| {
                const next = c.viewportOf(.{ q[0] + by[0], q[1] + by[1] });
                const step = @sqrt((next[0] - prev[0]) * (next[0] - prev[0]) + (next[1] - prev[1]) * (next[1] - prev[1]));
                defer {
                    run += step;
                    prev = next;
                }
                if (dashed and @mod(run, period) >= on) continue;
                try seg(p, area, f, prev, next, m.chosen and !dashed);
            }
        }
        try seg(p, area, f, c.viewportOf(mids[0]), c.viewportOf(mids[1]), false);
    }
    if (c.spot_drag) |d| if (d.index == null and c.trail_len > 1) {
        const trail = c.trail[0..c.trail_len];
        for (trail[1..], trail[0 .. trail.len - 1]) |b, a| try seg(p, area, f, c.viewportAt(a), c.viewportAt(b), false);
    };
}

/// The middle of the closed line `pts` moved by `by` (the average of its points).
fn middle(pts: []const [2]f64, by: [2]f64) [2]f64 {
    if (pts.len == 0) return by;
    var sum: [2]f64 = .{ 0, 0 };
    for (pts) |q| sum = .{ sum[0] + q[0], sum[1] + q[1] };
    const n: f64 = @floatFromInt(pts.len);
    return .{ sum[0] / n + by[0], sum[1] / n + by[1] };
}

/// A guide over the viewport `area`, drawn within `room`, white over a dark shadow, seen on
/// any photo.
fn guideLines(p: *Painter, c: *const Canvas, area: Rect, room: Rect, guide: Guide) Allocator.Error!void {
    try p.pushClip(room);
    defer p.popClip() catch {};
    switch (guide) {
        .line => |g| try lineGuide(p, c, area, room, g),
        .oval => |o| try ovalGuide(p, c, area, room, o),
        .crop => |k| try cropGuide(p, c, area, k),
        .path => |g| try pathGuide(p, c, area, g),
    }
}

/// A crop over the viewport `area`: the rest of the photo dimmed, the kept part's edge and
/// corners, its grid (stronger while a side is dragged); levelling, the line drawn.
fn cropGuide(p: *Painter, c: *const Canvas, area: Rect, k: CropFrame) Allocator.Error!void {
    const f: f64 = p.ui.geometry.scale.factor();
    const b = c.cropBox(k);
    const tl = viewPoint(area, f, .{ b[0], b[1] });
    const br = viewPoint(area, f, .{ b[2], b[3] });
    const dim: u32 = 0xa0000000;
    // Around the kept part: above, below, left, right.
    const far: f32 = 1 << 15;
    try p.rect(.{ .x = area.x - far, .y = area.y - far, .w = 2 * far, .h = tl.y - (area.y - far) }, dim, 0, 0);
    try p.rect(.{ .x = area.x - far, .y = br.y, .w = 2 * far, .h = far }, dim, 0, 0);
    try p.rect(.{ .x = area.x - far, .y = tl.y, .w = tl.x - (area.x - far), .h = br.y - tl.y }, dim, 0, 0);
    try p.rect(.{ .x = br.x, .y = tl.y, .w = far, .h = br.y - tl.y }, dim, 0, 0);
    const bw = br.x - tl.x;
    const bh = br.y - tl.y;
    if (!k.level) {
        const cuts: [2]f32 = switch (k.grid) {
            .thirds => .{ 1.0 / 3.0, 2.0 / 3.0 },
            .golden => .{ 0.381966, 0.618034 },
        };
        const color: u32 = if (k.sizing) grid_held else grid_shown;
        for (cuts) |t| {
            try p.line(.{ .x = tl.x + bw * t, .y = tl.y }, .{ .x = tl.x + bw * t, .y = br.y }, 1, color);
            try p.line(.{ .x = tl.x, .y = tl.y + bh * t }, .{ .x = br.x, .y = tl.y + bh * t }, 1, color);
        }
    }
    try p.rect(.{ .x = tl.x - 1, .y = tl.y - 1, .w = bw + 2, .h = bh + 2 }, guide_shade, 0, 1);
    try p.rect(.{ .x = tl.x, .y = tl.y, .w = bw, .h = bh }, guide_white, 0, 1);
    // Corners: L-shaped handles, 16 logical pixels long, 3 wide, inside the edge.
    const len: f32 = @min(16, @min(bw, bh) / 3);
    const th: f32 = 3;
    for ([_][2]f32{ .{ tl.x, tl.y }, .{ br.x, tl.y }, .{ br.x, br.y }, .{ tl.x, br.y } }, 0..) |q, i| {
        const sx: f32 = if (i == 1 or i == 2) -1 else 1;
        const sy: f32 = if (i >= 2) -1 else 1;
        const hx = if (sx > 0) q[0] else q[0] - len;
        const vy = if (sy > 0) q[1] else q[1] - len;
        try p.rect(.{ .x = hx, .y = if (sy > 0) q[1] else q[1] - th, .w = len, .h = th }, guide_white, 0, 0);
        try p.rect(.{ .x = if (sx > 0) q[0] else q[0] - th, .y = vy, .w = th, .h = len }, guide_white, 0, 0);
    }
    if (k.line) |l| {
        const w: f64 = @floatFromInt(c.view.width);
        const h: f64 = @floatFromInt(c.view.height);
        const a = viewPoint(area, f, c.viewportAt(.{ l[0][0] * w, l[0][1] * h }));
        const z = viewPoint(area, f, c.viewportAt(.{ l[1][0] * w, l[1][1] * h }));
        try p.line(a, z, 3, guide_shade);
        try p.line(a, z, 1.2, guide_white);
        for ([_]Ui.Point{ a, z }) |e| try p.rect(.{ .x = e.x - 4, .y = e.y - 4, .w = 8, .h = 8 }, guide_white, 4, 0);
    }
}

const guide_white: u32 = 0xf0ffffff;
/// The crop's grid: faint while the tool is on, stronger while a side or a corner is held.
const grid_shown: u32 = 0x50ffffff;
const grid_held: u32 = 0x90ffffff;
const guide_shade: u32 = 0x80000000;

/// An oval over the viewport `area`: its curve (the size), the ramp's two edges dashed, a
/// handle at the centre (moves it).
fn ovalGuide(p: *Painter, c: *const Canvas, area: Rect, room: Rect, o: Oval) Allocator.Error!void {
    const f: f64 = p.ui.geometry.scale.factor();
    const sz = c.size();
    const s = c.view.scale(sz[0], sz[1]);
    const rb = roomBounds(area, room, f);
    const a = c.ovalAxes(o);
    for ([_]f64{ o.inner, o.outer, o.mid() }, 0..) |d, which| {
        if (!(d > 0)) continue;
        const dashed = which < 2;
        // Enough segments for the dashes to follow the curve: about 3 logical pixels each.
        const around = 2 * std.math.pi * @max(a[0], a[1]) * d * s;
        const n: usize = @intFromFloat(std.math.clamp(around / (3 * f), 48, 2048));
        const on = 8 * f;
        const period = 14 * f;
        var run: f64 = 0;
        var prev = c.viewportAt(c.ovalPoint(o, d, 0));
        for (1..n + 1) |i| {
            const t = 2 * std.math.pi * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(n));
            const next = c.viewportAt(c.ovalPoint(o, d, t));
            const step = @sqrt((next[0] - prev[0]) * (next[0] - prev[0]) + (next[1] - prev[1]) * (next[1] - prev[1]));
            defer {
                run += step;
                prev = next;
            }
            if (dashed and @mod(run, period) >= on) continue;
            // Only the segments that may fall in the room.
            if (@max(prev[0], next[0]) < rb[0] or @min(prev[0], next[0]) > rb[2] or @max(prev[1], next[1]) < rb[1] or @min(prev[1], next[1]) > rb[3]) continue;
            try p.line(viewPoint(area, f, prev), viewPoint(area, f, next), if (dashed) 2.6 else 3, guide_shade);
            try p.line(viewPoint(area, f, prev), viewPoint(area, f, next), if (dashed) 1 else 1.2, guide_white);
        }
    }
    const mid = viewPoint(area, f, c.viewportAt(c.guideCentre(.{ .oval = o })));
    try p.rect(.{ .x = mid.x - 7, .y = mid.y - 7, .w = 14, .h = 14 }, guide_shade, 7, 0);
    try p.rect(.{ .x = mid.x - 6, .y = mid.y - 6, .w = 12, .h = 12 }, guide_white, 6, 0);
    if (!o.shaped) return;
    // Each half axis's handle on the curve (square), the turning one beyond (a ring).
    for ([_]f64{ 0, std.math.pi / 2.0 }) |t| {
        const q = viewPoint(area, f, c.viewportAt(c.ovalPoint(o, o.mid(), t)));
        try p.rect(.{ .x = q.x - 5, .y = q.y - 5, .w = 10, .h = 10 }, guide_shade, 1, 0);
        try p.rect(.{ .x = q.x - 4, .y = q.y - 4, .w = 8, .h = 8 }, guide_white, 1, 0);
    }
    const turn = viewPoint(area, f, c.ovalTurnAt(o, oval_turn_gap * f));
    try p.rect(.{ .x = turn.x - 6, .y = turn.y - 6, .w = 12, .h = 12 }, guide_shade, 6, 2.6);
    try p.rect(.{ .x = turn.x - 5, .y = turn.y - 5, .w = 10, .h = 10 }, guide_white, 5, 1.2);
}

/// A path over the viewport `area`: its curves (open while drawn, with a line on to the
/// pointer), its nodes as squares, the chosen node's handles; a freehand line as drawn.
fn pathGuide(p: *Painter, c: *const Canvas, area: Rect, g: PathGuide) Allocator.Error!void {
    const f: f64 = p.ui.geometry.scale.factor();
    const seg = struct {
        fn draw(pp: *Painter, a: Rect, scale: f64, from: [2]f64, to: [2]f64, thin: bool) Allocator.Error!void {
            try pp.line(viewPoint(a, scale, from), viewPoint(a, scale, to), if (thin) 2.4 else 3, guide_shade);
            try pp.line(viewPoint(a, scale, from), viewPoint(a, scale, to), if (thin) 1 else 1.2, guide_white);
        }
    }.draw;
    if (c.guide_drag) |d| if (d.part == .draw and d.start == .path and d.start.path.len == 0 and c.trail_len > 1) {
        const trail = c.trail[0..c.trail_len];
        for (trail[1..], trail[0 .. trail.len - 1]) |b, a| try seg(p, area, f, c.viewportAt(a), c.viewportAt(b), false);
        return;
    };
    var buf: [max_path_nodes]path.Node = undefined;
    const nodes = c.pathPixels(g, &buf);
    if (nodes.len == 0) return;
    const curves = if (g.drawing) nodes.len - 1 else nodes.len;
    for (0..curves) |k| {
        var prev = c.viewportAt(nodes[k].at);
        const straight = nodes[k].out[0] == 0 and nodes[k].out[1] == 0 and nodes[(k + 1) % nodes.len].in[0] == 0 and nodes[(k + 1) % nodes.len].in[1] == 0;
        const n: usize = if (straight) 1 else path.samples;
        for (1..n + 1) |j| {
            const next = c.viewportAt(path.point(nodes, k, @as(f64, @floatFromInt(j)) / @as(f64, @floatFromInt(n))));
            try seg(p, area, f, prev, next, false);
            prev = next;
        }
    }
    if (g.drawing) if (c.pointer) |at| {
        if (c.guide_drag == null) try seg(p, area, f, c.viewportAt(nodes[nodes.len - 1].at), at, true);
    };
    // The chosen node's handles (a drawn node's while its handles are pulled).
    const shown_handles: ?usize = if (g.chosen) |i| @as(usize, i) else if (g.drawing and c.guide_drag != null) nodes.len - 1 else null;
    if (shown_handles) |i| if (i < nodes.len) {
        const n = nodes[i];
        const mid = c.viewportAt(n.at);
        for ([_][2]f64{ n.in, n.out }) |h| {
            if (h[0] == 0 and h[1] == 0) continue;
            const tip = c.viewportAt(.{ n.at[0] + h[0], n.at[1] + h[1] });
            try seg(p, area, f, mid, tip, true);
            const q = viewPoint(area, f, tip);
            try p.rect(.{ .x = q.x - 4.5, .y = q.y - 4.5, .w = 9, .h = 9 }, guide_shade, 4.5, 0);
            try p.rect(.{ .x = q.x - 3.5, .y = q.y - 3.5, .w = 7, .h = 7 }, guide_white, 3.5, 0);
        }
    };
    for (nodes, 0..) |n, i| {
        const q = viewPoint(area, f, c.viewportAt(n.at));
        const chosen = if (g.chosen) |ch| ch == i else false;
        if (g.drawing and i == 0 and nodes.len >= 3) {
            // Where a press closes the path: a ring around the first node.
            try p.rect(.{ .x = q.x - 8, .y = q.y - 8, .w = 16, .h = 16 }, guide_shade, 8, 3);
            try p.rect(.{ .x = q.x - 7, .y = q.y - 7, .w = 14, .h = 14 }, guide_white, 7, 1.5);
        }
        try p.rect(.{ .x = q.x - 5, .y = q.y - 5, .w = 10, .h = 10 }, guide_shade, 1, 0);
        if (chosen) {
            try p.rect(.{ .x = q.x - 4, .y = q.y - 4, .w = 8, .h = 8 }, guide_white, 1, 0);
        } else {
            try p.rect(.{ .x = q.x - 4, .y = q.y - 4, .w = 8, .h = 8 }, guide_white, 1, 1.5);
        }
    }
}

/// Viewport pixels `q` as a point of `area` (logical pixels, `scale` physical to each).
fn viewPoint(area: Rect, scale: f64, q: [2]f64) Ui.Point {
    return .{ .x = area.x + @as(f32, @floatCast(q[0] / scale)), .y = area.y + @as(f32, @floatCast(q[1] / scale)) };
}

/// A line over the viewport `area`: the line, the band's edges dashed, a handle at the centre
/// (moves it) and one along the line (turns it).
fn lineGuide(p: *Painter, c: *const Canvas, area: Rect, room: Rect, g: Line) Allocator.Error!void {
    const f: f64 = p.ui.geometry.scale.factor();
    const sz = c.size();
    const s = c.view.scale(sz[0], sz[1]);
    const mid_px = c.viewportAt(c.guideCentre(.{ .line = g }));
    const d = g.dir();
    const n = g.normal();
    const rb = roomBounds(area, room, f);
    const rw = rb[2] - rb[0];
    const rh = rb[3] - rb[1];
    // Far enough each way to cross the whole room.
    const reach = @abs(mid_px[0] - rb[0]) + @abs(mid_px[1] - rb[1]) + rw + rh;
    const half = c.guideHalf(g) * s;
    const white: u32 = 0xf0ffffff;
    const shade: u32 = 0x80000000;
    const at = struct {
        fn point(a: Rect, scale: f64, q: [2]f64) Ui.Point {
            return .{ .x = a.x + @as(f32, @floatCast(q[0] / scale)), .y = a.y + @as(f32, @floatCast(q[1] / scale)) };
        }
    }.point;
    const ends = struct {
        fn both(o: [2]f64, dv: [2]f64, r: f64) [2][2]f64 {
            return .{ .{ o[0] - dv[0] * r, o[1] - dv[1] * r }, .{ o[0] + dv[0] * r, o[1] + dv[1] * r } };
        }
    }.both;
    const line = ends(mid_px, d, reach);
    try p.line(at(area, f, line[0]), at(area, f, line[1]), 3, shade);
    try p.line(at(area, f, line[0]), at(area, f, line[1]), 1.2, white);
    // The band's edges, dashed: 8 logical pixels on, 6 off, from the point nearest the mid_px.
    if (half >= 2) for ([_]f64{ -1, 1 }) |side| {
        const o: [2]f64 = .{ mid_px[0] + n[0] * half * side, mid_px[1] + n[1] * half * side };
        const on = 8 * f;
        const period = 14 * f;
        // Only the dashes that may fall in the room.
        const span = @sqrt(rw * rw + rh * rh) + @abs(o[0] - (rb[0] + rb[2]) / 2) + @abs(o[1] - (rb[1] + rb[3]) / 2);
        var t = -@ceil(span / period) * period;
        while (t < span) : (t += period) {
            const a: [2]f64 = .{ o[0] + d[0] * t, o[1] + d[1] * t };
            const b: [2]f64 = .{ o[0] + d[0] * (t + on), o[1] + d[1] * (t + on) };
            if (@max(a[0], b[0]) < rb[0] or @min(a[0], b[0]) > rb[2] or @max(a[1], b[1]) < rb[1] or @min(a[1], b[1]) > rb[3]) continue;
            try p.line(at(area, f, a), at(area, f, b), 2.6, shade);
            try p.line(at(area, f, a), at(area, f, b), 1, white);
        }
    };
    const mid = at(area, f, mid_px);
    try p.rect(.{ .x = mid.x - 7, .y = mid.y - 7, .w = 14, .h = 14 }, shade, 7, 0);
    try p.rect(.{ .x = mid.x - 6, .y = mid.y - 6, .w = 12, .h = 12 }, white, 6, 0);
    const r = c.turnRadius();
    const turn = at(area, f, .{ mid_px[0] + d[0] * r, mid_px[1] + d[1] * r });
    try p.rect(.{ .x = turn.x - 6, .y = turn.y - 6, .w = 12, .h = 12 }, shade, 6, 2.6);
    try p.rect(.{ .x = turn.x - 5, .y = turn.y - 5, .w = 10, .h = 10 }, white, 5, 1.4);
}

/// Where the photo's visible part lies in the viewport `area` (logical pixels).
fn photoBox(c: *const Canvas, area: Rect, f: f32) ?Rect {
    if (c.view.width == 0 or c.view.height == 0) return null;
    const sz = c.size();
    if (sz[0] == 0 or sz[1] == 0) return null;
    const sc = c.view.scale(sz[0], sz[1]);
    const o = c.view.origin(sz[0], sz[1]);
    const left = std.math.clamp(@round(o[0]), 0, sz[0]);
    const top = std.math.clamp(@round(o[1]), 0, sz[1]);
    const right = std.math.clamp(@round(o[0] + @as(f64, @floatFromInt(c.view.width)) * sc), 0, sz[0]);
    const bottom = std.math.clamp(@round(o[1] + @as(f64, @floatFromInt(c.view.height)) * sc), 0, sz[1]);
    if (right <= left or bottom <= top) return null;
    const fd: f64 = f;
    return .{ .x = area.x + @as(f32, @floatCast(left / fd)), .y = area.y + @as(f32, @floatCast(top / fd)), .w = @floatCast((right - left) / fd), .h = @floatCast((bottom - top) / fd) };
}

/// A rectangle's corners in physical pixels: x0, y0, x1, y1.
fn pixels(r: Rect, f: f32) [4]i32 {
    return .{
        @intFromFloat(@round(r.x * f)),
        @intFromFloat(@round(r.y * f)),
        @intFromFloat(@round((r.x + r.w) * f)),
        @intFromFloat(@round((r.y + r.h) * f)),
    };
}

/// The area being marked (fractions of the picture) over the viewport `area`: a white line
/// with a dark one outside, seen on any photo.
fn pickBox(p: *Painter, c: *const Canvas, area: Rect, r: [4]f64) Allocator.Error!void {
    const f = p.ui.geometry.scale.factor();
    const sz = c.size();
    const sc = c.view.scale(sz[0], sz[1]);
    const o = c.view.origin(sz[0], sz[1]);
    const pw: f64 = @floatFromInt(c.view.width);
    const ph: f64 = @floatFromInt(c.view.height);
    const lx: f32 = @floatCast(@round(o[0] + r[0] * pw * sc) / f);
    const ly: f32 = @floatCast(@round(o[1] + r[1] * ph * sc) / f);
    const lw: f32 = @floatCast(@max(@round(r[2] * pw * sc) / f, 1));
    const lh: f32 = @floatCast(@max(@round(r[3] * ph * sc) / f, 1));
    const box: Rect = .{ .x = area.x + lx, .y = area.y + ly, .w = lw, .h = lh };
    try p.rect(.{ .x = box.x - 1, .y = box.y - 1, .w = box.w + 2, .h = box.h + 2 }, 0xc0000000, 0, 1);
    try p.rect(box, 0xffffffff, 0, 1);
}

/// The white frame around the photo's visible box, `width` logical pixels wide.
fn assessFrame(p: *Painter, c: *const Canvas, x0: i32, y0: i32, width: f32) Allocator.Error!void {
    if (c.view.width == 0 or c.view.height == 0 or width <= 0) return;
    const sz = c.size();
    if (sz[0] == 0 or sz[1] == 0) return;
    const f = p.ui.geometry.scale.factor();
    const sc = c.view.scale(sz[0], sz[1]);
    const o = c.view.origin(sz[0], sz[1]);
    const w: f64 = @as(f64, @floatFromInt(c.view.width)) * sc;
    const h: f64 = @as(f64, @floatFromInt(c.view.height)) * sc;
    const left = std.math.clamp(@round(o[0]), 0, sz[0]);
    const top = std.math.clamp(@round(o[1]), 0, sz[1]);
    const right = std.math.clamp(@round(o[0] + w), 0, sz[0]);
    const bottom = std.math.clamp(@round(o[1] + h), 0, sz[1]);
    if (right <= left or bottom <= top) return;
    try p.rect(.{
        .x = @as(f32, @floatCast((@as(f64, @floatFromInt(x0)) + left) / f)) - width,
        .y = @as(f32, @floatCast((@as(f64, @floatFromInt(y0)) + top) / f)) - width,
        .w = @as(f32, @floatCast((right - left) / f)) + 2 * width,
        .h = @as(f32, @floatCast((bottom - top) / f)) + 2 * width,
    }, 0xffffffff, 0, 0);
}

/// A word on a dark rounded patch, readable over any photo.
fn tag(p: *Painter, x: f32, y: f32, s: []const u8, style: Ui.TextStyle) Allocator.Error!void {
    const size = p.measure(s, style);
    try p.rect(.{ .x = x, .y = y, .w = size.x + 12, .h = size.y + 6 }, 0x99000000, 3, 0);
    try p.text(x + 6, p.baseline(y + 3, style), s, style);
}

fn pair(p: *Painter, c: *const Canvas, layers: Pair, x0: i32, y0: i32, waiting: u32) Allocator.Error!void {
    // Nothing developed yet: the picture's frame, still, in a quiet grey, so the photo takes
    // its place without a jump.
    if (layers.preview == null and layers.sharp == null) return frame(p, c, x0, y0, waiting);
    if (layers.preview) |l| try layer(p, c, l, x0, y0);
    if (layers.sharp) |l| try layer(p, c, l, x0, y0);
}

/// Where the picture lies at the current view, filled with `color`.
fn frame(p: *Painter, c: *const Canvas, x0: i32, y0: i32, color: u32) Allocator.Error!void {
    if (c.view.width == 0 or c.view.height == 0) return;
    const sz = c.size();
    if (sz[0] == 0 or sz[1] == 0) return;
    const f = p.ui.geometry.scale.factor();
    const sc = c.view.scale(sz[0], sz[1]);
    const o = c.view.origin(sz[0], sz[1]);
    const w: f64 = @as(f64, @floatFromInt(c.view.width)) * sc;
    const h: f64 = @as(f64, @floatFromInt(c.view.height)) * sc;
    try p.rect(.{
        .x = @floatCast((@as(f64, @floatFromInt(x0)) + @round(o[0])) / f),
        .y = @floatCast((@as(f64, @floatFromInt(y0)) + @round(o[1])) / f),
        .w = @floatCast(@round(w) / f),
        .h = @floatCast(@round(h) / f),
    }, color, 0, 0);
}

fn layer(p: *Painter, c: *const Canvas, l: Layer, x0: i32, y0: i32) Allocator.Error!void {
    const sz = c.size();
    const placed = c.view.place(sz[0], sz[1], l.want) orelse return;
    try p.photo(.{
        .offset = l.offset,
        .width = l.want.width,
        .height = l.want.height,
        .part_x = placed.part_x,
        .part_y = placed.part_y,
        .part_width = placed.part_width,
        .part_height = placed.part_height,
        .x = x0 +| placed.x,
        .y = y0 +| placed.y,
        .box_width = placed.width,
        .box_height = placed.height,
        .highlights = c.highlights and !c.masking,
        .shadows = c.shadows and !c.masking,
        .stripes = c.stripes,
        .stamp = l.stamp,
    });
}

/// A tool of the bar: its icon, what it is (with its key) and whether it is in use.
pub const Tool = struct {
    paint: widgets.IconPaintFn,
    tip: Ui.Label,
    on: bool,
    /// False: drawn faint, nothing happens (a tool still to come).
    enabled: bool = true,
};

/// What the bar shows of a mode the tools are in (a mask's shapes): its name before them, and
/// a choice after them (`selected` changes when another is pressed).
pub const BarMode = struct {
    label: Ui.Label,
    choices: []const Ui.Label = &.{},
    selected: ?*usize = null,
    choices_tip: ?Ui.Label = null,
};

/// The bar under the photo: the zoom (a click fits or shows 100 %), the `tools`, `caption` in
/// the middle (what the photo is: camera, lens, exposure), then the clipped shares
/// when shown, and the switches for the clipped highlights (a sun), the shadows (a moon),
/// before, before and after (a click shows the next way) and the colour assessment, then the
/// filmstrip's when it has one; each says what it is and its key in a tooltip. The tool clicked, if any, by its place in `tools`.
pub fn bar(ui: *Ui, id: Id, c: *Canvas, caption: []const u8, tools: []const Tool, mode: ?BarMode) Ui.Error!?usize {
    const t = &ui.theme;
    const dim: Ui.TextStyle = .{ .size = t.small_size, .color = t.text_dim };
    try ui.open(.none, .{ .width = .fill, .height = .px(bar_height), .fill = t.bar, .align_y = .center, .padding = .xy(6, 0), .gap = 2 });
    const zoom_id = part(id, @src(), 0);
    const zin = ui.interaction(zoom_id);
    if (zin.clicks > 0) c.toggleZoom(c.centre());
    const label: Ui.Label = if (c.view.zoom == null)
        try ui.format(.canvas_fit, &.{try percent(ui, c.zoomPercent())})
    else
        try ui.format(.canvas_zoom, &.{try percent(ui, c.zoomPercent())});
    try ui.textIn(zoom_id, label, .{ .size = t.small_size, .color = t.text }, .{
        .padding = .xy(8, 0),
        .height = .px(24),
        .align_y = .center,
        .hit = true,
        .radius = t.radius_sm,
        .fill = if (zin.held) t.control_press else if (zin.hovered) t.control_hover else 0,
    });
    try widgets.tooltip(ui, zoom_id, try widgets.withKey(ui, .{ .str = .tip_zoom }, .{ .data = "Z" }));
    var clicked: ?usize = null;
    if (mode) |md| {
        try ui.leaf(.none, .{ .width = .px(6) });
        try ui.textIn(.none, md.label, .{ .size = t.small_size, .weight = .semibold, .color = t.accent }, .{ .padding = .xy(4, 0) });
    }
    if (tools.len > 0) {
        try ui.leaf(.none, .{ .width = .px(6) });
        for (tools, 0..) |tool, i| {
            var on = tool.on;
            const tid = part(id, @src(), 16 + i);
            if (!tool.enabled) {
                _ = try widgets.iconButton(ui, tid, tool.paint, .{ .width = 30, .tip = tool.tip, .enabled = false });
            } else if (try widgets.iconSwitch(ui, tid, &on, tool.paint, .{ .tip = tool.tip })) clicked = i;
        }
    }
    if (mode) |md| if (md.selected) |sel| if (md.choices.len > 0) {
        try ui.leaf(.none, .{ .width = .px(8) });
        const sid = part(id, @src(), 0);
        _ = try widgets.segmented(ui, sid, md.choices, sel, .{ .width = .px(150) });
        if (md.choices_tip) |tip| try widgets.tooltip(ui, sid, tip);
    };
    // The caption in the middle of the room left, then the shares: in a narrow bar the caption
    // gives way first, then the shares, never the switches.
    try ui.open(.none, .{ .width = .fill, .height = .fill, .align_y = .center, .clip = true });
    try ui.open(.none, .{ .width = .fill, .height = .fill, .align_x = .center, .align_y = .center, .clip = true, .padding = .xy(8, 0) });
    if (caption.len > 0) try ui.text(.none, .{ .data = caption }, .{ .size = t.small_size, .color = t.text });
    ui.close();
    if (c.shares) |s| {
        if (c.highlights or c.shadows) try ui.leaf(.none, .{ .width = .px(8) });
        if (c.highlights) {
            try ui.text(.none, try ui.format(.canvas_highlights, &.{try share(ui, s.highlights)}), dim);
            try ui.leaf(.none, .{ .width = .px(10) });
        }
        if (c.shadows) {
            try ui.text(.none, try ui.format(.canvas_shadows, &.{try share(ui, s.shadows)}), dim);
            try ui.leaf(.none, .{ .width = .px(10) });
        }
    }
    ui.close();
    if (c.cpu_tip) |tip| {
        if (try widgets.iconButton(ui, cpuId(id), paintCpu, .{ .tip = tip })) c.cpu_pressed = true;
        try ui.leaf(.none, .{ .width = .px(6) });
    }
    const shift_j = try ui.format(.shortcut_shift, &.{"J"});
    _ = try widgets.iconSwitch(ui, part(id, @src(), 1), &c.highlights, paintSun, .{ .tip = try widgets.withKey(ui, .{ .str = .tip_highlights }, .{ .data = "J" }) });
    _ = try widgets.iconSwitch(ui, part(id, @src(), 4), &c.shadows, paintMoon, .{ .tip = try widgets.withKey(ui, .{ .str = .tip_shadows }, shift_j) });
    _ = try widgets.iconSwitch(ui, part(id, @src(), 2), &c.show_before, widgets.paintBefore, .{ .tip = try widgets.withKey(ui, .{ .str = .tip_before }, .{ .data = "\\" }) });
    var on = c.compare != .off;
    const tip: Ui.Label = .{ .str = switch (c.compare) {
        .off => .tip_compare_off,
        .vertical => .tip_compare_vertical,
        .horizontal => .tip_compare_horizontal,
        .side_by_side => .tip_compare_side,
    } };
    const icon: widgets.IconPaintFn = switch (c.compare) {
        .off, .vertical => paintSplit,
        .horizontal => paintAcross,
        .side_by_side => if (c.stacked()) paintStacked else paintSide,
    };
    if (try widgets.iconSwitch(ui, part(id, @src(), 3), &on, icon, .{ .tip = try widgets.withKey(ui, tip, .{ .data = "Y" }) })) c.compare = c.compare.next();
    _ = try widgets.iconSwitch(ui, part(id, @src(), 5), &c.assess, paintAssess, .{ .tip = try widgets.withKey(ui, .{ .str = .tip_assess }, .{ .data = "A" }) });
    if (c.filmstrip) |shown| {
        var strip = shown;
        try ui.leaf(.none, .{ .width = .px(6) });
        const strip_tip: Ui.Label = .{ .str = if (shown) .tip_filmstrip_hide else .tip_filmstrip_show };
        if (try widgets.iconSwitch(ui, part(id, @src(), 6), &strip, paintFilmstrip, .{ .tip = try widgets.withKey(ui, strip_tip, .{ .data = "F" }) })) c.filmstrip = strip;
    }
    ui.close();
    return clicked;
}

fn cpuId(bar_id: Id) Id {
    return part(bar_id, @src(), 0);
}

/// The mark of a photo developed on the CPU, in the bar `bar_id` (for tests).
pub fn cpuRect(ui: *const Ui, bar_id: Id) ?Rect {
    return ui.interaction(cpuId(bar_id)).rect;
}

/// A processor: a square with its legs, a smaller one inside.
fn paintCpu(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 14) / 2);
    try p.rect(.{ .x = x + 2, .y = y + 2, .w = 10, .h = 10 }, color, 1, 1.3);
    try p.rect(.{ .x = x + 5, .y = y + 5, .w = 4, .h = 4 }, color, 0.5, 0);
    for ([_]f32{ 4, 8.7 }) |o| {
        try p.rect(.{ .x = x + o, .y = y, .w = 1.3, .h = 2 }, color, 0, 0);
        try p.rect(.{ .x = x + o, .y = y + 12, .w = 1.3, .h = 2 }, color, 0, 0);
        try p.rect(.{ .x = x, .y = y + o, .w = 2, .h = 1.3 }, color, 0, 0);
        try p.rect(.{ .x = x + 12, .y = y + o, .w = 2, .h = 1.3 }, color, 0, 0);
    }
}

/// The graduated filter's tool: a frame whose top is filled, fading in lines towards the middle.
pub fn paintGraduated(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 12) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 14, .h = 12 }, color, 1.5, 1);
    try p.rect(.{ .x = x, .y = y, .w = 14, .h = 3 }, color, 0, 0);
    try p.rect(.{ .x = x + 1, .y = y + 4.5, .w = 12, .h = 1.5 }, color, 0, 0);
    try p.rect(.{ .x = x + 1, .y = y + 7.5, .w = 12, .h = 0.8 }, color, 0, 0);
}

/// The vignette's tool: a frame whose corners are filled around an oval.
pub fn paintVignette(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 12) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 14, .h = 12 }, color, 1.5, 1);
    // The corners: small filled squares behind an oval drawn in the background.
    for ([_][2]f32{ .{ 0, 0 }, .{ 10, 0 }, .{ 0, 8 }, .{ 10, 8 } }) |o| try p.rect(.{ .x = x + o[0], .y = y + o[1], .w = 4, .h = 4 }, color, 1.5, 0);
    try p.rect(.{ .x = x + 2.5, .y = y + 2, .w = 9, .h = 8 }, color, 4.5, 1);
}

/// Retouching: a spot (a ring), its source (a dotted ring) and the line between them.
pub fn paintRetouch(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 16) / 2);
    const y = @round(area.y + (area.h - 16) / 2);
    try p.rect(.{ .x = x + 1, .y = y + 8, .w = 7, .h = 7 }, color, 3.5, 1.2);
    for (0..6) |k| {
        const t = @as(f32, @floatFromInt(k)) * std.math.pi / 3.0;
        try p.rect(.{ .x = x + 11.5 + 3.5 * @cos(t) - 0.8, .y = y + 4.5 + 3.5 * @sin(t) - 0.8, .w = 1.6, .h = 1.6 }, color, 0.8, 0);
    }
    try p.line(.{ .x = x + 7, .y = y + 9 }, .{ .x = x + 9, .y = y + 7 }, 1.2, color);
}

/// A mask's gradient: a line with the fade's edges dashed on both sides.
pub fn paintGradientShape(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 12) / 2);
    try p.rect(.{ .x = x, .y = y + 5.4, .w = 14, .h = 1.4 }, color, 0, 0);
    for ([_]f32{ 1, 10 }) |dy| {
        var dx: f32 = 0;
        while (dx < 14) : (dx += 4) try p.rect(.{ .x = x + dx, .y = y + dy, .w = 2.2, .h = 1 }, color, 0, 0);
    }
    try p.rect(.{ .x = x + 5, .y = y + 4, .w = 4, .h = 4 }, color, 2, 0);
}

/// A mask's ellipse: an oval inside a wider one.
pub fn paintEllipseShape(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 16) / 2);
    const y = @round(area.y + (area.h - 12) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 16, .h = 12 }, color, 6, 1);
    try p.rect(.{ .x = x + 4, .y = y + 3, .w = 8, .h = 6 }, color, 3, 1.2);
}

/// A pen's path: a curve between two nodes, a handle off one.
pub fn paintPathShape(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 14) / 2);
    try p.line(.{ .x = x + 2, .y = y + 12 }, .{ .x = x + 6, .y = y + 4 }, 1.3, color);
    try p.line(.{ .x = x + 6, .y = y + 4 }, .{ .x = x + 12, .y = y + 2 }, 1.3, color);
    try p.rect(.{ .x = x, .y = y + 10, .w = 4, .h = 4 }, color, 0, 0);
    try p.rect(.{ .x = x + 10.5, .y = y + 0.5, .w = 3, .h = 3 }, color, 0, 1);
}

/// The crop's tool: two corners of a frame, crossing.
pub fn paintCrop(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 14) / 2);
    try p.rect(.{ .x = x + 3, .y = y, .w = 1.5, .h = 11 }, color, 0, 0);
    try p.rect(.{ .x = x + 3, .y = y + 9.5, .w = 11, .h = 1.5 }, color, 0, 0);
    try p.rect(.{ .x = x, .y = y + 3, .w = 11, .h = 1.5 }, color, 0, 0);
    try p.rect(.{ .x = x + 9.5, .y = y + 3, .w = 1.5, .h = 11 }, color, 0, 0);
}

/// The straightening tool: a leaning line over a level one.
pub fn paintStraighten(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 14) / 2);
    try p.rect(.{ .x = x, .y = y + 9, .w = 14, .h = 1.2 }, color, 0, 0);
    try p.line(.{ .x = x + 1, .y = y + 12 }, .{ .x = x + 13, .y = y + 3 }, 1.5, color);
    try p.rect(.{ .x = x + 5.5, .y = y + 6, .w = 3, .h = 3 }, color, 1.5, 0);
}

fn percent(ui: *Ui, v: f64) Allocator.Error![]const u8 {
    return if (v < 10) ui.number("{d:.1}", .{v}) else ui.number("{d:.0}", .{v});
}

fn share(ui: *Ui, v: f64) Allocator.Error![]const u8 {
    return ui.number("{d:.2}", .{v * 100});
}

pub fn paintSun(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    try shapeIn(p, area, &icons.sun, color);
}

pub fn paintMoon(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    try shapeIn(p, area, &icons.moon, color);
}

fn shapeIn(p: *Painter, area: Rect, sh: *const @import("bz_font").Font.Shape, color: u32) Allocator.Error!void {
    const side: f32 = icons.icon_px;
    try p.shape(sh, @round(area.x + (area.w - side) / 2), @round(area.y + (area.h - side) / 2), side, color);
}

/// A 14 × 10 frame cut by a line.
fn paintSplit(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 10) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 14, .h = 10 }, color, 1.5, 1);
    try p.rect(.{ .x = x + 6, .y = y - 2, .w = 2, .h = 14 }, color, 0, 0);
}

/// A 14 × 10 frame cut across.
fn paintAcross(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 10) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 14, .h = 10 }, color, 1.5, 1);
    try p.rect(.{ .x = x - 2, .y = y + 4, .w = 18, .h = 2 }, color, 0, 0);
}

/// Two 7 × 10 frames side by side.
fn paintSide(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 16) / 2);
    const y = @round(area.y + (area.h - 10) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 7, .h = 10 }, color, 1.5, 1);
    try p.rect(.{ .x = x + 9, .y = y, .w = 7, .h = 10 }, color, 1.5, 1);
}

/// Two 14 × 5 frames one above the other.
fn paintStacked(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 12) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 14, .h = 5 }, color, 1.5, 1);
    try p.rect(.{ .x = x, .y = y + 7, .w = 14, .h = 5 }, color, 1.5, 1);
}

/// A photo in a wide frame: a 14 × 12 outline round a filled 6 × 4.
/// The filmstrip: three frames in a row on a line.
fn paintFilmstrip(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 16) / 2);
    const y = @round(area.y + (area.h - 12) / 2);
    for (0..3) |i| try p.rect(.{ .x = x + @as(f32, @floatFromInt(i)) * 6, .y = y, .w = 4, .h = 7 }, color, 1, 0);
    try p.rect(.{ .x = x, .y = y + 10, .w = 16, .h = 1.5 }, color, 0, 0);
}

fn paintAssess(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 12) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 14, .h = 12 }, color, 1.5, 1);
    try p.rect(.{ .x = x + 4, .y = y + 4, .w = 6, .h = 4 }, color, 0, 0);
}
