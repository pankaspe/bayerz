//! bz_platform: one window and its input, per OS, behind one contract (`Platform`). The UI
//! sees only this: events, logical and physical sizes, frames to show, the cursor, the
//! clipboard and a wait with a timeout. `Headless` keeps the contract without a window, for
//! tests; `conformance` checks any platform against it.

const std = @import("std");
const builtin = @import("builtin");

pub const geometry = @import("geometry.zig");
pub const Geometry = geometry.Geometry;
pub const Scale = geometry.Scale;
pub const Point = geometry.Point;
pub const Size = geometry.Size;
pub const PhysicalSize = geometry.PhysicalSize;

pub const event = @import("event.zig");
pub const Event = event.Event;
pub const Key = event.Key;
pub const Modifiers = event.Modifiers;

/// Untrusted text in, own text out.
pub const text = @import("text.zig");

pub const Platform = @import("Platform.zig");
pub const Frame = Platform.Frame;
pub const Cursor = Platform.Cursor;

/// XKB keymaps and keysyms: what keys type on Linux.
pub const xkb = @import("xkb.zig");
pub const keysym = @import("keysym.zig");

pub const Headless = @import("Headless.zig");
pub const conformance = @import("conformance.zig");

/// Linux's window system, without libwayland.
pub const wayland = if (builtin.os.tag == .linux) @import("wayland/root.zig") else struct {};

test {
    std.testing.refAllDecls(@This());
    _ = @import("tests/geometry_test.zig");
    _ = @import("tests/text_test.zig");
    _ = @import("tests/headless_test.zig");
    _ = @import("tests/xkb_test.zig");
    if (builtin.os.tag == .linux) {
        _ = @import("tests/wayland_wire_test.zig");
        _ = @import("tests/wayland_connection_test.zig");
        _ = @import("tests/wayland_window_test.zig");
        _ = @import("tests/wayland_dmabuf_test.zig");
    }
}
