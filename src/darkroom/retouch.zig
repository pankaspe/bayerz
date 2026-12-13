//! Retouching in the darkroom: the Retouch row's body (the tool, how it works, the spots one
//! row each, the chosen one's fill, feather and opacity) and the strip over the photo while the
//! tool is on. Spots are placed, picked and moved on the photo (`canvas`); the window maps them
//! to the camera's picture, where the edit keeps them.

const std = @import("std");
const bz_ui = @import("bz_ui");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const Document = @import("Document.zig");
const sidebar = @import("sidebar.zig");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const w = bz_ui.widgets;
const cv = bz_ui.canvas;
const Sidebar = sidebar.Sidebar;
const Spot = pipe.retouch.Spot;

/// What the controls of a spot asked: the spot at `index` changed so, or taken away.
pub const Ask = union(enum) {
    remove: usize,
    mode: struct { index: usize, mode: pipe.retouch.Mode },
    feather: struct { index: usize, value: f32 },
    opacity: struct { index: usize, value: f32 },
};

/// A slider of a spot held: its value shown, recorded once let go.
pub const Hold = struct { index: usize, opacity: bool, value: f32 };

/// A spot placed or drawn, waiting for its source (found on the developing lane): positions on
/// the camera's picture, as the edit keeps them.
pub const Pending = struct {
    circle: ?pipe.retouch.Circle = null,
    nodes: [cv.max_path_nodes]pipe.mask.Node = undefined,
    len: u8 = 0,
    mode: pipe.retouch.Mode = .heal,

    /// The spot with its source `source`.
    pub fn spot(p: *const Pending, source: [2]f32) Spot {
        return .{
            .shape = if (p.circle) |c| .{ .circle = c } else .{ .path = p.nodes[0..p.len] },
            .source = source,
            .mode = p.mode,
        };
    }

    /// A source when none was found: beside the spot, three of its sizes away, within the
    /// picture (`size`: the camera's picture, pixels).
    pub fn fallback(p: *const Pending, size: [2]f64) [2]f32 {
        var lo: [2]f64 = .{ 1, 1 };
        var hi: [2]f64 = .{ 0, 0 };
        if (p.circle) |c| {
            const long = @max(size[0], size[1]);
            for (0..2) |j| {
                const r = c.radius * long / size[j];
                lo[j] = c.centre[j] - r;
                hi[j] = c.centre[j] + r;
            }
        } else for (p.nodes[0..p.len]) |n| for (0..2) |j| {
            lo[j] = @min(lo[j], n.at[j]);
            hi[j] = @max(hi[j], n.at[j]);
        };
        // The same distance on the photo both ways: three of the larger extent.
        const ext = @max((hi[0] - lo[0]) * size[0], (hi[1] - lo[1]) * size[1]);
        const d = [2]f64{ 3 * ext / size[0], 3 * ext / size[1] };
        for ([_][2]f64{ .{ d[0], 0 }, .{ -d[0], 0 }, .{ 0, d[1] }, .{ 0, -d[1] } }) |o| {
            if (lo[0] + o[0] >= 0 and hi[0] + o[0] <= 1 and lo[1] + o[1] >= 0 and hi[1] + o[1] <= 1)
                return .{ @floatCast(o[0]), @floatCast(o[1]) };
        }
        return .{ @floatCast(std.math.clamp(d[0], 0, 1)), 0 };
    }
};

/// The spots of `doc`'s edit.
pub fn spotsOf(doc: *const Document) []const Spot {
    const inst = doc.edit.find(.retouch, "") orelse return &.{};
    return inst.spots;
}

