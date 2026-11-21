//! The allocator an executable hands to its code. In builds with runtime safety (debug and
//! safe) it checks for leaks and `finish` exits the process with `exit_code_leak` when
//! anything leaked, so a leak can never go unnoticed by a script or a build step. (std's own
//! leak report does not change the exit code, and valgrind does not see mmap-based
//! allocations.) In fast and small builds it is the process allocator.
//!
//! Usage, in `main`:
//!     var process_allocator: ProcessAllocator = .init(init.gpa);
//!     defer process_allocator.finish();
//!     const gpa = process_allocator.allocator();

const std = @import("std");
const ProcessAllocator = @This();

/// Exit code of a process that leaked memory (EX_SOFTWARE from sysexits.h).
pub const exit_code_leak = 70;

const checking = std.debug.runtime_safety;

debug: if (checking) std.heap.DebugAllocator(.{}) else void,
fallback: std.mem.Allocator,

/// `fallback` is used as is when leak checking is off.
pub fn init(fallback: std.mem.Allocator) ProcessAllocator {
    return .{ .debug = if (checking) .init else {}, .fallback = fallback };
}

/// The allocator to hand to the program.
pub fn allocator(self: *ProcessAllocator) std.mem.Allocator {
    return if (checking) self.debug.allocator() else self.fallback;
}

/// Reports leaks (safe builds only) and exits with `exit_code_leak` if there were any.
pub fn finish(self: *ProcessAllocator) void {
    if (checking and self.debug.deinit() == .leak) std.process.exit(exit_code_leak);
}
