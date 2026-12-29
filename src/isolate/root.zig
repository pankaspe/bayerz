//! bz_isolate: reading RAW files in a helper process and taking back only checked results.

const std = @import("std");

/// Fixed-layout encoding of plain values.
pub const wire = @import("wire.zig");
/// The messages between Bayerz and the helper.
pub const protocol = @import("protocol.zig");
/// Sealed shared memory for payloads (Linux).
pub const SharedMemory = @import("SharedMemory.zig");
/// A packet connection that carries file descriptors (Linux).
pub const Channel = @import("Channel.zig");
/// The helper's side: answering requests.
pub const helper = @import("helper.zig");
/// The helper's reading of a JPEG, in sRGB.
pub const picture = @import("picture.zig");
/// The helper's cage (Linux): limits, landlock, seccomp.
pub const sandbox = @import("sandbox.zig");
/// Bayerz's side: asking, and checking the answers.
pub const Isolation = @import("Isolation.zig");
/// Warm helper processes, timeouts, crash recovery.
pub const Pool = @import("Pool.zig");

test {
    std.testing.refAllDecls(@This());
}
