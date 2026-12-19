//! The desktop's file manager over the session bus (`org.freedesktop.FileManager1`, offered by
//! Nautilus, Dolphin, Nemo, COSMIC Files and others): a file shown chosen in its folder.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const wire = @import("wire.zig");
const address = @import("address.zig");
const Value = wire.Value;

/// The `ShowItems` call for the files `uris` (`file://` URIs).
pub fn showItemsMessage(arena: Allocator, uris: []const []const u8) Allocator.Error!wire.Outgoing {
    const list = try arena.alloc(Value, uris.len);
    for (list, uris) |*v, u| v.* = .{ .string = u };
    const body = try arena.alloc(Value, 2);
    body[0] = .{ .array = list };
    body[1] = .{ .string = "" };
    return .{
        .destination = "org.freedesktop.FileManager1",
        .path = "/org/freedesktop/FileManager1",
        .interface = "org.freedesktop.FileManager1",
        .member = "ShowItems",
        .signature = "ass",
        .body = body,
        .serial = 0,
    };
}

pub const Shown = enum {
    shown,
    /// No file manager on the bus offers it.
    none,
    /// Asked; none answered yet (one may be starting).
    asked,
};

/// Asks the file manager to show `uris`, waiting a moment for its answer.
pub const showItems = if (builtin.os.tag == .linux) showItemsOn else void;

fn showItemsOn(gpa: Allocator, socket: address.Socket, uris: []const []const u8) !Shown {
    const Connection = @import("Connection.zig");
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    var c = try Connection.open(gpa, socket, 2_000);
    defer c.deinit();
    var reply = c.call(try showItemsMessage(arena_state.allocator(), uris), 1_500) catch |err| switch (err) {
        error.Timeout => return .asked,
        else => return err,
    };
    defer reply.deinit();
    return if (reply.message.type == .@"error") .none else .shown;
}
