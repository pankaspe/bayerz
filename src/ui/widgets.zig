//! The controls: buttons, toggles, sliders, dropdowns, tabs, sections, a histogram, scrolled
//! views and menus, made of the core's elements and drawn in `ui.theme`. Each answers what
//! changed in this frame; what it remembers lives in the core under its id, and the ids of its
//! parts come from its own. Every control is reached by the arrows ↑ ↓ and used from the
//! keyboard: ← → change it, Enter or Space act.

const std = @import("std");
const text = @import("bz_core").text;
const Allocator = std.mem.Allocator;
const platform = @import("bz_platform");
const Ui = @import("Ui.zig");
const icons = @import("icons.zig");
const Id = Ui.Id;
const Label = Ui.Label;
const Rect = Ui.Rect;
const Point = Ui.Point;
const Size = Ui.Size;
const Insets = Ui.Insets;
const Painter = Ui.Painter;
const Interaction = Ui.Interaction;
const Key = platform.Key;

pub const Error = Ui.Error;

/// The id of a widget's `index`th part of the kind written at `src`.
fn part(owner: Id, src: std.builtin.SourceLocation, index: u64) Id {
    return Id.from(owner, src, index);
}

/// Enter or Space on the focused `id` (a press, not a repeat): used.
pub fn activates(ui: *Ui, id: Id) bool {
    const k = ui.keyFor(id) orelse return false;
    if (k.action != .press) return false;
    switch (k.key) {
        .enter, .keypad_enter, .space => {
            ui.consumeKey();
            return true;
        },
        else => return false,
    }
}

/// The focused `id`'s key, pressed or repeated.
fn keyDown(ui: *Ui, id: Id) ?platform.event.KeyEvent {
    const k = ui.keyFor(id) orelse return null;
    return if (k.action == .release) null else k;
}

pub fn ring(in: Interaction) f32 {
    return if (in.focus_visible) 2 else 0;
}

// ---------------------------------------------------------------------------------------------
// Icons, drawn with lines.

pub const Icon = enum { chevron_down, chevron_right, check };

const IconPaint = struct { icon: Icon, color: u32 };

fn paintIcon(v: *const IconPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    const r = @min(a.w, a.h) / 2;
    const w = @max(r / 4, 1.25);
    const pts: [3]Point = switch (v.icon) {
        .chevron_down => .{ .{ .x = cx - r * 0.6, .y = cy - r * 0.3 }, .{ .x = cx, .y = cy + r * 0.3 }, .{ .x = cx + r * 0.6, .y = cy - r * 0.3 } },
        .chevron_right => .{ .{ .x = cx - r * 0.3, .y = cy - r * 0.6 }, .{ .x = cx + r * 0.3, .y = cy }, .{ .x = cx - r * 0.3, .y = cy + r * 0.6 } },
        .check => .{ .{ .x = cx - r * 0.65, .y = cy }, .{ .x = cx - r * 0.2, .y = cy + r * 0.45 }, .{ .x = cx + r * 0.65, .y = cy - r * 0.5 } },
    };
    try p.line(pts[0], pts[1], w, v.color);
    try p.line(pts[1], pts[2], w, v.color);
}

/// An icon in a square box of `size`.
pub fn icon(ui: *Ui, which: Icon, color: u32, size: f32) Error!void {
    try ui.leaf(.none, .{ .width = .px(size), .height = .px(size), .paint = try ui.paintWith(IconPaint, .{ .icon = which, .color = color }, paintIcon) });
}

// ---------------------------------------------------------------------------------------------
// Button.

pub const ButtonKind = enum {
    normal,
    /// The one action that matters here, on the accent.
    primary,
    /// No background until the pointer is over it (bars).
    ghost,
};

pub const ButtonOptions = struct {
    kind: ButtonKind = .normal,
    width: Size = .fit_content,
    enabled: bool = true,
    /// A chevron after the words: it opens a menu.
    chevron: bool = false,
    /// An icon before the words.
    icon: ?IconPaintFn = null,
};

/// A button with a label: true when clicked, or Enter/Space while focused.
pub fn button(ui: *Ui, id: Id, label: Label, o: ButtonOptions) Error!bool {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const clicked = o.enabled and (in.clicks > 0 or activates(ui, id));
    const fill: u32 = switch (o.kind) {
        .normal => if (in.held) t.control_press else if (in.hovered) t.control_hover else t.control,
        .primary => if (in.hovered or in.held) t.accent_hover else t.accent,
        .ghost => if (in.held) t.control_press else if (in.hovered) t.control_hover else 0,
    };
    const color = if (!o.enabled) t.text_off else if (o.kind == .primary) t.on_accent else t.text;
    if (o.chevron or o.icon != null) {
        try ui.open(id, .{
            .width = o.width,
            .height = .px(t.control_height),
            .padding = .{ .left = if (o.icon != null) 8 else 10, .right = if (o.chevron) 6 else 12 },
            .gap = 4,
            .align_y = .center,
            .fill = if (o.enabled) fill else t.control,
            .radius = t.radius,
            .border = ring(in),
            .border_color = t.focus,
            .hit = o.enabled,
            .focusable = o.enabled,
        });
        if (o.icon) |paint| try ui.leaf(.none, .{ .width = .px(16), .height = .px(16), .paint = try ui.paintWith(SwitchPaint, .{ .paint = paint, .color = color }, paintSwitch) });
        try ui.text(.none, label, .{ .size = t.text_size, .color = color });
        if (o.chevron) try icon(ui, .chevron_down, if (o.enabled) t.text_dim else t.text_off, 14);
        ui.close();
        return clicked;
    }
    try ui.textIn(id, label, .{ .size = t.text_size, .color = color, .alignment = .center, .weight = if (o.kind == .primary) .semibold else .regular }, .{
        .width = o.width,
        .height = .px(t.control_height),
        .padding = .xy(12, 0),
        .fill = if (o.enabled) fill else t.control,
        .radius = t.radius,
        .border = ring(in),
        .border_color = t.focus,
        .hit = o.enabled,
        .focusable = o.enabled,
    });
    return clicked;
}

// ---------------------------------------------------------------------------------------------
// Tooltip.

/// The pointer rests this long on an element before its tooltip shows.
pub const tooltip_delay_ns = 500 * std.time.ns_per_ms;

const TipState = struct {
    /// When the pointer came to rest on the element; 0: not on it.
    since: u64 = 0,
    /// Pressed: hidden until the pointer leaves.
    dismissed: bool = false,
};

/// What `id` is for (its name, and its key when it has one), shown in a small box beside it
/// once the pointer has rested on it, or at once while it holds the keyboard's focus. Written
/// after the element; it takes no pointer.
pub fn tooltip(ui: *Ui, id: Id, label: Label) Error!void {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const st = try ui.state(TipState, part(id, @src(), 0), .{});
    if (!in.hovered) {
        st.* = .{};
    } else {
        if (in.pressed or in.held) st.dismissed = true;
        if (st.since == 0) st.since = @max(ui.now, 1);
        // Asked again each frame: a frame made for something else in between takes the wake.
        if (!st.dismissed and ui.now < st.since + tooltip_delay_ns) ui.wakeAt(st.since + tooltip_delay_ns);
    }
    const rested = in.hovered and !st.dismissed and ui.now >= st.since + tooltip_delay_ns;
    if (!(rested or (in.focus_visible and !in.held))) return;
    const r = in.rect orelse return;
    try ui.textIn(part(id, @src(), 0), label, .{ .size = t.small_size, .color = t.text }, .{
        .padding = .xy(8, 4),
        .fill = t.popup,
        .border = 1,
        .border_color = t.popup_border,
        .radius = t.radius_sm,
        // Above the element, centred; below when there is no room.
        .float = .{ .anchor = .{ .rect = r }, .at = .{ .center, .start }, .pivot = .{ .center, .end }, .offset = .{ .y = 6 } },
    });
}

/// A tooltip's words: a name and its key, "Clipped highlights · J".
pub fn withKey(ui: *Ui, name: Label, key: Label) Error!Label {
    return ui.format(.tip_with_key, &.{ try ui.resolve(name), try ui.resolve(key) });
}

// ---------------------------------------------------------------------------------------------
// Icon switch.

pub const IconSwitchOptions = struct {
    width: f32 = 30,
    height: f32 = 24,
    /// What it does, for its tooltip.
    tip: ?Label = null,
};

/// A switch shown as an icon (`paint` draws it in the colour it is given): the accent behind
/// it when on. True when it flipped `on` (a click, or Enter/Space while focused).
pub fn iconSwitch(ui: *Ui, id: Id, on: *bool, paint: IconPaintFn, o: IconSwitchOptions) Error!bool {
    const t = &ui.theme;
    const in = ui.interaction(id);
    var changed = false;
    if (in.clicks > 0 or activates(ui, id)) {
        on.* = !on.*;
        changed = true;
    }
    const colors = t.iconSwitch(on.*, in.hovered, in.held);
    try ui.leaf(id, .{
        .width = .px(o.width),
        .height = .px(o.height),
        .hit = true,
        .focusable = true,
        .radius = t.radius_sm,
        .fill = colors.fill,
        .border = ring(in),
        .border_color = t.focus,
        .paint = try ui.paintWith(SwitchPaint, .{ .paint = paint, .color = colors.icon }, paintSwitch),
    });
    if (o.tip) |tip| try tooltip(ui, id, tip);
    return changed;
}

pub const SwitchButtonOptions = struct {
    /// Its words beside the icon; false: the icon alone (no room), a plain icon switch.
    words: bool = true,
    tip: ?Label = null,
};

/// A switch with an icon and its words, outlined; on, a tick after them, the words in
/// semibold and the icon in the accent. True when it flipped `on`.
pub fn switchButton(ui: *Ui, id: Id, on: *bool, paint: IconPaintFn, label: Label, o: SwitchButtonOptions) Error!bool {
    if (!o.words) return iconSwitch(ui, id, on, paint, .{ .tip = o.tip });
    const t = &ui.theme;
    const in = ui.interaction(id);
    const changed = in.clicks > 0 or activates(ui, id);
    if (changed) on.* = !on.*;
    try ui.open(id, .{
        .height = .px(t.control_height),
        .padding = .xy(8, 0),
        .gap = 5,
        .align_y = .center,
        .radius = t.radius,
        .fill = if (in.held) t.control_press else if (in.hovered) t.control_hover else if (on.*) t.control else 0,
        .border = @max(ring(in), 1),
        .border_color = if (in.focus_visible) t.focus else t.edge,
        .hit = true,
        .focusable = true,
    });
    try iconMark(ui, paint, if (on.*) t.accent else t.text_dim, .{ .width = 18, .height = 18 });
    try ui.text(.none, label, .{ .size = t.text_size, .color = t.text, .weight = if (on.*) .semibold else .regular });
    if (on.*) try iconMark(ui, paintTick, t.accent, .{ .width = 12, .height = 12 });
    ui.close();
    if (o.tip) |tip| try tooltip(ui, id, tip);
    return changed;
}

/// A tick: on, chosen.
fn paintTick(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    try p.line(.{ .x = cx - 5, .y = cy }, .{ .x = cx - 2, .y = cy + 3 }, 1.6, color);
    try p.line(.{ .x = cx - 2, .y = cy + 3 }, .{ .x = cx + 4, .y = cy - 4 }, 1.6, color);
}

pub const IconButtonOptions = struct {
    width: f32 = 24,
    height: f32 = 24,
    /// What it does, for its tooltip.
    tip: ?Label = null,
    /// False: drawn faint, and nothing happens (nothing to do now).
    enabled: bool = true,
    /// The icon in the accent: it marks a state (a point pinned) that the click undoes.
    accent: bool = false,
};

/// A button shown as an icon: true when it was clicked (or Enter/Space while focused).
pub fn iconButton(ui: *Ui, id: Id, paint: IconPaintFn, o: IconButtonOptions) Error!bool {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const clicked = o.enabled and (in.clicks > 0 or activates(ui, id));
    const live = o.enabled and (in.hovered or in.held);
    try ui.leaf(id, .{
        .width = .px(o.width),
        .height = .px(o.height),
        .hit = true,
        .focusable = o.enabled,
        .radius = t.radius_sm,
        .fill = if (!live) 0 else if (in.held) t.control_press else t.control_hover,
        .border = ring(in),
        .border_color = t.focus,
        .paint = try ui.paintWith(SwitchPaint, .{ .paint = paint, .color = if (!o.enabled) t.text_off else if (o.accent) (if (live) t.accent_hover else t.accent) else if (live) t.text else t.text_dim }, paintSwitch),
    });
    if (o.tip) |tip| try tooltip(ui, id, tip);
    return clicked;
}

/// ↺, back to the defaults.
pub fn paintReset(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const side: f32 = icons.icon_px;
    try p.shape(&icons.reset, @round(a.x + (a.w - side) / 2), @round(a.y + (a.h - side) / 2), side, color);
}

/// A mask: a 14 × 10 frame with a disc in it.
pub fn paintMask(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const x = @round(a.x + (a.w - 14) / 2);
    const y = @round(a.y + (a.h - 10) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 14, .h = 10 }, color, 1.5, 1.25);
    try p.rect(.{ .x = x + 4, .y = y + 2, .w = 6, .h = 6 }, color, 3, 0);
}

/// A pushpin, upright: a cap, a body, a flange and the needle.
pub fn paintPin(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const x = @round(a.x + (a.w - 10) / 2);
    const y = @round(a.y + (a.h - 14) / 2);
    try p.rect(.{ .x = x + 2, .y = y + 1, .w = 6, .h = 2 }, color, 0, 0);
    try p.rect(.{ .x = x + 3, .y = y + 3, .w = 4, .h = 4 }, color, 0, 0);
    try p.rect(.{ .x = x, .y = y + 7, .w = 10, .h = 2 }, color, 0, 0);
    try p.rect(.{ .x = x + 4.25, .y = y + 9, .w = 1.5, .h = 4 }, color, 0, 0);
}

/// A plus, 10 px.
pub fn paintPlus(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const x = @round(a.x + (a.w - 10) / 2);
    const y = @round(a.y + (a.h - 10) / 2);
    try p.rect(.{ .x = x + 4.25, .y = y, .w = 1.5, .h = 10 }, color, 0, 0);
    try p.rect(.{ .x = x, .y = y + 4.25, .w = 10, .h = 1.5 }, color, 0, 0);
}

/// An ×, 8 px: delete, let go.
pub fn paintDelete(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    try paintCross(&.{ .color = color, .size = 8, .width = 1.25 }, p, a);
}

