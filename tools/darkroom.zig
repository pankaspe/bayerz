//! `zig build darkroom -- [FILE...]`: `bayerz darkroom` from the build, with the sandboxed
//! decoder named by `--helper` (the build adds it: it is not beside this program).

const std = @import("std");
const darkroom = @import("bz_darkroom");

pub fn main(init: std.process.Init) !u8 {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len < 3 or !std.mem.eql(u8, args[1], "--helper")) {
        std.log.err("usage: darkroom --helper DECODER " ++ darkroom.app.usage, .{});
        return 2;
    }
    const env = init.environ_map;
    const arena = init.arena.allocator();
    // As `bayerz`: `$XDG_CONFIG_HOME/bayerz` when absolute, else `~/.config/bayerz`.
    const xdg: ?[]const u8 = if (env.get("XDG_CONFIG_HOME")) |x| (if (x.len > 0 and x[0] == '/') try std.fs.path.join(arena, &.{ x, "bayerz" }) else null) else null;
    const config_dir = xdg orelse if (env.get("HOME")) |h| (if (h.len > 0) try std.fs.path.join(arena, &.{ h, ".config", "bayerz" }) else null) else null;
    return darkroom.app.main(init.gpa, init.io, .{
        .wayland_display = env.get("WAYLAND_DISPLAY"),
        .xdg_runtime_dir = env.get("XDG_RUNTIME_DIR"),
        .dbus_session_bus_address = env.get("DBUS_SESSION_BUS_ADDRESS"),
        .home = env.get("HOME"),
        .config_dir = config_dir,
    }, args[2], args[3..]);
}
