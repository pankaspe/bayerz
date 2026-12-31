//! What the program asks of the desktop it runs on, one file per system behind the same names:
//!
//! - `Window`, `open`: the window; `Window.platform()` is what the interface sees of it.
//! - `Dialog`: the system's file dialog, the window drawing meanwhile: `start`, `take` once the
//!   window was woken, `finish` always. A system without one answers `no_portal`.
//! - `showFiles`: files shown chosen in the system's file manager.
//! - `browse`: an address opened in the browser.
//!
//! What a system does not have yet says so (false, null, an error), and the program goes on
//! without it. Nothing outside this folder names a window system.

const builtin = @import("builtin");
const std = @import("std");

const system = switch (builtin.os.tag) {
    .linux => @import("linux.zig"),
    .windows => @import("windows.zig"),
    else => @import("unsupported.zig"),
};

pub const Window = system.Window;
pub const open = system.open;
pub const Dialog = system.Dialog;
pub const showFiles = system.showFiles;
pub const browse = system.browse;
pub const Browsing = system.Browsing;

/// Where the desktop is reached, from the environment. Read on Linux only; empty elsewhere.
pub const Env = struct {
    wayland_display: ?[]const u8 = null,
    xdg_runtime_dir: ?[]const u8 = null,
    dbus_session_bus_address: ?[]const u8 = null,

    pub fn of(map: *const std.process.Environ.Map) Env {
        return .{
            .wayland_display = map.get("WAYLAND_DISPLAY"),
            .xdg_runtime_dir = map.get("XDG_RUNTIME_DIR"),
            .dbus_session_bus_address = map.get("DBUS_SESSION_BUS_ADDRESS"),
        };
    }
};

/// The window asked for.
pub const Options = struct {
    title: []const u8 = "Bayerz",
    /// Content size in logical pixels, where the choice is ours.
    width: u32 = 1280,
    height: u32 = 800,
    /// Asks for the system's own title bar, where there is a choice.
    system_bar: bool = false,
};

test {
    std.testing.refAllDecls(@This());
}
