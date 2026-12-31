//! A Vulkan device for compute, with no window: an instance (with the validation layer and
//! debug messages when asked and present), the best suited physical device, one compute queue.
//! Buffers and kernels are made from it (`Buffer.zig`, `Kernel.zig`). Two threads may use one
//! context at once (the window drawing, a picture developing): the queue, the memory and the
//! transfer buffers are each taken in turn, and each recording has a command pool of its own.

const std = @import("std");
const linux = @import("bz_core").linux;
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const vk = @import("vk.zig");
const loading = @import("loader.zig");
const kernels = @import("bz_kernels");
const Memory = @import("Memory.zig");
const Buffer = @import("Buffer.zig");
const Recording = @import("Recording.zig");

const Context = @This();

pub const Error = loading.Error || Allocator.Error || error{
    /// No device can run Bayerz's kernels (Vulkan 1.2 with 64-bit integers and buffer addresses).
    NoDevice,
    /// The device has no memory of the kind asked for.
    NoMemoryType,
    /// A kernel asked for more buffers than the descriptor pool of a kernel holds.
    TooManyBuffers,
    /// The push constants given are not the size the kernel was made with.
    WrongPushSize,
    /// A kernel has no descriptor set of that number.
    NoSuchSet,
    /// Vulkan has no buffers of size 0.
    EmptyBuffer,
    /// A transfer reaches past the end of its buffer.
    OutOfRange,
    /// A picture or a buffer over what the kernels address or what the device allows.
    TooLarge,
    /// The device cannot hand its memory to another process as a dma-buf.
    NoDmaBuf,
};

pub const Options = struct {
    /// Turn on the validation layer and print its messages. Default: in Debug builds.
    validation: bool = builtin.mode == .debug,
    /// Use the n-th device the loader lists instead of the best one.
    device_index: ?usize = null,
    /// Use this card when the machine has it and it can run the kernels, else the best one.
    card: ?CardId = null,
};

/// A model of graphics card, whatever driver runs it (the numbers `lspci -n` shows).
pub const CardId = struct { vendor: u32, device: u32 };

/// A device that can run the kernels.
pub const Card = struct {
    id: CardId,
    name_buf: [256]u8,
    /// The processor posing as a card (a software driver).
    software: bool,

    pub fn name(c: *const Card) []const u8 {
        return std.mem.sliceTo(&c.name_buf, 0);
    }

    fn of(p: *const vk.PhysicalDeviceProperties) Card {
        return .{ .id = idOf(p), .name_buf = p.device_name, .software = p.device_type == .cpu };
    }
};

/// Workgroups in one dimension a device must allow: one invocation per pixel of a 2^26-pixel
/// picture in workgroups of 64. A device that allows fewer than `kernels.gpu_max_pixels` needs
/// takes smaller pictures (`max_pixels`).
const min_groups: u32 = (1 << 26) / kernels.workgroup;

const validation_layer = "VK_LAYER_KHRONOS_validation";
/// Device extensions turned on when present: memory exported as a dma-buf file descriptor.
const dma_buf_extensions = [_]?[*:0]const u8{ "VK_KHR_external_memory_fd", "VK_EXT_external_memory_dma_buf" };
/// Only read: which DRM device this is.
const drm_extension = "VK_EXT_physical_device_drm";
const debug_extension = "VK_EXT_debug_utils";

gpa: Allocator,
loader: loading.Loader,
instance: loading.Instance,
debug: *DebugState,
messenger: vk.DebugUtilsMessengerEXT,
physical: vk.PhysicalDevice,
properties: vk.PhysicalDeviceProperties,
memory_properties: vk.PhysicalDeviceMemoryProperties,
device: loading.Device,
queue: vk.Queue,
queue_family: u32,
/// What two threads take in turn.
locks: *Locks,
/// The validation layer is on.
validation: bool,
/// Memory can be handed to other processes as dma-buf (Linux: a compositor shows it).
dma_buf: bool,
/// The device's DRM nodes, primary and render, as `dev_t` values, when the driver tells.
drm_nodes: [2]?u64,
/// The largest storage buffer and the largest single allocation the device allows.
max_buffer: u64,
max_allocation: u64,
/// The most pixels a picture developed on this device may have: `kernels.gpu_max_pixels`, or
/// fewer if the device dispatches fewer workgroups in one dimension.
max_pixels: u32 = kernels.gpu_max_pixels,
/// Where buffers get their memory.
memory: Memory,
/// Host memory that uploads go through, and cached memory that downloads come back through,
/// each made when first needed.
staging: ?Buffer,
readback: ?Buffer,
/// The work one batch of a recording may hold, in nanoseconds of the reference device (about a
/// hundred times that on a slow integrated GPU, well under a driver's patience): `batchFor`.
batch_ns: u64 = default_batch_ns,
/// Recordings of other threads wait between their batches while the window's thread makes a
/// frame (`Frame`): on one queue of a slow device, a frame behind a develop's batches waited
/// for them all (a second on an integrated GPU). A discrete card runs them fast enough.
yields_to_frames: bool = false,

