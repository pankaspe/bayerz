const std = @import("std");
const vk = @import("../vk.zig");

const expected = @import("layout.zon");

test "every structure is laid out as the C compiler lays it out" {
    @setEvalBranchQuota(100_000);
    inline for (expected) |row| {
        const T = @field(vk, row.name);
        try std.testing.expectEqual(@as(usize, row.size), @sizeOf(T));
        const names = @typeInfo(T).@"struct".field_names;
        try std.testing.expectEqual(row.offsets.len, names.len);
        inline for (names, row.offsets) |name, offset| {
            try std.testing.expectEqual(@as(usize, offset), @offsetOf(T, name));
        }
    }
}

test "the table covers what the renderer fills in" {
    const names = [_][]const u8{ "InstanceCreateInfo", "DeviceCreateInfo", "BufferCreateInfo", "ComputePipelineCreateInfo", "SubmitInfo", "PhysicalDeviceVulkan12Features" };
    inline for (names) |name| {
        var found = false;
        inline for (expected) |row| found = found or std.mem.eql(u8, row.name, name);
        try std.testing.expect(found);
    }
}

test "flags are the integers the driver reads, and structures know their type" {
    try std.testing.expectEqual(@as(u32, 1 << 5 | 1 << 1), @as(u32, @bitCast(vk.BufferUsageFlags{ .storage_buffer = true, .transfer_dst = true })));
    try std.testing.expectEqual(@as(u32, 1 << 5), @as(u32, @bitCast(vk.ShaderStageFlags{ .compute = true })));
    try std.testing.expectEqual(vk.StructureType.buffer_create_info, (vk.BufferCreateInfo{ .size = 0, .usage = .{}, .sharing_mode = .exclusive }).s_type);
    try std.testing.expectEqual(@as(u32, 1), @backingInt(vk.Bool32.true));
}

test "failure codes become errors, the others pass through" {
    try std.testing.expectEqual(vk.Result.success, try vk.check(.success));
    try std.testing.expectEqual(vk.Result.timeout, try vk.check(.timeout));
    try std.testing.expectError(error.OutOfHostMemory, vk.check(.error_out_of_host_memory));
    try std.testing.expectError(error.DeviceLost, vk.check(.error_device_lost));
    try std.testing.expectError(error.Unexpected, vk.check(@fromBackingInt(@intCast(-424242))));
}
