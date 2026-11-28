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

pub const wl_compositor = struct {
    pub const name = "wl_compositor";
    pub const version = 6;
    pub const Request = union(enum) {
        create_surface: struct { id: NewId(wl_surface) },
        create_region: struct { id: NewId(wl_region) },
    };
    pub const Event = union(enum) {};
    pub const destructors = .{};
};

pub const wl_surface = struct {
    pub const name = "wl_surface";
    pub const version = 6;
    pub const Request = union(enum) {
        destroy: struct {},
        attach: struct { buffer: ?Id(wl_buffer), x: i32, y: i32 },
        damage: struct { x: i32, y: i32, width: i32, height: i32 },
        frame: struct { callback: NewId(wl_callback) },
        set_opaque_region: struct { region: ?Id(wl_region) },
        set_input_region: struct { region: ?Id(wl_region) },
        commit: struct {},
        set_buffer_transform: struct { transform: i32 },
        set_buffer_scale: struct { scale: i32 },
        /// Since 4.
        damage_buffer: struct { x: i32, y: i32, width: i32, height: i32 },
        offset: struct { x: i32, y: i32 },
    };
    pub const Event = union(enum) {
        enter: struct { output: Id(wl_output) },
        leave: struct { output: Id(wl_output) },
        preferred_buffer_scale: struct { factor: i32 },
        preferred_buffer_transform: struct { transform: u32 },
    };
    pub const destructors = .{.destroy};
};

pub const wl_region = struct {
    pub const name = "wl_region";
    pub const version = 1;
    pub const Request = union(enum) {
        destroy: struct {},
        add: struct { x: i32, y: i32, width: i32, height: i32 },
        subtract: struct { x: i32, y: i32, width: i32, height: i32 },
    };
    pub const Event = union(enum) {};
    pub const destructors = .{.destroy};
};

pub const wl_output = struct {
    pub const name = "wl_output";
    pub const version = 4;
    pub const Request = union(enum) {
        release: struct {},
    };
    pub const Event = union(enum) {
        geometry: struct { x: i32, y: i32, physical_width: i32, physical_height: i32, subpixel: i32, make: wire.String, model: wire.String, transform: i32 },
        mode: struct { flags: u32, width: i32, height: i32, refresh: i32 },
        done: struct {},
        scale: struct { factor: i32 },
        name: struct { name: wire.String },
        description: struct { description: wire.String },
    };
    pub const destructors = .{.release};
};

pub const xdg_wm_base = struct {
    pub const name = "xdg_wm_base";
    pub const version = 6;
    pub const Request = union(enum) {
        destroy: struct {},
        create_positioner: struct { id: NewId(xdg_positioner) },
        get_xdg_surface: struct { id: NewId(xdg_surface), surface: Id(wl_surface) },
        pong: struct { serial: u32 },
    };
    pub const Event = union(enum) {
        /// Answered with `pong`, or the compositor calls the program unresponsive.
        ping: struct { serial: u32 },
    };
    pub const destructors = .{.destroy};
};

pub const xdg_surface = struct {
    pub const name = "xdg_surface";
    pub const version = 6;
    pub const Request = union(enum) {
        destroy: struct {},
        get_toplevel: struct { id: NewId(xdg_toplevel) },
        get_popup: struct { id: NewId(xdg_popup), parent: ?Id(xdg_surface), positioner: Id(xdg_positioner) },
        set_window_geometry: struct { x: i32, y: i32, width: i32, height: i32 },
        ack_configure: struct { serial: u32 },
    };
    pub const Event = union(enum) {
        /// Ends a configure sequence: the state its role's events gave applies, once acked.
        configure: struct { serial: u32 },
    };
    pub const destructors = .{.destroy};
};

pub const xdg_toplevel = struct {
    pub const name = "xdg_toplevel";
    pub const version = 6;
    pub const Request = union(enum) {
        destroy: struct {},
        set_parent: struct { parent: ?Id(xdg_toplevel) },
        set_title: struct { title: wire.String },
        set_app_id: struct { app_id: wire.String },
        show_window_menu: struct { seat: Id(wl_seat), serial: u32, x: i32, y: i32 },
        move: struct { seat: Id(wl_seat), serial: u32 },
        resize: struct { seat: Id(wl_seat), serial: u32, edges: u32 },
        set_max_size: struct { width: i32, height: i32 },
        set_min_size: struct { width: i32, height: i32 },
        set_maximized: struct {},
        unset_maximized: struct {},
        set_fullscreen: struct { output: ?Id(wl_output) },
        unset_fullscreen: struct {},
        set_minimized: struct {},
    };
    pub const Event = union(enum) {
        /// 0 for a side: the client's choice. `states` holds `State` words.
        configure: struct { width: i32, height: i32, states: wire.Array },
        close: struct {},
        configure_bounds: struct { width: i32, height: i32 },
        wm_capabilities: struct { capabilities: wire.Array },
    };
    pub const destructors = .{.destroy};

    pub const State = enum(u32) {
        maximized = 1,
        fullscreen = 2,
        resizing = 3,
        activated = 4,
        tiled_left = 5,
        tiled_right = 6,
        tiled_top = 7,
        tiled_bottom = 8,
        suspended = 9,
        _,
    };
};

pub const zxdg_decoration_manager_v1 = struct {
    pub const name = "zxdg_decoration_manager_v1";
    pub const version = 1;
    pub const Request = union(enum) {
        destroy: struct {},
        get_toplevel_decoration: struct { id: NewId(zxdg_toplevel_decoration_v1), toplevel: Id(xdg_toplevel) },
    };
    pub const Event = union(enum) {};
    pub const destructors = .{.destroy};
};

pub const zxdg_toplevel_decoration_v1 = struct {
    pub const name = "zxdg_toplevel_decoration_v1";
    pub const version = 1;
    pub const Request = union(enum) {
        destroy: struct {},
        set_mode: struct { mode: u32 },
        unset_mode: struct {},
    };
    pub const Event = union(enum) {
        configure: struct { mode: u32 },
    };
    pub const destructors = .{.destroy};

    pub const Mode = enum(u32) { client_side = 1, server_side = 2, _ };
};

/// An interface a request names that Bayerz does not speak yet: it keeps the opcodes of the
/// requests after it. Not in any protocol, so no object of it can be made.
fn Unspoken(comptime n: []const u8) type {
    return struct {
        pub const name = n;
        pub const version = 1;
        pub const Request = union(enum) {};
        pub const Event = union(enum) {};
        pub const destructors = .{};
    };
}

pub const wl_seat = Unspoken("wl_seat");
pub const xdg_positioner = Unspoken("xdg_positioner");
pub const xdg_popup = Unspoken("xdg_popup");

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

        pub fn contains(comptime I: type) bool {
            inline for (list) |J| {
                if (J == I) return true;
            }
            return false;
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
pub const core = Protocol(.{
    wl_display,    wl_registry,                wl_callback,                 wl_shm,    wl_shm_pool, wl_buffer,
    wl_compositor, wl_surface,                 wl_region,                   wl_output, xdg_wm_base, xdg_surface,
    xdg_toplevel,  zxdg_decoration_manager_v1, zxdg_toplevel_decoration_v1,
});