pub const default_batch_ns: u64 = 1_000_000;

/// The size of the staging buffer: bigger transfers go through it in pieces.
pub const staging_size: u64 = 32 << 20;

/// The parts of a context threads share: each taken by one thread at a time.
pub const Locks = struct {
    queue: std.atomic.Mutex = .unlocked,
    memory: std.atomic.Mutex = .unlocked,
    /// The staging and readback buffers, for a whole transfer.
    transfer: std.atomic.Mutex = .unlocked,

    frame: Frame = .{},

    /// Waits for `m` (held briefly, or for one transfer), then holds it.
    pub fn hold(m: *std.atomic.Mutex) void {
        var spins: u32 = 0;
        while (!m.tryLock()) : (spins +|= 1) {
            // Another thread's whole transfer may be under way: no core kept busy for it.
            if (spins < 100) std.atomic.spinLoopHint() else if (spins < 200) std.Thread.yield() catch {} else nap(50 * std.time.ns_per_us);
        }
    }
};

/// Leaves the core for about `ns` nanoseconds.
pub fn nap(comptime ns: u32) void {
    switch (builtin.os.tag) {
        .linux => _ = linux.nanosleep(&.{ .sec = 0, .nsec = ns }, null),
        .windows => {
            // Relative, in 100 ns units; the system rounds it up to its timer's tick.
            const interval: std.os.windows.LARGE_INTEGER = -@as(i64, ns / 100);
            _ = std.os.windows.ntdll.NtDelayExecution(.FALSE, &interval);
        },
        else => std.Thread.yield() catch {},
    }
}

/// A frame being made: from the buffer asked for to its recording done, on one thread.
pub const Frame = struct {
    making: std.atomic.Value(bool) = .init(false),
    thread: std.atomic.Value(std.Thread.Id) = .init(0),
    /// Time recordings spent waiting for frames, ns, until `takeYielded`.
    yielded: std.atomic.Value(u64) = .init(0),

    /// The time waited for frames since the last call.
    pub fn takeYielded(f: *Frame) u64 {
        return f.yielded.swap(0, .acq_rel);
    }

    pub fn begin(f: *Frame) void {
        f.thread.store(std.Thread.getCurrentId(), .release);
        f.making.store(true, .release);
    }

    pub fn end(f: *Frame) void {
        f.making.store(false, .release);
    }

    /// A frame is being made on another thread than the caller's.
    pub fn waits(f: *const Frame) bool {
        return f.making.load(.acquire) and f.thread.load(.acquire) != std.Thread.getCurrentId();
    }
};

/// What the debug messenger counts, from whatever thread the driver calls it.
const DebugState = struct {
    errors: std.atomic.Value(u32) = .init(0),
    warnings: std.atomic.Value(u32) = .init(0),
};

fn onMessage(
    severity: vk.DebugUtilsMessageSeverityFlagBitsEXT,
    _: vk.DebugUtilsMessageTypeFlagsEXT,
    data: *const vk.DebugUtilsMessengerCallbackDataEXT,
    user: ?*anyopaque,
) callconv(.c) vk.Bool32 {
    const state: *DebugState = @ptrCast(@alignCast(user.?));
    const text = data.p_message orelse "(no message)";
    if (severity.@"error") {
        _ = state.errors.fetchAdd(1, .monotonic);
        std.log.err("vulkan: {s}", .{text});
    } else if (severity.warning) {
        _ = state.warnings.fetchAdd(1, .monotonic);
        std.log.warn("vulkan: {s}", .{text});
    }
    return .false;
}