/// The picture before the edit: a 14 × 10 frame, its left half filled.
pub fn paintBefore(p: *Painter, area: Rect, color: u32) Allocator.Error!void {
    const x = @round(area.x + (area.w - 14) / 2);
    const y = @round(area.y + (area.h - 10) / 2);
    try p.rect(.{ .x = x, .y = y, .w = 14, .h = 10 }, color, 1.5, 1);
    try p.rect(.{ .x = x, .y = y, .w = 7, .h = 10 }, color, 0, 0);
}

/// An icon shown, not used: a mark of what a row is.
pub fn iconMark(ui: *Ui, paint: IconPaintFn, color: u32, o: struct { width: f32 = 24, height: f32 = 24 }) Error!void {
    try ui.leaf(.none, .{ .width = .px(o.width), .height = .px(o.height), .paint = try ui.paintWith(SwitchPaint, .{ .paint = paint, .color = color }, paintSwitch) });
}

/// Draws an icon in `color` in the middle of `area`.
pub const IconPaintFn = *const fn (p: *Painter, area: Rect, color: u32) Allocator.Error!void;

const SwitchPaint = struct { paint: IconPaintFn, color: u32 };

fn paintSwitch(v: *const SwitchPaint, p: *Painter, a: Rect) Allocator.Error!void {
    try v.paint(p, a, v.color);
}

// ---------------------------------------------------------------------------------------------
// Busy mark.

/// How long the busy mark holds each step: two changes a second, far from a flash.
pub const busy_step_ns = 500 * std.time.ns_per_ms;
pub const busy_dots = 8;

/// Something under way: a ring of dots, one lit and the one behind it half lit, moving on by
/// one every half second. A shape, not a colour alone; calm, never flashing.
pub fn busy(ui: *Ui, size: f32) Error!void {
    const t = &ui.theme;
    const steps = ui.now / busy_step_ns;
    ui.wakeAt((steps + 1) * busy_step_ns);
    try ui.leaf(.none, .{ .width = .px(size), .height = .px(size), .paint = try ui.paintWith(BusyPaint, .{
        .lit = @intCast(steps % busy_dots),
        .on = t.text,
        .trail = t.text_dim,
        .off = t.text_off,
    }, paintBusy) });
}

const BusyPaint = struct { lit: u8, on: u32, trail: u32, off: u32 };

fn paintBusy(v: *const BusyPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const side = @min(a.w, a.h);
    const dot = @max(2, @round(side / 5));
    const r = (side - dot) / 2;
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    for (0..busy_dots) |i| {
        // Clockwise from the top.
        const angle = @as(f32, @floatFromInt(i)) * std.math.tau / busy_dots;
        const x = @round(cx + r * @sin(angle) - dot / 2);
        const y = @round(cy - r * @cos(angle) - dot / 2);
        const color = if (i == v.lit) v.on else if ((i + 1) % busy_dots == v.lit) v.trail else v.off;
        try p.rect(.{ .x = x, .y = y, .w = dot, .h = dot }, color, dot / 2, 0);
    }
}

// ---------------------------------------------------------------------------------------------
// Toggle.

/// A switch, with its label on the left when there is one: true when it flipped `on`.
pub fn toggle(ui: *Ui, id: Id, on: *bool, label: ?Label) Error!bool {
    const t = &ui.theme;
    const in = ui.interaction(id);
    var changed = false;
    if (in.clicks > 0 or activates(ui, id)) {
        on.* = !on.*;
        changed = true;
    }
    try ui.open(id, .{ .width = if (label != null) .fill else .fit_content, .height = .px(t.control_height), .align_y = .center, .gap = 8, .hit = true, .focusable = true });
    if (label) |l| try ui.textIn(.none, l, .{ .size = t.text_size, .color = t.text }, .{ .width = .fill });
    const track = if (on.*)
        (if (in.hovered) t.accent_hover else t.accent)
    else if (in.hovered) t.control_press else t.control_hover;
    try ui.open(.none, .{ .width = .px(30), .height = .px(16), .radius = 8, .fill = track, .padding = .all(2), .align_x = if (on.*) .end else .start, .border = ring(in), .border_color = t.focus });
    try ui.leaf(.none, .{ .width = .px(12), .height = .px(12), .radius = 6, .fill = if (on.*) t.on_accent else t.text });
    ui.close();
    ui.close();
    return changed;
}

// ---------------------------------------------------------------------------------------------
// Slider.

pub const SliderOptions = struct {
    min: f32 = 0,
    max: f32 = 1,
    /// Where a double click puts it back.
    default: f32 = 0,
    /// Where the filled part starts (0 for a range around zero); `min` when null. A value
    /// above it is shown with its sign.
    origin: ?f32 = null,
    /// What an arrow key moves it by (a tenth with Shift); a hundredth of the range when 0.
    step: f32 = 0,
    /// Digits after the point.
    precision: u8 = 2,
    /// After the number (data: "EV", "%", "K").
    unit: []const u8 = "",
    label: ?Label = null,
    /// Where the accent's fill starts and the tick stands (the default, for a range without a
    /// zero in it); the origin when null.
    from: ?f32 = null,
    /// The track drawn as what it does (cool to warm, dark to light): colours spread evenly
    /// from the left end to the right; empty: a grey track filled in the accent from the
    /// origin to the value.
    gradient: []const u32 = &.{},
    /// The track alone, `compact_height` tall, for a bar (its words in a tooltip, its value
    /// written beside it by the caller).
    compact: bool = false,
};

/// A compact slider's height.
pub const compact_height = 24;

/// A line being typed: a number in place of a slider, a name.
pub const Edit = struct {
    /// UTF-8; `caret` is always between characters.
    buf: [255]u8 = undefined,
    len: u8 = 0,
    caret: u8 = 0,
    /// Everything selected: typing replaces it.
    all: bool = true,
    /// The longest line taken, in characters (a name; a folder takes more).
    limit: u8 = 32,

    pub fn slice(e: *const Edit) []const u8 {
        return e.buf[0..e.len];
    }

    /// `s` (UTF-8), cut between characters at `limit` characters or what `buf` holds.
    pub fn set(e: *Edit, s: []const u8) void {
        var n = text.cut(s, e.buf.len).len;
        while (text.count(s[0..n]) > e.limit) n = text.before(s, n);
        @memcpy(e.buf[0..n], s[0..n]);
        e.len = @intCast(n);
        e.caret = e.len;
        e.all = true;
    }

    fn insert(e: *Edit, cp: u21) void {
        if (e.all) e.clear();
        var bytes: [4]u8 = undefined;
        const n: u8 = std.unicode.utf8Encode(cp, &bytes) catch return;
        if (text.count(e.slice()) >= e.limit or @as(usize, e.len) + n > e.buf.len) return;
        std.mem.copyBackwards(u8, e.buf[@as(usize, e.caret) + n .. @as(usize, e.len) + n], e.buf[e.caret..e.len]);
        @memcpy(e.buf[e.caret..][0..n], bytes[0..n]);
        e.len += n;
        e.caret += n;
    }

    fn clear(e: *Edit) void {
        e.len = 0;
        e.caret = 0;
        e.all = false;
    }

    /// Backspace (`forward` false) or Delete.
    fn erase(e: *Edit, forward: bool) void {
        if (e.all) return e.clear();
        const at: u8 = if (forward) e.caret else if (e.caret > 0) @intCast(text.before(e.slice(), e.caret)) else return;
        if (at >= e.len) return;
        const end: u8 = @intCast(text.after(e.slice(), at));
        const n = end - at;
        std.mem.copyForwards(u8, e.buf[at .. e.len - n], e.buf[end..e.len]);
        e.len -= n;
        e.caret = at;
    }

    /// A number typed: a comma for the point too.
    fn number(e: *const Edit) ?f32 {
        var tmp: [255]u8 = undefined;
        const s = tmp[0..e.len];
        for (s, e.slice()) |*d, c| d.* = if (c == ',') '.' else c;
        const trimmed = std.mem.trim(u8, s, " ");
        if (trimmed.len == 0) return null;
        const v = std.fmt.parseFloat(f32, trimmed) catch return null;
        return if (std.math.isFinite(v)) v else null;
    }
};

const SliderState = struct {
    editing: bool = false,
    edit: Edit = .{},
    /// A drag counts from here: the value and the pointer's x, and whether Shift was held
    /// (pressed or let go mid-drag, it starts again from where it is).
    start: f32 = 0,
    from: f32 = 0,
    fine: bool = false,
    /// When the wheel or an arrow last moved it (0: never), and the value it left, unrounded:
    /// small moves of a touchpad add up from there, not from the number shown.
    stepped_at: u64 = 0,
    exact: f32 = 0,
};

/// A slider moved by the wheel or the arrows counts as held until they have been still this
/// long: the moves make one change, as a drag does.
pub const step_settle_ns = 500 * std.time.ns_per_ms;

/// A touchpad's scrolling: this many logical pixels make one notch of the wheel.
pub const pixels_per_step = 15;

/// A notch of the wheel over a knob moves its slider by this much of a step (a hundredth of its
/// range, or its own step); with Shift, by `wheel_coarse` of one.
pub const wheel_fine: f32 = 0.5;
pub const wheel_coarse: f32 = 2.5;

/// How far past the knob's edge the wheel still takes it, logical pixels.
pub const knob_reach = 6;

/// The slider `id` is being moved: dragged, or stepped by the wheel or the arrows not long
/// ago (`step_settle_ns`). Its changes are shown; recorded once this turns false.
pub fn sliderHeld(ui: *Ui, id: Id) Error!bool {
    if (ui.interaction(id).held) return true;
    const st = try ui.state(SliderState, id, .{});
    return st.stepped_at != 0 and ui.now < st.stepped_at + step_settle_ns;
}

/// A number dragged left and right (Shift: a tenth as fast), back to its default on a double
/// click, typed after a right click or Enter (Tab goes on typing in the next one), stepped by
/// ← → (Shift: a tenth of a step) and by the wheel: a gesture begun over its knob, or anywhere
/// over it with Ctrl (up or right: more; fine steps, Shift coarse; a touchpad's moves add up
/// smoothly; its knob lit while it takes them). True when it changed.
pub fn slider(ui: *Ui, id: Id, value: *f32, o: SliderOptions) Error!bool {
    const t = &ui.theme;
    var lo = @min(o.min, o.max);
    var hi = @max(o.min, o.max);
    if (!std.math.isFinite(lo) or !std.math.isFinite(hi)) {
        lo = 0;
        hi = 1;
    }
    const range = hi - lo;
    const default = if (std.math.isFinite(o.default)) std.math.clamp(o.default, lo, hi) else lo;
    const before = value.*;
    var v = if (std.math.isFinite(value.*)) std.math.clamp(value.*, lo, hi) else default;
    const in = ui.interaction(id);
    const st = try ui.state(SliderState, id, .{});

    if (in.pressed and in.button == .right and !st.editing) try startEdit(ui, st, v, o);
    if (in.tabbed and !st.editing) try startEdit(ui, st, v, o);
    if (st.editing) {
        if (!in.focused) {
            if (st.edit.number()) |n| v = n;
            st.editing = false;
        } else if (try typeInto(ui, id, &st.edit, numberChar)) |done| {
            if (done) if (st.edit.number()) |n| {
                v = n;
            };
            st.editing = false;
        }
    } else {
        if (in.pressed and in.button == .left) {
            st.start = v;
            st.from = in.press.x;
            st.fine = in.mods.shift;
        }
        // From where it was pressed, not step by step: back from past an end it turns only
        // once the pointer is over the track again.
        if (in.held and in.button == .left) if (in.rect) |r| if (r.w > 0) if (ui.pointerPos()) |p| {
            if (in.mods.shift != st.fine) {
                st.start = v;
                st.from = p.x;
                st.fine = in.mods.shift;
            }
            v = st.start + (p.x - st.from) / r.w * range * (if (st.fine) @as(f32, 0.1) else 1);
        };
        if (in.clicks == 2 and in.button == .left) v = default;
        const base = if (o.step > 0 and std.math.isFinite(o.step)) o.step else range / 100;
        // The wheel's notches, or a touchpad's pixels; up and right are more.
        const notches = if (in.pushed_steps.x != 0 or in.pushed_steps.y != 0)
            in.pushed_steps.x - in.pushed_steps.y
        else
            (in.pushed.x - in.pushed.y) / pixels_per_step;
        if (notches != 0 and std.math.isFinite(notches) and !in.held) {
            // From the unrounded value the last move left, while the number shown is still it.
            const half_digit = 0.5 / std.math.pow(f32, 10, @floatFromInt(@min(o.precision, 4)));
            const from = if (st.stepped_at != 0 and @abs(st.exact - v) <= half_digit) st.exact else v;
            v = std.math.clamp(from + notches * base * (if (in.mods.shift) wheel_coarse else wheel_fine), lo, hi);
            st.exact = v;
            st.stepped_at = @max(ui.now, 1);
            ui.wakeAt(st.stepped_at + step_settle_ns);
        }
        // Lit while the gesture is its: out once it pauses.
        if (ui.wheelCaught(id)) ui.wakeAt(ui.gestureEnds());
        if (keyDown(ui, id)) |k| {
            const step = if (k.mods.shift) base / 10 else base;
            switch (k.key) {
                .left, .right => {
                    v += if (k.key == .left) -step else step;
                    st.exact = std.math.clamp(v, lo, hi);
                    st.stepped_at = @max(ui.now, 1);
                    ui.wakeAt(st.stepped_at + step_settle_ns);
                },
                .home => v = lo,
                .end => v = hi,
                .enter, .keypad_enter => if (k.action == .press) try startEdit(ui, st, v, o),
                else => {},
            }
            switch (k.key) {
                .left, .right, .home, .end, .enter, .keypad_enter => ui.consumeKey(),
                else => {},
            }
        }
    }
    v = std.math.clamp(v, lo, hi);
    value.* = v;

    const fit = struct {
        fn frac(x: f32, a: f32, b: f32) f32 {
            return if (b > a) (x - a) / (b - a) else 0;
        }
    };
    if (st.editing) {
        try ui.open(id, .{ .width = .fill, .height = .px(t.slider_height), .padding = .xy(8, 0), .align_y = .center, .fill = t.workspace, .radius = t.radius_sm, .border = 1, .border_color = t.focus, .hit = true, .focusable = true, .editable = true, .typing = true, .cursor = .text, .paint = try ui.paintWith(EditPaint, .{
            .edit = st.edit,
            .style = .{ .size = t.text_size, .color = t.text },
            .select = t.control_press,
            .caret = t.text,
            .left = 8,
        }, paintEdit) });
        ui.close();
    } else {
        const origin = std.math.clamp(o.from orelse o.origin orelse lo, lo, hi);
        try ui.open(id, .{
            .width = .fill,
            .height = .px(if (o.compact) compact_height else t.slider_height),
            .direction = .column,
            .padding = .{ .top = if (o.compact) 2 else t.slider_top },
            .radius = t.radius_sm,
            .hit = true,
            .focusable = true,
            .editable = true,
            .wheel = true,
            .wheel_zone = .{ .at = fit.frac(v, lo, hi), .inset = knob_radius, .half = knob_radius + knob_reach },
            .border = ring(in),
            .border_color = t.focus,
            .cursor = if (in.held) .resize_ew else null,
        });
        if (!o.compact) {
            const small: Ui.TextStyle = .{ .size = t.text_size, .color = t.text };
            try ui.open(.none, .{ .width = .fill, .height = .px(t.slider_words), .align_y = .center, .gap = 8 });
            if (o.label) |l| try ui.textIn(.none, l, small, .{ .width = .fill }) else try ui.leaf(.none, .{ .width = .fill });
            try ui.text(.none, .{ .data = try formatValue(ui, v, o) }, .{ .size = t.text_size, .color = if (in.hovered or in.held) t.text else t.text_dim });
            ui.close();
        }
        try ui.leaf(.none, .{
            .width = .fill,
            .height = .fill,
            .paint = try ui.paintWith(SliderPaint, .{
                .from = fit.frac(origin, lo, hi),
                .to = fit.frac(v, lo, hi),
                .tick = (o.origin != null or o.from != null) and origin > lo and origin < hi,
                .track = t.control_press,
                .fill = if (in.hovered or in.held) t.accent_hover else t.accent,
                .gradient = try ui.arena().dupe(u32, o.gradient),
                .tick_color = t.text_dim,
                .knob = t.text,
                .big = in.hovered or in.held,
                .caught = if (ui.wheelCaught(id)) t.accent else null,
            }, paintSlider),
        });
        ui.close();
    }
    return v != before;
}

