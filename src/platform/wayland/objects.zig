//! Which object each id names. Ids below `wire.server_id_start` are ours (a freed one is
//! reused first); above it they are the compositor's, created by its events in order. Ours
//! outlive their destruction as zombies until the compositor's `delete_id`, so the events
//! still in flight to them can be read and dropped; the compositor's stay zombies until it
//! reuses their id.

const std = @import("std");
const Allocator = std.mem.Allocator;
const wire = @import("wire.zig");

pub const Error = error{
    /// An id that names no object (or one not of this side).
    UnknownObject,
    /// A new id from the compositor out of order, or already in use.
    BadNewId,
    TooManyObjects,
    OutOfMemory,
};

/// Most objects the compositor may create on our side; far more than one window needs.
pub const max_server = 4096;
/// Most of ours alive at once.
pub const max_client = 1 << 16;

pub fn Objects(comptime Kind: type) type {
    return struct {
        const Self = @This();

        /// Index: id - 1.
        client: std.ArrayList(?Entry) = .empty,
        /// Freed ids of ours, reused last freed first. Room for every id is kept, so a
        /// `delete_id` never allocates.
        free: std.ArrayList(u32) = .empty,
        /// Index: id - `wire.server_id_start`.
        server: std.ArrayList(?Entry) = .empty,

        pub const Entry = struct {
            kind: Kind,
            version: u32,
            /// Destroyed by us, its id not yet released by the compositor.
            zombie: bool = false,
        };

        pub fn deinit(o: *Self, gpa: Allocator) void {
            o.client.deinit(gpa);
            o.free.deinit(gpa);
            o.server.deinit(gpa);
        }

        pub fn get(o: *const Self, id: u32) ?Entry {
            if (id == 0) return null;
            if (id < wire.server_id_start) {
                return if (id - 1 < o.client.items.len) o.client.items[id - 1] else null;
            }
            const i = id - wire.server_id_start;
            return if (i < o.server.items.len) o.server.items[i] else null;
        }

        /// A new id of ours for an object of `kind`.
        pub fn create(o: *Self, gpa: Allocator, kind: Kind, version: u32) Error!u32 {
            if (o.free.pop()) |id| {
                o.client.items[id - 1] = .{ .kind = kind, .version = version };
                return id;
            }
            if (o.client.items.len >= max_client) return error.TooManyObjects;
            try o.free.ensureTotalCapacity(gpa, o.client.items.len + 1);
            try o.client.append(gpa, .{ .kind = kind, .version = version });
            return @intCast(o.client.items.len);
        }

        /// An object the compositor created with `id` (a new_id in one of its events).
        pub fn insertServer(o: *Self, gpa: Allocator, id: u32, kind: Kind, version: u32) Error!void {
            if (id < wire.server_id_start) return error.BadNewId;
            const i = id - wire.server_id_start;
            const entry: Entry = .{ .kind = kind, .version = version };
            if (i < o.server.items.len) {
                if (o.server.items[i]) |e| if (!e.zombie) return error.BadNewId;
                o.server.items[i] = entry;
                return;
            }
            if (i != o.server.items.len) return error.BadNewId;
            if (i >= max_server) return error.TooManyObjects;
            try o.server.append(gpa, entry);
        }

        /// We destroyed the live object `id`.
        pub fn destroy(o: *Self, id: u32) void {
            std.debug.assert(o.get(id) != null);
            if (id < wire.server_id_start) {
                o.client.items[id - 1].?.zombie = true;
            } else {
                // No `delete_id` comes for the compositor's ids: a zombie until it makes a
                // new object with the id.
                o.server.items[id - wire.server_id_start].?.zombie = true;
            }
        }

        /// The compositor's `delete_id`: our id, destroyed, is free again. A live object's
        /// id is refused (it would be handed out while still in use).
        pub fn deleteId(o: *Self, id: u32) Error!void {
            if (id == 0 or id >= wire.server_id_start) return error.UnknownObject;
            const e = o.get(id) orelse return error.UnknownObject;
            if (!e.zombie) return error.UnknownObject;
            // wl_display is never deleted.
            if (id == 1) return error.UnknownObject;
            o.client.items[id - 1] = null;
            o.free.appendAssumeCapacity(id);
        }
    };
}
