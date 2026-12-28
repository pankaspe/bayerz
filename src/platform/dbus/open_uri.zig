//! An address opened by the desktop's own program for it (a web page in the browser), through
//! the portal (`org.freedesktop.portal.OpenURI`).

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const wire = @import("wire.zig");
const address = @import("address.zig");
const Value = wire.Value;
const Connection = if (builtin.os.tag == .linux) @import("Connection.zig") else void;

/// The `OpenURI` call for `uri`, no window named and no options.
pub fn openMessage(arena: Allocator, uri: []const u8) Allocator.Error!wire.Outgoing {
    const body = try arena.alloc(Value, 3);
    body[0] = .{ .string = "" };
    body[1] = .{ .string = uri };
    body[2] = .{ .array = &.{} };
    return .{
        .destination = "org.freedesktop.portal.Desktop",
        .path = "/org/freedesktop/portal/desktop",
        .interface = "org.freedesktop.portal.OpenURI",
        .member = "OpenURI",
        .signature = "ssa{sv}",
        .body = body,
        .serial = 0,
    };
}

/// An address asked for.
pub const Asked = struct {
    /// Null when the desktop has no portal that opens addresses. Else to be kept (then
    /// `deinit`ed) for as long as the user may be choosing the program: the portal's first
    /// answer only says it heard, and it may drop a request whose caller leaves the bus.
    connection: ?Connection,
};

/// Asks the desktop to open `uri`, waiting a moment for its answer (a portal still starting
/// may give none yet).
pub const open = if (builtin.os.tag == .linux) openOn else void;

fn openOn(gpa: Allocator, socket: address.Socket, uri: []const u8) !Asked {
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    var c = try Connection.open(gpa, socket, 2_000);
    errdefer c.deinit();
    var reply = c.call(try openMessage(arena_state.allocator(), uri), 1_500) catch |err| switch (err) {
        error.Timeout => return .{ .connection = c },
        else => return err,
    };
    defer reply.deinit();
    if (reply.message.type != .@"error") return .{ .connection = c };
    c.deinit();
    return .{ .connection = null };
}