fn startEdit(ui: *Ui, st: *SliderState, v: f32, o: SliderOptions) Error!void {
    var plain = o;
    plain.origin = null;
    plain.unit = "";
    st.editing = true;
    st.edit = .{};
    st.edit.set(try formatValue(ui, v, plain));
    ui.requestFrame();
}

/// What a number field takes.
fn numberChar(c: u21) ?u21 {
    return switch (c) {
        '0'...'9', '.', ',', '-', '+' => c,
        else => null,
    };
}

/// What a name takes (`a-z 0-9 _ -`): capitals as small letters, a space as `-`.
pub fn nameChar(c: u21) ?u21 {
    return switch (c) {
        'a'...'z', '0'...'9', '_', '-' => c,
        'A'...'Z' => c + ('a' - 'A'),
        ' ' => '-',
        else => null,
    };
}

/// What a free label takes (a snapshot's name, a file's): any printable character
/// (`core.text`) but `"` and `\`.
pub fn labelChar(c: u21) ?u21 {
    return if (text.printable(c) and c != '"' and c != '\\') c else null;
}

/// Keys and text into `e` while `id` has the focus, each character through `accept` (null:
/// left out): null while typing goes on, true for Enter, false for Escape. Every key is used,
/// so no shortcut fires while typing (Tab still goes on to the next field).
fn typeInto(ui: *Ui, id: Id, e: *Edit, accept: *const fn (u21) ?u21) Allocator.Error!?bool {
    if (ui.textFor(id)) |s| if (std.unicode.Utf8View.init(s)) |view| {
        var it = view.iterator();
        while (it.nextCodepoint()) |c| if (accept(c)) |k| e.insert(k);
    } else |_| {};
    const k = keyDown(ui, id) orelse return null;
    if (k.key == .tab) return null;
    ui.consumeKey();
    switch (k.key) {
        .enter, .keypad_enter => return true,
        .escape => return false,
        .backspace => e.erase(false),
        .delete => e.erase(true),
        .left => {
            e.all = false;
            e.caret = @intCast(text.before(e.slice(), e.caret));
        },
        .right => {
            e.all = false;
            e.caret = @intCast(text.after(e.slice(), e.caret));
        },
        .home => {
            e.all = false;
            e.caret = 0;
        },
        .end => {
            e.all = false;
            e.caret = e.len;
        },
        else => {},
    }
    return null;
}

pub const FieldOptions = struct {
    /// What each typed character becomes; null leaves it out.
    accept: *const fn (u21) ?u21 = nameChar,
    height: f32 = 26,
    width: Size = .fill,
    /// Always in sight (a form's field): ringed in the focus colour only while it has the focus.
    quiet: bool = false,
    /// Before the words.
    icon: ?IconPaintFn = null,
    /// What to type, faint, while there is nothing.
    hint: ?Label = null,
    /// A × that empties the field while there is something, with this tooltip.
    clear_tip: ?Label = null,
};

/// A line typed in `e` (keep it from frame to frame; `Edit.set` gives what it starts with,
/// all selected). Give it the focus before its first frame (`Ui.setFocus`). Null while typing goes on; true
/// for Enter; false for Escape or when it lost the focus.
pub fn textField(ui: *Ui, id: Id, e: *Edit, o: FieldOptions) Error!?bool {
    const t = &ui.theme;
    const in = ui.interaction(id);
    var done: ?bool = null;
    if (!in.focused) {
        done = false;
    } else if (try typeInto(ui, id, e, o.accept)) |d| done = d;
    const caret = !o.quiet or in.focused;
    var shown = e.*;
    // Unfocused in a form: the words as they are, nothing selected, no caret.
    if (!caret) {
        shown.all = false;
        shown.caret = std.math.maxInt(u8);
    }
    try ui.open(id, .{ .width = o.width, .height = .px(o.height), .padding = .xy(8, 0), .align_y = .center, .fill = t.field, .radius = t.radius_sm, .border = if (in.focused) 2 else 1, .border_color = if (in.focused) t.focus else t.edge, .hit = true, .focusable = true, .editable = true, .typing = in.focused or !o.quiet, .cursor = .text });
    if (o.icon) |paint| try ui.leaf(.none, .{ .width = .px(20), .height = .px(18), .paint = try ui.paintWith(SwitchPaint, .{ .paint = paint, .color = t.text_dim }, paintSwitch) });
    try ui.leaf(.none, .{ .width = .fill, .height = .fill, .clip = true, .paint = try ui.paintWith(EditPaint, .{
        .edit = shown,
        .hint = if (o.hint) |h| try ui.resolve(h) else "",
        .style = .{ .size = t.text_size, .color = t.text },
        .faint = t.text_dim,
        .select = t.control_press,
        .caret = t.text,
    }, paintEdit) });
    if (o.clear_tip) |tip| if (e.len > 0) {
        if (try iconButton(ui, part(id, @src(), 0), paintDelete, .{ .width = 20, .height = 20, .tip = tip })) {
            e.set("");
            ui.setFocus(id);
            ui.requestFrame();
        }
    };
    ui.close();
    return done;
}

/// The number as shown: rounded to the digits asked, no "-0", a sign above the origin.
fn formatValue(ui: *Ui, v: f32, o: SliderOptions) Allocator.Error![]const u8 {
    const digits = @min(o.precision, 4);
    const p = std.math.pow(f32, 10, @floatFromInt(digits));
    var r = @round(v * p) / p;
    if (r == 0) r = 0;
    const sign: []const u8 = if (o.origin != null and r > 0) "+" else "";
    const space: []const u8 = if (o.unit.len > 0) " " else "";
    return switch (digits) {
        inline 0...4 => |d| ui.number("{s}{d:." ++ std.fmt.comptimePrint("{d}", .{d}) ++ "}{s}{s}", .{ sign, r, space, o.unit }),
        else => unreachable,
    };
}

const SliderPaint = struct {
    from: f32,
    to: f32,
    tick: bool,
    track: u32,
    fill: u32,
    gradient: []const u32,
    tick_color: u32,
    knob: u32,
    big: bool,
    caught: ?u32 = null,
};

/// The knob's radius at rest; a pixel more under the pointer.
const knob_radius = 6;

/// A 4 px track across the box (in from each end by the knob's radius): plain grey filled in
/// the accent from the origin, or the gradient; a tick at the origin; the knob at the value,
/// ringed dark so it stands on any colour.
fn paintSlider(v: *const SliderPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const left = a.x + knob_radius;
    const w = @max(a.w - 2 * knob_radius, 1);
    const cy = @round(a.y + a.h / 2);
    const track: Rect = .{ .x = left, .y = cy - 2, .w = w, .h = 4 };
    if (v.gradient.len >= 2) {
        // One column per pixel, the colour between the two stops around it.
        const n: usize = @intFromFloat(@ceil(w));
        const spans: f32 = @floatFromInt(v.gradient.len - 1);
        for (0..n) |i| {
            const f = (@as(f32, @floatFromInt(i)) + 0.5) / @as(f32, @floatFromInt(n)) * spans;
            const k: usize = @min(@as(usize, @intFromFloat(f)), v.gradient.len - 2);
            try p.rect(.{ .x = left + @as(f32, @floatFromInt(i)), .y = track.y, .w = 1, .h = track.h }, mix(v.gradient[k], v.gradient[k + 1], f - @as(f32, @floatFromInt(k))), 0, 0);
        }
    } else {
        try p.rect(track, v.track, 2, 0);
        const x0 = left + w * @min(v.from, v.to);
        const x1 = left + w * @max(v.from, v.to);
        if (x1 - x0 >= 0.5) try p.rect(.{ .x = x0, .y = track.y, .w = x1 - x0, .h = track.h }, v.fill, 2, 0);
    }
    if (v.tick) {
        const x = @round(left + w * v.from);
        try p.rect(.{ .x = x, .y = cy - 6, .w = 1, .h = 12 }, v.tick_color, 0, 0);
    }
    const r: f32 = if (v.big or v.caught != null) knob_radius + 1 else knob_radius;
    const kx = left + w * v.to;
    try p.rect(.{ .x = kx - r - 1, .y = cy - r - 1, .w = 2 * r + 2, .h = 2 * r + 2 }, 0x80000000, r + 1, 0);
    try p.rect(.{ .x = kx - r, .y = cy - r, .w = 2 * r, .h = 2 * r }, v.knob, r, 0);
    // Taking the wheel: a ring of the accent around it.
    if (v.caught) |c| try p.rect(.{ .x = kx - r - 2, .y = cy - r - 2, .w = 2 * r + 4, .h = 2 * r + 4 }, c, r + 2, 2);
}

/// `a` towards `b` by `f` (0 to 1), channel by channel, opaque.
fn mix(a: u32, b: u32, f: f32) u32 {
    var out: u32 = 0xff000000;
    inline for (.{ 16, 8, 0 }) |sh| {
        const ca: f32 = @floatFromInt((a >> sh) & 0xff);
        const cb: f32 = @floatFromInt((b >> sh) & 0xff);
        const c: u32 = @intFromFloat(std.math.clamp(@round(ca + (cb - ca) * f), 0, 255));
        out |= c << sh;
    }
    return out;
}

const EditPaint = struct {
    edit: Edit,
    hint: []const u8 = "",
    style: Ui.TextStyle,
    faint: u32 = 0,
    select: u32,
    caret: u32,
    /// Where the words start, from the area's left.
    left: f32 = 2,
};

fn paintEdit(v: *const EditPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const s = v.edit.slice();
    const x = a.x + v.left;
    const size = p.measure(s, v.style);
    const top = a.y + (a.h - size.y) / 2;
    if (v.edit.all and s.len > 0) try p.rect(.{ .x = x - 2, .y = top - 1, .w = size.x + 4, .h = size.y + 2 }, v.select, 2, 0);
    if (s.len == 0 and v.hint.len > 0) {
        var faint = v.style;
        faint.color = v.faint;
        try p.text(x + 3, p.baseline(top, v.style), v.hint, faint);
    }
    try p.text(x, p.baseline(top, v.style), s, v.style);
    if (!v.edit.all and v.edit.caret <= s.len) {
        const cx = x + p.measure(s[0..v.edit.caret], v.style).x;
        try p.line(.{ .x = cx, .y = top }, .{ .x = cx, .y = top + size.y }, 1, v.caret);
    }
}

// ---------------------------------------------------------------------------------------------
// Popups: a list floating over the rest, closed by a press anywhere else (which does nothing
// more) or Escape.

const PopupState = struct {
    open: bool = false,
    /// The row under the pointer or the arrows; none when maxInt.
    highlight: u32 = std.math.maxInt(u32),
    /// Rows of the last frame, and which of them can be chosen (the first 64).
    count: u32 = 0,
    enabled: u64 = 0,
    /// Where a context menu was asked for.
    at: Point = .{},
    /// Where the pointer was: the row under it is highlighted only when it moves, so it does
    /// not undo the arrows.
    pointer: ?Point = null,

    /// The row under the pointer, if it moved, becomes the highlighted one.
    fn follow(st: *PopupState, ui: *Ui, owner: Id) void {
        const p = ui.pointerPos();
        const moved = if (p) |a| (if (st.pointer) |b| a.x != b.x or a.y != b.y else true) else false;
        st.pointer = p;
        if (!moved) return;
        var i: u32 = 0;
        while (i < st.count) : (i += 1) if (ui.interaction(rowId(owner, i)).hovered) {
            if (i >= 64 or st.enabled >> @intCast(i) & 1 != 0) st.highlight = i;
        };
    }
};

/// A popup's `i`th row.
fn rowId(owner: Id, i: u64) Id {
    return part(owner, @src(), i);
}

const Placement = struct {
    anchor: Ui.Anchor,
    at: [2]Ui.Align = .{ .start, .end },
    pivot: [2]Ui.Align = .{ .start, .start },
    offset: Point = .{ .y = 4 },
    min_width: f32 = 0,
};

const shadow_pad = 8;

