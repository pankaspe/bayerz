//! A shared library opened at run time: `std.DynLib` where it exists, the Win32 loader on
//! Windows (std has none there).

const std = @import("std");
const builtin = @import("builtin");

pub const Library = if (builtin.os.tag == .windows) WindowsLibrary else PosixLibrary;

/// The names the Vulkan loader goes by on this system, most specific first.
pub const vulkan_names: []const [:0]const u8 = if (builtin.os.tag == .windows)
    &.{"vulkan-1.dll"}
else
    &.{ "libvulkan.so.1", "libvulkan.so" };

const PosixLibrary = struct {
    lib: std.DynLib,

    pub fn open(name: [:0]const u8) error{NotFound}!PosixLibrary {
        return .{ .lib = std.DynLib.open(name) catch return error.NotFound };
    }

    pub fn close(l: *PosixLibrary) void {
        l.lib.close();
    }

    pub fn lookup(l: *PosixLibrary, comptime T: type, name: [:0]const u8) ?T {
        return l.lib.lookup(T, name);
    }
};

const WindowsLibrary = struct {
    module: *anyopaque,

    const win = struct {
        /// Only System32: never the current or the program's folder, where a planted DLL of
        /// the same name would be picked first.
        const load_library_search_system32: u32 = 0x0000_0800;
        extern "kernel32" fn LoadLibraryExW(name: [*:0]const u16, file: ?*anyopaque, flags: u32) callconv(.winapi) ?*anyopaque;
        extern "kernel32" fn GetProcAddress(module: *anyopaque, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
        extern "kernel32" fn FreeLibrary(module: *anyopaque) callconv(.winapi) i32;
    };

    pub fn open(name: [:0]const u8) error{NotFound}!WindowsLibrary {
        var wide: [64:0]u16 = undefined;
        if (name.len > wide.len) return error.NotFound;
        for (name, 0..) |c, i| wide[i] = c;
        wide[name.len] = 0;
        const module = win.LoadLibraryExW(&wide, null, win.load_library_search_system32) orelse return error.NotFound;
        return .{ .module = module };
    }

    pub fn close(l: *WindowsLibrary) void {
        _ = win.FreeLibrary(l.module);
    }

    pub fn lookup(l: *WindowsLibrary, comptime T: type, name: [:0]const u8) ?T {
        return @ptrCast(win.GetProcAddress(l.module, name.ptr) orelse return null);
    }
};
