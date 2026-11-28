//! Wayland, spoken directly: the wire format, the interfaces Bayerz uses and a connection
//! over the compositor's socket. No libwayland.

pub const wire = @import("wire.zig");
pub const protocol = @import("protocol.zig");
pub const objects = @import("objects.zig");
/// A window: the `Platform` on Wayland.
pub const Window = @import("Window.zig");

const connection = @import("connection.zig");
pub const Connection = connection.Connection;
pub const Core = connection.Core;
pub const Env = connection.Env;
pub const Failure = connection.Failure;
pub const socketPath = connection.socketPath;
pub const ConnectError = connection.ConnectError;
pub const SendError = connection.SendError;
pub const ReceiveError = connection.ReceiveError;