/// Opens the layer under a popup and the popup's column; `popupEnd` closes them. True when
/// the layer was pressed (the popup should close).
fn popupBegin(ui: *Ui, owner: Id, place: Placement) Error!bool {
    const t = &ui.theme;
    ui.popups += 1;
    const scrim = part(owner, @src(), 0);
    const pressed = ui.interaction(scrim).pressed;
    try ui.leaf(scrim, .{ .width = .fill, .height = .fill, .hit = true, .scrollable = true, .cover = true, .float = .{ .anchor = .window, .at = .{ .start, .start } } });
    // A margin for the shadow, kept out of the placement.
    var off = place.offset;
    off.x += switch (place.pivot[0]) {
        .start => -shadow_pad,
        .center => 0,
        .end => shadow_pad,
    };
    off.y += switch (place.pivot[1]) {
        .start => -shadow_pad + 2,
        .center => 0,
        .end => shadow_pad + 2,
    };
    try ui.open(part(owner, @src(), 0), .{
        .motion = .pop,
        .padding = .all(shadow_pad),
        .float = .{ .anchor = place.anchor, .at = place.at, .pivot = place.pivot, .offset = off },
        .paint = try ui.paintWith(ShadowPaint, .{ .color = t.shadow, .radius = t.radius }, paintShadow),
    });
    try ui.open(part(owner, @src(), 0), .{
        .width = .{ .fit = .{ .min = @max(place.min_width, 0) } },
        .direction = .column,
        .padding = .all(4),
        .fill = t.popup,
        .border = 1,
        .border_color = t.popup_border,
        .radius = t.radius,
        .hit = true,
        .scrollable = true,
    });
    return pressed;
}

fn popupEnd(ui: *Ui) void {
    ui.close();
    ui.close();
}

const ShadowPaint = struct { color: u32, radius: f32 };

fn paintShadow(v: *const ShadowPaint, p: *Painter, a: Rect) Allocator.Error!void {
    // Layers growing outward, each faint: dense only right at the edge, fading over the pad,
    // a little lower than the box (light from above).
    const layers = 6;
    const alpha = (v.color >> 24) / 6;
    const rgb = v.color & 0xffffff;
    var k: f32 = 0;
    while (k < layers) : (k += 1) {
        const inset = shadow_pad - 1 - k * (shadow_pad - 1) / layers;
        try p.rect(.{ .x = a.x + inset, .y = a.y + inset + 1, .w = a.w - 2 * inset, .h = a.h - 2 * inset }, rgb | alpha << 24, v.radius + shadow_pad - inset, 0);
    }
}

/// Arrows, Enter and Escape for an open popup (which takes every key while open). Returns the
/// row chosen with Enter; closes it on Escape or Tab.
fn popupKeys(ui: *Ui, st: *PopupState) ?u32 {
    const k = ui.peekKey() orelse return null;
    ui.consumeKey();
    if (k.action == .release) return null;
    switch (k.key) {
        .escape, .tab => st.open = false,
        .down, .up => {
            var i = st.highlight;
            var tries: u32 = 0;
            while (tries < st.count) : (tries += 1) {
                i = if (k.key == .down)
                    (if (i >= st.count) 0 else (i + 1) % st.count)
                else if (i == 0 or i >= st.count) st.count - 1 else i - 1;
                if (i >= 64 or st.enabled >> @intCast(i) & 1 != 0) break;
            }
            if (st.count > 0) st.highlight = i;
        },
        .home => st.highlight = 0,
        .end => st.highlight = st.count -| 1,
        .enter, .keypad_enter, .space => if (k.action == .press and st.highlight < st.count) return st.highlight,
        else => {},
    }
    return null;
}

// ---------------------------------------------------------------------------------------------
// Dropdown.

/// Words over a part of a dropdown's list, not to be chosen.
pub const DropdownHeading = struct {
    /// The option they are over.
    before: usize,
    label: Label,
};

pub const DropdownOptions = struct {
    width: Size = .fill,
    headings: []const DropdownHeading = &.{},
};

/// One of `options`, chosen from a list that opens under it (or with ← → while it has the
/// focus, without opening). True when `selected` changed.
pub fn dropdown(ui: *Ui, id: Id, options: []const Label, selected: *usize, o: DropdownOptions) Error!bool {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const st = try ui.state(PopupState, id, .{});
    const before = selected.*;
    const n = options.len;
    if (n == 0) {
        try ui.leaf(id, .{ .width = o.width, .height = .px(t.control_height), .fill = t.control, .radius = t.radius_sm });
        return false;
    }
    var sel = @min(selected.*, n - 1);

    if (st.open) {
        if (popupKeys(ui, st)) |i| {
            sel = i;
            st.open = false;
        }
    } else if (in.clicks > 0 or activates(ui, id)) {
        st.open = true;
        st.highlight = @intCast(sel);
    } else if (keyDown(ui, id)) |k| switch (k.key) {
        .right => {
            sel = @min(sel + 1, n - 1);
            ui.consumeKey();
        },
        .left => {
            sel -|= 1;
            ui.consumeKey();
        },
        else => {},
    };

    try ui.open(id, .{
        .width = o.width,
        .height = .px(t.control_height),
        .padding = .{ .left = 8, .right = 6 },
        .gap = 6,
        .align_y = .center,
        .fill = if (in.held or st.open) t.control_press else if (in.hovered) t.control_hover else t.control,
        .radius = t.radius_sm,
        .border = ring(in),
        .border_color = t.focus,
        .hit = true,
        .focusable = true,
    });
    try ui.textIn(.none, options[sel], .{ .size = t.text_size, .color = t.text }, .{ .width = .fill, .clip = true });
    try icon(ui, .chevron_down, t.text_dim, 14);
    ui.close();

    if (st.open) if (in.rect) |r| {
        const closing = try popupBegin(ui, id, .{ .anchor = .{ .rect = r }, .min_width = r.w });
        st.count = @intCast(n);
        st.enabled = std.math.maxInt(u64);
        st.follow(ui, id);
        for (options, 0..) |label, i| {
            for (o.headings) |h| if (h.before == i) {
                try ui.textIn(.none, h.label, .{ .size = t.small_size, .weight = .semibold, .color = t.text_dim }, .{ .width = .fill, .padding = .{ .left = 6, .right = 12, .top = 8, .bottom = 2 } });
            };
            const row = rowId(id, i);
            const ri = ui.interaction(row);
            if (ri.clicks > 0) {
                sel = i;
                st.open = false;
            }
            try ui.open(row, .{ .width = .fill, .height = .px(t.row_height), .padding = .{ .left = 6, .right = 12 }, .gap = 6, .align_y = .center, .radius = t.radius_sm, .fill = if (st.highlight == i) t.highlight else 0, .hit = true });
            if (i == sel) try icon(ui, .check, t.text, 14) else try ui.leaf(.none, .{ .width = .px(14) });
            try ui.text(.none, label, .{ .size = t.text_size, .color = t.text });
            ui.close();
        }
        popupEnd(ui);
        if (closing) st.open = false;
        if (!st.open) ui.requestFrame();
    } else {
        st.open = false;
    };
    selected.* = sel;
    return sel != before;
}

// ---------------------------------------------------------------------------------------------
// Segmented control.

pub const TagOptions = struct {
    /// In the colour of what the camera made of several exposures.
    computed: bool = false,
    /// Its words dimmer (a tab not shown); never a computed one's.
    dim: bool = false,
};

/// Beside a tag's words.
pub const tag_pad = 5;

/// How a photo was made, in a few characters on a plate ("HR", "Bkt 6/7").
pub fn tag(ui: *Ui, label: Label, o: TagOptions) Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .padding = .xy(tag_pad, 1), .radius = t.radius_sm, .fill = if (o.computed) t.computed else t.control });
    try ui.text(.none, label, .{ .size = t.small_size, .weight = if (o.computed) .semibold else .regular, .color = if (o.computed) t.on_computed else if (o.dim) t.text_dim else t.text });
    ui.close();
}

pub const SegmentedOptions = struct {
    width: Size = .fill,
};

/// A few choices side by side, all in sight (a dropdown for more): the chosen one raised in a
/// lighter grey with its words in semibold, so it reads without colour. A press chooses; ← →
/// move while it has the focus. `selected` past the last: none chosen (until one is). True when
/// `selected` changed.
pub fn segmented(ui: *Ui, id: Id, labels: []const Label, selected: *usize, o: SegmentedOptions) Error!bool {
    const t = &ui.theme;
    const before = selected.*;
    if (labels.len == 0) return false;
    const none = selected.* >= labels.len;
    var sel = if (none) labels.len else selected.*;
    const in = ui.interaction(id);
    if (keyDown(ui, id)) |k| switch (k.key) {
        .left => {
            sel = if (none) labels.len - 1 else sel -| 1;
            ui.consumeKey();
        },
        .right => {
            sel = if (none) 0 else @min(sel + 1, labels.len - 1);
            ui.consumeKey();
        },
        else => {},
    };
    for (labels, 0..) |_, i| if (ui.interaction(segmentId(id, i)).pressed) {
        sel = i;
    };
    try ui.open(id, .{
        .width = o.width,
        .height = .px(t.control_height),
        .padding = .all(2),
        .gap = 2,
        .fill = t.control,
        .radius = t.radius_sm,
        .border = ring(in),
        .border_color = t.focus,
        .focusable = true,
    });
    for (labels, 0..) |label, i| {
        const seg = segmentId(id, i);
        const si = ui.interaction(seg);
        const chosen = i == sel;
        try ui.textIn(seg, label, .{
            .size = t.small_size,
            .weight = if (chosen) .semibold else .regular,
            .color = if (chosen or si.hovered) t.text else t.text_dim,
            .alignment = .center,
        }, .{
            .width = .fill,
            .height = .fill,
            .padding = .xy(6, 0),
            .fill = if (chosen) t.selection else if (si.hovered) t.control_hover else 0,
            .radius = t.radius_sm - 1,
            .hit = true,
        });
    }
    ui.close();
    if (sel == labels.len) return false;
    selected.* = sel;
    return sel != before;
}

/// The part of `segmented`'s `owner` that chooses `i`.
pub fn segmentId(owner: Id, i: usize) Id {
    return part(owner, @src(), i);
}

// ---------------------------------------------------------------------------------------------
// Tabs.

pub const TabsOptions = struct {
    height: f32 = 34,
    /// Behind the tabs not chosen.
    background: ?u32 = null,
    /// Tabs shown dimmer while not chosen (bit `i`: the `i`th), as one that has nothing to
    /// show yet; they can still be chosen.
    dimmed: u64 = 0,
};

/// Tabs side by side: the chosen one takes the workspace's colour, joins what is below it and
/// carries the accent along its top; the others stay in the bar's grey with dimmer words. The
/// arrows move between them while they have the focus. True when `selected` changed.
pub fn tabs(ui: *Ui, id: Id, labels: []const Label, selected: *usize, o: TabsOptions) Error!bool {
    const t = &ui.theme;
    const before = selected.*;
    if (labels.len == 0) return false;
    var sel = @min(selected.*, labels.len - 1);
    const in = ui.interaction(id);
    if (keyDown(ui, id)) |k| switch (k.key) {
        .left => {
            sel -|= 1;
            ui.consumeKey();
        },
        .right => {
            sel = @min(sel + 1, labels.len - 1);
            ui.consumeKey();
        },
        else => {},
    };
    for (labels, 0..) |_, i| if (ui.interaction(tabId(id, i)).pressed) {
        sel = i;
    };
    const bg = o.background orelse t.bar;
    try ui.open(id, .{ .height = .px(o.height), .focusable = true });
    for (labels, 0..) |label, i| {
        const tab_id = tabId(id, i);
        const ti = ui.interaction(tab_id);
        const chosen = i == sel;
        const dim = i < 64 and o.dimmed & (@as(u64, 1) << @intCast(i)) != 0;
        try ui.textIn(tab_id, label, .{
            .size = t.text_size,
            .weight = if (chosen) .semibold else .regular,
            .color = if (chosen or ti.hovered) t.text else if (dim) t.text_off else t.text_dim,
            .alignment = .center,
        }, .{
            .height = .fill,
            .width = .{ .fit = .{ .min = 96 } },
            .padding = .xy(18, 0),
            .fill = if (chosen) t.workspace else if (ti.hovered) t.panel else bg,
            .hit = true,
            .paint = try ui.paintWith(TabPaint, .{
                .chosen = chosen,
                .accent = t.accent,
                .divider = t.divider,
                .ring = if (chosen and in.focus_visible) t.focus else 0,
                .first = i == 0,
            }, paintTab),
        });
    }
    ui.close();
    selected.* = sel;
    return sel != before;
}

fn tabId(owner: Id, i: usize) Id {
    return part(owner, @src(), i);
}

const TabPaint = struct { chosen: bool, accent: u32, divider: u32, ring: u32, first: bool };

fn paintTab(v: *const TabPaint, p: *Painter, a: Rect) Allocator.Error!void {
    if (v.chosen) {
        try p.rect(.{ .x = a.x, .y = a.y, .w = a.w, .h = 2 }, v.accent, 0, 0);
    } else {
        try p.rect(.{ .x = a.x, .y = a.y + a.h - 1, .w = a.w, .h = 1 }, v.divider, 0, 0);
    }
    if (v.first) try p.rect(.{ .x = a.x, .y = a.y, .w = 1, .h = a.h }, v.divider, 0, 0);
    try p.rect(.{ .x = a.x + a.w - 1, .y = a.y, .w = 1, .h = a.h }, v.divider, 0, 0);
    if (v.ring >> 24 != 0) try p.rect(.{ .x = a.x + 2, .y = a.y + 4, .w = a.w - 4, .h = a.h - 6 }, v.ring, 3, 1);
}

// ---------------------------------------------------------------------------------------------
// Collapsible section.

pub const SectionOptions = struct {
    /// Open the first time it is shown.
    open: bool = true,
    /// A switch at the right of the header (a module on or off).
    enabled: ?*bool = null,
    /// A ↺ before the switch, set true when clicked (a module back to its defaults).
    reset: ?*bool = null,
    /// The ↺ does something (the values are not the defaults already); else it is faint.
    can_reset: bool = true,
    /// The ↺'s tooltip.
    reset_tip: ?Label = null,
    /// A switch that cannot go off: shown on and dimmed, its tooltip saying why.
    locked: bool = false,
    locked_tip: ?Label = null,
    /// A mask icon before the ↺ (an instance with a mask); `mask_clicked` set true when clicked.
    mask: bool = false,
    mask_clicked: ?*bool = null,
    mask_tip: ?Label = null,
    /// Three small red, green and blue dots after the name (a module working on the raw), with
    /// their tooltip.
    raw_tip: ?Label = null,
    /// More room at the left of the fold sign (an instance under its module).
    indent: f32 = 0,
    /// An × before the ↺, set true when clicked (an instance taken out).
    remove: ?*bool = null,
    remove_tip: ?Label = null,
    /// Open or closed as the caller keeps it, not by itself: what is asked of it is told in
    /// `asked` (and shown at once).
    shown: ?bool = null,
    asked: ?*Fold = null,
    look: Look = .plain,
};