pub fn init(gpa: Allocator, options: Options) Error!Context {
    var l = try loading.Loader.open();
    errdefer l.close();

    var has_layer = options.validation and try hasLayer(gpa, l, validation_layer);
    const has_debug = options.validation and try hasInstanceExtension(gpa, l, debug_extension);
    const layers = [_]?[*:0]const u8{validation_layer};
    const extensions = [_]?[*:0]const u8{debug_extension};
    const app: vk.ApplicationInfo = .{ .p_application_name = "bayerz", .api_version = loading.api_version_1_2 };

    const debug = try gpa.create(DebugState);
    errdefer gpa.destroy(debug);
    debug.* = .{};
    const locks = try gpa.create(Locks);
    errdefer gpa.destroy(locks);
    locks.* = .{};
    // Asking for debug messages at creation too, so the messages about the instance's own
    // creation are not lost.
    const messenger_info: vk.DebugUtilsMessengerCreateInfoEXT = .{
        .message_severity = .{ .warning = true, .@"error" = true },
        .message_type = .{ .general = true, .validation = true, .performance = true },
        .pfn_user_callback = onMessage,
        .p_user_data = debug,
    };
    var instance = while (true) {
        const made = l.createInstance(&.{
            .p_next = if (has_debug) &messenger_info else null,
            .p_application_info = &app,
            .enabled_layer_count = @intFromBool(has_layer),
            .pp_enabled_layer_names = &layers,
            .enabled_extension_count = @intFromBool(has_debug),
            .pp_enabled_extension_names = &extensions,
        });
        // A layer that is listed but cannot be loaded (a library built for another C library)
        // is not a reason to stop: go on without it.
        break made catch |e| if (e == error.LayerNotPresent and has_layer) {
            has_layer = false;
            continue;
        } else return e;
    };
    errdefer instance.destroy();

    var messenger: vk.DebugUtilsMessengerEXT = .null_handle;
    if (has_debug) {
        if (instance.commands.createDebugUtilsMessengerEXT) |create| {
            _ = try vk.check(create(instance.handle, &messenger_info, null, &messenger));
        }
    }
    errdefer if (messenger != .null_handle) instance.commands.destroyDebugUtilsMessengerEXT.?(instance.handle, messenger, null);

    const choice = try pickDevice(gpa, instance, options.device_index, options.card);

    // The kernels are compiled with 64-bit integers and buffer addresses in their capabilities:
    // the device must be asked for both.
    var features12: vk.PhysicalDeviceVulkan12Features = .{ .buffer_device_address = .true };
    const features2: vk.PhysicalDeviceFeatures2 = .{
        .p_next = &features12,
        .features = .{ .shader_int64 = .true },
    };
    const dma_buf = try hasDeviceExtension(gpa, instance, choice.physical, dma_buf_extensions[0]) and
        try hasDeviceExtension(gpa, instance, choice.physical, dma_buf_extensions[1]);
    const drm_nodes = if (try hasDeviceExtension(gpa, instance, choice.physical, drm_extension)) drmNodes(instance, choice.physical) else @as([2]?u64, @splat(null));
    const priority = [_]f32{1};
    const queue_info: vk.DeviceQueueCreateInfo = .{
        .queue_family_index = choice.family,
        .queue_count = 1,
        .p_queue_priorities = &priority,
    };
    var device = try instance.createDevice(choice.physical, &.{
        .p_next = &features2,
        .queue_create_info_count = 1,
        .p_queue_create_infos = @ptrCast(&queue_info),
        .enabled_extension_count = if (dma_buf) dma_buf_extensions.len else 0,
        .pp_enabled_extension_names = &dma_buf_extensions,
    });
    errdefer device.destroy();

    var queue: vk.Queue = .null_handle;
    device.commands.getDeviceQueue(device.handle, choice.family, 0, &queue);
    var memory_properties: vk.PhysicalDeviceMemoryProperties = undefined;
    instance.commands.getPhysicalDeviceMemoryProperties(choice.physical, &memory_properties);

    return .{
        .gpa = gpa,
        .loader = l,
        .instance = instance,
        .debug = debug,
        .messenger = messenger,
        .physical = choice.physical,
        .properties = choice.properties,
        .memory_properties = memory_properties,
        .device = device,
        .queue = queue,
        .queue_family = choice.family,
        .locks = locks,
        .validation = has_layer,
        .dma_buf = dma_buf and device.commands.getMemoryFdKHR != null,
        .drm_nodes = drm_nodes,
        .max_buffer = choice.properties.limits.max_storage_buffer_range,
        .max_allocation = choice.max_allocation,
        .max_pixels = maxPixels(choice.properties.limits.max_compute_work_group_count[0]),
        .memory = Memory.init(gpa),
        .staging = null,
        .readback = null,
        .batch_ns = batchFor(choice.properties.device_type),
        .yields_to_frames = choice.properties.device_type != .discrete_gpu,
    };
}

