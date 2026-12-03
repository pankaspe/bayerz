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
    return darkroom.app.main(init.gpa, init.io, .{
        .wayland_display = env.get("WAYLAND_DISPLAY"),
        .xdg_runtime_dir = env.get("XDG_RUNTIME_DIR"),
        .dbus_session_bus_address = env.get("DBUS_SESSION_BUS_ADDRESS"),
        .home = env.get("HOME"),
    }, args[2], args[3..]);
}