/// What a header held by its caller was asked.
pub const Fold = enum {
    none,
    /// Opened or closed.
    toggle,
    /// Opened with Shift: beside the open one rather than instead of it.
    beside,
};

/// A header's place among others where one is in focus.
pub const Look = enum { plain, focused, quiet };

/// A header that opens and closes what follows it (the caller writes that only when this
/// returns true). Click, Enter or Space toggle; Right opens, Left closes.
pub fn section(ui: *Ui, id: Id, label: Label, o: SectionOptions) Error!bool {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const open = try ui.state(bool, id, o.open);
    if (o.shown) |v| open.* = v;
    const was = open.*;
    const clicked = in.clicks > 0;
    if (clicked or activates(ui, id)) open.* = !open.*;
    if (keyDown(ui, id)) |k| switch (k.key) {
        .right => {
            open.* = true;
            ui.consumeKey();
        },
        .left => {
            open.* = false;
            ui.consumeKey();
        },
        else => {},
    };
    // What follows grows or shrinks: a list measuring it needs the next frame.
    if (open.* != was) ui.requestFrame();
    if (o.asked) |a| if (open.* != was) {
        a.* = if (clicked and in.mods.shift) .beside else .toggle;
    };
    try ui.open(id, .{
        .width = .fill,
        .height = .px(t.control_height + 4),
        .padding = .{ .left = 4 + o.indent, .right = 4 },
        .gap = 6,
        .align_y = .center,
        .fill = if (in.hovered) t.control else 0,
        .radius = t.radius_sm,
        .border = ring(in),
        .border_color = t.focus,
        .hit = true,
        .focusable = true,
    });
    const quiet = o.look == .quiet;
    try foldSign(ui, open.*, if (quiet) t.text_dim else t.accent);
    const style: Ui.TextStyle = .{ .size = t.text_size, .weight = if (quiet) .regular else .semibold, .color = if (quiet) t.text_dim else t.text };
    if (o.raw_tip) |tip| {
        try ui.textIn(.none, label, style, .{ .width = .fit_content, .clip = true });
        const bid = part(id, @src(), 0);
        try ui.leaf(bid, .{ .width = .px(20), .height = .px(t.control_height), .hit = true, .paint = try ui.paintWith(u8, if (quiet) 0x90 else 0xff, paintRawDots) });
        try tooltip(ui, bid, tip);
        try ui.leaf(.none, .{ .width = .fill });
    } else try ui.textIn(.none, label, style, .{ .width = .fill });
    if (o.mask) {
        const mid = part(id, @src(), 0);
        if (try iconButton(ui, mid, paintMask, .{ .width = 26, .tip = o.mask_tip, .accent = true })) {
            if (o.mask_clicked) |c| c.* = true;
        }
    } else if (o.reset != null) {
        // Where a mask icon would be: the ↺ lines up down the list.
        try ui.leaf(.none, .{ .width = .px(26) });
    }
    if (o.remove) |r| {
        if (try iconButton(ui, part(id, @src(), 0), paintDelete, .{ .tip = o.remove_tip })) r.* = true;
    }
    if (o.reset) |r| {
        if (try iconButton(ui, part(id, @src(), 0), paintReset, .{ .tip = o.reset_tip, .enabled = o.can_reset })) r.* = true;
    }
    if (o.locked) {
        try lockedSwitch(ui, part(id, @src(), 0), o.locked_tip);
    } else if (o.enabled) |on| {
        _ = try toggle(ui, part(id, @src(), 0), on, null);
    } else if (o.reset != null) {
        // Where a switch would be: the ↺ lines up with those of the headers that have one.
        try ui.leaf(.none, .{ .width = .px(30) });
    }
    ui.close();
    // What `nested` wrote under it folds away.
    if (!open.*) _ = try ui.beginFold(foldId(id), false, .column);
    return open.*;
}

/// A switch that cannot go off: on, dimmed, its tooltip saying why.
fn lockedSwitch(ui: *Ui, id: Id, tip: ?Label) Error!void {
    const t = &ui.theme;
    try ui.open(id, .{ .height = .px(t.control_height), .align_y = .center, .hit = true });
    try ui.open(.none, .{ .width = .px(30), .height = .px(16), .radius = 8, .fill = (t.accent & 0x00ffffff) | 0x58000000, .padding = .all(2), .align_x = .end });
    try ui.leaf(.none, .{ .width = .px(12), .height = .px(12), .radius = 6, .fill = (t.on_accent & 0x00ffffff) | 0xa0000000 });
    ui.close();
    ui.close();
    if (tip) |l| try tooltip(ui, id, l);
}

/// Three dots, red, green and blue, at the given alpha: the raw's colours.
fn paintRawDots(alpha: *const u8, p: *Painter, a: Rect) Allocator.Error!void {
    const colors = [_]u32{ 0xd9473f, 0x3fae55, 0x3f74d9 };
    const d: f32 = 4;
    const y = @round(a.y + (a.h - d) / 2);
    for (colors, 0..) |c, i| {
        const x = a.x + 4 + @as(f32, @floatFromInt(i)) * (d + 1.5);
        try p.rect(.{ .x = x, .y = y, .w = d, .h = d }, c | @as(u32, alpha.*) << 24, d / 2, 0);
    }
}

/// What folds shows [−] while open, [+] while closed, in words rather than a shape, in the
/// accent's colour.
pub fn foldSign(ui: *Ui, open: bool, color: u32) Error!void {
    const t = &ui.theme;
    try ui.textIn(.none, .{ .data = if (open) "[\u{2212}]" else "[+]" }, .{ .size = t.small_size, .weight = .semibold, .color = color }, .{ .width = .px(22) });
}

pub const HeadingOptions = struct {
    /// Open the first time it is shown.
    open: bool = true,
    /// Words at the right before the sign (how many of its modules are on).
    count: ?Label = null,
    /// The first on its panel: less air above it.
    first: bool = false,
};

/// A group's heading on a panel (a sidebar's section): a band a step lighter than the panel,
/// its name in capitals, a count and the sign at the right; click, Enter or Space fold what follows (written only when this returns
/// true), Right opens, Left closes.
pub fn heading(ui: *Ui, id: Id, label: Label, o: HeadingOptions) Error!bool {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const open = try ui.state(bool, id, o.open);
    if (in.clicks > 0 or activates(ui, id)) open.* = !open.*;
    if (keyDown(ui, id)) |k| switch (k.key) {
        .right => {
            open.* = true;
            ui.consumeKey();
        },
        .left => {
            open.* = false;
            ui.consumeKey();
        },
        else => {},
    };
    const words = try ui.resolve(label);
    const caps = try ui.arena().alloc(u8, words.len);
    for (words, caps) |c, *d| d.* = std.ascii.toUpper(c);
    const name: Label = .{ .data = caps };
    const top: f32 = if (o.first) 8 else 20;
    try ui.leaf(.none, .{ .width = .fill, .height = .px(top - 6) });
    try ui.open(id, .{ .width = .fill, .height = .px(26), .padding = .xy(module_pad, 0), .gap = 8, .align_y = .center, .fill = if (in.hovered) t.control_hover else t.control, .border = ring(in), .border_color = t.focus, .hit = true, .focusable = true });
    try ui.textIn(.none, name, .{ .size = t.small_size, .weight = .semibold, .color = t.text }, .{ .width = .fill });
    if (o.count) |c| try ui.text(.none, c, .{ .size = t.small_size, .color = t.text_dim });
    try foldSign(ui, open.*, t.accent);
    ui.close();
    return open.*;
}

/// Words wrapped to the width `id`'s box had in the last frame, each line under the last; the
/// first time (no box yet) one line, clipped. A box of another width makes the frame again.
pub fn paragraph(ui: *Ui, id: Id, label: Label, style: Ui.TextStyle, padding: Insets) Error!void {
    return paragraphAligned(ui, id, label, style, padding, .start);
}

/// `paragraph`, each line placed by `align_x` (`.center`: centred).
pub fn paragraphAligned(ui: *Ui, id: Id, label: Label, style: Ui.TextStyle, padding: Insets, align_x: Ui.Align) Error!void {
    return wrapped(ui, id, label, style, padding, align_x, false);
}

/// A file's path wrapped as `paragraph` wraps words, a line also ending after a '/'.
pub fn pathParagraph(ui: *Ui, id: Id, label: Label, style: Ui.TextStyle, padding: Insets) Error!void {
    return wrapped(ui, id, label, style, padding, .start, true);
}

fn wrapped(ui: *Ui, id: Id, label: Label, style: Ui.TextStyle, padding: Insets, align_x: Ui.Align, slashes: bool) Error!void {
    const s = try ui.resolve(label);
    try ui.open(id, .{ .width = .fill, .direction = .column, .padding = padding, .align_x = align_x });
    defer ui.close();
    const box = ui.interaction(id).rect orelse {
        try ui.builtFor(id, -1);
        return ui.textIn(.none, .{ .data = s }, style, .{ .width = .fill, .clip = true });
    };
    try ui.builtFor(id, box.w);
    const room = box.w - padding.left - padding.right;
    var rest = std.mem.trim(u8, s, " ");
    while (rest.len > 0) {
        const n = fitWords(ui, rest, style, room, slashes);
        try ui.textIn(.none, .{ .data = rest[0..n] }, style, if (align_x == .start) .{ .width = .fill, .clip = true } else .{});
        rest = std.mem.trimStart(u8, rest[n..], " ");
    }
}

/// How many bytes of `s` fit in `room` on one line, cut after a whole word (at least one word);
/// with `slashes`, a '/' ends a word too, kept on its line.
fn fitWords(ui: *const Ui, s: []const u8, style: Ui.TextStyle, room: f32, slashes: bool) usize {
    var end: usize = 0;
    var i: usize = 0;
    while (i <= s.len) : (i += 1) {
        if (slashes and i > 0 and s[i - 1] == '/' and i < s.len and s[i] != ' ') {
            if (end > 0 and ui.measure(s[0..i], style).x > room) return end;
            end = i;
        }
        if (i < s.len and s[i] != ' ') continue;
        if (end > 0 and ui.measure(s[0..i], style).x > room) return end;
        end = i;
        if (i == s.len) return end;
    }
    return s.len;
}

// ---------------------------------------------------------------------------------------------
// A module in a sidebar.

/// A sidebar's room on each side of a module's header and body.
pub const module_pad = 10;

/// The width of the bar marking a module in focus.
pub const focus_edge = 3;

pub const ModuleOptions = struct {
    /// Open the first time it is shown.
    open: bool = false,
    /// Its switch at the right of the header.
    enabled: ?*bool = null,
    /// The first of its list: no divider above it.
    first: bool = false,
    /// The one above is open: its drawer's edge parts them, no line.
    after_open: bool = false,
    /// The header's ↺ (`SectionOptions.reset`).
    reset: ?*bool = null,
    can_reset: bool = true,
    reset_tip: ?Label = null,
    /// `SectionOptions.locked`, `locked_tip`.
    locked: bool = false,
    locked_tip: ?Label = null,
    /// The header's mask icon (`SectionOptions.mask`).
    mask: bool = false,
    mask_clicked: ?*bool = null,
    mask_tip: ?Label = null,
    /// `SectionOptions.raw_tip`, `indent`.
    raw_tip: ?Label = null,
    indent: f32 = 0,
    /// The header's × (`SectionOptions.remove`).
    remove: ?*bool = null,
    remove_tip: ?Label = null,
    /// `SectionOptions.shown`, `asked`, `look`.
    shown: ?bool = null,
    asked: ?*Fold = null,
    look: Look = .plain,
};

/// An open module's body: the caller writes its rows, then `end`.
pub const Module = struct {
    ui: *Ui,
    /// Header and body inside a box of their own (in focus).
    wrapped: bool = false,
    /// It unfolds and folds under its header.
    folds: bool = false,

    pub fn end(m: *const Module) void {
        m.ui.close();
        if (m.folds) m.ui.endFold();
        if (m.wrapped) m.ui.close();
    }
};

/// A module in a sidebar with no padding across: a divider above it (but the first) with air
/// on both sides, its header (`section`: the sidebar's colour), and while open its body on a
/// surface of its own, a step darker, across the sidebar's width. Null while closed.
pub fn module(ui: *Ui, id: Id, label: Label, o: ModuleOptions) Error!?Module {
    const t = &ui.theme;
    try moduleGap(ui, o.first, o.after_open);
    // In focus: an accent bar down the left of its header and drawer.
    const boxed = o.look == .focused;
    if (boxed) try ui.open(.none, .{ .width = .fill, .direction = .column, .paint = try ui.paintWith(u32, t.accent, paintFocusEdge) });
    try ui.open(.none, .{ .width = .fill, .padding = .xy(module_pad - 4, 0) });
    const open = try section(ui, id, label, .{ .open = o.open, .enabled = o.enabled, .reset = o.reset, .can_reset = o.can_reset, .reset_tip = o.reset_tip, .locked = o.locked, .locked_tip = o.locked_tip, .mask = o.mask, .mask_clicked = o.mask_clicked, .mask_tip = o.mask_tip, .raw_tip = o.raw_tip, .indent = o.indent, .remove = o.remove, .remove_tip = o.remove_tip, .shown = o.shown, .asked = o.asked, .look = o.look });
    ui.close();
    if (!open) {
        if (boxed) ui.close();
        return null;
    }
    try ui.open(.none, .{
        .width = .fill,
        .direction = .column,
        .padding = .{ .left = module_pad, .right = module_pad, .top = t.module_top, .bottom = t.module_bottom },
        .gap = t.module_gap,
        .fill = t.module_body,
        .paint = try ui.paintWith(DrawerPaint, .{ .divider = t.divider, .shade = t.drawer_shade, .edge = if (boxed) t.accent else 0 }, paintDrawer),
    });
    return .{ .ui = ui, .wrapped = boxed };
}

/// A focused module's bar down the box's left edge.
fn paintFocusEdge(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    try p.rect(.{ .x = a.x, .y = a.y, .w = focus_edge, .h = a.h }, color.*, 0, 0);
}

/// What parts a module from the one above: nothing for the first, air under an open one, else
/// a divider with air on both sides.
fn moduleGap(ui: *Ui, first: bool, after_open: bool) Error!void {
    if (after_open) {
        try ui.leaf(.none, .{ .width = .fill, .height = .px(8) });
    } else if (!first) try ui.leaf(.none, .{
        .width = .fill,
        .height = .px(17),
        .paint = try ui.paintWith(u32, ui.theme.divider, paintMiddleLine),
    });
}