/// The most pixels a picture may have on a device that dispatches `groups` workgroups in one
/// dimension at most.
pub fn maxPixels(groups: u32) u32 {
    return @intCast(@min(@as(u64, groups) * kernels.workgroup, kernels.gpu_max_pixels));
}

/// The work a batch may hold on a device of `kind`: a discrete card runs it near the reference
/// device's speed; anything else may be a hundred times slower.
pub fn batchFor(kind: vk.PhysicalDeviceType) u64 {
    return if (kind == .discrete_gpu) 8 * default_batch_ns else default_batch_ns;
}

pub fn deinit(c: *Context) void {
    if (c.staging) |*s| s.deinit(c);
    if (c.readback) |*s| s.deinit(c);
    c.memory.deinit(c);
    c.device.destroy();
    if (c.messenger != .null_handle) c.instance.commands.destroyDebugUtilsMessengerEXT.?(c.instance.handle, c.messenger, null);
    c.instance.destroy();
    c.loader.close();
    c.gpa.destroy(c.debug);
    c.gpa.destroy(c.locks);
    c.* = undefined;
}

/// The device's name.
pub fn deviceName(c: *const Context) []const u8 {
    return std.mem.sliceTo(&c.properties.device_name, 0);
}

/// The card in use.
pub fn card(c: *const Context) Card {
    return .of(&c.properties);
}

/// The cards of this machine that can run the kernels, each model once, in the loader's order
/// (owned).
pub fn cards(c: *const Context, gpa: Allocator) Error![]Card {
    return cardsOf(gpa, c.instance);
}

/// `cards` with no context at hand: asks the loader, and lets it go.
pub fn listCards(gpa: Allocator) Error![]Card {
    var l = try loading.Loader.open();
    defer l.close();
    const app: vk.ApplicationInfo = .{ .p_application_name = "bayerz", .api_version = loading.api_version_1_2 };
    var instance = try l.createInstance(&.{ .p_application_info = &app });
    defer instance.destroy();
    return cardsOf(gpa, instance);
}

fn cardsOf(gpa: Allocator, instance: loading.Instance) Error![]Card {
    const devices = try instance.physicalDevices(gpa);
    defer gpa.free(devices);
    var out: std.ArrayList(Card) = .empty;
    errdefer out.deinit(gpa);
    next: for (devices) |d| {
        const choice = (try suitable(gpa, instance, d)) orelse continue;
        const found: Card = .of(&choice.properties);
        // Two drivers of one card, or two cards of one model.
        for (out.items) |x| if (std.meta.eql(x.id, found.id)) continue :next;
        try out.append(gpa, found);
    }
    return out.toOwnedSlice(gpa);
}

fn idOf(p: *const vk.PhysicalDeviceProperties) CardId {
    return .{ .vendor = p.vendor_id, .device = p.device_id };
}

/// Errors the validation layer reported since the context was made (always 0 without it).
pub fn validationErrors(c: *const Context) u32 {
    return c.debug.errors.load(.monotonic);
}

/// Warnings the validation layer reported since the context was made.
pub fn validationWarnings(c: *const Context) u32 {
    return c.debug.warnings.load(.monotonic);
}

/// Waits until the device has finished everything it was given.
pub fn waitIdle(c: *const Context) Error!void {
    Locks.hold(&c.locks.queue);
    defer c.locks.queue.unlock();
    _ = try vk.check(c.device.commands.deviceWaitIdle(c.device.handle));
}

