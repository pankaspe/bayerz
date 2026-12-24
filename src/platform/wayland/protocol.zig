//! The Wayland interfaces Bayerz speaks, written by hand from the protocol's definition, and
//! the set of them a connection knows. An interface is a struct: `name`, the highest
//! `version` used, `Request` and `Event` unions (field order = opcode, each field the message's
//! arguments, see `wire`), and `destructors`, the requests after which the object is gone
//! (`event_destructors`: the events after which the compositor destroys it).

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
    pub const event_destructors = .{.done};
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

    pub const ResizeEdge = enum(u32) {
        top = 1,
        bottom = 2,
        left = 4,
        top_left = 5,
        bottom_left = 6,
        right = 8,
        top_right = 9,
        bottom_right = 10,
    };

    pub const Capability = enum(u32) { window_menu = 1, maximize = 2, fullscreen = 3, minimize = 4, _ };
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

pub const wl_seat = struct {
    pub const name = "wl_seat";
    pub const version = 9;
    pub const Request = union(enum) {
        get_pointer: struct { id: NewId(wl_pointer) },
        get_keyboard: struct { id: NewId(wl_keyboard) },
        get_touch: struct { id: NewId(wl_touch) },
        /// Since 5.
        release: struct {},
    };
    pub const Event = union(enum) {
        /// `Capability` bits.
        capabilities: struct { capabilities: u32 },
        name: struct { name: wire.String },
    };
    pub const destructors = .{.release};

    pub const Capability = struct {
        pub const pointer: u32 = 1;
        pub const keyboard: u32 = 2;
        pub const touch: u32 = 4;
    };
};

pub const wl_pointer = struct {
    pub const name = "wl_pointer";
    pub const version = 9;
    pub const Request = union(enum) {
        set_cursor: struct { serial: u32, surface: ?Id(wl_surface), hotspot_x: i32, hotspot_y: i32 },
        /// Since 3.
        release: struct {},
    };
    pub const Event = union(enum) {
        enter: struct { serial: u32, surface: Id(wl_surface), x: wire.Fixed, y: wire.Fixed },
        leave: struct { serial: u32, surface: Id(wl_surface) },
        motion: struct { time: u32, x: wire.Fixed, y: wire.Fixed },
        /// `button` is a Linux input code (`BTN_LEFT` = 0x110); state 1 is pressed.
        button: struct { serial: u32, time: u32, button: u32, state: u32 },
        axis: struct { time: u32, axis: u32, value: wire.Fixed },
        /// Since 5: the end of a group of events that happened together.
        frame: struct {},
        axis_source: struct { source: u32 },
        axis_stop: struct { time: u32, axis: u32 },
        axis_discrete: struct { axis: u32, discrete: i32 },
        /// Since 8: replaces `axis_discrete`; 120 is one notch.
        axis_value120: struct { axis: u32, value120: i32 },
        axis_relative_direction: struct { axis: u32, direction: u32 },
    };
    pub const destructors = .{.release};

    pub const Axis = enum(u32) { vertical = 0, horizontal = 1, _ };
    pub const AxisSource = enum(u32) { wheel = 0, finger = 1, continuous = 2, wheel_tilt = 3, _ };
};

pub const wl_keyboard = struct {
    pub const name = "wl_keyboard";
    pub const version = 9;
    pub const Request = union(enum) {
        /// Since 3.
        release: struct {},
    };
    pub const Event = union(enum) {
        /// `format` 1 is an XKB text keymap of `size` bytes in `fd` (mapped read-only).
        keymap: struct { format: u32, fd: wire.Fd, size: u32 },
        enter: struct { serial: u32, surface: Id(wl_surface), keys: wire.Array },
        leave: struct { serial: u32, surface: Id(wl_surface) },
        /// `key` is a Linux input code (the XKB keycode less 8); state 1 is pressed.
        key: struct { serial: u32, time: u32, key: u32, state: u32 },
        modifiers: struct { serial: u32, depressed: u32, latched: u32, locked: u32, group: u32 },
        /// Since 4: keys per second (0: no repeat) and the delay before the first, in ms.
        repeat_info: struct { rate: i32, delay: i32 },
    };
    pub const destructors = .{.release};

    pub const KeymapFormat = enum(u32) { no_keymap = 0, xkb_v1 = 1, _ };
};

