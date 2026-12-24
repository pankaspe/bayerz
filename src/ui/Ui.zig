//! The immediate-mode core. Each frame the interface is described from scratch: `begin`, then
//! elements opened and closed in rows and columns (`open`, `close`, `text`), then `end`, which
//! lays them out and leaves a draw packet. What the user does is answered from the frame
//! before (`interaction`): the boxes it laid out are the ones the pointer was over.
//!
//! Frames are made only when something happens: an event, a widget asking for one
//! (`requestFrame`, `wakeAt`), or a frame whose layout moved what is under the pointer. One
//! frame takes at most one press, release, key or text: two clicks in one batch of events are
//! two frames, so none is lost. A frame drawn the same as the one before is not shown again.
//!
//! A floating element (`Element.float`: a dropdown's list, a menu) leaves its parent's flow, is
//! drawn after the tree it was written in and is hit before it.

const std = @import("std");
const Allocator = std.mem.Allocator;
const font = @import("bz_font");
const platform = @import("bz_platform");
const Event = platform.Event;
const Key = platform.Key;
const Modifiers = platform.Modifiers;
const Cursor = platform.Cursor;
const Geometry = platform.Geometry;

const layout = @import("layout.zig");
const draw = @import("draw.zig");
const strings = @import("strings.zig");
const motion = @import("motion.zig");
const coasting = @import("coast.zig");
pub const Id = @import("id.zig").Id;

pub const Size = layout.Size;
pub const Direction = layout.Direction;
pub const Align = layout.Align;
pub const Insets = layout.Insets;
pub const Point = layout.Point;
pub const Rect = layout.Rect;
pub const Float = layout.Float;
pub const Anchor = layout.Anchor;
pub const Theme = @import("theme.zig").Theme;
pub const Weight = draw.Weight;
pub const Draw = draw.Draw;
pub const Str = strings.Str;

const Ui = @This();

pub const Fonts = struct {
    regular: *const font.Font,
    semibold: *const font.Font,

    fn get(f: Fonts, w: Weight) *const font.Font {
        return switch (w) {
            .regular => f.regular,
            .semibold => f.semibold,
        };
    }
};

pub const Options = struct {
    language: strings.Language = .english,
    /// Two presses closer than this in time and space are a double click.
    double_click_ns: u64 = 400 * std.time.ns_per_ms,
    double_click_distance: f32 = 4,
    /// Scrolling after a pause this long starts a new gesture; until then it goes where the
    /// gesture began, whatever the pointer passes over.
    gesture_pause_ns: u64 = 300 * std.time.ns_per_ms,
};

/// What an element is and does. Sizes and spacing are logical pixels; colours `0xAARRGGBB`.
pub const Element = struct {
    width: Size = .fit_content,
    height: Size = .fit_content,
    /// How the children follow one another.
    direction: Direction = .row,
    /// The first at the far end (a row from right to left); the keys still go in the order written.
    reversed: bool = false,
    padding: Insets = .{},
    gap: f32 = 0,
    /// Where the children sit in the space they leave.
    align_x: Align = .start,
    align_y: Align = .start,
    fill: u32 = 0,
    radius: f32 = 0,
    border: f32 = 0,
    border_color: u32 = 0,
    /// Children and painting are cut to the element's box.
    clip: bool = false,
    /// Children moved back by this much (a scrolled view; with `clip`).
    scroll: Point = .{},
    /// The pointer can press it; the topmost such element under the pointer is hovered.
    hit: bool = false,
    /// It can hold the keyboard focus (a click gives it, the arrows ↑ ↓ move it).
    focusable: bool = false,
    /// Something is typed in it (a number): Tab while typing goes on to the next such.
    editable: bool = false,
    /// Being typed in now: Tab goes on to the next `editable`, the shortcuts wait.
    typing: bool = false,
    /// It takes the wheel and the touchpad's scrolling when the pointer is over it.
    scrollable: bool = false,
    /// It lies over the window under a menu or a sheet: nothing beneath is under the pointer.
    cover: bool = false,
    /// It takes them over a `scrollable` around it when a gesture begins over its `wheel_zone`,
    /// or anywhere over it with Ctrl held (a slider: its knob takes the wheel, the rest of it
    /// lets the panel scroll).
    wheel: bool = false,
    wheel_zone: ?WheelZone = null,
    /// Pointer motion over it makes frames (a readout that follows the pointer).
    track: bool = false,
    /// Out of its parent's flow, pinned to an anchor, over the rest.
    float: ?Float = null,
    /// The pointer's shape over it.
    cursor: ?Cursor = null,
    /// Drawing of its own, once its box is known.
    paint: ?Paint = null,
    /// How it comes and goes while `animate` is on (with an id of its own).
    motion: motion.Kind = .none,
};

/// The part of a `wheel` element's width that takes the wheel: a band around a point `at` of the
/// way from `inset` to the width less `inset`, `half` to each side.
pub const WheelZone = struct {
    at: f32,
    inset: f32 = 0,
    half: f32,

    fn of(z: WheelZone, r: Rect) [2]f32 {
        const x = r.x + z.inset + z.at * @max(r.w - 2 * z.inset, 0);
        return .{ x - z.half, x + z.half };
    }
};

pub const TextStyle = struct {
    weight: Weight = .regular,
    /// Pixels per em, logical.
    size: f32 = 13,
    color: u32 = 0xffdcdcdc,
    /// Across a box wider than the text.
    alignment: Align = .start,
};

/// Words through the lookup (`str`), formatted words (`format`), or data: numbers, names of
/// files, what the user typed. Never a literal word.
pub const Label = union(enum) {
    str: Str,
    formatted: []const u8,
    data: []const u8,
};

/// Drawing an element does itself; `ctx` must last until `end` (the frame's arena does).
pub const Paint = struct {
    ctx: ?*const anyopaque,
    func: *const fn (ctx: ?*const anyopaque, p: *Painter, area: Rect) Allocator.Error!void,
};

/// What the user did to an element, as of this frame.
pub const Interaction = struct {
    /// The pointer is over it, and no other element holds the pointer.
    hovered: bool = false,
    /// A button went down on it in this frame.
    pressed: bool = false,
    /// It holds the pointer: pressed and not yet released.
    held: bool = false,
    /// The button that held it went up in this frame (wherever the pointer was).
    released: bool = false,
    /// Released over it: 1 for a click, 2 for a double click, and so on; 0 otherwise.
    clicks: u8 = 0,
    button: platform.event.Button = .left,
    focused: bool = false,
    /// Focused by the keyboard: the focus is worth drawing.
    focus_visible: bool = false,
    /// The focus came by Tab from a field being typed in: typing goes on here.
    tabbed: bool = false,
    /// Pointer movement in this frame while held.
    drag: Point = .{},
    /// Where the press happened.
    press: Point = .{},
    /// Scrolled over it in this frame (logical pixels; wheel notches in `steps`).
    scroll: Point = .{},
    steps: Point = .{},
    /// The same the way the fingers went, natural scrolling or not: what sets a value.
    pushed: Point = .{},
    pushed_steps: Point = .{},
    /// It came from a touchpad (or goes on after it).
    fingers: bool = false,
    mods: Modifiers = .{},
    /// Its box in the last frame, if it had one.
    rect: ?Rect = null,

    /// How far a list goes for `scroll`: fingers have a short way on a touchpad.
    pub fn travel(in: *const Interaction) Point {
        const k: f32 = if (in.fingers) finger_travel else 1;
        return .{ .x = in.scroll.x * k, .y = in.scroll.y * k };
    }
};

/// A list goes this much further than the fingers.
pub const finger_travel = 1.75;

pub const Outcome = struct {
    /// The packet differs from the last frame's: draw and present it.
    changed: bool,
    /// Another frame is wanted already (events left, or the layout moved under the pointer).
    again: bool,
    cursor: Cursor,
};

pub const Stats = struct {
    elements: u32 = 0,
    draws: u32 = 0,
    /// Elements whose id was already used in the frame (told apart, but a mistake).
    duplicate_ids: u32 = 0,
    /// State asked for with another type than the one it was made with (made again).
    state_mismatches: u32 = 0,
    /// Frames made again because the layout moved what was under the pointer.
    settled: u32 = 0,
};

