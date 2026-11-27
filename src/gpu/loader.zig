//! The Vulkan loader, opened at run time (the program does not link to it, so a machine with
//! no Vulkan runs on the CPU), and the command tables of an instance and of a device.

const std = @import("std");
const vk = @import("vk.zig");
const Library = @import("library.zig").Library;
const vulkan_names = @import("library.zig").vulkan_names;

pub const Error = error{
    /// No Vulkan loader on this machine.
    LoaderNotFound,
    /// The loader has no `vkGetInstanceProcAddr`, or a command the program needs is missing.
    MissingCommand,
} || vk.Error;

pub fn makeApiVersion(variant: u3, major: u7, minor: u10, patch: u12) u32 {
    return @as(u32, variant) << 29 | @as(u32, major) << 22 | @as(u32, minor) << 12 | patch;
}

/// Vulkan 1.2: the version whose features the kernels rely on (buffer addresses, 8 and 16 bit
/// storage, timeline semaphores).
pub const api_version_1_2 = makeApiVersion(0, 1, 2, 0);

/// Fills a table of commands, field by field, through `lookup`. The table's `names` say what
/// to ask for; a field that is an optional gets `null` when the command is absent.
fn loadTable(comptime T: type, context: anytype, comptime lookup: fn (@TypeOf(context), [:0]const u8) ?vk.PfnVoidFunction) error{MissingCommand}!T {
    const info = @typeInfo(T).@"struct";
    comptime std.debug.assert(info.field_names.len == T.names.len);
    var table: T = undefined;
    inline for (info.field_names, info.field_types, T.names) |field, Field, name| {
        const found = lookup(context, name);
        switch (@typeInfo(Field)) {
            .optional => |o| @field(table, field) = if (found) |f| @as(o.child, @ptrCast(f)) else null,
            else => @field(table, field) = @as(Field, @ptrCast(found orelse return error.MissingCommand)),
        }
    }
    return table;
}

pub const Loader = struct {
    lib: Library,
    base: vk.BaseCommands,

    /// Opens the system's Vulkan loader.
    pub fn open() Error!Loader {
        var lib: Library = for (vulkan_names) |name| {
            break Library.open(name) catch continue;
        } else return error.LoaderNotFound;
        errdefer lib.close();
        const get = lib.lookup(vk.PfnGetInstanceProcAddr, "vkGetInstanceProcAddr") orelse return error.MissingCommand;
        const base = try loadTable(vk.BaseCommands, get, lookupBase);
        return .{ .lib = lib, .base = base };
    }

    pub fn close(l: *Loader) void {
        l.lib.close();
        l.* = undefined;
    }

    fn lookupBase(get: vk.PfnGetInstanceProcAddr, name: [:0]const u8) ?vk.PfnVoidFunction {
        return get(.null_handle, name);
    }

    /// The highest Vulkan version the loader supports.
    pub fn version(l: Loader) Error!u32 {
        var v: u32 = 0;
        _ = try vk.check(l.base.enumerateInstanceVersion(&v));
        return v;
    }

    pub fn createInstance(l: Loader, info: *const vk.InstanceCreateInfo) Error!Instance {
        var handle: vk.Instance = .null_handle;
        _ = try vk.check(l.base.createInstance(info, null, &handle));
        const commands = loadTable(vk.InstanceCommands, InstanceLookup{ .get = l.base.getInstanceProcAddr, .instance = handle }, lookupInstance) catch |e| {
            if (l.base.getInstanceProcAddr(handle, "vkDestroyInstance")) |raw| {
                const f: vk.PfnDestroyInstance = @ptrCast(raw);
                f(handle, null);
            }
            return e;
        };
        return .{ .handle = handle, .commands = commands };
    }

    const InstanceLookup = struct {
        get: vk.PfnGetInstanceProcAddr,
        instance: vk.Instance,
    };

    fn lookupInstance(c: InstanceLookup, name: [:0]const u8) ?vk.PfnVoidFunction {
        return c.get(c.instance, name);
    }
};

pub const Instance = struct {
    handle: vk.Instance,
    commands: vk.InstanceCommands,

    pub fn destroy(i: *Instance) void {
        i.commands.destroyInstance(i.handle, null);
        i.* = undefined;
    }

    /// The physical devices, in the loader's order, in memory from `gpa`.
    pub fn physicalDevices(i: Instance, gpa: std.mem.Allocator) (Error || std.mem.Allocator.Error)![]vk.PhysicalDevice {
        var count: u32 = 0;
        _ = try vk.check(i.commands.enumeratePhysicalDevices(i.handle, &count, null));
        const list = try gpa.alloc(vk.PhysicalDevice, count);
        errdefer gpa.free(list);
        // A device may appear between the two calls: `incomplete` then means a shorter list.
        _ = try vk.check(i.commands.enumeratePhysicalDevices(i.handle, &count, list.ptr));
        return gpa.realloc(list, count);
    }

    pub fn createDevice(i: Instance, physical: vk.PhysicalDevice, info: *const vk.DeviceCreateInfo) Error!Device {
        var handle: vk.Device = .null_handle;
        _ = try vk.check(i.commands.createDevice(physical, info, null, &handle));
        const context: DeviceLookup = .{ .get = i.commands.getDeviceProcAddr, .device = handle };
        const commands = loadTable(vk.DeviceCommands, context, lookupDevice) catch |e| {
            if (context.get(handle, "vkDestroyDevice")) |raw| {
                const f: vk.PfnDestroyDevice = @ptrCast(raw);
                f(handle, null);
            }
            return e;
        };
        return .{ .handle = handle, .commands = commands };
    }

    const DeviceLookup = struct {
        get: vk.PfnGetDeviceProcAddr,
        device: vk.Device,
    };

    fn lookupDevice(c: DeviceLookup, name: [:0]const u8) ?vk.PfnVoidFunction {
        return c.get(c.device, name);
    }
};

pub const Device = struct {
    handle: vk.Device,
    commands: vk.DeviceCommands,

    pub fn destroy(d: *Device) void {
        d.commands.destroyDevice(d.handle, null);
        d.* = undefined;
    }
};
