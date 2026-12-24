//! A D-Bus client of our own, for what the desktop offers over the session bus: the portal's
//! file dialog and the file manager. Messages are read and written everywhere (and tested
//! so); the connection is Linux's.

const builtin = @import("builtin");

pub const wire = @import("wire.zig");
pub const address = @import("address.zig");
pub const portal = @import("portal.zig");
/// The desktop's file manager: a file shown in its folder.
pub const file_manager = @import("file_manager.zig");
/// An address opened in the desktop's browser.
pub const open_uri = @import("open_uri.zig");
pub const Connection = if (builtin.os.tag == .linux) @import("Connection.zig") else void;
/// The portal's file dialog on a thread, the window drawing meanwhile.
pub const Dialog = if (builtin.os.tag == .linux) @import("Dialog.zig") else void;