/// The index of a memory type that `type_bits` allows, that has all of `required` and none of
/// `avoid`.
pub fn findMemoryType(c: *const Context, type_bits: u32, required: vk.MemoryPropertyFlags, avoid: vk.MemoryPropertyFlags) Error!u32 {
    const want: u32 = @bitCast(required);
    const unwanted: u32 = @bitCast(avoid);
    const props = &c.memory_properties;
    for (props.memory_types[0..props.memory_type_count], 0..) |t, i| {
        if (type_bits & (@as(u32, 1) << @intCast(i)) == 0) continue;
        const have: u32 = @bitCast(t.property_flags);
        if (have & want == want and have & unwanted == 0) return @intCast(i);
    }
    return error.NoMemoryType;
}

/// Starts a list of commands for the device.
pub fn record(c: *const Context) Error!Recording {
    return Recording.begin(c);
}

fn stagingBuffer(c: *Context) Error!*Buffer {
    if (c.staging == null) c.staging = try Buffer.init(c, staging_size, .{ .transfer_src = true, .transfer_dst = true }, .host);
    return &c.staging.?;
}

fn readbackBuffer(c: *Context) Error!*Buffer {
    if (c.readback == null) c.readback = try Buffer.init(c, staging_size, .{ .transfer_dst = true }, .readback);
    return &c.readback.?;
}

/// Writes `data` into `dst` at `offset`. A device buffer is filled by copies through the staging
/// buffer; returns when the data is there.
pub fn upload(c: *Context, dst: Buffer, offset: u64, data: []const u8) Error!void {
    if (offset + data.len > dst.size) return error.OutOfRange;
    if (dst.location != .device) {
        @memcpy(dst.bytes[@intCast(offset)..][0..data.len], data);
        return;
    }
    Locks.hold(&c.locks.transfer);
    defer c.locks.transfer.unlock();
    const stage = try c.stagingBuffer();
    var done: usize = 0;
    while (done < data.len) {
        const n: usize = @intCast(@min(stage.size, data.len - done));
        @memcpy(stage.bytes[0..n], data[done..][0..n]);
        var r = try c.record();
        errdefer r.deinit();
        try r.copy(stage.*, 0, dst, offset + done, n);
        try r.submit();
        done += n;
    }
}

/// Reads `out.len` bytes of `src` from `offset`, waiting for whatever the device was doing.
pub fn download(c: *Context, src: Buffer, offset: u64, out: []u8) Error!void {
    if (offset + out.len > src.size) return error.OutOfRange;
    if (src.location != .device) {
        @memcpy(out, src.bytes[@intCast(offset)..][0..out.len]);
        return;
    }
    Locks.hold(&c.locks.transfer);
    defer c.locks.transfer.unlock();
    const stage = try c.readbackBuffer();
    var done: usize = 0;
    while (done < out.len) {
        const n: usize = @intCast(@min(stage.size, out.len - done));
        var r = try c.record();
        errdefer r.deinit();
        try r.copy(src, offset + done, stage.*, 0, n);
        try r.submit();
        @memcpy(out[done..][0..n], stage.bytes[0..n]);
        done += n;
    }
}

// ---------------------------------------------------------------------------------------------

const Choice = struct {
    physical: vk.PhysicalDevice,
    properties: vk.PhysicalDeviceProperties,
    family: u32,
    max_allocation: u64,
};

fn pickDevice(gpa: Allocator, instance: loading.Instance, index: ?usize, wanted: ?CardId) Error!Choice {
    const devices = try instance.physicalDevices(gpa);
    defer gpa.free(devices);
    var best: ?Choice = null;
    var best_score: u32 = 0;
    for (devices, 0..) |d, i| {
        if (index) |only| if (only != i) continue;
        const choice = (try suitable(gpa, instance, d)) orelse continue;
        const score: u32 = if (wanted != null and std.meta.eql(wanted.?, idOf(&choice.properties))) 5 else switch (choice.properties.device_type) {
            .discrete_gpu => 4,
            .integrated_gpu => 3,
            .virtual_gpu => 2,
            else => 1,
        };
        if (score > best_score) {
            best = choice;
            best_score = score;
        }
    }
    return best orelse error.NoDevice;
}

