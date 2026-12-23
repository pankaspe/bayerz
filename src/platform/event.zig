//! What a platform tells the UI. Positions are logical pixels from the window's top left;
//! times are nanoseconds on the platform's clock (`Platform.now`). No event owns memory.

const std = @import("std");
const geometry = @import("geometry.zig");
const text = @import("text.zig");
const Point = geometry.Point;
const Geometry = geometry.Geometry;

pub const Modifiers = packed struct(u8) {
    shift: bool = false,
    ctrl: bool = false,
    alt: bool = false,
    /// The Windows key, Command on macOS.
    super: bool = false,
    caps_lock: bool = false,
    num_lock: bool = false,
    _: u2 = 0,
};

pub const Button = enum(u8) { left, right, middle, back, forward, other };

/// A key as the keyboard layout names it (on an Italian layout the key that types `z` is
/// `.z`). A key the list lacks is `.unknown`; what it types still arrives as `text`.
pub const Key = enum(u8) {
    unknown,
    a,
    b,
    c,
    d,
    e,
    f,
    g,
    h,
    i,
    j,
    k,
    l,
    m,
    n,
    o,
    p,
    q,
    r,
    s,
    t,
    u,
    v,
    w,
    x,
    y,
    z,
    @"0",
    @"1",
    @"2",
    @"3",
    @"4",
    @"5",
    @"6",
    @"7",
    @"8",
    @"9",
    f1,
    f2,
    f3,
    f4,
    f5,
    f6,
    f7,
    f8,
    f9,
    f10,
    f11,
    f12,
    escape,
    tab,
    enter,
    space,
    backspace,
    delete,
    insert,
    home,
    end,
    page_up,
    page_down,
    left,
    right,
    up,
    down,
    minus,
    equal,
    left_bracket,
    right_bracket,
    backslash,
    semicolon,
    apostrophe,
    grave,
    comma,
    period,
    slash,
    keypad_0,
    keypad_1,
    keypad_2,
    keypad_3,
    keypad_4,
    keypad_5,
    keypad_6,
    keypad_7,
    keypad_8,
    keypad_9,
    keypad_add,
    keypad_subtract,
    keypad_multiply,
    keypad_divide,
    keypad_decimal,
    keypad_enter,
    left_shift,
    right_shift,
    left_ctrl,
    right_ctrl,
    left_alt,
    right_alt,
    left_super,
    right_super,
    caps_lock,
    num_lock,
    menu,
    print_screen,
};

pub const KeyAction = enum(u8) {
    press,
    /// Held down: the platform repeats it at the system's rate.
    repeat,
    release,
};

pub const Pointer = struct { pos: Point, mods: Modifiers = .{} };

pub const PointerButton = struct {
    pos: Point,
    button: Button,
    pressed: bool,
    mods: Modifiers = .{},
};

pub const ScrollSource = enum(u8) {
    /// A mouse wheel: `steps` counts its notches.
    wheel,
    /// Fingers on a touchpad: `stop` ends a gesture (kinetic scrolling may follow).
    finger,
    /// Anything else continuous (a tilt, a trackpoint).
    continuous,
};

pub const Scroll = struct {
    pos: Point,
    /// Logical pixels; positive is towards the end (down, right).
    delta: Point,
    /// Wheel notches, fractions for high-resolution wheels; zero when not a wheel.
    steps: Point = .{ .x = 0, .y = 0 },
    source: ScrollSource,
    stop: bool = false,
    /// The fingers (or the wheel) went the other way: natural scrolling. What sets a value
    /// follows the fingers, not the content.
    inverted: bool = false,
    /// When it happened by the device's clock, milliseconds (it wraps): events read together
    /// keep their distance.
    device_ms: ?u32 = null,
    mods: Modifiers = .{},
};

/// A pinch on a touchpad.
pub const Zoom = struct {
    pos: Point,
    /// Relative to the previous zoom event of the gesture; above 1 enlarges.
    factor: f32,
    mods: Modifiers = .{},
};

pub const KeyEvent = struct {
    key: Key,
    action: KeyAction,
    mods: Modifiers = .{},
    /// The platform's own code of the physical key (evdev, scan code), for diagnostics only.
    scancode: u32 = 0,
};

/// The window's state as the window system has it.
pub const WindowState = packed struct(u8) {
    maximized: bool = false,
    fullscreen: bool = false,
    /// Tiled against other windows or a screen's edge: no shadow, no rounded corners.
    tiled: bool = false,
    activated: bool = false,
    /// The system draws a title bar of its own: the UI's bar then shows no window buttons.
    system_bar: bool = false,
    _: u3 = 0,
};

pub const Kind = union(enum) {
    pointer_enter: Pointer,
    pointer_leave,
    pointer_motion: Pointer,
    pointer_button: PointerButton,
    scroll: Scroll,
    zoom: Zoom,
    /// Fingers came to rest on a touchpad: what still scrolls by itself stops.
    hold,
    key: KeyEvent,
    /// Typed text, after the layout and any input method; never control characters.
    text: text.Piece,
    /// Keyboard focus gained (true) or lost: forget held keys and modifiers when lost.
    focus: bool,
    /// The window's size changed. The next frame is of the new size.
    resize: Geometry,
    /// The window's scale changed (it moved to another screen), with the size that follows.
    scale: Geometry,
    /// The window was maximised, restored, tiled, activated…: what the bar shows may change.
    window_state: WindowState,
    /// The next frame may be presented.
    frame_ready,
    /// The user asked to close the window; the UI decides.
    close,
};

pub const Event = struct {
    time: u64,
    kind: Kind,

    /// Whether the event keeps the contract: finite positions, a positive zoom, valid text and
    /// sizes. A platform checks what it builds from foreign bytes before it hands it on.
    pub fn valid(e: *const Event) bool {
        return switch (e.kind) {
            .pointer_enter, .pointer_motion => |p| p.pos.finite(),
            .pointer_button => |b| b.pos.finite(),
            .scroll => |s| s.pos.finite() and s.delta.finite() and s.steps.finite(),
            .zoom => |z| z.pos.finite() and std.math.isFinite(z.factor) and z.factor > 0,
            .text => |*t| t.valid(),
            .resize, .scale => |g| if (g.check()) |_| true else |_| false,
            .pointer_leave, .hold, .key, .focus, .window_state, .frame_ready, .close => true,
        };
    }
};
