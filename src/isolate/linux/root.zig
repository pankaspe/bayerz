//! What reading RAW files in a helper needs of Linux. `system.zig` says what each part promises.

pub const Channel = @import("Channel.zig");
pub const SharedMemory = @import("SharedMemory.zig");
pub const sandbox = @import("sandbox.zig");
pub const process = @import("process.zig");

const std = @import("std");
const linux = @import("bz_core").linux;

/// The file's length through its descriptor alone: the sandbox allows no call that takes a path.
pub fn fileLength(_: std.Io, file: std.Io.File) ?u64 {
    const end = linux.lseek(file.handle, 0, linux.SEEK.END);
    return if (linux.errno(end) == .SUCCESS) end else null;
}