pub const wl_data_device_manager = struct {
    pub const name = "wl_data_device_manager";
    pub const version = 3;
    pub const Request = union(enum) {
        create_data_source: struct { id: NewId(wl_data_source) },
        get_data_device: struct { id: NewId(wl_data_device), seat: Id(wl_seat) },
    };
    pub const Event = union(enum) {};
    pub const destructors = .{};
};

pub const wl_data_source = struct {
    pub const name = "wl_data_source";
    pub const version = 3;
    pub const Request = union(enum) {
        offer: struct { mime_type: wire.String },
        destroy: struct {},
        set_actions: struct { dnd_actions: u32 },
    };
    pub const Event = union(enum) {
        target: struct { mime_type: ?wire.String },
        /// Write the data to `fd`, then close it.
        send: struct { mime_type: wire.String, fd: wire.Fd },
        /// Replaced by another selection: destroy it.
        cancelled: struct {},
        dnd_drop_performed: struct {},
        dnd_finished: struct {},
        action: struct { dnd_action: u32 },
    };
    pub const destructors = .{.destroy};
};

pub const wl_data_device = struct {
    pub const name = "wl_data_device";
    pub const version = 3;
    pub const Request = union(enum) {
        start_drag: struct { source: ?Id(wl_data_source), origin: Id(wl_surface), icon: ?Id(wl_surface), serial: u32 },
        set_selection: struct { source: ?Id(wl_data_source), serial: u32 },
        /// Since 2.
        release: struct {},
    };
    pub const Event = union(enum) {
        /// A new offer; its `offer` events follow, then `selection` or `enter` names it.
        data_offer: struct { id: NewId(wl_data_offer) },
        enter: struct { serial: u32, surface: Id(wl_surface), x: wire.Fixed, y: wire.Fixed, id: ?Id(wl_data_offer) },
        leave: struct {},
        motion: struct { time: u32, x: wire.Fixed, y: wire.Fixed },
        drop: struct {},
        /// The clipboard now holds this offer (null: nothing). The previous one is ours to destroy.
        selection: struct { id: ?Id(wl_data_offer) },
    };
    pub const destructors = .{.release};
};

pub const wl_data_offer = struct {
    pub const name = "wl_data_offer";
    pub const version = 3;
    pub const Request = union(enum) {
        accept: struct { serial: u32, mime_type: ?wire.String },
        /// The source writes the data to `fd` and closes it.
        receive: struct { mime_type: wire.String, fd: wire.Fd },
        destroy: struct {},
        finish: struct {},
        set_actions: struct { dnd_actions: u32, preferred_action: u32 },
    };
    pub const Event = union(enum) {
        offer: struct { mime_type: wire.String },
        source_actions: struct { source_actions: u32 },
        action: struct { dnd_action: u32 },
    };
    pub const destructors = .{.destroy};
};

pub const wp_cursor_shape_manager_v1 = struct {
    pub const name = "wp_cursor_shape_manager_v1";
    pub const version = 1;
    pub const Request = union(enum) {
        destroy: struct {},
        get_pointer: struct { id: NewId(wp_cursor_shape_device_v1), pointer: Id(wl_pointer) },
        get_tablet_tool_v2: struct { id: NewId(wp_cursor_shape_device_v1), tablet_tool: Id(zwp_tablet_tool_v2) },
    };
    pub const Event = union(enum) {};
    pub const destructors = .{.destroy};
};

pub const wp_cursor_shape_device_v1 = struct {
    pub const name = "wp_cursor_shape_device_v1";
    pub const version = 1;
    pub const Request = union(enum) {
        destroy: struct {},
        /// `serial`: the pointer's latest `enter`.
        set_shape: struct { serial: u32, shape: u32 },
    };
    pub const Event = union(enum) {};
    pub const destructors = .{.destroy};

    /// The shapes of version 1, by their CSS names.
    pub const Shape = enum(u32) {
        default = 1,
        context_menu = 2,
        help = 3,
        pointer = 4,
        progress = 5,
        wait = 6,
        cell = 7,
        crosshair = 8,
        text = 9,
        vertical_text = 10,
        alias = 11,
        copy = 12,
        move = 13,
        no_drop = 14,
        not_allowed = 15,
        grab = 16,
        grabbing = 17,
        e_resize = 18,
        n_resize = 19,
        ne_resize = 20,
        nw_resize = 21,
        s_resize = 22,
        se_resize = 23,
        sw_resize = 24,
        w_resize = 25,
        ew_resize = 26,
        ns_resize = 27,
        nesw_resize = 28,
        nwse_resize = 29,
        col_resize = 30,
        row_resize = 31,
        all_scroll = 32,
        zoom_in = 33,
        zoom_out = 34,
    };
};