pub const Error = Allocator.Error || strings.FormatError;

const Elem = struct {
    id: Id,
    el: Element,
    text: ?struct { s: []const u8, style: TextStyle } = null,
};

const Hit = struct {
    id: Id,
    /// Its box, cut by the clips around it.
    rect: Rect,
    flags: packed struct { hit: bool, focusable: bool, scrollable: bool, track: bool, wheel: bool, cover: bool },
    cursor: ?Cursor,
    /// Of a `wheel` element: the part of its width that takes the wheel (none: Ctrl only).
    zone: ?[2]f32 = null,
};

const State = struct {
    type_hash: u64,
    frame: u64,
    bytes: []align(16) u8,
};

const Click = struct { id: Id, time: u64, pos: Point, count: u8 };

const max_settle = 4;

gpa: Allocator,
arena_state: std.heap.ArenaAllocator,
options: Options,
fonts: Fonts,
geometry: Geometry,
/// The widgets' colours and measures.
theme: Theme = .dark,

// The frame being built.
building: bool = false,
frame: u64 = 0,
now: u64 = 0,
nodes: std.ArrayList(layout.Node) = .empty,
elems: std.ArrayList(Elem) = .empty,
stack: std.ArrayList(u32) = .empty,
seen: std.AutoHashMapUnmanaged(Id, u32) = .empty,
draws: std.ArrayList(Draw) = .empty,
/// Clips while painting (logical, and the box sent to the renderer).
clips: std.ArrayList(Rect) = .empty,
/// Where the clips, and the elements kept for their motion, end.
ends: std.ArrayList(End) = .empty,
/// Floating elements met while painting, painted after.
floats: std.ArrayList(Floating) = .empty,
focus_order: std.ArrayList(Id) = .empty,
edit_order: std.ArrayList(Id) = .empty,
/// Elements built for a width (words wrapped): another frame when their box has another.
widths: std.ArrayList(struct { id: Id, w: f32 }) = .empty,
/// The element being typed in, in this frame and in the last.
typing_id: Id = .none,
typing_last: Id = .none,
/// Where Tab took the focus while typing (told to it in the next frame).
tabbed: Id = .none,

// The frame before: what the pointer was over.
hits: std.ArrayList(Hit) = .empty,
rects: std.AutoHashMapUnmanaged(Id, Rect) = .empty,
last_hash: ?u64 = null,

// Input.
queue: std.ArrayList(Event) = .empty,
head: usize = 0,
pointer: ?Point = null,
mods: Modifiers = .{},
window_focused: bool = true,
hot: Id = .none,
active: Id = .none,
active_button: platform.event.Button = .left,
press_pos: Point = .{},
focus: Id = .none,
focus_visible: bool = false,
last_click: ?Click = null,
close_requested: bool = false,
/// Popups and sheets written in this frame (they cover the window: its bar is theirs).
popups: u32 = 0,
/// The window's state, as the platform last told (`window_state` events).
window_state: platform.WindowState = .{ .activated = true },
/// This frame's input.
input: FrameInput = .{},

/// What opens and closes moves there; else it is there, or gone, at once.
animate: bool = false,
/// The time motion goes by: it stands still while a turn's frames settle (`turn`).
clock: u64 = 0,
clock_free: bool = true,
/// This frame is the turn's first: motion took its step in it.
stepped: bool = false,
/// When motion wants its next step.
motion_at: ?u64 = null,
/// Nothing begins to move in this frame (`cut`).
cutting: bool = false,
/// Parts being written that are still unfolding.
unfolding: u32 = 0,
/// The parts of the packet with a motion, in this frame and in the last; the last frame's
/// packet and memory, kept while `animate` is on.
kept: std.ArrayList(motion.Kept) = .empty,
kept_last: std.ArrayList(motion.Kept) = .empty,
draws_last: std.ArrayList(Draw) = .empty,
arena_last: std.heap.ArenaAllocator,
/// The pictures of the parts folding, and what pops up or goes away.
folded: std.ArrayList(FoldGhost) = .empty,
pops: std.ArrayList(Pop) = .empty,
/// The scrolling gesture going on: where it began (what takes it), when it last moved, and
/// whether Ctrl was held (pressed or let go, a new one begins).
gesture: Id = .none,
gesture_at: u64 = 0,
gesture_ctrl: bool = false,
/// The fingers' last movements on the touchpad, and the scrolling that goes on by itself once
/// they lifted.
track: coasting.Track = .{},
coast: ?coasting.Coast = null,

states: std.AutoHashMapUnmanaged(Id, State) = .empty,
requested: bool = true,
wake_at: ?u64 = null,
settle: u32 = 0,
stats: Stats = .{},

const Floating = struct {
    node: u32,
    /// What cuts it, for one kept `within`.
    clip: ?Rect = null,
};

const End = struct {
    node: u32,
    /// Of `kept`; null: a clip.
    kept: ?u32 = null,
};

const FoldGhost = struct { id: Id, frame: u64, ghost: motion.Ghost };

const Pop = struct {
    id: Id,
    kind: motion.Kind,
    slide: motion.Slide,
    /// The last frame that wrote it.
    frame: u64 = 0,
    /// Its last picture, once gone.
    ghost: ?motion.Ghost = null,
};

const FrameInput = struct {
    pressed: Id = .none,
    released: Id = .none,
    clicks: u8 = 0,
    drag: Point = .{},
    scroll_target: Id = .none,
    scroll: Point = .{},
    steps: Point = .{},
    /// `scroll` and `steps` the way the fingers went.
    pushed: Point = .{},
    pushed_steps: Point = .{},
    fingers: bool = false,
    zoom: ?platform.event.Zoom = null,
    key: ?platform.event.KeyEvent = null,
    key_used: bool = false,
    text: ?platform.text.Piece = null,
    text_used: bool = false,
};

pub fn init(gpa: Allocator, fonts: Fonts, geometry: Geometry, options: Options) Ui {
    return .{ .gpa = gpa, .arena_state = .init(gpa), .arena_last = .init(gpa), .options = options, .fonts = fonts, .geometry = geometry };
}

pub fn deinit(ui: *Ui) void {
    var it = ui.states.valueIterator();
    while (it.next()) |s| ui.gpa.free(s.bytes);
    ui.states.deinit(ui.gpa);
    ui.forgetMotion();
    inline for (.{ &ui.kept, &ui.kept_last, &ui.draws_last, &ui.folded, &ui.pops, &ui.nodes, &ui.elems, &ui.stack, &ui.draws, &ui.clips, &ui.ends, &ui.floats, &ui.focus_order, &ui.edit_order, &ui.widths, &ui.hits, &ui.queue }) |l| l.deinit(ui.gpa);
    ui.seen.deinit(ui.gpa);
    ui.rects.deinit(ui.gpa);
    ui.arena_state.deinit();
    ui.arena_last.deinit();
    ui.* = undefined;
}

/// Memory that lasts until the next frame begins.
pub fn arena(ui: *Ui) Allocator {
    return ui.arena_state.allocator();
}

// ---------------------------------------------------------------------------------------------
// Events and frames.

/// Queues a platform's events for the frames to come. `frame_ready` is the caller's business
/// and ignored here.
pub fn feed(ui: *Ui, events: []const Event) Allocator.Error!void {
    if (ui.head > 0 and ui.head == ui.queue.items.len) {
        ui.queue.clearRetainingCapacity();
        ui.head = 0;
    }
    try ui.queue.ensureUnusedCapacity(ui.gpa, events.len);
    for (events) |e| {
        std.debug.assert(e.valid());
        if (e.kind == .frame_ready) continue;
        ui.queue.appendAssumeCapacity(e);
    }
}

/// Element `element_id` was built for a box `width` wide: if its box turns out another, the
/// frame is made again.
pub fn builtFor(ui: *Ui, element_id: Id, width: f32) Allocator.Error!void {
    try ui.widths.append(ui.gpa, .{ .id = element_id, .w = width });
}