const DrawerPaint = struct {
    divider: u32,
    shade: u8,
    /// A focused module's bar down the left edge in this colour (none if clear).
    edge: u32 = 0,
};

/// An open part inside an opened module (its Advanced): its rows in a drawer a step darker,
/// sunk under its header (section `id`) as the module's own. The caller writes the rows, then
/// `end`.
pub fn nested(ui: *Ui, id: Id) Error!Module {
    const t = &ui.theme;
    const body = foldId(id);
    _ = try ui.beginFold(body, true, .column);
    try ui.open(body, .{
        .motion = .fold,
        .width = .fill,
        .direction = .column,
        .padding = .{ .left = 8, .right = 8, .top = t.module_top - 2, .bottom = t.module_bottom - 2 },
        .gap = t.module_gap,
        .fill = t.module_nested,
        .paint = try ui.paintWith(DrawerPaint, .{ .divider = t.divider, .shade = t.drawer_shade }, paintDrawer),
    });
    return .{ .ui = ui, .folds = true };
}

/// An open part under section `id`, on the surface it is in, its rows `gap` apart. The caller
/// writes the rows, then `end`.
pub fn unfolded(ui: *Ui, id: Id, gap: f32) Error!Module {
    const body = foldId(id);
    _ = try ui.beginFold(body, true, .column);
    try ui.open(body, .{ .motion = .fold, .width = .fill, .direction = .column, .gap = gap });
    return .{ .ui = ui, .folds = true };
}

/// The part under header `id` that unfolds and folds.
fn foldId(id: Id) Id {
    return part(id, @src(), 0);
}

/// A drawer's edges: sunk under the header (a dark line, then a shade fading down over four
/// pixels, each a fraction of the line's) and closed by a line at the bottom.
fn paintDrawer(v: *const DrawerPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const line: u32 = v.shade;
    try p.rect(.{ .x = a.x, .y = a.y, .w = a.w, .h = 1 }, line << 24, 0, 0);
    const parts = [_]u32{ 40, 25, 13, 6 };
    for (parts, 0..) |n, i| {
        const alpha = line * n / 96;
        try p.rect(.{ .x = a.x, .y = a.y + 1 + @as(f32, @floatFromInt(i)), .w = a.w, .h = 1 }, alpha << 24, 0, 0);
    }
    if (v.edge >> 24 != 0) try p.rect(.{ .x = a.x, .y = a.y, .w = focus_edge, .h = a.h }, v.edge, 0, 0);
    try p.rect(.{ .x = a.x, .y = a.y + a.h - 1, .w = a.w, .h = 1 }, v.divider, 0, 0);
}

/// A one-pixel line across the middle of the box, on a whole pixel.
fn paintMiddleLine(color: *const u32, p: *Painter, a: Rect) Allocator.Error!void {
    try p.rect(.{ .x = a.x, .y = @floor(a.y + a.h / 2), .w = a.w, .h = 1 }, color.*, 0, 0);
}

// ---------------------------------------------------------------------------------------------
// A layer in a stack.

/// What a layer's mask looks like in its row.
pub const Thumb = union(enum) {
    /// None shown (a layer that takes no mask).
    none,
    /// White: the whole photo.
    whole,
    /// Part of the photo, not yet read: a soft disc stands for it.
    part,
    /// The mask read small: 0 to 255 per pixel, row by row.
    mask: MaskThumb,
};

pub const MaskThumb = struct { width: u32, height: u32, values: []const u8 };

/// A thumbnail's box, logical pixels.
pub const thumb_width = 22;
pub const thumb_height = 15;

pub const LayerOptions = struct {
    /// Open the first time it is shown (or as `shown` says).
    open: bool = false,
    shown: ?bool = null,
    asked: ?*Fold = null,
    /// Its category's colours: the stripe and icon muted, the bar down it open strong.
    tint: u32,
    strong: u32,
    icon: ?IconPaintFn = null,
    /// Dim after the name: the module of a named layer.
    kind: ?Label = null,
    /// Dim after that: its category, when tags are shown.
    tag: ?Label = null,
    /// At the right: what it is set to, in a word or a number.
    value: ?Label = null,
    thumb: Thumb = .none,
    thumb_clicked: ?*bool = null,
    thumb_tip: ?Label = null,
    /// Its eye: shown or hidden. Null for one always on (a faint eye, `locked_tip`).
    visible: ?*bool = null,
    /// No eye at all (its room kept): a row whose parts switch on their own inside.
    eyeless: bool = false,
    eye_tip: ?Label = null,
    locked_tip: ?Label = null,
    /// While open, a ↺ and an × before the value (`SectionOptions`).
    reset: ?*bool = null,
    can_reset: bool = true,
    reset_tip: ?Label = null,
    /// Set when the presets' button (shown while open) is pressed.
    presets: ?*bool = null,
    presets_tip: ?Label = null,
    remove: ?*bool = null,
    remove_tip: ?Label = null,
    /// Another layer is open: this one steps back.
    dimmed: bool = false,
    /// Its name being typed anew: a field in its place.
    naming: ?*Naming = null,
    /// A group of layers: open, the rows below it are its own, set in by `group_indent` with
    /// its bar down their left.
    group: bool = false,
};

/// A layer's name being typed (`LayerOptions.naming`).
pub const Naming = struct {
    edit: *Edit,
    /// Give the field the focus in this frame (once, when it appears).
    focus: bool = false,
    /// Set by `layer`: true for Enter, false for Escape or the focus lost; null while typing.
    done: ?bool = null,
};

/// How far a group's layers are set in.
pub const group_indent = 12;

/// A layer of a stack: one row, its stripe and icon in its category's colour, a name, a value,
/// a mask's thumbnail and an eye; clicked, it opens its body below, a bar in the category's
/// colour down both. Null while closed; else the caller writes the body's rows, then `end`.
pub fn layer(ui: *Ui, id: Id, label: Label, o: LayerOptions) Error!?Module {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const open = try ui.state(bool, id, o.open);
    if (o.shown) |v| open.* = v;
    const was = open.*;
    const clicked = in.clicks > 0;
    if (clicked or activates(ui, id)) open.* = !open.*;
    if (keyDown(ui, id)) |k| switch (k.key) {
        .right => {
            open.* = true;
            ui.consumeKey();
        },
        .left => {
            open.* = false;
            ui.consumeKey();
        },
        else => {},
    };
    // What follows grows or shrinks: a list measuring it needs the next frame.
    if (open.* != was) ui.requestFrame();
    if (o.asked) |a| if (open.* != was) {
        a.* = if (clicked and in.mods.shift) .beside else .toggle;
    };
    const hidden = if (o.visible) |v| !v.* else false;
    const back = o.dimmed or hidden;
    const fade: u32 = if (back) 0x80000000 else 0xff000000;
    const tint = (o.tint & 0x00ffffff) | fade;
    try ui.open(id, .{
        .width = .fill,
        .height = .px(t.layer_height),
        .padding = .{ .left = focus_edge + 4, .right = 4 },
        .gap = 4,
        .align_y = .center,
        .fill = if (open.*) t.control else if (in.hovered) t.highlight else 0,
        .border = ring(in),
        .border_color = t.focus,
        .hit = true,
        .focusable = true,
        .paint = try ui.paintWith(RowPaint, .{ .stripe = if (open.*) o.strong else tint, .divider = t.divider }, paintLayerRow),
    });
    try ui.leaf(.none, .{ .width = .px(14), .height = .fill, .paint = try ui.paintWith(SwitchPaint, .{ .paint = if (open.*) paintChevronDown else paintChevronRight, .color = t.text_dim }, paintSwitch) });
    if (o.icon) |ic| try ui.leaf(.none, .{ .width = .px(20), .height = .fill, .paint = try ui.paintWith(SwitchPaint, .{ .paint = ic, .color = tint }, paintSwitch) });
    const name_color = if (hidden) t.text_off else if (o.dimmed) t.text_dim else t.text;
    const dim_color = if (back) t.text_off else t.text_dim;
    if (o.naming) |n| {
        const fid = part(id, @src(), 0);
        if (n.focus) {
            ui.setFocus(fid);
            n.focus = false;
        }
        n.done = try textField(ui, fid, n.edit, .{ .accept = labelChar, .height = 22 });
    } else {
        // Words at their width, cut short when the row is crowded (a narrow sidebar, a long name).
        try shrinking(ui, label, .{ .size = t.text_size, .weight = .semibold, .color = name_color }, 3);
        if (o.kind) |k| try shrinking(ui, k, .{ .size = t.small_size, .color = dim_color }, 2);
        if (o.tag) |g| try shrinking(ui, g, .{ .size = t.small_size, .color = (o.tint & 0x00ffffff) | fade }, 1);
        try ui.leaf(.none, .{ .width = .{ .grow = .{ .weight = 0.001 } } });
    }
    if (open.*) {
        if (o.presets) |p| {
            if (try iconButton(ui, presetsId(id), paintPresets, .{ .tip = o.presets_tip })) p.* = true;
        }
        if (o.remove) |r| {
            if (try iconButton(ui, part(id, @src(), 0), paintDelete, .{ .tip = o.remove_tip })) r.* = true;
        }
        if (o.reset) |r| {
            if (try iconButton(ui, part(id, @src(), 0), paintReset, .{ .tip = o.reset_tip, .enabled = o.can_reset })) r.* = true;
        }
    } else if (o.value) |v| try shrinking(ui, v, .{ .size = t.small_size, .color = dim_color }, 1);
    if (o.thumb != .none) {
        const tid = part(id, @src(), 0);
        const ti = ui.interaction(tid);
        if (ti.clicks > 0) if (o.thumb_clicked) |c| {
            c.* = true;
        };
        // Its pixels as grey, in the frame's memory.
        const grey: []const u32 = switch (o.thumb) {
            .mask => |m| blk: {
                const out = try ui.arena().alloc(u32, m.values.len);
                for (m.values, out) |v, *d| {
                    const c: u32 = v;
                    d.* = (fade & 0xff000000) | c << 16 | c << 8 | c;
                }
                break :blk out;
            },
            else => &.{},
        };
        try ui.leaf(tid, .{ .width = .px(28), .height = .fill, .hit = o.thumb_clicked != null, .paint = try ui.paintWith(ThumbPaint, .{ .kind = o.thumb, .grey = grey, .fade = fade, .edge = if (ti.hovered) t.text else t.text_off }, paintThumb) });
        if (o.thumb_tip) |tip| try tooltip(ui, tid, tip);
    }
    if (o.visible) |v| {
        const eid = part(id, @src(), 0);
        const ei = ui.interaction(eid);
        if (ei.clicks > 0 or activates(ui, eid)) v.* = !v.*;
        try ui.leaf(eid, .{
            .width = .px(24),
            .height = .px(24),
            .hit = true,
            .focusable = true,
            .radius = t.radius_sm,
            .fill = if (ei.held) t.control_press else if (ei.hovered) t.control_hover else 0,
            .border = ring(ei),
            .border_color = t.focus,
            .paint = try ui.paintWith(SwitchPaint, .{ .paint = if (v.*) paintEye else paintEyeOff, .color = if (!v.*) t.text_off else if (ei.hovered or !o.dimmed) t.text else t.text_dim }, paintSwitch),
        });
        if (o.eye_tip) |tip| try tooltip(ui, eid, tip);
    } else if (o.eyeless) {
        try ui.leaf(.none, .{ .width = .px(24), .height = .px(24) });
    } else {
        const eid = part(id, @src(), 0);
        try ui.leaf(eid, .{ .width = .px(24), .height = .px(24), .hit = o.locked_tip != null, .paint = try ui.paintWith(SwitchPaint, .{ .paint = paintEye, .color = t.text_off }, paintSwitch) });
        if (o.locked_tip) |tip| try tooltip(ui, eid, tip);
    }
    ui.close();
    const body = foldId(id);
    if (!try ui.beginFold(body, open.*, .column)) return null;
    if (o.group) {
        try ui.open(body, .{
            .motion = .fold,
            .width = .fill,
            .direction = .column,
            .padding = .{ .left = group_indent },
            .paint = try ui.paintWith(DrawerPaint, .{ .divider = 0, .shade = 0, .edge = o.strong }, paintDrawer),
        });
        return .{ .ui = ui, .folds = true };
    }
    try ui.open(body, .{
        .motion = .fold,
        .width = .fill,
        .direction = .column,
        .padding = .{ .left = module_pad + focus_edge, .right = module_pad, .top = t.module_top, .bottom = t.module_bottom },
        .gap = t.module_gap,
        .fill = t.module_body,
        .paint = try ui.paintWith(DrawerPaint, .{ .divider = t.divider, .shade = t.drawer_shade, .edge = o.strong }, paintDrawer),
    });
    return .{ .ui = ui, .folds = true };
}

/// The presets' button of the layer `layer_id` (its menu opens under it).
pub fn presetsId(layer_id: Id) Id {
    return part(layer_id, @src(), 0);
}

/// Values kept under names: a list, a dot before each line.
pub fn paintPresets(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const x = @round(a.x + (a.w - 14) / 2);
    const y = @round(a.y + (a.h - 12) / 2);
    for ([_]f32{ 0, 5, 10 }) |dy| {
        try p.rect(.{ .x = x, .y = y + dy, .w = 2, .h = 2 }, color, 1, 0);
        try p.rect(.{ .x = x + 5, .y = y + dy + 0.25, .w = 9, .h = 1.5 }, color, 0, 0);
    }
}

/// A text as wide as it is, giving back room by `weight` when its row lacks it (cut short).
fn shrinking(ui: *Ui, label: Label, style: Ui.TextStyle, weight: f32) Error!void {
    const words = try ui.resolve(label);
    const w = @ceil(ui.measure(words, style).x);
    try ui.textIn(.none, .{ .data = words }, style, .{ .width = .{ .grow = .{ .weight = weight, .max = w } }, .clip = true });
}

const RowPaint = struct { stripe: u32, divider: u32 };

/// A layer row's stripe at the left (none when clear) and its line at the bottom.
fn paintLayerRow(v: *const RowPaint, p: *Painter, a: Rect) Allocator.Error!void {
    if (v.stripe >> 24 != 0) try p.rect(.{ .x = a.x, .y = a.y, .w = focus_edge, .h = a.h }, v.stripe, 0, 0);
    try p.rect(.{ .x = a.x, .y = a.y + a.h - 1, .w = a.w, .h = 1 }, v.divider, 0, 0);
}