pub const zwp_pointer_gestures_v1 = struct {
    pub const name = "zwp_pointer_gestures_v1";
    pub const version = 3;
    pub const Request = union(enum) {
        get_swipe_gesture: struct { id: NewId(zwp_pointer_gesture_swipe_v1), pointer: Id(wl_pointer) },
        get_pinch_gesture: struct { id: NewId(zwp_pointer_gesture_pinch_v1), pointer: Id(wl_pointer) },
        /// Since 2.
        release: struct {},
        /// Since 3.
        get_hold_gesture: struct { id: NewId(zwp_pointer_gesture_hold_v1), pointer: Id(wl_pointer) },
    };
    pub const Event = union(enum) {};
    pub const destructors = .{.release};
};

/// Fingers resting on a touchpad without moving.
pub const zwp_pointer_gesture_hold_v1 = struct {
    pub const name = "zwp_pointer_gesture_hold_v1";
    pub const version = 3;
    pub const Request = union(enum) {
        destroy: struct {},
    };
    pub const Event = union(enum) {
        begin: struct { serial: u32, time: u32, surface: Id(wl_surface), fingers: u32 },
        end: struct { serial: u32, time: u32, cancelled: i32 },
    };
    pub const destructors = .{.destroy};
};

pub const zwp_pointer_gesture_pinch_v1 = struct {
    pub const name = "zwp_pointer_gesture_pinch_v1";
    pub const version = 3;
    pub const Request = union(enum) {
        destroy: struct {},
    };
    pub const Event = union(enum) {
        begin: struct { serial: u32, time: u32, surface: Id(wl_surface), fingers: u32 },
        /// `scale` is relative to the gesture's start.
        update: struct { time: u32, dx: wire.Fixed, dy: wire.Fixed, scale: wire.Fixed, rotation: wire.Fixed },
        end: struct { serial: u32, time: u32, cancelled: i32 },
    };
    pub const destructors = .{.destroy};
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

pub const wl_touch = Unspoken("wl_touch");
pub const xdg_positioner = Unspoken("xdg_positioner");
pub const xdg_popup = Unspoken("xdg_popup");
pub const zwp_tablet_tool_v2 = Unspoken("zwp_tablet_tool_v2");
pub const zwp_pointer_gesture_swipe_v1 = Unspoken("zwp_pointer_gesture_swipe_v1");

/// The interfaces of a connection: `Kind` names them, `Event` holds any event of any of them.
pub fn Protocol(comptime list: anytype) type {
    return struct {
        pub const interfaces = list;

        pub const Kind = blk: {
            var names: [list.len][:0]const u8 = undefined;
            @setEvalBranchQuota(100 * list.len * list.len);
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
            @setEvalBranchQuota(20 * list.len + 1000);
            inline for (list) |J| {
                if (J == I) return true;
            }
            return false;
        }

        pub fn kindOf(comptime I: type) Kind {
            @setEvalBranchQuota(20 * list.len + 1000);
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

pub const zwp_linux_dmabuf_v1 = struct {
    pub const name = "zwp_linux_dmabuf_v1";
    /// 4 brought the feedback; 6 drops `main_device`, which is not needed either way.
    pub const version = 5;
    pub const Request = union(enum) {
        destroy: struct {},
        create_params: struct { params_id: NewId(zwp_linux_buffer_params_v1) },
        get_default_feedback: struct { id: NewId(zwp_linux_dmabuf_feedback_v1) },
        get_surface_feedback: struct { id: NewId(zwp_linux_dmabuf_feedback_v1), surface: Id(wl_surface) },
    };
    pub const Event = union(enum) {
        /// Before version 4 only.
        format: struct { format: u32 },
        modifier: struct { format: u32, modifier_hi: u32, modifier_lo: u32 },
    };
    pub const destructors = .{.destroy};
};

pub const zwp_linux_buffer_params_v1 = struct {
    pub const name = "zwp_linux_buffer_params_v1";
    pub const version = 5;
    pub const Request = union(enum) {
        destroy: struct {},
        add: struct { fd: wire.Fd, plane_idx: u32, offset: u32, stride: u32, modifier_hi: u32, modifier_lo: u32 },
        create: struct { width: i32, height: i32, format: u32, flags: u32 },
        create_immed: struct { buffer_id: NewId(wl_buffer), width: i32, height: i32, format: u32, flags: u32 },
    };
    pub const Event = union(enum) {
        created: struct { buffer: NewId(wl_buffer) },
        failed: struct {},
    };
    pub const destructors = .{.destroy};
};

pub const zwp_linux_dmabuf_feedback_v1 = struct {
    pub const name = "zwp_linux_dmabuf_feedback_v1";
    pub const version = 5;
    pub const Request = union(enum) {
        destroy: struct {},
    };
    pub const Event = union(enum) {
        done: struct {},
        format_table: struct { fd: wire.Fd, size: u32 },
        main_device: struct { device: wire.Array },
        tranche_done: struct {},
        tranche_target_device: struct { device: wire.Array },
        tranche_formats: struct { indices: wire.Array },
        tranche_flags: struct { flags: u32 },
    };
    pub const destructors = .{.destroy};
};

/// Tells a surface the scale to draw at, in 120ths; the buffer is then shown through a viewport.
pub const wp_fractional_scale_manager_v1 = struct {
    pub const name = "wp_fractional_scale_manager_v1";
    pub const version = 1;
    pub const Request = union(enum) {
        destroy: struct {},
        get_fractional_scale: struct { id: NewId(wp_fractional_scale_v1), surface: Id(wl_surface) },
    };
    pub const Event = union(enum) {};
    pub const destructors = .{.destroy};
};

pub const wp_fractional_scale_v1 = struct {
    pub const name = "wp_fractional_scale_v1";
    pub const version = 1;
    pub const Request = union(enum) {
        destroy: struct {},
    };
    pub const Event = union(enum) {
        preferred_scale: struct { scale: u32 },
    };
    pub const destructors = .{.destroy};
};

pub const wp_viewporter = struct {
    pub const name = "wp_viewporter";
    pub const version = 1;
    pub const Request = union(enum) {
        destroy: struct {},
        get_viewport: struct { id: NewId(wp_viewport), surface: Id(wl_surface) },
    };
    pub const Event = union(enum) {};
    pub const destructors = .{.destroy};
};

pub const wp_viewport = struct {
    pub const name = "wp_viewport";
    pub const version = 1;
    pub const Request = union(enum) {
        destroy: struct {},
        set_source: struct { x: wire.Fixed, y: wire.Fixed, width: wire.Fixed, height: wire.Fixed },
        /// The surface's size in logical pixels, whatever the buffer's.
        set_destination: struct { width: i32, height: i32 },
    };
    pub const Event = union(enum) {};
    pub const destructors = .{.destroy};
};

/// What Bayerz speaks.
pub const core = Protocol(.{
    wl_display,                     wl_registry,                  wl_callback,                 wl_shm,              wl_shm_pool,                wl_buffer,
    wl_compositor,                  wl_surface,                   wl_region,                   wl_output,           xdg_wm_base,                xdg_surface,
    xdg_toplevel,                   zxdg_decoration_manager_v1,   zxdg_toplevel_decoration_v1, wl_seat,             wl_pointer,                 wl_keyboard,
    wl_data_device_manager,         wl_data_source,               wl_data_device,              wl_data_offer,       wp_cursor_shape_manager_v1, wp_cursor_shape_device_v1,
    zwp_pointer_gestures_v1,        zwp_pointer_gesture_pinch_v1, zwp_pointer_gesture_hold_v1, zwp_linux_dmabuf_v1, zwp_linux_buffer_params_v1, zwp_linux_dmabuf_feedback_v1,
    wp_fractional_scale_manager_v1, wp_fractional_scale_v1,       wp_viewporter,               wp_viewport,
});