/// The spot asked of `doc` (one history entry), or nothing when the edit cannot change.
pub fn apply(s: *Sidebar, doc: *Document, ask: Ask) std.mem.Allocator.Error!void {
    const spots = spotsOf(doc);
    const index = switch (ask) {
        .remove => |i| i,
        inline else => |a| a.index,
    };
    if (index >= spots.len) return;
    var spot = spots[index];
    switch (ask) {
        .remove => {},
        .mode => |a| spot.mode = a.mode,
        .feather => |a| spot.feather = std.math.clamp(a.value, 0, pipe.retouch.max_feather),
        .opacity => |a| spot.opacity = std.math.clamp(a.value, 0, 1),
    }
    doc.setSpot(index, if (ask == .remove) null else spot) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return,
    };
    if (ask == .remove) {
        if (s.spot) |c| s.spot = if (c == index) null else if (c > index) c - 1 else c;
    }
}

/// The Retouch row's body: the tool, how it works, the spots, the chosen one's controls.
pub fn body(ui: *Ui, mod_id: Id, s: *Sidebar, doc: *const Document) Ui.Error!void {
    const t = &ui.theme;
    const spots = spotsOf(doc);
    if (s.spot) |i| if (i >= spots.len) {
        s.spot = null;
    };
    try ui.open(.none, .{ .width = .fill, .gap = 6, .padding = .{ .top = 2, .bottom = 4 } });
    const tool_id = Id.from(mod_id, @src(), 0);
    if (try w.button(ui, tool_id, .{ .str = .retouch_on_photo }, .{ .kind = if (s.retouching) .primary else .normal })) s.tool_ask = .retouch;
    try w.tooltip(ui, tool_id, try w.withKey(ui, .{ .str = .tip_tool_retouch }, .{ .data = "Q" }));
    ui.close();
    try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = .retouch_hint }, .{ .size = t.small_size, .color = t.text_dim }, .{ .top = 2, .bottom = 4 });
    if (s.spot_busy) try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = .retouch_finding }, .{ .size = t.small_size, .color = t.text }, .{ .bottom = 4 });
    if (s.spot_note) |n| try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = n }, .{ .size = t.small_size, .color = t.text }, .{ .bottom = 4 });
    const list = Id.from(mod_id, @src(), 0);
    for (spots, 0..) |sp, i| {
        const rid = Id.from(list, @src(), i);
        const chosen = s.spot == i;
        const r = try w.listRow(ui, rid, .{ .selected = chosen, .height = 26 });
        try ui.text(.none, try ui.format(.retouch_spot_row, &.{
            try ui.print("{d}", .{i + 1}),
            ui.say(if (sp.shape == .circle) .retouch_circle else .retouch_lasso),
            ui.say(if (sp.mode == .heal) .retouch_heal else .retouch_clone),
        }), .{ .size = t.text_size, .color = t.text, .weight = if (chosen) .semibold else .regular });
        try ui.leaf(.none, .{ .width = .fill });
        const x_id = Id.from(rid, @src(), 0);
        if (try w.iconButton(ui, x_id, w.paintDelete, .{ .tip = try ui.format(.tip_retouch_remove, &.{try ui.print("{d}", .{i + 1})}) })) s.spot_ask = .{ .remove = i };
        r.end();
        if (r.clicked) {
            s.spot = if (chosen) null else i;
            s.retouching = true;
            ui.requestFrame();
        }
    }
    if (s.spot) |i| try controls(ui, Id.from(mod_id, @src(), 0), s, spots[i], i, true);
}

