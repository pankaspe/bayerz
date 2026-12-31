//! Linux: a Wayland window; the file dialog, the file manager and the browser over the session
//! bus.

const std = @import("std");
const Allocator = std.mem.Allocator;
const root = @import("root.zig");
const wayland = @import("../wayland/root.zig");
const dbus = @import("../dbus/root.zig");
const chooser = @import("../chooser.zig");
const Platform = @import("../Platform.zig");

pub const Window = wayland.Window;

pub fn open(gpa: Allocator, env: root.Env, o: root.Options) !*Window {
    return .open(gpa, .{ .wayland_display = env.wayland_display, .xdg_runtime_dir = env.xdg_runtime_dir }, .{ .title = o.title, .width = o.width, .height = o.height, .system_bar = o.system_bar });
}

fn bus(env: root.Env) dbus.address.Error!dbus.address.Socket {
    return dbus.address.session(env.dbus_session_bus_address, env.xdg_runtime_dir);
}

pub const Dialog = struct {
    under: *dbus.Dialog,

    pub fn start(gpa: Allocator, env: root.Env, options: chooser.Options, wake: ?Platform) !Dialog {
        return .{ .under = try .start(gpa, try bus(env), options, wake) };
    }

    pub fn take(d: Dialog) ?(dbus.portal.Error!chooser.Outcome) {
        return d.under.take();
    }

    pub fn finish(d: Dialog) void {
        d.under.finish();
    }
};

/// Whether a file manager was asked to show the files `uris` (`file://` URIs).
pub fn showFiles(gpa: Allocator, env: root.Env, uris: []const []const u8) !bool {
    return try dbus.file_manager.showItems(gpa, try bus(env), uris) != .none;
}

/// The bus connection the address was asked on, kept while the user may be choosing the program.
pub const Browsing = dbus.Connection;

/// Opens `url`; null when the desktop has nothing that does.
pub fn browse(gpa: Allocator, env: root.Env, url: []const u8) !?Browsing {
    return (try dbus.open_uri.open(gpa, try bus(env), url)).connection;
}