const ThumbPaint = struct { kind: Thumb, grey: []const u32, fade: u32, edge: u32 };

/// A mask's thumbnail, 22 × 15: white for the whole photo, else black with a soft white disc.
fn paintThumb(v: *const ThumbPaint, p: *Painter, a: Rect) Allocator.Error!void {
    var box: Rect = .{ .x = @round(a.x + (a.w - thumb_width) / 2), .y = @round(a.y + (a.h - thumb_height) / 2), .w = thumb_width, .h = thumb_height };
    const alpha = v.fade & 0xff000000;
    switch (v.kind) {
        .none => return,
        .whole => try p.rect(box, 0x00ffffff | alpha, 2, 0),
        .part => {
            try p.rect(box, 0x00101010 | alpha, 2, 0);
            try p.rect(.{ .x = box.x + 6, .y = box.y + 3, .w = 10, .h = 9 }, 0x00909090 | alpha, 4.5, 0);
            try p.rect(.{ .x = box.x + 8, .y = box.y + 5, .w = 6, .h = 5 }, 0x00ffffff | alpha, 2.5, 0);
        },
        .mask => |m| {
            // The photo's shape inside the box (an upright one narrower).
            box = fitted(box, m.width, m.height);
            try p.image(box, m.width, m.height, v.grey);
        },
    }
    try p.rect(box, (v.edge & 0x00ffffff) | alpha, 2, 1);
}

/// The largest box of `width` : `height` inside `box`, centred on whole pixels.
fn fitted(box: Rect, width: u32, height: u32) Rect {
    if (width == 0 or height == 0) return box;
    const aspect = @as(f32, @floatFromInt(width)) / @as(f32, @floatFromInt(height));
    const w = @round(@min(box.w, box.h * aspect));
    const h = @round(@min(box.h, box.w / aspect));
    return .{ .x = @round(box.x + (box.w - w) / 2), .y = @round(box.y + (box.h - h) / 2), .w = w, .h = h };
}

/// A chevron pointing right (closed), 8 px.
pub fn paintChevronRight(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const cx = @round(a.x + a.w / 2);
    const cy = @round(a.y + a.h / 2);
    try p.line(.{ .x = cx - 2, .y = cy - 4 }, .{ .x = cx + 2, .y = cy }, 1.4, color);
    try p.line(.{ .x = cx + 2, .y = cy }, .{ .x = cx - 2, .y = cy + 4 }, 1.4, color);
}

/// A chevron pointing left: what opens on the left side, 8 px.
pub fn paintChevronLeft(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const cx = @round(a.x + a.w / 2);
    const cy = @round(a.y + a.h / 2);
    try p.line(.{ .x = cx + 2, .y = cy - 4 }, .{ .x = cx - 2, .y = cy }, 1.4, color);
    try p.line(.{ .x = cx - 2, .y = cy }, .{ .x = cx + 2, .y = cy + 4 }, 1.4, color);
}

/// A chevron pointing down (open), 8 px.
pub fn paintChevronDown(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const cx = @round(a.x + a.w / 2);
    const cy = @round(a.y + a.h / 2);
    try p.line(.{ .x = cx - 4, .y = cy - 2 }, .{ .x = cx, .y = cy + 2 }, 1.4, color);
    try p.line(.{ .x = cx, .y = cy + 2 }, .{ .x = cx + 4, .y = cy - 2 }, 1.4, color);
}

/// An open eye: shown.
pub fn paintEye(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    try eyeOutline(p, a, color);
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    try p.rect(.{ .x = cx - 2.5, .y = cy - 2.5, .w = 5, .h = 5 }, color, 2.5, 0);
}

/// An eye struck through: hidden.
pub fn paintEyeOff(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    try eyeOutline(p, a, color);
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    try p.line(.{ .x = cx - 6, .y = cy + 5 }, .{ .x = cx + 6, .y = cy - 5 }, 1.4, color);
}

/// An eye's outline, 14 × 8: two arcs meeting at the corners.
fn eyeOutline(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    const n = 8;
    var prev_top: Point = .{ .x = cx - 7, .y = cy };
    var prev_bottom = prev_top;
    for (1..n + 1) |i| {
        const f = @as(f32, @floatFromInt(i)) / n;
        const x = cx - 7 + 14 * f;
        const h = 4.5 * @sin(std.math.pi * f);
        const top: Point = .{ .x = x, .y = cy - h };
        const bottom: Point = .{ .x = x, .y = cy + h };
        try p.line(prev_top, top, 1.3, color);
        try p.line(prev_bottom, bottom, 1.3, color);
        prev_top = top;
        prev_bottom = bottom;
    }
}

/// A padlock, 10 × 11: a shackle over a body.
pub fn paintLock(p: *Painter, a: Rect, color: u32) Allocator.Error!void {
    const x = @round(a.x + (a.w - 10) / 2);
    const y = @round(a.y + (a.h - 11) / 2);
    try p.rect(.{ .x = x + 2, .y = y, .w = 6, .h = 8 }, color, 3, 1.25);
    try p.rect(.{ .x = x, .y = y + 5, .w = 10, .h = 6 }, color, 1, 0);
}

// ---------------------------------------------------------------------------------------------
// Splitter.

/// The handle's width: what the pointer can take hold of.
pub const splitter_width = 6;

pub const SplitterOptions = struct {
    min: f32 = 240,
    max: f32 = 560,
    /// Where a double click puts it back.
    default: f32 = 320,
    /// The panel it sizes comes after it (a sidebar on the right: dragging left widens it);
    /// the line is on the handle's side away from the panel.
    panel_after: bool = true,
    /// Behind the handle: the panel's colour (null), so it reads as the panel's edge.
    fill: ?u32 = null,
    /// Laid over the panel's edge (written first inside it, this tall) instead of beside it:
    /// the panel's content starts at the line. A panel at the left has it just past its right
    /// edge, clear of the scroll thumb there.
    over: ?f32 = null,
    /// A handle across the top or bottom edge that sizes a panel's height (dragged up or
    /// down); `panel_after`: the panel is below it.
    vertical: bool = false,
};

const SplitterState = struct { start: f32 = 0 };

/// A handle on a panel's edge that sizes it: dragged, the edge follows the pointer within
/// `min`-`max` (never past: hiding it is a key's business); a double click puts it back to
/// `default`. A line in the divider's grey along the edge, lighter under the pointer and
/// while dragged. True when `size` changed.
pub fn splitter(ui: *Ui, id: Id, size: *f32, o: SplitterOptions) Error!bool {
    const t = &ui.theme;
    var lo = @min(o.min, o.max);
    var hi = @max(o.min, o.max);
    if (!std.math.isFinite(lo) or !std.math.isFinite(hi)) {
        lo = 0;
        hi = 0;
    }
    const default = if (std.math.isFinite(o.default)) std.math.clamp(o.default, lo, hi) else lo;
    const before = size.*;
    var v = if (std.math.isFinite(size.*)) std.math.clamp(size.*, lo, hi) else default;
    const in = ui.interaction(id);
    const st = try ui.state(SplitterState, id, .{});
    if (in.pressed and in.button == .left) st.start = v;
    // From where it was pressed, not step by step: back over the limit it turns at once.
    if (in.held and in.button == .left) if (ui.pointerPos()) |p| {
        const moved = if (o.vertical) p.y - in.press.y else p.x - in.press.x;
        v = st.start + if (o.panel_after) -moved else moved;
    };
    if (in.clicks == 2 and in.button == .left) v = default;
    v = @round(std.math.clamp(v, lo, hi));
    size.* = v;
    const across: Size = if (o.over) |h| .px(h) else .fill;
    try ui.leaf(id, .{
        .width = if (o.vertical) across else .px(splitter_width),
        .height = if (o.vertical) .px(splitter_width) else across,
        .float = if (o.over != null) .{ .anchor = .parent, .at = .{ if (o.panel_after) .start else .end, .start }, .offset = .{ .x = if (o.panel_after) 0 else -1 } } else null,
        .hit = true,
        .cursor = if (o.vertical) .resize_ns else .resize_ew,
        .fill = if (o.over != null) 0 else o.fill orelse t.panel,
        .paint = try ui.paintWith(EdgePaint, .{
            .color = if (in.held) t.fill_hover else if (in.hovered) t.fill else t.divider,
            .left = o.panel_after or o.over != null,
            .vertical = o.vertical,
        }, paintEdge),
    });
    return v != before;
}

const EdgePaint = struct { color: u32, left: bool, vertical: bool = false };

fn paintEdge(v: *const EdgePaint, p: *Painter, a: Rect) Allocator.Error!void {
    if (v.vertical) return p.rect(.{ .x = a.x, .y = if (v.left) a.y else a.y + a.h - 1, .w = a.w, .h = 1 }, v.color, 0, 0);
    try p.rect(.{ .x = if (v.left) a.x else a.x + a.w - 1, .y = a.y, .w = 1, .h = a.h }, v.color, 0, 0);
}

// ---------------------------------------------------------------------------------------------
// Histogram.

pub const Channel = struct {
    bins: []const u32,
    /// With some transparency, so channels show through one another.
    color: u32,
};

pub const HistogramOptions = struct {
    height: f32 = 96,
    /// Counts on a logarithmic scale, so the small ones show.
    log: bool = true,
};

/// Channels of counts drawn as columns over the width, a line following the pointer. Returns
/// where the pointer is across it, 0 to 1, while it is over it.
pub fn histogram(ui: *Ui, id: Id, channels: []const Channel, o: HistogramOptions) Error!?f32 {
    const t = &ui.theme;
    const in = ui.interaction(id);
    var at: ?f32 = null;
    if (in.hovered) if (ui.pointerPos()) |p| if (in.rect) |r| if (r.w > 0) {
        at = std.math.clamp((p.x - r.x) / r.w, 0, 1);
    };
    const copy = try ui.arena().alloc(Channel, channels.len);
    for (copy, channels) |*d, c| d.* = .{ .bins = try ui.arena().dupe(u32, c.bins), .color = c.color };
    try ui.leaf(id, .{
        .width = .fill,
        .height = .px(o.height),
        .fill = t.workspace,
        .radius = t.radius_sm,
        .clip = true,
        .hit = true,
        .track = true,
        .paint = try ui.paintWith(HistogramPaint, .{ .channels = copy, .log = o.log, .at = at, .line = t.text_dim }, paintHistogram),
    });
    return at;
}

pub const HistogramPaint = struct { channels: []const Channel, log: bool, at: ?f32, line: u32 };

pub fn paintHistogram(v: *const HistogramPaint, p: *Painter, a: Rect) Allocator.Error!void {
    var peak: u32 = 0;
    for (v.channels) |c| for (c.bins) |b| {
        peak = @max(peak, b);
    };
    if (peak > 0 and a.w >= 1) {
        const top = scaled(@floatFromInt(peak), v.log);
        const cols: usize = @intFromFloat(@min(@floor(a.w), 4096));
        const cw = a.w / @as(f32, @floatFromInt(cols));
        for (v.channels) |c| {
            const n = c.bins.len;
            if (n == 0) continue;
            for (0..cols) |col| {
                const b0 = col * n / cols;
                const b1 = @max((col + 1) * n / cols, b0 + 1);
                var m: u32 = 0;
                for (c.bins[b0..@min(b1, n)]) |b| m = @max(m, b);
                if (m == 0) continue;
                const h = a.h * scaled(@floatFromInt(m), v.log) / top;
                try p.rect(.{ .x = a.x + @as(f32, @floatFromInt(col)) * cw, .y = a.y + a.h - h, .w = cw, .h = h }, c.color, 0, 0);
            }
        }
    }
    if (v.at) |f| {
        const x = a.x + a.w * f;
        try p.line(.{ .x = x, .y = a.y }, .{ .x = x, .y = a.y + a.h }, 1, v.line);
    }
}

fn scaled(x: f32, log: bool) f32 {
    return if (log) @log(1 + x) else x;
}

// ---------------------------------------------------------------------------------------------
// Rows of a list.

pub const RowOptions = struct {
    /// The one chosen (the current variant, the point of the history the edit is at).
    selected: bool = false,
    height: f32 = 26,
    padding: Insets = .{ .left = 12, .right = 6 },
};

/// An open row: its content written in a line, then `end`.
pub const ListRow = struct {
    ui: *Ui,
    /// Clicked once, or Enter/Space while it has the focus.
    clicked: bool,
    /// Clicked twice.
    double: bool,
    /// Under the pointer (over its buttons too) or focused: its buttons are shown.
    live: bool,

    pub fn end(r: *const ListRow) void {
        r.ui.close();
    }
};

/// A row of a list: focusable, a click chooses it; write its content in a line, then `end`.
pub fn listRow(ui: *Ui, id: Id, o: RowOptions) Error!ListRow {
    const t = &ui.theme;
    const in = ui.interaction(id);
    const over = ui.pointerOver(id);
    const clicked = (in.clicks == 1 and in.button == .left) or activates(ui, id);
    try ui.open(id, .{
        .width = .fill,
        .height = .px(o.height),
        .padding = o.padding,
        .gap = 4,
        .align_y = .center,
        .hit = true,
        .focusable = true,
        .fill = if (o.selected) t.selection else if (in.held) t.control_press else if (over) t.control_hover else 0,
        .border = ring(in),
        .border_color = t.focus,
    });
    return .{ .ui = ui, .clicked = clicked, .double = in.clicks == 2 and in.button == .left, .live = over or in.focused };
}

// ---------------------------------------------------------------------------------------------
// Scrolled view.

pub const ScrollOptions = struct {
    width: Size = .fill,
    height: Size = .fill,
    padding: Insets = .{},
    gap: f32 = 0,
    /// The wheel with Ctrl held is left to the caller (it sizes what is shown).
    ctrl_passes: bool = false,
    /// As tall as its content, up to this; instead of `height`.
    up_to: ?f32 = null,
};

const ScrollState = struct {
    offset: f32 = 0,
    view: f32 = -1,
    content: f32 = -1,
};