/// The chosen spot's fill, feather and opacity (`wide`: one under the other, for the row);
/// with none chosen, the fill of the next spot.
fn controls(ui: *Ui, id: Id, s: *Sidebar, spot: ?Spot, index: usize, wide: bool) Ui.Error!void {
    const labels = [_]Ui.Label{ .{ .str = .retouch_heal }, .{ .str = .retouch_clone } };
    const mode = if (spot) |sp| sp.mode else s.spot_mode;
    var sel: usize = @backingInt(mode);
    const seg_id = Id.from(id, @src(), 0);
    try ui.open(.none, .{ .width = if (wide) .fill else .px(130), .direction = .column });
    if (try w.segmented(ui, seg_id, &labels, &sel, .{})) {
        const m: pipe.retouch.Mode = if (sel == 0) .heal else .clone;
        if (spot != null) s.spot_ask = .{ .mode = .{ .index = index, .mode = m } } else s.spot_mode = m;
    }
    ui.close();
    try w.tooltip(ui, seg_id, .{ .str = .tip_retouch_mode });
    const sp = spot orelse return;
    inline for (.{ false, true }) |opacity| {
        const fid = Id.from(id, @src(), @intFromBool(opacity));
        const held = try w.sliderHeld(ui, fid);
        const own: f32 = if (opacity) sp.opacity * 100 else sp.feather * 100;
        var v: f32 = if (s.spot_hold) |h| (if (h.index == index and h.opacity == opacity) h.value else own) else own;
        try ui.open(.none, .{ .width = if (wide) .fill else .px(150), .direction = .column });
        const o: w.SliderOptions = if (opacity)
            .{ .min = 0, .max = 100, .default = 100, .precision = 0, .unit = "%", .label = .{ .str = .retouch_opacity } }
        else
            .{ .min = 0, .max = 5, .default = 0.2, .precision = 1, .unit = "%", .label = .{ .str = .retouch_feather } };
        const moved = try w.slider(ui, fid, &v, o);
        ui.close();
        try w.tooltip(ui, fid, .{ .str = if (opacity) .tip_retouch_opacity else .tip_retouch_feather });
        const holding = if (s.spot_hold) |h| h.index == index and h.opacity == opacity else false;
        if (moved and held) {
            s.spot_hold = .{ .index = index, .opacity = opacity, .value = v };
        } else if (moved or (holding and !held)) {
            s.spot_hold = null;
            s.spot_ask = if (opacity) .{ .opacity = .{ .index = index, .value = v / 100 } } else .{ .feather = .{ .index = index, .value = v / 100 } };
        }
    }
}

/// The strip over the photo while retouching: the fill, the chosen spot's feather and opacity,
/// Done.
pub fn strip(ui: *Ui, id: Id, s: *Sidebar, doc: *const Document, over: Ui.Rect) Ui.Error!void {
    const t = &ui.theme;
    const spots = spotsOf(doc);
    const chosen: ?usize = if (s.spot) |i| (if (i < spots.len) i else null) else null;
    try ui.open(id, .{
        .direction = .row,
        .align_y = .center,
        .gap = 10,
        .padding = .{ .left = 10, .right = 8, .top = 4, .bottom = 4 },
        .fill = t.popup,
        .border = 1,
        .border_color = t.popup_border,
        .radius = t.radius,
        .hit = true,
        .float = .{ .anchor = .{ .rect = over }, .at = .{ .center, .end }, .pivot = .{ .center, .end }, .offset = .{ .y = -16 } },
    });
    try w.iconMark(ui, cv.paintRetouch, t.category_strong[@backingInt(sidebar.Category.raw)], .{ .width = 16, .height = 24 });
    try ui.text(.none, .{ .str = .module_retouch }, .{ .size = t.text_size, .weight = .semibold, .color = t.text });
    if (chosen) |i| {
        try ui.text(.none, try ui.format(.change_spot, &.{try ui.print("{d}", .{i + 1})}), .{ .size = t.small_size, .color = t.text_dim });
        try controls(ui, Id.from(id, @src(), 0), s, spots[i], i, false);
    } else {
        try controls(ui, Id.from(id, @src(), 0), s, null, 0, false);
        try ui.text(.none, .{ .str = .retouch_strip_hint }, .{ .size = t.small_size, .color = t.text_dim });
    }
    const done = Id.from(id, @src(), 0);
    if (try w.button(ui, done, .{ .str = .tool_done }, .{})) s.tool_ask = .done;
    try w.tooltip(ui, done, .{ .str = .tip_tool_done });
    ui.close();
}