/// A frame asked for by the program (data changed: a render finished).
pub fn requestFrame(ui: *Ui) void {
    ui.requested = true;
}

/// A frame at `time` on the platform's clock at the latest (a caret's blink, a delay).
pub fn wakeAt(ui: *Ui, time: u64) void {
    ui.wake_at = if (ui.wake_at) |w| @min(w, time) else time;
}

/// Whether a frame should be made now. Pointer motion that changes nothing (no element held,
/// the same one under the pointer) is taken here without one.
pub fn needsFrame(ui: *Ui, now: u64) bool {
    if (ui.requested or ui.settle > 0) return true;
    if (ui.clock_free) if (ui.motion_at) |m| if (now >= m) return true;
    if (ui.wake_at) |w| if (now >= w) return true;
    while (ui.head < ui.queue.items.len) {
        const e = ui.queue.items[ui.head];
        switch (e.kind) {
            .pointer_enter, .pointer_motion => |p| {
                if (ui.active != .none or ui.topmost(toPoint(p.pos), .hit) != ui.hot or ui.flagsOf(ui.hot).track) return true;
                ui.pointer = toPoint(p.pos);
                ui.mods = p.mods;
                ui.head += 1;
            },
            else => return true,
        }
    }
    return false;
}

/// How long the platform may wait for events (`Platform.wait`'s timeout): 0 when a frame is
/// due, null when only an event can bring one.
pub fn timeout(ui: *Ui, now: u64) ?u64 {
    if (ui.needsFrame(now)) return 0;
    const at = @min(ui.wake_at orelse std.math.maxInt(u64), ui.motion_at orelse std.math.maxInt(u64));
    return if (at == std.math.maxInt(u64)) null else at -| now;
}

/// Starts a frame at `now` (the platform's clock), taking the queued events it will answer.
pub fn begin(ui: *Ui, now: u64) Allocator.Error!void {
    std.debug.assert(!ui.building);
    if (ui.animate) {
        // The frame before stays readable: what is closed in this one leaves its picture.
        std.mem.swap(std.heap.ArenaAllocator, &ui.arena_state, &ui.arena_last);
        std.mem.swap(std.ArrayList(Draw), &ui.draws, &ui.draws_last);
        std.mem.swap(std.ArrayList(motion.Kept), &ui.kept, &ui.kept_last);
    } else ui.forgetMotion();
    ui.kept.clearRetainingCapacity();
    // Keeping the arena's memory may need a larger block: out of memory if it cannot.
    if (!ui.arena_state.reset(.retain_capacity)) return error.OutOfMemory;
    ui.building = true;
    ui.frame += 1;
    ui.now = now;
    if (ui.clock_free) {
        ui.clock = now;
        ui.motion_at = null;
        ui.clock_free = false;
        ui.stepped = true;
    } else ui.stepped = false;
    ui.cutting = false;
    ui.unfolding = 0;
    ui.sweepFolded();
    ui.requested = false;
    if (ui.wake_at) |w| if (now >= w) {
        ui.wake_at = null;
    };
    ui.stats = .{};
    ui.input = .{};
    ui.popups = 0;
    ui.nodes.clearRetainingCapacity();
    ui.elems.clearRetainingCapacity();
    ui.stack.clearRetainingCapacity();
    ui.seen.clearRetainingCapacity();
    ui.draws.clearRetainingCapacity();
    ui.focus_order.clearRetainingCapacity();
    ui.edit_order.clearRetainingCapacity();
    ui.widths.clearRetainingCapacity();
    ui.typing_id = .none;
    ui.takeEvents();
    ui.stepCoast();
    // The window: a column filling it.
    try ui.nodes.append(ui.gpa, .{ .direction = .column });
    try ui.elems.append(ui.gpa, .{ .id = .none, .el = .{} });
    try ui.stack.append(ui.gpa, 0);
}

fn takeEvents(ui: *Ui) void {
    const start = ui.pointer;
    while (ui.head < ui.queue.items.len) {
        const e = ui.queue.items[ui.head];
        switch (e.kind) {
            .pointer_enter, .pointer_motion => |p| {
                ui.pointer = toPoint(p.pos);
                ui.mods = p.mods;
            },
            .pointer_leave => ui.pointer = null,
            .pointer_button => |b| {
                if (ui.input.pressed != .none or ui.input.released != .none) break;
                const pos = toPoint(b.pos);
                // A release that ends a drag waits for a frame of its own if the pointer moved
                // in this one: the held element takes the motion as a drag first.
                if (!b.pressed and ui.active != .none) if (start) |a| {
                    const p = ui.pointer orelse pos;
                    if (p.x != a.x or p.y != a.y) break;
                    if (pos.x != a.x or pos.y != a.y) {
                        ui.pointer = pos;
                        break;
                    }
                };
                ui.pointer = pos;
                ui.mods = b.mods;
                ui.stopCoast();
                ui.head += 1;
                if (b.pressed) ui.press(pos, b.button) else ui.release(e.time, pos, b.button);
                if (ui.input.pressed != .none or ui.input.released != .none) break;
                continue;
            },
            .scroll => |s| {
                const ms = s.device_ms orelse @as(u32, @truncate(e.time / std.time.ns_per_ms));
                // The fingers lifted, nothing moved.
                if (s.stop and s.delta.x == 0 and s.delta.y == 0 and s.steps.x == 0 and s.steps.y == 0) {
                    ui.lifted(ms, e.time);
                    ui.head += 1;
                    continue;
                }
                const live = ui.gesture_at != 0 and e.time -| ui.gesture_at <= ui.options.gesture_pause_ns and s.mods.ctrl == ui.gesture_ctrl;
                const target = if (live) ui.gesture else ui.wheelTarget(toPoint(s.pos), s.mods.ctrl);
                ui.gesture = target;
                ui.gesture_at = @max(e.time, 1);
                ui.gesture_ctrl = s.mods.ctrl;
                if (ui.input.scroll_target != .none and target != ui.input.scroll_target) break;
                ui.input.scroll_target = target;
                ui.input.scroll.x += s.delta.x;
                ui.input.scroll.y += s.delta.y;
                ui.input.steps.x += s.steps.x;
                ui.input.steps.y += s.steps.y;
                const way: f32 = if (s.inverted) -1 else 1;
                ui.input.pushed.x += s.delta.x * way;
                ui.input.pushed.y += s.delta.y * way;
                ui.input.pushed_steps.x += s.steps.x * way;
                ui.input.pushed_steps.y += s.steps.y * way;
                ui.input.fingers = s.source == .finger;
                ui.mods = s.mods;
                ui.coast = null;
                if (s.source == .finger) ui.track.add(ms, toPoint(s.delta)) else ui.track.len = 0;
                if (s.stop) ui.lifted(ms, e.time);
            },
            .hold => ui.stopCoast(),
            .zoom => |z| {
                ui.stopCoast();
                if (ui.input.zoom) |*have| {
                    have.factor *= z.factor;
                    have.pos = z.pos;
                } else ui.input.zoom = z;
            },
            .key => |k| {
                if (ui.input.key != null or ui.input.text != null) break;
                ui.stopCoast();
                ui.input.key = k;
                ui.mods = k.mods;
                ui.head += 1;
                break;
            },
            .text => |t| {
                if (ui.input.key != null or ui.input.text != null) break;
                ui.input.text = t;
                ui.head += 1;
                break;
            },
            .focus => |f| {
                ui.window_focused = f;
                ui.stopCoast();
                if (!f) ui.mods = .{};
                ui.head += 1;
                break;
            },
            .resize, .scale => |g| ui.geometry = g,
            .window_state => |st| ui.window_state = st,
            .close => {
                ui.close_requested = true;
                ui.head += 1;
                break;
            },
            .frame_ready => {},
        }
        ui.head += 1;
    }
    if (ui.active != .none and ui.input.pressed == .none) if (start) |a| if (ui.pointer) |b| {
        ui.input.drag = .{ .x = b.x - a.x, .y = b.y - a.y };
    };
    ui.hot = if (ui.pointer) |p| ui.topmost(p, .hit) else .none;
}

