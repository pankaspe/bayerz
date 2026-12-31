//! What reading RAW files in a helper needs of the system, one folder per system behind the same
//! names. A system is supported when it has all four; until then `unsupported.zig` stands for it,
//! and no RAW file is read there: never one without the sandbox.
//!
//! - `Channel`: a private connection that carries whole packets, each with at most one `Handle`.
//!   What is not a packet of this kind is refused, and what came with it closed.
//! - `SharedMemory`: memory the helper fills and then gives up: once `seal`ed neither its size
//!   nor its content can change, and `receive` refuses any that still could.
//! - `sandbox`: `enter` leaves the helper its channel and stderr, no file, no network, no other
//!   process, and a limit on memory; or it fails, and the helper does not serve. `supported`
//!   says whether this system has one.
//! - `process`: whether a helper ended (without waiting for it), and ending it.

const builtin = @import("builtin");

const system = switch (builtin.os.tag) {
    .linux => @import("linux/root.zig"),
    else => @import("unsupported.zig"),
};

pub const Channel = system.Channel;
pub const SharedMemory = system.SharedMemory;
pub const sandbox = system.sandbox;
pub const process = system.process;
/// The length of an open file; asked in the sandbox too.
pub const fileLength = system.fileLength;

/// What a packet can carry: an open file or a region, as the system names it.
pub const Handle = SharedMemory.Handle;