/// The device with its compute queue family, or null if it cannot run the kernels.
fn suitable(gpa: Allocator, instance: loading.Instance, d: vk.PhysicalDevice) Error!?Choice {
    var props: vk.PhysicalDeviceProperties = undefined;
    instance.commands.getPhysicalDeviceProperties(d, &props);
    if (props.api_version < loading.api_version_1_2) return null;
    // The kernels cover a picture with one dimension of workgroups: a 2^26-pixel picture is
    // 2^20 of them (the specification promises 65 535; desktop drivers give far more).
    if (props.limits.max_compute_work_group_count[0] < min_groups) return null;

    var features12: vk.PhysicalDeviceVulkan12Features = .{};
    var features2: vk.PhysicalDeviceFeatures2 = .{ .p_next = &features12, .features = .{} };
    instance.commands.getPhysicalDeviceFeatures2(d, &features2);
    if (features2.features.shader_int64 != .true or features12.buffer_device_address != .true) return null;

    var count: u32 = 0;
    instance.commands.getPhysicalDeviceQueueFamilyProperties(d, &count, null);
    const families = try gpa.alloc(vk.QueueFamilyProperties, count);
    defer gpa.free(families);
    instance.commands.getPhysicalDeviceQueueFamilyProperties(d, &count, families.ptr);
    // The largest single allocation: Vulkan 1.1's properties.
    var props11 = std.mem.zeroes(vk.PhysicalDeviceVulkan11Properties);
    props11.s_type = .physical_device_vulkan_1_1_properties; // zeroes wiped the structure type
    var props2: vk.PhysicalDeviceProperties2 = .{ .p_next = &props11, .properties = undefined };
    instance.commands.getPhysicalDeviceProperties2(d, &props2);
    for (families[0..count], 0..) |f, i| {
        if (f.queue_flags.compute) return .{ .physical = d, .properties = props, .family = @intCast(i), .max_allocation = props11.max_memory_allocation_size };
    }
    return null;
}

fn hasLayer(gpa: Allocator, l: loading.Loader, name: []const u8) Error!bool {
    var count: u32 = 0;
    _ = try vk.check(l.base.enumerateInstanceLayerProperties(&count, null));
    const list = try gpa.alloc(vk.LayerProperties, count);
    defer gpa.free(list);
    _ = try vk.check(l.base.enumerateInstanceLayerProperties(&count, list.ptr));
    for (list[0..count]) |p| if (std.mem.eql(u8, std.mem.sliceTo(&p.layer_name, 0), name)) return true;
    return false;
}

fn hasDeviceExtension(gpa: Allocator, instance: loading.Instance, d: vk.PhysicalDevice, name: ?[*:0]const u8) Error!bool {
    var count: u32 = 0;
    _ = try vk.check(instance.commands.enumerateDeviceExtensionProperties(d, null, &count, null));
    const list = try gpa.alloc(vk.ExtensionProperties, count);
    defer gpa.free(list);
    _ = try vk.check(instance.commands.enumerateDeviceExtensionProperties(d, null, &count, list.ptr));
    for (list[0..count]) |p| if (std.mem.eql(u8, std.mem.sliceTo(&p.extension_name, 0), std.mem.span(name.?))) return true;
    return false;
}

/// The primary and render nodes of `d` as Linux's `dev_t` (glibc's `makedev`).
fn drmNodes(instance: loading.Instance, d: vk.PhysicalDevice) [2]?u64 {
    var drm: vk.PhysicalDeviceDrmPropertiesEXT = .{};
    var props2: vk.PhysicalDeviceProperties2 = .{ .p_next = &drm, .properties = undefined };
    instance.commands.getPhysicalDeviceProperties2(d, &props2);
    return .{
        if (drm.has_primary == .true) makeDev(drm.primary_major, drm.primary_minor) else null,
        if (drm.has_render == .true) makeDev(drm.render_major, drm.render_minor) else null,
    };
}

pub fn makeDev(major: i64, minor: i64) u64 {
    const ma: u64 = @bitCast(major);
    const mi: u64 = @bitCast(minor);
    return (ma & 0xfffff000) << 32 | (ma & 0xfff) << 8 | (mi & 0xffffff00) << 12 | (mi & 0xff);
}

fn hasInstanceExtension(gpa: Allocator, l: loading.Loader, name: []const u8) Error!bool {
    var count: u32 = 0;
    _ = try vk.check(l.base.enumerateInstanceExtensionProperties(null, &count, null));
    const list = try gpa.alloc(vk.ExtensionProperties, count);
    defer gpa.free(list);
    _ = try vk.check(l.base.enumerateInstanceExtensionProperties(null, &count, list.ptr));
    for (list[0..count]) |p| if (std.mem.eql(u8, std.mem.sliceTo(&p.extension_name, 0), name)) return true;
    return false;
}