/// The fingers left the touchpad: a view they were scrolling goes on, unless nothing may move.
fn lifted(ui: *Ui, device_ms: u32, time: u64) void {
    defer ui.track.len = 0;
    if (!ui.animate or ui.gesture == .none or ui.gesture_ctrl) return;
    const flags = ui.flagsOf(ui.gesture);
    if (!flags.scrollable or flags.wheel) return;
    const speed = ui.track.speed(device_ms) orelse return;
    ui.coast = .{ .speed = speed, .since = time };
}

fn stopCoast(ui: *Ui) void {
    ui.coast = null;
    ui.track.len = 0;
}

/// `element_id` cannot go further: it no longer scrolls by itself.
pub fn endCoast(ui: *Ui, element_id: Id) void {
    if (ui.gesture == element_id) ui.coast = null;
}

/// This frame's part of the scrolling that goes on by itself: one step a turn of the window.
fn stepCoast(ui: *Ui) void {
    const c = if (ui.coast) |*c| c else return;
    if (!ui.animate or !ui.flagsOf(ui.gesture).scrollable) {
        ui.coast = null;
        return;
    }
    if (ui.stepped and (ui.input.scroll_target == .none or ui.input.scroll_target == ui.gesture)) {
        const d = c.step(ui.clock);
        ui.input.scroll_target = ui.gesture;
        ui.input.scroll.x += d.x;
        ui.input.scroll.y += d.y;
        ui.input.fingers = true;
        if (c.still(ui.clock)) {
            ui.coast = null;
            return;
        }
    }
    ui.keepMoving();
}

fn press(ui: *Ui, pos: Point, button: platform.event.Button) void {
    if (ui.active != .none) return;
    const target = ui.topmost(pos, .hit);
    ui.press_pos = pos;
    if (target == .none) {
        ui.focus = .none;
        return;
    }
    ui.active = target;
    ui.active_button = button;
    ui.input.pressed = target;
    ui.focus = if (ui.flagsOf(target).focusable) target else .none;
    ui.focus_visible = false;
}

fn release(ui: *Ui, time: u64, pos: Point, button: platform.event.Button) void {
    if (ui.active == .none or button != ui.active_button) return;
    const held = ui.active;
    ui.active = .none;
    ui.input.released = held;
    if (ui.topmost(pos, .hit) != held) return;
    var count: u8 = 1;
    if (ui.last_click) |c| {
        const near = @abs(c.pos.x - pos.x) <= ui.options.double_click_distance and @abs(c.pos.y - pos.y) <= ui.options.double_click_distance;
        if (c.id == held and near and time -| c.time <= ui.options.double_click_ns) count = c.count +| 1;
    }
    ui.input.clicks = count;
    ui.last_click = .{ .id = held, .time = time, .pos = pos, .count = count };
}

const HitKind = enum { hit, scrollable };

/// The topmost element of the last frame under `p` that takes `kind`.
fn topmost(ui: *const Ui, p: Point, kind: HitKind) Id {
    var i = ui.hits.items.len;
    while (i > 0) {
        i -= 1;
        const h = ui.hits.items[i];
        const takes = switch (kind) {
            .hit => h.flags.hit,
            .scrollable => h.flags.scrollable,
        };
        if (takes and h.rect.contains(p)) return h.id;
    }
    return .none;
}

/// The pointer is over `element_id`'s box, on it or on a control within it, and no menu or
/// sheet lies between.
pub fn pointerOver(ui: *const Ui, element_id: Id) bool {
    const p = ui.pointer orelse return false;
    var i = ui.hits.items.len;
    while (i > 0) {
        i -= 1;
        const h = ui.hits.items[i];
        if (h.id == element_id) return h.rect.contains(p);
        if (h.flags.cover and h.rect.contains(p)) return false;
    }
    return false;
}

/// What takes scrolling at `p`: the topmost `wheel` element there with `p` in its zone (any,
/// with `ctrl`), else the topmost `scrollable`.
fn wheelTarget(ui: *const Ui, p: Point, ctrl: bool) Id {
    var i = ui.hits.items.len;
    while (i > 0) {
        i -= 1;
        const h = ui.hits.items[i];
        if (!h.rect.contains(p)) continue;
        if (h.flags.wheel and (ctrl or inZone(h, p))) return h.id;
        if (h.flags.scrollable) return h.id;
    }
    return .none;
}

fn inZone(h: Hit, p: Point) bool {
    const z = h.zone orelse return false;
    return p.x >= z[0] and p.x <= z[1];
}

/// `element_id` takes the scrolling gesture going on (begun over it, not paused since).
pub fn wheelCaught(ui: *const Ui, element_id: Id) bool {
    return element_id != .none and ui.gesture == element_id and ui.gesture_at != 0 and ui.now -| ui.gesture_at <= ui.options.gesture_pause_ns;
}

/// When the scrolling gesture going on ends, if nothing scrolls before.
pub fn gestureEnds(ui: *const Ui) u64 {
    return ui.gesture_at + ui.options.gesture_pause_ns + 1;
}

fn flagsOf(ui: *const Ui, which: Id) @FieldType(Hit, "flags") {
    for (ui.hits.items) |h| if (h.id == which) return h.flags;
    return .{ .hit = false, .focusable = false, .scrollable = false, .track = false, .wheel = false, .cover = false };
}

fn cursorOf(ui: *const Ui, which: Id) ?Cursor {
    for (ui.hits.items) |h| if (h.id == which) return h.cursor;
    return null;
}

fn toPoint(p: platform.Point) Point {
    return .{ .x = p.x, .y = p.y };
}

/// Lays the frame out and leaves its draw packet (`draws`) until the next `begin`.
pub fn end(ui: *Ui) Error!Outcome {
    std.debug.assert(ui.building);
    std.debug.assert(ui.stack.items.len == 1);
    ui.building = false;
    const nodes = ui.nodes.items;
    nodes[0].end = @intCast(nodes.len);
    const logical = ui.geometry.logical();
    layout.solve(nodes, .{ logical.w, logical.h });
    try ui.paint();
    if (ui.animate) try ui.movePops();
    for (ui.widths.items) |b| if (ui.rects.get(b.id)) |r| if (r.w != b.w) {
        ui.requested = true;
    };
    ui.stats.elements = @intCast(nodes.len - 1);
    ui.stats.draws = @intCast(ui.draws.items.len);

    // The keys no one took that move the focus: Tab while typing (to the next field typed
    // in), ↑ ↓ (through the controls), Esc (lets it go). A popup open keeps them.
    ui.tabbed = .none;
    if (ui.input.key) |k| if (!ui.input.key_used and k.action != .release and !k.mods.ctrl and !k.mods.alt) {
        const typing_now = ui.typing_id != .none and ui.typing_id == ui.focus;
        switch (k.key) {
            .tab => if (typing_now) {
                ui.input.key_used = true;
                ui.moveFocus(ui.edit_order.items, k.mods.shift);
                ui.tabbed = ui.focus;
            },
            .up, .down => if (ui.popups == 0 and !k.mods.shift) {
                ui.input.key_used = true;
                ui.moveFocus(ui.focus_order.items, k.key == .up);
            },
            .escape => if (ui.focus != .none and ui.popups == 0) {
                ui.input.key_used = true;
                ui.focus = .none;
                ui.focus_visible = false;
                ui.requested = true;
            },
            else => {},
        }
    };
    ui.typing_last = ui.typing_id;
    // What left the frame lets go.
    if (ui.focus != .none and !ui.seen.contains(ui.focus)) ui.focus = .none;
    if (ui.active != .none and !ui.seen.contains(ui.active)) ui.active = .none;

    // The new boxes: did they move what is under the pointer?
    const hot = if (ui.pointer) |p| ui.topmost(p, .hit) else .none;
    if (hot != ui.hot) {
        if (ui.settle < max_settle) {
            ui.settle += 1;
            ui.stats.settled = ui.settle;
        } else ui.settle = 0;
    } else ui.settle = 0;

    try ui.collectStates();

    const g = ui.geometry.physical;
    const digest = draw.hash(ui.draws.items, g.w, g.h);
    const changed = ui.last_hash == null or ui.last_hash.? != digest;
    ui.last_hash = digest;
    const holder = if (ui.active != .none) ui.active else hot;
    return .{
        .changed = changed,
        .again = ui.needsFrame(ui.now),
        .cursor = ui.cursorOf(holder) orelse .default,
    };
}

