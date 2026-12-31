//! bz_isolate: reading RAW files in a helper process and taking back only checked results.

const std = @import("std");

const system = @import("system.zig");

/// Fixed-layout encoding of plain values.
pub const wire = @import("wire.zig");
/// The messages between Bayerz and the helper.
pub const protocol = @import("protocol.zig");
/// Sealed shared memory for payloads.
pub const SharedMemory = system.SharedMemory;
/// A packet connection that carries open files.
pub const Channel = system.Channel;
/// The helper's side: answering requests.
pub const helper = @import("helper.zig");
/// The helper's reading of a JPEG, in sRGB.
pub const picture = @import("picture.zig");
/// The helper's cage.
pub const sandbox = system.sandbox;
/// Bayerz's side: asking, and checking the answers.
pub const Isolation = @import("Isolation.zig");
/// Warm helper processes, timeouts, crash recovery.
pub const Pool = @import("Pool.zig");

test {
    std.testing.refAllDecls(@This());
    if (!sandbox.supported) _ = @import("unsupported.zig");
}
