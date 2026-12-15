//! bz_gpu: Vulkan, with nothing but the system's loader. `vk` holds the bindings, generated
//! from the Khronos registry; `Loader` opens the loader at run time and builds instances and
//! devices with their command tables.

/// The bindings (`tools/vk_gen.zig` writes this file).
pub const vk = @import("vk.zig");

const loader = @import("loader.zig");
pub const Loader = loader.Loader;
pub const Instance = loader.Instance;
pub const Device = loader.Device;
pub const Error = loader.Error;
/// A Vulkan device for compute.
pub const Context = @import("Context.zig");
/// A buffer, on the host or on the device.
pub const Buffer = @import("Buffer.zig");
/// A buffer another process reaches as a dma-buf (Linux).
pub const DmaBuf = if (@import("builtin").os.tag == .linux) @import("DmaBuf.zig") else struct {};
/// A picture on the device.
pub const Image = @import("Image.zig");
/// A list of commands: kernels and copies, run in order.
pub const Recording = @import("Recording.zig");
/// The developing chain on the device.
pub const Pipeline = @import("Pipeline.zig");
/// Device memory shared out of a few big blocks.
pub const Memory = @import("Memory.zig");
/// A compute pipeline made from SPIR-V.
pub const Kernel = @import("Kernel.zig");
pub const makeApiVersion = loader.makeApiVersion;
pub const api_version_1_2 = loader.api_version_1_2;

test {
    _ = @import("tests/layout_test.zig");
    _ = @import("tests/loader_test.zig");
    _ = @import("block_allocator.zig");
    _ = @import("tests/compute_test.zig");
    _ = @import("tests/recording_test.zig");
    _ = @import("tests/memory_test.zig");
    _ = @import("tests/kernels_test.zig");
    _ = @import("tests/pipeline_test.zig");
    if (@import("builtin").os.tag == .linux) _ = @import("tests/dma_buf_test.zig");
}