fn moveFocus(ui: *Ui, order: []const Id, back: bool) void {
    if (order.len == 0) return;
    var at: ?usize = null;
    for (order, 0..) |f, i| if (f == ui.focus) {
        at = i;
    };
    const next = if (at) |i|
        (if (back) (i + order.len - 1) % order.len else (i + 1) % order.len)
    else if (back) order.len - 1 else 0;
    ui.focus = order[next];
    ui.focus_visible = true;
    ui.requested = true;
}

/// Keeps the state the frame used, frees the rest.
fn collectStates(ui: *Ui) Allocator.Error!void {
    var gone: std.ArrayList(Id) = .empty;
    var it = ui.states.iterator();
    while (it.next()) |e| if (e.value_ptr.frame != ui.frame) try gone.append(ui.arena(), e.key_ptr.*);
    for (gone.items) |g| {
        const s = ui.states.fetchRemove(g).?;
        ui.gpa.free(s.value.bytes);
    }
}

// ---------------------------------------------------------------------------------------------
// Building.

/// An id for an element in the one open now, from where the call is written.
pub fn id(ui: *const Ui, src: std.builtin.SourceLocation) Id {
    return ui.idIndex(src, 0);
}

/// An id for the `index`th element made by the same call (in a loop).
pub fn idIndex(ui: *const Ui, src: std.builtin.SourceLocation, index: u64) Id {
    return Id.from(ui.elems.items[ui.stack.items[ui.stack.items.len - 1]].id, src, index);
}

/// Opens an element in the current one; elements opened before `close` go inside it.
/// `.none` for an element nothing asks about (it cannot be hit or focused).
pub fn open(ui: *Ui, element_id: Id, el: Element) Allocator.Error!void {
    std.debug.assert(ui.building);
    const index: u32 = @intCast(ui.nodes.items.len);
    var eid = element_id;
    if (eid != .none) {
        var n: u32 = 0;
        while (ui.seen.contains(eid)) : (n += 1) eid = element_id.again(n);
        if (n > 0) ui.stats.duplicate_ids += 1;
    }
    try ui.nodes.ensureUnusedCapacity(ui.gpa, 1);
    try ui.elems.ensureUnusedCapacity(ui.gpa, 1);
    try ui.stack.ensureUnusedCapacity(ui.gpa, 1);
    // Every allocation before any change: a failure leaves the tree as it was.
    if (el.focusable and eid != .none) try ui.focus_order.ensureUnusedCapacity(ui.gpa, 1);
    if (el.editable and eid != .none) try ui.edit_order.ensureUnusedCapacity(ui.gpa, 1);
    if (eid != .none) try ui.seen.put(ui.gpa, eid, index);
    if (el.focusable and eid != .none) ui.focus_order.appendAssumeCapacity(eid);
    if (el.editable and eid != .none) ui.edit_order.appendAssumeCapacity(eid);
    if (el.typing and eid != .none) ui.typing_id = eid;

    const parent = ui.stack.items[ui.stack.items.len - 1];
    var node: layout.Node = .{
        .parent = parent,
        .size = .{ el.width, el.height },
        .direction = el.direction,
        .reversed = el.reversed,
        .padding = el.padding,
        .gap = el.gap,
        .alignment = .{ el.align_x, el.align_y },
        .offset = el.scroll,
        .float = el.float,
    };
    node.sanitize();
    if (el.float == null) {
        const p = &ui.nodes.items[parent];
        if (p.last == layout.none) p.first = index else ui.nodes.items[p.last].next = index;
        p.last = index;
    }
    ui.nodes.appendAssumeCapacity(node);
    ui.elems.appendAssumeCapacity(.{ .id = eid, .el = el });
    ui.stack.appendAssumeCapacity(index);
}

pub fn close(ui: *Ui) void {
    std.debug.assert(ui.stack.items.len > 1);
    const index = ui.stack.pop().?;
    ui.nodes.items[index].end = @intCast(ui.nodes.items.len);
}

/// An element with nothing inside.
pub fn leaf(ui: *Ui, element_id: Id, el: Element) Allocator.Error!void {
    try ui.open(element_id, el);
    ui.close();
}

/// A line of text, as wide and tall as it is (put it in a box for other sizes).
pub fn text(ui: *Ui, element_id: Id, label: Label, style: TextStyle) Error!void {
    try ui.textIn(element_id, label, style, .{});
}

/// A line of text in an element of its own: `el`'s sizes fit the text unless set.
pub fn textIn(ui: *Ui, element_id: Id, label: Label, style: TextStyle, el: Element) Error!void {
    const s = try ui.resolve(label);
    try ui.open(element_id, el);
    defer ui.close();
    const index = ui.stack.items[ui.stack.items.len - 1];
    const size = ui.measure(s, style);
    ui.nodes.items[index].content = .{ size.x, size.y };
    ui.nodes.items[index].sanitize();
    ui.elems.items[index].text = .{ .s = s, .style = style };
}

/// A label's text, lasting until the next frame begins.
pub fn resolve(ui: *Ui, label: Label) Allocator.Error![]const u8 {
    return switch (label) {
        .str => |v| strings.get(ui.options.language, v),
        .formatted, .data => |v| try ui.arena().dupe(u8, v),
    };
}

/// A word through the lookup.
pub fn say(ui: *const Ui, s: Str) []const u8 {
    return strings.get(ui.options.language, s);
}

/// A template through the lookup with its places filled (already formatted text).
pub fn format(ui: *Ui, s: Str, args: []const []const u8) Error!Label {
    return .{ .formatted = try strings.format(ui.arena(), ui.options.language, s, args) };
}

/// `std.fmt` into the frame's arena: data for a label (a number, a name).
pub fn print(ui: *Ui, comptime fmt: []const u8, args: anytype) Allocator.Error![]const u8 {
    return std.fmt.allocPrint(ui.arena(), fmt, args);
}

/// `print` for numbers shown to the user: the decimal point written as the language writes it.
/// Only for text whose every '.' is a decimal point.
pub fn number(ui: *Ui, comptime fmt: []const u8, args: anytype) Allocator.Error![]const u8 {
    const out = try std.fmt.allocPrint(ui.arena(), fmt, args);
    localDecimal(out, ui.options.language);
    return out;
}

/// The decimal points of `digits` (a number as `std.fmt` writes it) as `language` writes them.
pub fn localDecimal(digits: []u8, language: strings.Language) void {
    const d = language.decimal();
    if (d != '.') std.mem.replaceScalar(u8, digits, '.', d);
}

/// The logical size of a line of `s` in `style`: the pen's advance, and ascent plus descent.
pub fn measure(ui: *const Ui, s: []const u8, style: TextStyle) Point {
    const f = ui.fonts.get(style.weight);
    const scale = ui.geometry.scale.factor();
    const px = layout.clean(style.size);
    const m = f.lineMetrics().scaled(f.scaleFor(px));
    return .{ .x = font.layout.width(f, px * scale, s) / scale, .y = m.ascent + m.descent };
}

/// A drawing for `Element.paint`: `value` copied into the frame's arena.
pub fn paintWith(ui: *Ui, comptime T: type, value: T, comptime func: fn (*const T, *Painter, Rect) Allocator.Error!void) Allocator.Error!Paint {
    const copy = try ui.arena().create(T);
    copy.* = value;
    const Thunk = struct {
        fn call(ctx: ?*const anyopaque, p: *Painter, area: Rect) Allocator.Error!void {
            return func(@ptrCast(@alignCast(ctx.?)), p, area);
        }
    };
    return .{ .ctx = copy, .func = Thunk.call };
}

// ---------------------------------------------------------------------------------------------
// Answers.

