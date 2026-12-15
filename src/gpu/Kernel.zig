//! A compute kernel: a pipeline made from a SPIR-V blob, the descriptor set its buffers are
//! bound through (set 0, bindings 0..n, all storage buffers) and the size of its push
//! constants.

const std = @import("std");
const vk = @import("vk.zig");
const Context = @import("Context.zig");
const Buffer = @import("Buffer.zig");
const Recording = @import("Recording.zig");

const Kernel = @This();

pub const Description = struct {
    /// Storage buffers, at bindings 0 to `buffers - 1`.
    buffers: u32,
    /// Bytes of push constants (a multiple of 4).
    push_bytes: u32,
    /// Descriptor sets: one per distinct group of buffers the kernel will be run with in the
    /// same recording (a kernel run twice on different buffers needs two).
    sets: u32 = 1,
    /// The worst time one workgroup takes on the reference device (a Radeon RX 6650 XT), in
    /// nanoseconds, rounded up: how a recording splits the work into batches.
    group_ns: u32 = 2,
};

module: vk.ShaderModule,
set_layout: vk.DescriptorSetLayout,
layout: vk.PipelineLayout,
pipeline: vk.Pipeline,
pool: vk.DescriptorPool,
/// `description.sets` descriptor sets, all of the same layout.
sets: []vk.DescriptorSet,
description: Description,
gpa: std.mem.Allocator,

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
        // Dispatches may start past workgroup 0 (`Recording.dispatch` splits big ones).
        .flags = .{ .dispatch_base = true },
        .stage = .{ .stage = .{ .compute = true }, .module = module, .p_name = "main" },
        .layout = layout,
    };
    var pipeline: vk.Pipeline = .null_handle;
    _ = try vk.check(cmd.createComputePipelines(dev, .null_handle, 1, @ptrCast(&create), null, @ptrCast(&pipeline)));
    errdefer cmd.destroyPipeline(dev, pipeline, null);

    if (description.sets == 0 or description.buffers > max_buffers) return error.TooManyBuffers;
    const pool_size: vk.DescriptorPoolSize = .{ .type = .storage_buffer, .descriptor_count = description.buffers * description.sets };
    var pool: vk.DescriptorPool = .null_handle;
    _ = try vk.check(cmd.createDescriptorPool(dev, &.{
        .max_sets = description.sets,
        .pool_size_count = 1,
        .p_pool_sizes = @ptrCast(&pool_size),
    }, null, &pool));
    errdefer cmd.destroyDescriptorPool(dev, pool, null);
    const layouts = try gpa.alloc(vk.DescriptorSetLayout, description.sets);
    defer gpa.free(layouts);
    @memset(layouts, set_layout);
    const sets = try gpa.alloc(vk.DescriptorSet, description.sets);
    errdefer gpa.free(sets);
    _ = try vk.check(cmd.allocateDescriptorSets(dev, &.{
        .descriptor_pool = pool,
        .descriptor_set_count = description.sets,
        .p_set_layouts = layouts.ptr,
    }, sets.ptr));

    return .{
        .module = module,
        .set_layout = set_layout,
        .layout = layout,
        .pipeline = pipeline,
        .pool = pool,
        .sets = sets,
        .description = description,
        .gpa = gpa,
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
    k.gpa.free(k.sets);
    k.* = undefined;
}

/// Points binding i of descriptor set `set` at `buffers[i]`, whole. The set must not be in a
/// recording that has not run yet.
pub fn bind(k: *Kernel, c: *const Context, set: u32, buffers: []const Buffer) Context.Error!void {
    if (set >= k.sets.len) return error.NoSuchSet;
    if (buffers.len != k.description.buffers) return error.TooManyBuffers;
    var infos: [max_buffers]vk.DescriptorBufferInfo = undefined;
    var writes: [max_buffers]vk.WriteDescriptorSet = undefined;
    for (buffers, 0..) |b, i| {
        infos[i] = .{ .buffer = b.handle, .offset = 0, .range = vk.whole_size };
        writes[i] = .{
            .dst_set = k.sets[set],
            .dst_binding = @intCast(i),
            .descriptor_count = 1,
            .descriptor_type = .storage_buffer,
            .p_buffer_info = infos[i..].ptr,
        };
    }
    c.device.commands.updateDescriptorSets(c.device.handle, @intCast(buffers.len), &writes, 0, null);
}

const max_buffers = 8;

/// Runs the kernel once, on set 0, and waits for it to finish: a recording of one command.
pub fn dispatch(k: *const Kernel, c: *const Context, push: []const u8, groups: [3]u32) Context.Error!void {
    var r = try Recording.begin(c);
    r.dispatch(k, 0, push, groups) catch |e| {
        r.deinit();
        return e;
    };
    try r.submit();
}
