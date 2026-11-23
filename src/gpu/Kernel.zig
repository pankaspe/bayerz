//! A compute kernel: a pipeline made from a SPIR-V blob, the descriptor set its buffers are
//! bound through (set 0, bindings 0..n, all storage buffers) and the size of its push
//! constants.

const std = @import("std");
const vk = @import("vk.zig");
const Context = @import("Context.zig");
const Buffer = @import("Buffer.zig");

const Kernel = @This();

pub const Description = struct {
    /// Storage buffers, at bindings 0 to `buffers - 1`.
    buffers: u32,
    /// Bytes of push constants (a multiple of 4).
    push_bytes: u32,
};

module: vk.ShaderModule,
set_layout: vk.DescriptorSetLayout,
layout: vk.PipelineLayout,
pipeline: vk.Pipeline,
pool: vk.DescriptorPool,
set: vk.DescriptorSet,
description: Description,

pub fn init(c: *const Context, spirv: []align(4) const u8, description: Description) Context.Error!Kernel {
    const cmd = &c.device.commands;
    const dev = c.device.handle;
    const gpa = c.gpa;

    var module: vk.ShaderModule = .null_handle;
    _ = try vk.check(cmd.createShaderModule(dev, &.{
        .code_size = spirv.len,
        .p_code = @ptrCast(spirv.ptr),
    }, null, &module));
    errdefer cmd.destroyShaderModule(dev, module, null);

    const bindings = try gpa.alloc(vk.DescriptorSetLayoutBinding, description.buffers);
    defer gpa.free(bindings);
    for (bindings, 0..) |*b, i| b.* = .{
        .binding = @intCast(i),
        .descriptor_type = .storage_buffer,
        .descriptor_count = 1,
        .stage_flags = .{ .compute = true },
    };
    var set_layout: vk.DescriptorSetLayout = .null_handle;
    _ = try vk.check(cmd.createDescriptorSetLayout(dev, &.{
        .binding_count = description.buffers,
        .p_bindings = bindings.ptr,
    }, null, &set_layout));
    errdefer cmd.destroyDescriptorSetLayout(dev, set_layout, null);

    const push_range: vk.PushConstantRange = .{ .stage_flags = .{ .compute = true }, .offset = 0, .size = description.push_bytes };
    var layout: vk.PipelineLayout = .null_handle;
    _ = try vk.check(cmd.createPipelineLayout(dev, &.{
        .set_layout_count = 1,
        .p_set_layouts = @ptrCast(&set_layout),
        .push_constant_range_count = @intFromBool(description.push_bytes > 0),
        .p_push_constant_ranges = @ptrCast(&push_range),
    }, null, &layout));
    errdefer cmd.destroyPipelineLayout(dev, layout, null);

    const create: vk.ComputePipelineCreateInfo = .{
        .stage = .{ .stage = .{ .compute = true }, .module = module, .p_name = "main" },
        .layout = layout,
    };
    var pipeline: vk.Pipeline = .null_handle;
    _ = try vk.check(cmd.createComputePipelines(dev, .null_handle, 1, @ptrCast(&create), null, @ptrCast(&pipeline)));
    errdefer cmd.destroyPipeline(dev, pipeline, null);

    const pool_size: vk.DescriptorPoolSize = .{ .type = .storage_buffer, .descriptor_count = description.buffers };
    var pool: vk.DescriptorPool = .null_handle;
    _ = try vk.check(cmd.createDescriptorPool(dev, &.{
        .max_sets = 1,
        .pool_size_count = 1,
        .p_pool_sizes = @ptrCast(&pool_size),
    }, null, &pool));
    errdefer cmd.destroyDescriptorPool(dev, pool, null);
    var set: vk.DescriptorSet = .null_handle;
    _ = try vk.check(cmd.allocateDescriptorSets(dev, &.{
        .descriptor_pool = pool,
        .descriptor_set_count = 1,
        .p_set_layouts = @ptrCast(&set_layout),
    }, @ptrCast(&set)));

    return .{
        .module = module,
        .set_layout = set_layout,
        .layout = layout,
        .pipeline = pipeline,
        .pool = pool,
        .set = set,
        .description = description,
    };
}