/// What the user did to the element `element_id`, from the last frame's boxes and this
/// frame's events.
pub fn interaction(ui: *const Ui, element_id: Id) Interaction {
    if (element_id == .none) return .{};
    const in = &ui.input;
    const is_active = ui.active == element_id;
    const released = in.released == element_id;
    return .{
        .hovered = ui.hot == element_id and (ui.active == .none or is_active),
        .pressed = in.pressed == element_id,
        .held = is_active,
        .released = released,
        .clicks = if (released) in.clicks else 0,
        .button = ui.active_button,
        .focused = ui.focus == element_id,
        .focus_visible = ui.focus == element_id and ui.focus_visible,
        .tabbed = ui.tabbed == element_id and ui.focus == element_id,
        .drag = if (is_active) in.drag else .{},
        .press = ui.press_pos,
        .scroll = if (in.scroll_target == element_id) in.scroll else .{},
        .steps = if (in.scroll_target == element_id) in.steps else .{},
        .pushed = if (in.scroll_target == element_id) in.pushed else .{},
        .pushed_steps = if (in.scroll_target == element_id) in.pushed_steps else .{},
        .fingers = in.scroll_target == element_id and in.fingers,
        .mods = ui.mods,
        .rect = ui.rects.get(element_id),
    };
}

/// Gives `element_id` the keyboard focus (shown, as if moved by the keys).
pub fn setFocus(ui: *Ui, element_id: Id) void {
    ui.focus = element_id;
    ui.focus_visible = element_id != .none;
    ui.requested = true;
}

/// This frame's key, if `element_id` has the focus and no one took it yet. It stays there
/// (for the focus keys, for shortcuts) unless the widget uses it: `consumeKey`.
pub fn keyFor(ui: *const Ui, element_id: Id) ?platform.event.KeyEvent {
    if (element_id == .none or ui.focus != element_id or ui.input.key_used) return null;
    return ui.input.key;
}

/// The key of this frame is used: no one else gets it.
pub fn consumeKey(ui: *Ui) void {
    ui.input.key_used = true;
}

/// This frame's key if no one took it yet, left there (shortcuts: ask after the widgets and
/// `consumeKey` what they use; ↑ ↓ left unused move the focus).
pub fn peekKey(ui: *const Ui) ?platform.event.KeyEvent {
    if (ui.input.key_used) return null;
    return ui.input.key;
}

/// This frame's key if no one took it yet, used.
pub fn takeKey(ui: *Ui) ?platform.event.KeyEvent {
    if (ui.input.key_used) return null;
    const k = ui.input.key orelse return null;
    ui.input.key_used = true;
    return k;
}

/// This frame's typed text, if `element_id` has the focus and no one took it yet.
pub fn textFor(ui: *Ui, element_id: Id) ?[]const u8 {
    if (element_id == .none or ui.focus != element_id or ui.input.text_used) return null;
    // Through a pointer to the field: a copy's bytes would be gone on return.
    const t = if (ui.input.text) |*t| t else return null;
    ui.input.text_used = true;
    return t.slice();
}

/// This frame's typed text if no one took it yet, left there (shortcuts typed as a
/// character: `?`); `consumeText` uses it.
pub fn peekText(ui: *const Ui) ?[]const u8 {
    if (ui.input.text_used) return null;
    const t = if (ui.input.text) |*t| t else return null;
    return t.slice();
}

pub fn consumeText(ui: *Ui) void {
    ui.input.text_used = true;
}

/// `k` pressed, as if by hand with nothing in focus: a command chosen by its name does what
/// its key does. False when this frame has a key or text of its own: ask again in the next.
pub fn pressKey(ui: *Ui, k: platform.event.KeyEvent) bool {
    if (ui.input.key != null or ui.input.text != null) return false;
    ui.input.key = k;
    ui.input.key_used = false;
    ui.focus = .none;
    ui.focus_visible = false;
    return true;
}

/// Something is being typed in (a number field with the focus): the shortcuts wait. True
/// from the frame that started typing; asked before the field is written, the last frame's.
pub fn typing(ui: *const Ui) bool {
    if (ui.focus == .none) return false;
    return ui.typing_id == ui.focus or ui.typing_last == ui.focus;
}

/// A pinch in this frame (the canvas's business).
pub fn zoom(ui: *const Ui) ?platform.event.Zoom {
    return ui.input.zoom;
}

/// The pointer, in logical pixels, if it is in the window.
pub fn pointerPos(ui: *const Ui) ?Point {
    return ui.pointer;
}

/// The window was asked to close (once; the program decides).
pub fn takeClose(ui: *Ui) bool {
    defer ui.close_requested = false;
    return ui.close_requested;
}

/// `element_id`'s own state of type `T` (plain data, owning no memory), made from `initial`
/// the first frame it is asked for. It lasts while frames keep asking; a frame that does
/// not frees it.
pub fn state(ui: *Ui, comptime T: type, element_id: Id, initial: T) Allocator.Error!*T {
    comptime std.debug.assert(@alignOf(T) <= 16);
    std.debug.assert(element_id != .none);
    const type_hash = comptime std.hash.Wyhash.hash(@sizeOf(T), @typeName(T));
    // Found first: `getOrPut` would hide a failed growth when the key is there.
    if (ui.states.getPtr(element_id)) |have| if (have.type_hash == type_hash) {
        have.frame = ui.frame;
        return @ptrCast(@alignCast(have.bytes.ptr));
    };
    const gop = try ui.states.getOrPut(ui.gpa, element_id);
    var fresh = !gop.found_existing;
    if (!fresh and gop.value_ptr.type_hash != type_hash) {
        ui.stats.state_mismatches += 1;
        ui.gpa.free(gop.value_ptr.bytes);
        fresh = true;
    }
    if (fresh) {
        const bytes = ui.gpa.alignedAlloc(u8, .@"16", @sizeOf(T)) catch |err| {
            ui.states.removeByPtr(gop.key_ptr);
            return err;
        };
        gop.value_ptr.* = .{ .type_hash = type_hash, .frame = ui.frame, .bytes = bytes };
        @as(*T, @ptrCast(@alignCast(bytes.ptr))).* = initial;
    }
    gop.value_ptr.frame = ui.frame;
    return @ptrCast(@alignCast(gop.value_ptr.bytes.ptr));
}

// ---------------------------------------------------------------------------------------------
// Motion.

/// A new turn of the window's loop (its events just read): motion may take a step in its first
/// frame. The turn's other frames settle at the same moment, so one step is built and shown at
/// a time however long a frame takes.
pub fn turn(ui: *Ui) void {
    ui.clock_free = true;
}

/// Nothing begins to move in this frame: what it shows is another thing (another photo), not
/// the same one changed.
pub fn cut(ui: *Ui) void {
    ui.cutting = true;
}

/// Motion goes on: a frame when its next step is due.
pub fn keepMoving(ui: *Ui) void {
    ui.motion_at = ui.clock + motion.step_ns;
}

/// The share of the way left that `g` covers in this frame (1: all of it, there).
pub fn glide(ui: *Ui, g: *motion.Glide) f32 {
    if (!ui.animate or ui.cutting) return 1;
    const share = g.step(ui.clock);
    if (share < 1) ui.keepMoving();
    return share;
}