/// A column taller than its box, moved by the wheel or the bar at its right (shown when
/// needed). Write the content, then `end`.
pub const Scroll = struct {
    ui: *Ui,
    id: Id,
    offset: f32,
    view: f32,
    content: f32,
    /// `ui.popups` when it opened: one written since covers it.
    popups: u32 = 0,

    pub fn end(s: *const Scroll) Error!void {
        const ui = s.ui;
        const t = &ui.theme;
        ui.close(); // content
        ui.close(); // viewport
        // A thin thumb over the content's right edge, so nothing gives up its width (not
        // over a popup written while it was open; one inside a popup or a sheet has its own).
        // It floats, so a part still unfolding would not cut it: it waits.
        if (s.content > s.view and s.view > 0 and ui.popups == s.popups and ui.unfolding == 0) {
            const thumb = thumbId(s.id);
            const ti = ui.interaction(thumb);
            const h = @max(s.view * s.view / s.content, 24);
            const span = @max(s.view - h, 0);
            const top = if (s.content > s.view) s.offset / (s.content - s.view) * span else 0;
            try ui.leaf(thumb, .{
                .width = .px(6),
                .height = .px(h),
                .radius = 3,
                .fill = if (ti.held or ti.hovered) t.fill_hover else t.fill,
                .hit = true,
                .float = .{ .anchor = .parent, .at = .{ .end, .start }, .pivot = .{ .end, .start }, .offset = .{ .x = -2, .y = top } },
            });
        }
        ui.close(); // outer
    }

    /// Which of `count` rows `row` tall are in view (a long list writes only those, between
    /// spacers `before` and `after` tall).
    pub fn rows(s: *const Scroll, count: usize, row: f32) Rows {
        if (count == 0 or !(row > 0)) return .{ .first = 0, .end = 0, .before = 0, .after = 0 };
        const first: usize = @min(@as(usize, @intFromFloat(@max(@floor(s.offset / row), 0))), count);
        const shown: usize = @as(usize, @intFromFloat(@ceil(@max(s.view, row) / row))) + 1;
        const end_ = @min(first + shown, count);
        return .{
            .first = first,
            .end = end_,
            .before = @as(f32, @floatFromInt(first)) * row,
            .after = @as(f32, @floatFromInt(count - end_)) * row,
        };
    }
};

pub const Rows = struct { first: usize, end: usize, before: f32, after: f32 };

pub fn scroll(ui: *Ui, id: Id, o: ScrollOptions) Error!Scroll {
    const st = try ui.state(ScrollState, id, .{});
    const in = ui.interaction(id);
    const content_id = part(id, @src(), 0);
    const view = if (in.rect) |r| r.h else 0;
    const content = if (ui.interaction(content_id).rect) |r| r.h else 0;
    // Sizes are the last frame's: one more frame when they moved.
    if (view != st.view or content != st.content) {
        st.view = view;
        st.content = content;
        ui.requestFrame();
    }
    const most = @max(content - view, 0);
    const by = if (o.ctrl_passes and in.mods.ctrl) 0 else in.travel().y;
    var offset = st.offset + by;
    // At an end: nothing more to go on for.
    if ((by < 0 and offset <= 0) or (by > 0 and offset >= most)) ui.endCoast(id);
    const bar = ui.interaction(thumbId(id));
    if (bar.held and view > 0) {
        const h = @max(view * view / @max(content, 1), 24);
        const span = view - h;
        if (span > 0) offset += bar.drag.y * most / span;
    }
    offset = std.math.clamp(offset, 0, most);
    if (!std.math.isFinite(offset)) offset = 0;
    st.offset = offset;
    const height: Size = if (o.up_to) |most_high| .px(if (content > 0) @min(content, most_high) else most_high) else o.height;
    try ui.open(id, .{ .width = o.width, .height = height, .scrollable = true });
    try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column, .clip = true, .scroll = .{ .y = offset } });
    try ui.open(content_id, .{ .width = .fill, .direction = .column, .padding = o.padding, .gap = o.gap });
    return .{ .ui = ui, .id = id, .offset = offset, .view = view, .content = content, .popups = ui.popups };
}

/// Moves scroll `id` so that element `target` (as laid out last frame) stands `margin` under
/// its top. False while either was not laid out yet: call again the next frame.
pub fn scrollTo(ui: *Ui, id: Id, target: Id, margin: f32) Error!bool {
    const view = ui.interaction(id).rect orelse return false;
    const at = ui.interaction(target).rect orelse return false;
    const st = try ui.state(ScrollState, id, .{});
    st.offset = @max(st.offset + (at.y - view.y) - margin, 0);
    ui.requestFrame();
    return true;
}

/// Moves scroll `id` a `share` of the way to where `scrollTo` would (a glide's step).
pub fn scrollToward(ui: *Ui, id: Id, target: Id, share: f32) Error!void {
    const view = ui.interaction(id).rect orelse return;
    const at = ui.interaction(target).rect orelse return;
    const st = try ui.state(ScrollState, id, .{});
    st.offset = @max(@round(st.offset + (at.y - view.y) * share), 0);
}

/// Where scroll `id` stands: how far its content is moved up.
pub fn scrollOffset(ui: *Ui, id: Id) Error!f32 {
    return (try ui.state(ScrollState, id, .{})).offset;
}

/// Moves scroll `id` to `offset` (kept within its content when it is next written).
pub fn scrollSet(ui: *Ui, id: Id, offset: f32) Error!void {
    const st = try ui.state(ScrollState, id, .{});
    if (!std.math.isFinite(offset)) return;
    if (st.offset != offset) ui.requestFrame();
    st.offset = @max(offset, 0);
}

/// Moves scroll `id` the least that shows its content from `top` to `bottom` (logical pixels
/// from the content's top), as far as its view is tall.
pub fn scrollReveal(ui: *Ui, id: Id, top: f32, bottom: f32) Error!void {
    const st = try ui.state(ScrollState, id, .{});
    if (st.view <= 0) return;
    const was = st.offset;
    if (top < st.offset) st.offset = top else if (bottom > st.offset + st.view) st.offset = @min(top, bottom - st.view);
    if (st.offset != was) ui.requestFrame();
}

fn thumbId(owner: Id) Id {
    return part(owner, @src(), 0);
}

// ---------------------------------------------------------------------------------------------
// Menus.

pub const ItemOptions = struct {
    /// Dimmed at the right: the key that does the same.
    shortcut: ?Label = null,
    enabled: bool = true,
    /// A check before the words: false leaves its place empty.
    checked: ?bool = null,
    /// Shown when the pointer rests on it (enabled or not: a disabled row says why).
    tip: ?Label = null,
};

/// An open menu: rows written with `item` and `separator`, then `end`.
pub const Menu = struct {
    ui: *Ui,
    id: Id,
    st: *PopupState,
    index: u32 = 0,
    chosen: ?u32,
    enabled: u64 = 0,

    /// A row: true when clicked or chosen with Enter (the menu then closes).
    pub fn item(m: *Menu, label: Label, o: ItemOptions) Error!bool {
        const ui = m.ui;
        const t = &ui.theme;
        const i = m.index;
        m.index += 1;
        if (o.enabled and i < 64) m.enabled |= @as(u64, 1) << @intCast(i);
        const row = rowId(m.id, i);
        const ri = ui.interaction(row);
        const picked = o.enabled and (ri.clicks > 0 or m.chosen == i);
        if (picked) m.st.open = false;
        const color = if (o.enabled) t.text else t.text_off;
        try ui.open(row, .{
            .width = .fill,
            .height = .px(t.row_height),
            .padding = .{ .left = 8, .right = 10 },
            .gap = 8,
            .align_y = .center,
            .radius = t.radius_sm,
            .fill = if (o.enabled and m.st.highlight == i) t.highlight else 0,
            .hit = true,
        });
        if (o.checked) |c| {
            if (c) try icon(ui, .check, color, 14) else try ui.leaf(.none, .{ .width = .px(14) });
        }
        try ui.textIn(.none, label, .{ .size = t.text_size, .color = color }, .{ .width = .fill });
        if (o.shortcut) |s| {
            try ui.leaf(.none, .{ .width = .px(16) });
            try ui.text(.none, s, .{ .size = t.small_size, .color = t.text_dim });
        }
        ui.close();
        if (o.tip) |tip| try tooltip(ui, row, tip);
        return picked;
    }

    pub fn separator(m: *Menu) Error!void {
        const t = &m.ui.theme;
        try m.ui.open(.none, .{ .width = .fill, .padding = .xy(4, 4) });
        try m.ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = t.divider });
        m.ui.close();
    }

    pub fn end(m: *Menu) void {
        popupEnd(m.ui);
        m.st.count = m.index;
        m.st.enabled = m.enabled;
        if (m.st.highlight != std.math.maxInt(u32) and m.st.highlight >= m.index) m.st.highlight = std.math.maxInt(u32);
        if (!m.st.open) m.ui.requestFrame();
    }
};

/// Opens the menu `id` (from a button: the next `menu` call with that id shows it).
pub fn openMenu(ui: *Ui, id: Id) Error!void {
    const st = try ui.state(PopupState, id, .{});
    st.* = .{ .open = true };
    ui.requestFrame();
}

pub const MenuPlacement = struct {
    anchor: Ui.Anchor,
    at: [2]Ui.Align = .{ .start, .end },
    pivot: [2]Ui.Align = .{ .start, .start },
    offset: Point = .{ .y = 4 },
};

/// The menu `id` if open, placed as asked; write its rows and `end` it. Call it every frame.
pub fn menu(ui: *Ui, id: Id, place: MenuPlacement) Error!?Menu {
    const st = try ui.state(PopupState, id, .{});
    if (!st.open) return null;
    const chosen = popupKeys(ui, st);
    if (!st.open) {
        ui.requestFrame();
        return null;
    }
    st.follow(ui, id);
    const closing = try popupBegin(ui, id, .{ .anchor = place.anchor, .at = place.at, .pivot = place.pivot, .offset = place.offset, .min_width = 200 });
    if (closing) st.open = false;
    return .{ .ui = ui, .id = id, .st = st, .chosen = chosen };
}

/// The menu a right click on the element `target` opens where the pointer is. Call it every
/// frame after writing `target`.
pub fn contextMenu(ui: *Ui, target: Id) Error!?Menu {
    const id = part(target, @src(), 0);
    const st = try ui.state(PopupState, id, .{});
    const in = ui.interaction(target);
    if (in.pressed and in.button == .right) if (ui.pointerPos()) |p| {
        st.* = .{ .open = true, .at = p };
        ui.requestFrame();
    };
    if (!st.open) return null;
    return menu(ui, id, .{ .anchor = .{ .point = st.at }, .at = .{ .start, .start }, .offset = .{ .x = 2, .y = 2 } });
}

// ---------------------------------------------------------------------------------------------
// Sheets.

pub const SheetOptions = struct {
    width: f32 = 520,
    /// What the sheet covers and darkens (the workspace); null: the window.
    area: ?Rect = null,
    /// Dim words at the right of the title (what the sheet is about).
    note: ?Label = null,
};

/// An open sheet: its rows written by the caller, then `end`.
pub const Sheet = struct {
    ui: *Ui,
    open: *bool,

    /// Escape left by the rows (an open dropdown's, a number being typed) closes the sheet.
    pub fn end(s: *const Sheet) void {
        s.ui.close();
        s.ui.close();
        if (s.ui.peekKey()) |k| if (k.key == .escape) {
            s.ui.consumeKey();
            if (k.action == .press) {
                s.open.* = false;
                s.ui.requestFrame();
            }
        };
    }
};

/// A sheet over the workspace while `open.*`: a card with `title` and a close button, the
/// area behind darkened. Escape (at `end`), the close button or a press outside close it.
/// Call it every frame, after the workspace.
pub fn sheet(ui: *Ui, id: Id, open: *bool, title: Label, o: SheetOptions) Error!?Sheet {
    if (!open.*) return null;
    const t = &ui.theme;
    const scrim = part(id, @src(), 0);
    const close_id = part(id, @src(), 0);
    if (ui.interaction(scrim).pressed or ui.interaction(close_id).clicks > 0) open.* = false;
    if (!open.*) {
        ui.requestFrame();
        return null;
    }
    ui.popups += 1;
    const anchor: Ui.Anchor = if (o.area) |a| .{ .rect = a } else .window;
    const area = o.area orelse blk: {
        const l = ui.geometry.logical();
        break :blk Rect{ .w = l.w, .h = l.h };
    };
    try ui.leaf(scrim, .{
        .width = .px(area.w),
        .height = .px(area.h),
        .motion = .fade,
        .fill = 0x80000000,
        .hit = true,
        .scrollable = true,
        .cover = true,
        .float = .{ .anchor = anchor, .at = .{ .start, .start } },
    });
    try ui.open(part(id, @src(), 0), .{
        .motion = .pop,
        .padding = .all(shadow_pad),
        .float = .{ .anchor = anchor, .at = .{ .center, .start }, .pivot = .{ .center, .start }, .offset = .{ .y = 48 - shadow_pad } },
        .paint = try ui.paintWith(ShadowPaint, .{ .color = t.shadow, .radius = t.radius }, paintShadow),
    });
    try ui.open(part(id, @src(), 0), .{
        .width = .px(o.width),
        .direction = .column,
        .padding = .{ .left = 20, .right = 12, .top = 12, .bottom = 20 },
        .gap = 12,
        .fill = t.popup,
        .border = 1,
        .border_color = t.popup_border,
        .radius = t.radius,
        .hit = true,
        .scrollable = true,
    });
    try ui.open(.none, .{ .width = .fill, .align_y = .center });
    try ui.textIn(.none, title, .{ .size = 15, .weight = .semibold, .color = t.text }, .{ .width = .fill });
    if (o.note) |n| try ui.textIn(.none, n, .{ .size = t.small_size, .color = t.text_dim }, .{ .padding = .{ .right = 8 }, .clip = true });
    const ci = ui.interaction(close_id);
    try ui.leaf(close_id, .{
        .width = .px(t.control_height),
        .height = .px(t.control_height),
        .radius = t.radius,
        .fill = if (ci.held) t.control_press else if (ci.hovered) t.control_hover else 0,
        .hit = true,
        .paint = try ui.paintWith(CrossPaint, .{ .color = t.text_dim, .size = 10, .width = 1.25 }, paintCross),
    });
    ui.close();
    return .{ .ui = ui, .open = open };
}

pub const CrossPaint = struct { color: u32, size: f32, width: f32 };

/// An × of `size` in the middle of the box.
pub fn paintCross(v: *const CrossPaint, p: *Painter, a: Rect) Allocator.Error!void {
    const cx = a.x + a.w / 2;
    const cy = a.y + a.h / 2;
    const h = v.size / 2;
    try p.line(.{ .x = cx - h, .y = cy - h }, .{ .x = cx + h, .y = cy + h }, v.width, v.color);
    try p.line(.{ .x = cx - h, .y = cy + h }, .{ .x = cx + h, .y = cy - h }, v.width, v.color);
}
