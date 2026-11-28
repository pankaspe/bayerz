//! The Wayland interfaces Bayerz speaks, written by hand from the protocol's definition, and
//! the set of them a connection knows. An interface is a struct: `name`, the highest
//! `version` used, `Request` and `Event` unions (field order = opcode, each field the message's
//! arguments, see `wire`), and `destructors`, the requests after which the object is gone.

const std = @import("std");
const wire = @import("wire.zig");
const Id = wire.Id;
const NewId = wire.NewId;

pub const wl_display = struct {
    pub const name = "wl_display";
    pub const version = 1;
    pub const Request = union(enum) {
        sync: struct { callback: NewId(wl_callback) },
        get_registry: struct { registry: NewId(wl_registry) },
    };
    pub const Event = union(enum) {
        /// Fatal: the connection ends after it.
        @"error": struct { object_id: u32, code: u32, message: wire.String },
        delete_id: struct { id: u32 },
    };
    pub const destructors = .{};

    pub const ErrorCode = enum(u32) { invalid_object = 0, invalid_method = 1, no_memory = 2, implementation = 3, _ };
};

pub const wl_registry = struct {
    pub const name = "wl_registry";
    pub const version = 1;
    pub const Request = union(enum) {
        bind: struct { name: u32, id: wire.UntypedNewId },
    };
    pub const Event = union(enum) {
        global: struct { name: u32, interface: wire.String, version: u32 },
        global_remove: struct { name: u32 },
    };
    pub const destructors = .{};
};

pub const wl_callback = struct {
    pub const name = "wl_callback";
    pub const version = 1;
    pub const Request = union(enum) {};
    pub const Event = union(enum) {
        /// The compositor destroys the callback after it.
        done: struct { callback_data: u32 },
    };
    pub const destructors = .{};
};

pub const wl_shm = struct {
    pub const name = "wl_shm";
    pub const version = 2;
    pub const Request = union(enum) {
        create_pool: struct { id: NewId(wl_shm_pool), fd: wire.Fd, size: i32 },
        release: struct {},
    };
    pub const Event = union(enum) {
        format: struct { format: u32 },
    };
    pub const destructors = .{.release};

    /// The two every compositor supports; the rest are DRM fourcc codes.
    pub const Format = enum(u32) { argb8888 = 0, xrgb8888 = 1, _ };
};

pub const wl_shm_pool = struct {
    pub const name = "wl_shm_pool";
    pub const version = 2;
    pub const Request = union(enum) {
        create_buffer: struct { id: NewId(wl_buffer), offset: i32, width: i32, height: i32, stride: i32, format: u32 },
        destroy: struct {},
        resize: struct { size: i32 },
    };
    pub const Event = union(enum) {};
    pub const destructors = .{.destroy};
};

pub const wl_buffer = struct {
    pub const name = "wl_buffer";
    pub const version = 1;
    pub const Request = union(enum) {
        destroy: struct {},
    };
    pub const Event = union(enum) {
        release: struct {},
    };
    pub const destructors = .{.destroy};
};

/// The interfaces of a connection: `Kind` names them, `Event` holds any event of any of them.
pub fn Protocol(comptime list: anytype) type {
    return struct {
        pub const interfaces = list;

        pub const Kind = blk: {
            var names: [list.len][:0]const u8 = undefined;
            for (list, 0..) |I, i| {
                names[i] = I.name;
                for (names[0..i]) |n| if (std.mem.eql(u8, n, I.name)) @compileError("two interfaces named " ++ I.name);
            }
            const Tag = std.math.IntFittingRange(0, list.len - 1);
            break :blk @Enum(Tag, .exhaustive, &names, &std.simd.iota(Tag, list.len));
        };

        pub const Event = blk: {
            var names: [list.len][:0]const u8 = undefined;
            var types: [list.len]type = undefined;
            for (list, 0..) |I, i| {
                names[i] = I.name;
                types[i] = I.Event;
            }
            const attrs: [list.len]std.builtin.Type.Union.FieldAttributes = @splat(.{});
            break :blk @Union(.auto, Kind, &names, &types, &attrs);
        };

        pub fn Interface(comptime k: Kind) type {
            return list[@backingInt(k)];
        }

        pub fn kindOf(comptime I: type) Kind {
            inline for (list, 0..) |J, i| {
                if (J == I) return @fromBackingInt(@intCast(i));
            }
            @compileError(@typeName(I) ++ " is not in this protocol");
        }

        /// Whether request `tag` of `I` destroys its object.
        pub fn isDestructor(comptime I: type, comptime tag: std.meta.Tag(I.Request)) bool {
            inline for (I.destructors) |d| {
                if (comptime std.mem.eql(u8, @tagName(d), @tagName(tag))) return true;
            }
            return false;
        }
    };
}

/// What Bayerz speaks.
pub const core = Protocol(.{ wl_display, wl_registry, wl_callback, wl_shm, wl_shm_pool, wl_buffer });