/// A part that unfolds and folds along `along`: call it every frame where the part goes. True
/// while `open_now`: the caller writes one element with id `part_id` and `.motion = .fold`,
/// then `endFold`. While it folds, its last picture shrinks there. A part first asked for
/// stands as it is asked.
pub fn beginFold(ui: *Ui, part_id: Id, open_now: bool, along: Direction) Allocator.Error!bool {
    const to: f32 = if (open_now) 1 else 0;
    const slide = try ui.state(motion.Slide, Id.from(part_id, @src(), 0), .rest(to));
    if (!ui.animate or ui.cutting) {
        slide.* = .rest(to);
    } else if (slide.to != to) {
        slide.aim(to, ui.clock);
        ui.dropFolded(part_id);
        if (!open_now) {
            if (ui.lastPicture(part_id)) |k| {
                try ui.folded.ensureUnusedCapacity(ui.gpa, 1);
                ui.folded.appendAssumeCapacity(.{ .id = part_id, .frame = ui.frame, .ghost = try .of(ui.gpa, ui.draws_last.items[k.start..k.end], k.rect) });
            } else slide.* = .rest(0);
        }
    }
    const moving = slide.moving(ui.clock);
    if (moving) ui.keepMoving();
    // A step taken, the last too: what measures the part (a list) follows in the next frame.
    if (slide.from != slide.to and ui.stepped) ui.requested = true;
    if (!moving) slide.* = .rest(to);
    const share = slide.at(ui.clock);
    const across = along == .row;
    if (!open_now) {
        if (moving) for (ui.folded.items) |*f| if (f.id == part_id) {
            f.frame = ui.frame;
            const size = Size.px(@round((if (across) f.ghost.rect.w else f.ghost.rect.h) * share));
            try ui.leaf(.none, .{
                .width = if (across) size else .fill,
                .height = if (across) .fill else size,
                .clip = true,
                .paint = try ui.paintWith(motion.Ghost, f.ghost, paintGhost),
            });
            break;
        };
        return false;
    }
    var size: Size = .fit_content;
    if (moving) {
        ui.unfolding += 1;
        // Its size is the last frame's: none before it was laid out once.
        const whole = if (ui.rects.get(part_id)) |r| (if (across) r.w else r.h) else blk: {
            ui.requested = true;
            break :blk 0;
        };
        size = .px(@round(whole * share));
    }
    try ui.open(Id.from(part_id, @src(), 0), .{
        .width = if (across) size else .fill,
        .height = if (across) .fill else size,
        .direction = if (across) .row else .column,
        .clip = moving,
    });
    return true;
}

pub fn endFold(ui: *Ui) void {
    // The wrapper is cut only while it moves.
    if (ui.elems.items[ui.stack.items[ui.stack.items.len - 1]].el.clip) ui.unfolding -= 1;
    ui.close();
}

fn paintGhost(g: *const motion.Ghost, p: *Painter, area: Rect) Allocator.Error!void {
    const s = p.ui.geometry.scale.factor();
    try p.ui.addGhost(g, @intFromFloat(@round(area.x * s) - @round(g.rect.x * s)), @intFromFloat(@round(area.y * s) - @round(g.rect.y * s)), 1);
}

fn addGhost(ui: *Ui, g: *const motion.Ghost, dx: i32, dy: i32, alpha: f32) Allocator.Error!void {
    const start = ui.draws.items.len;
    try ui.draws.appendSlice(ui.gpa, g.draws);
    try motion.change(ui.arena(), ui.draws.items[start..], dx, dy, alpha);
}

/// Where `which` lies in the last frame's packet.
fn lastPicture(ui: *const Ui, which: Id) ?motion.Kept {
    for (ui.kept_last.items) |k| if (k.id == which) return k;
    return null;
}

/// What pops up comes in and what was there in the last frame and is no more goes out, over
/// everything: the packet of the frame just painted changed so.
fn movePops(ui: *Ui) Allocator.Error!void {
    for (ui.kept.items) |k| {
        if (k.kind == .fold) continue;
        const pop = for (ui.pops.items) |*p| {
            if (p.id == k.id) break p;
        } else blk: {
            try ui.pops.append(ui.gpa, .{ .id = k.id, .kind = k.kind, .slide = .{ .from = 0, .to = 0, .length = motion.pop_ns } });
            break :blk &ui.pops.items[ui.pops.items.len - 1];
        };
        if (pop.ghost) |*g| {
            g.deinit();
            pop.ghost = null;
        }
        pop.kind = k.kind;
        pop.frame = ui.frame;
        if (ui.cutting) pop.slide = .{ .from = 1, .to = 1, .length = motion.pop_ns } else pop.slide.aim(1, ui.clock);
        if (!pop.slide.moving(ui.clock)) continue;
        ui.keepMoving();
        const share = pop.slide.at(ui.clock);
        try motion.change(ui.arena(), ui.draws.items[k.start..k.end], 0, ui.rise(pop.kind, share), share);
    }
    var i: usize = 0;
    while (i < ui.pops.items.len) {
        const pop = &ui.pops.items[i];
        if (pop.frame == ui.frame) {
            i += 1;
            continue;
        }
        // Still there but moving another way now: no picture of it.
        const gone = !ui.cutting and !ui.seen.contains(pop.id);
        if (pop.ghost == null and gone) if (ui.lastPicture(pop.id)) |k| {
            pop.ghost = try .of(ui.gpa, ui.draws_last.items[k.start..k.end], k.rect);
            // Its picture is as faint as it was: from there to nothing.
            pop.slide = .{ .from = 1, .to = 0, .since = ui.clock, .length = motion.pop_ns };
        };
        if (pop.ghost == null or !gone or !pop.slide.moving(ui.clock)) {
            if (pop.ghost) |*g| g.deinit();
            _ = ui.pops.orderedRemove(i);
            continue;
        }
        ui.keepMoving();
        const share = pop.slide.at(ui.clock);
        try ui.addGhost(&pop.ghost.?, 0, ui.rise(pop.kind, share), share);
        i += 1;
    }
}

/// How far from its place (physical pixels) what pops up is, `share` of the way in.
fn rise(ui: *const Ui, kind: motion.Kind, share: f32) i32 {
    if (kind != .pop) return 0;
    return @intFromFloat(@round(-(1 - share) * motion.pop_rise * ui.geometry.scale.factor()));
}

/// The picture of `which` no longer drawn; freed by `sweepFolded` once the last frame's packet,
/// which may hold it, is gone too.
fn dropFolded(ui: *Ui, which: Id) void {
    for (ui.folded.items) |*f| if (f.id == which) {
        f.id = .none;
    };
}

/// The pictures the last frame did not draw let go of.
fn sweepFolded(ui: *Ui) void {
    var i: usize = 0;
    while (i < ui.folded.items.len) {
        const f = &ui.folded.items[i];
        if (f.frame + 1 >= ui.frame) {
            i += 1;
            continue;
        }
        f.ghost.deinit();
        _ = ui.folded.swapRemove(i);
    }
}

/// Every picture kept for a motion let go of.
fn forgetMotion(ui: *Ui) void {
    for (ui.folded.items) |*f| f.ghost.deinit();
    ui.folded.clearRetainingCapacity();
    for (ui.pops.items) |*p| if (p.ghost) |*g| g.deinit();
    ui.pops.clearRetainingCapacity();
    ui.kept_last.clearRetainingCapacity();
    ui.motion_at = null;
}

// ---------------------------------------------------------------------------------------------
// Painting.