pub fn deinit(k: *Kernel, c: *const Context) void {
    const cmd = &c.device.commands;
    const dev = c.device.handle;
    cmd.destroyDescriptorPool(dev, k.pool, null);
    cmd.destroyPipeline(dev, k.pipeline, null);
    cmd.destroyPipelineLayout(dev, k.layout, null);
    cmd.destroyDescriptorSetLayout(dev, k.set_layout, null);
    cmd.destroyShaderModule(dev, k.module, null);
    k.* = undefined;
}

/// Points binding i at `buffers[i]`, whole. The kernel must not be running.
pub fn bind(k: *Kernel, c: *const Context, buffers: []const Buffer) Context.Error!void {
    if (buffers.len != k.description.buffers) return error.TooManyBuffers;
    var infos: [max_buffers]vk.DescriptorBufferInfo = undefined;
    var writes: [max_buffers]vk.WriteDescriptorSet = undefined;
    if (buffers.len > max_buffers) return error.TooManyBuffers;
    for (buffers, 0..) |b, i| {
        infos[i] = .{ .buffer = b.handle, .offset = 0, .range = vk.whole_size };
        writes[i] = .{
            .dst_set = k.set,
            .dst_binding = @intCast(i),
            .descriptor_count = 1,
            .descriptor_type = .storage_buffer,
            .p_buffer_info = infos[i..].ptr,
        };
    }
    c.device.commands.updateDescriptorSets(c.device.handle, @intCast(buffers.len), &writes, 0, null);
}

const max_buffers = 8;

/// Runs the kernel over `groups` workgroups and waits for it to finish. `push` is the push
/// constants, as bytes.
pub fn dispatch(k: *const Kernel, c: *const Context, push: []const u8, groups: [3]u32) Context.Error!void {
    if (push.len != k.description.push_bytes) return error.WrongPushSize;
    const cmd = &c.device.commands;
    const dev = c.device.handle;

    var buffer: vk.CommandBuffer = .null_handle;
    _ = try vk.check(cmd.allocateCommandBuffers(dev, &.{
        .command_pool = c.pool,
        .level = .primary,
        .command_buffer_count = 1,
    }, @ptrCast(&buffer)));
    defer cmd.freeCommandBuffers(dev, c.pool, 1, @ptrCast(&buffer));

    _ = try vk.check(cmd.beginCommandBuffer(buffer, &.{ .flags = .{ .one_time_submit = true } }));
    cmd.cmdBindPipeline(buffer, .compute, k.pipeline);
    cmd.cmdBindDescriptorSets(buffer, .compute, k.layout, 0, 1, @ptrCast(&k.set), 0, null);
    if (push.len > 0) cmd.cmdPushConstants(buffer, k.layout, .{ .compute = true }, 0, @intCast(push.len), push.ptr);
    cmd.cmdDispatch(buffer, groups[0], groups[1], groups[2]);
    // What the kernel wrote is for the host to read next.
    const barrier: vk.MemoryBarrier = .{
        .src_access_mask = .{ .shader_write = true },
        .dst_access_mask = .{ .host_read = true },
    };
    cmd.cmdPipelineBarrier(buffer, .{ .compute_shader = true }, .{ .host = true }, .{}, 1, @ptrCast(&barrier), 0, null, 0, null);
    _ = try vk.check(cmd.endCommandBuffer(buffer));

    var fence: vk.Fence = .null_handle;
    _ = try vk.check(cmd.createFence(dev, &.{}, null, &fence));
    defer cmd.destroyFence(dev, fence, null);
    const submit: vk.SubmitInfo = .{ .command_buffer_count = 1, .p_command_buffers = @ptrCast(&buffer) };
    _ = try vk.check(cmd.queueSubmit(c.queue, 1, @ptrCast(&submit), fence));
    _ = try vk.check(cmd.waitForFences(dev, 1, @ptrCast(&fence), .true, std.math.maxInt(u64)));
}
