//! Windows' window system, through user32 and gdi32. `input` (what Windows sends, in the
//! contract's terms) builds and is tested everywhere; the window only on Windows.

const builtin = @import("builtin");

pub const input = @import("input.zig");
/// A window: the `Platform` on Windows.
pub const Window = if (builtin.os.tag == .windows) @import("Window.zig") else void;
/// The Win32 declarations, for tests that speak to a window as Windows would.
pub const api = if (builtin.os.tag == .windows) @import("api.zig") else void;
/// Windows' own file dialog.
pub const dialog = if (builtin.os.tag == .windows) @import("dialog.zig") else void;