/// Drawing in an element's box (logical pixels), turned into the packet's physical pixels.
pub const Painter = struct {
    ui: *Ui,

    pub fn rect(p: *Painter, r: Rect, color: u32, radius: f32, border: f32) Allocator.Error!void {
        const s = p.ui.geometry.scale.factor();
        if (color >> 24 == 0) return;
        try p.ui.draws.append(p.ui.gpa, .{ .rect = .{ .area = snap(r, s), .color = color, .radius = radius * s, .border = border * s } });
    }

    pub fn line(p: *Painter, a: Point, b: Point, width: f32, color: u32) Allocator.Error!void {
        const s = p.ui.geometry.scale.factor();
        try p.ui.draws.append(p.ui.gpa, .{ .line = .{ .ax = a.x * s, .ay = a.y * s, .bx = b.x * s, .by = b.y * s, .width = width * s, .color = color } });
    }

    /// A line of text with its pen at `x` on the baseline `y`.
    pub fn text(p: *Painter, x: f32, y: f32, s: []const u8, style: TextStyle) Allocator.Error!void {
        const f = p.ui.geometry.scale.factor();
        try p.ui.draws.append(p.ui.gpa, .{ .text = .{ .weight = style.weight, .px = layout.clean(style.size) * f, .x = x * f, .y = y * f, .s = s, .color = style.color } });
    }

    /// `shape` (`units` units a side, as the logo) filling the square of side `side` whose
    /// top-left corner is (`x`, `y`).
    pub fn shape(p: *Painter, sh: *const font.Font.Shape, x: f32, y: f32, side: f32, color: u32) Allocator.Error!void {
        const f = p.ui.geometry.scale.factor();
        const px = @round(layout.clean(side) * f);
        try p.ui.draws.append(p.ui.gpa, .{ .shape = .{ .shape = sh, .px = px, .x = @round(x * f), .y = @round(y * f) + px, .color = color } });
    }

    /// A part of one of the renderer's photos into a box of physical pixels (a photo is drawn
    /// pixel for pixel, not at the interface's scale).
    pub fn photo(p: *Painter, v: draw.Photo) Allocator.Error!void {
        try p.ui.draws.append(p.ui.gpa, .{ .photo = v });
    }

    /// `width` × `height` pixels (`0xAARRGGBB`, straight alpha) stretched over `r`, nearest
    /// pixel; copied into the frame.
    pub fn image(p: *Painter, r: Rect, width: u32, height: u32, pixels: []const u32) Allocator.Error!void {
        std.debug.assert(pixels.len == @as(usize, width) * height);
        if (width == 0 or height == 0) return;
        const copy = try p.ui.arena().dupe(u32, pixels);
        try p.ui.draws.append(p.ui.gpa, .{ .image = .{ .box = box(r, p.ui.geometry.scale.factor()), .width = width, .height = height, .pixels = copy } });
    }

    /// Cuts what is drawn until `popClip` to `r` (within the clips around it).
    pub fn pushClip(p: *Painter, r: Rect) Allocator.Error!void {
        try p.ui.draws.append(p.ui.gpa, .{ .push_clip = box(r, p.ui.geometry.scale.factor()) });
    }

    pub fn popClip(p: *Painter) Allocator.Error!void {
        try p.ui.draws.append(p.ui.gpa, .pop_clip);
    }

    /// The logical size of a line of `s` in `style`.
    pub fn measure(p: *const Painter, s: []const u8, style: TextStyle) Point {
        return p.ui.measure(s, style);
    }

    /// The baseline of a line of `style` whose top is at `top`.
    pub fn baseline(p: *const Painter, top: f32, style: TextStyle) f32 {
        const f = p.ui.fonts.get(style.weight);
        return top + f.lineMetrics().scaled(f.scaleFor(layout.clean(style.size))).ascent;
    }
};

/// Edges on whole physical pixels, so boxes stay sharp at any scale.
fn snap(r: Rect, s: f32) draw.Area {
    return .{ .x0 = @round(r.x * s), .y0 = @round(r.y * s), .x1 = @round((r.x + r.w) * s), .y1 = @round((r.y + r.h) * s) };
}

fn box(r: Rect, s: f32) draw.Box {
    const a = snap(r, s);
    const lim = 1 << 20;
    return .{
        .x0 = @intFromFloat(std.math.clamp(a.x0, -lim, lim)),
        .y0 = @intFromFloat(std.math.clamp(a.y0, -lim, lim)),
        .x1 = @intFromFloat(std.math.clamp(a.x1, -lim, lim)),
        .y1 = @intFromFloat(std.math.clamp(a.y1, -lim, lim)),
    };
}

/// Walks the laid-out elements in order: their fills, borders, text and own drawing, clips
/// around their children; and keeps their boxes for the next frame's pointer. Floating
/// elements wait for the tree they are in, then come in the order they were met, those kept
/// `within` it first.
fn paint(ui: *Ui) Error!void {
    ui.hits.clearRetainingCapacity();
    ui.rects.clearRetainingCapacity();
    ui.floats.clearRetainingCapacity();
    try ui.paintTree(.{ .node = 0 });
    var k: usize = 0;
    while (k < ui.floats.items.len) : (k += 1) try ui.paintTree(ui.floats.items[k]);
}

/// Paints the subtree of node `f.node`, leaving out the floating ones within it.
fn paintTree(ui: *Ui, f: Floating) Error!void {
    const root = f.node;
    const s = ui.geometry.scale.factor();
    const nodes = ui.nodes.items;
    ui.clips.clearRetainingCapacity();
    ui.ends.clearRetainingCapacity();
    try ui.clips.append(ui.gpa, f.clip orelse nodes[0].rect);
    if (f.clip) |c| {
        if (c.isEmpty()) return;
        try ui.draws.append(ui.gpa, .{ .push_clip = box(c, s) });
    }
    var kept_within = ui.floats.items.len;
    var painter: Painter = .{ .ui = ui };
    var i = root;
    const stop = nodes[root].end;
    while (i < stop) : (i += 1) {
        while (ui.ends.items.len > 0 and ui.ends.items[ui.ends.items.len - 1].node <= i) try ui.finish(ui.ends.pop().?);
        const n = &nodes[i];
        if (i != root and n.float != null) {
            if (n.float.?.within) {
                try ui.floats.insert(ui.gpa, kept_within, .{ .node = i, .clip = ui.clips.items[ui.clips.items.len - 1] });
                kept_within += 1;
            } else try ui.floats.append(ui.gpa, .{ .node = i });
            i = n.end - 1;
            continue;
        }
        const e = &ui.elems.items[i];
        const r = n.rect;
        const clip = ui.clips.items[ui.clips.items.len - 1];
        if (e.id != .none) {
            try ui.rects.put(ui.gpa, e.id, r);
            const el = &e.el;
            if (el.hit or el.focusable or el.scrollable) try ui.hits.append(ui.gpa, .{
                .id = e.id,
                .rect = r.intersect(clip),
                .flags = .{ .hit = el.hit or el.focusable, .focusable = el.focusable, .scrollable = el.scrollable, .track = el.track, .wheel = el.wheel, .cover = el.cover },
                .cursor = el.cursor,
                .zone = if (el.wheel) if (el.wheel_zone) |z| z.of(r) else null else null,
            });
        }
        if (i == 0) continue;
        const el = &e.el;
        if (ui.animate and el.motion != .none and e.id != .none) {
            try ui.ends.append(ui.gpa, .{ .node = n.end, .kept = @intCast(ui.kept.items.len) });
            try ui.kept.append(ui.gpa, .{ .id = e.id, .kind = el.motion, .start = ui.draws.items.len, .rect = r });
        }
        if (el.fill >> 24 != 0) try painter.rect(r, el.fill, el.radius, 0);
        if (el.border > 0 and el.border_color >> 24 != 0) try painter.rect(r, el.border_color, el.radius, el.border);
        const clipped = el.clip and (n.first != layout.none or el.paint != null or e.text != null);
        if (clipped) {
            const c = r.intersect(clip);
            try ui.clips.append(ui.gpa, c);
            try ui.ends.append(ui.gpa, .{ .node = n.end });
            try ui.draws.append(ui.gpa, .{ .push_clip = box(c, s) });
        }
        if (e.text) |t| {
            const free = r.w - n.padding.left - n.padding.right - n.content[0];
            const lead: f32 = switch (t.style.alignment) {
                .start => 0,
                .center => @max(free, 0) / 2,
                .end => @max(free, 0),
            };
            const top = r.y + n.padding.top + @max(r.h - n.padding.top - n.padding.bottom - n.content[1], 0) / 2;
            try painter.text(r.x + n.padding.left + lead, painter.baseline(top, t.style), t.s, t.style);
        }
        if (el.paint) |p| try p.func(p.ctx, &painter, r);
    }
    while (ui.ends.pop()) |e| try ui.finish(e);
    if (f.clip != null) try ui.draws.append(ui.gpa, .pop_clip);
}

/// A clip, or an element kept for its motion, ends here.
fn finish(ui: *Ui, e: End) Allocator.Error!void {
    if (e.kept) |k| {
        ui.kept.items[k].end = ui.draws.items.len;
        return;
    }
    _ = ui.clips.pop();
    try ui.draws.append(ui.gpa, .pop_clip);
}

/// The packet of the last frame (valid until the next `begin`).
pub fn packet(ui: *const Ui) []const Draw {
    return ui.draws.items;
}
