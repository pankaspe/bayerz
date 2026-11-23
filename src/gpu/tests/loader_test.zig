const std = @import("std");
const testing = std.testing;
const vk = @import("../vk.zig");
const loader = @import("../loader.zig");

/// Opens the loader; a machine with no Vulkan (or no driver) skips the test.
fn openOrSkip() !loader.Loader {
    return loader.Loader.open() catch |e| switch (e) {
        error.LoaderNotFound => return error.SkipZigTest,
        else => return e,
    };
}

fn createOrSkip(l: loader.Loader) !loader.Instance {
    const app: vk.ApplicationInfo = .{ .api_version = loader.api_version_1_2 };
    return l.createInstance(&.{ .p_application_info = &app }) catch |e| switch (e) {
        error.IncompatibleDriver, error.InitializationFailed => return error.SkipZigTest,
        else => return e,
    };
}

test "the loader opens and says its version" {
    var l = try openOrSkip();
    defer l.close();
    try testing.expect(try l.version() >= loader.makeApiVersion(0, 1, 1, 0));
}

test "an instance, its devices, and their properties" {
    var l = try openOrSkip();
    defer l.close();
    var instance = try createOrSkip(l);
    defer instance.destroy();
    const devices = try instance.physicalDevices(testing.allocator);
    defer testing.allocator.free(devices);
    for (devices) |d| {
        var props: vk.PhysicalDeviceProperties = undefined;
        instance.commands.getPhysicalDeviceProperties(d, &props);
        try testing.expect(props.api_version >= loader.makeApiVersion(0, 1, 0, 0));
        try testing.expect(std.mem.indexOfScalar(u8, &props.device_name, 0) != null);
    }
}

test "extension commands are looked up as optional" {
    var l = try openOrSkip();
    defer l.close();
    var instance = try createOrSkip(l);
    defer instance.destroy();
    // The extension was not enabled: the loader may still know the name, but the test only
    // asserts that asking never fails.
    _ = instance.commands.createDebugUtilsMessengerEXT;
}
