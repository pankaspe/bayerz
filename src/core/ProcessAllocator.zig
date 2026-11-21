//! The allocator an executable hands to its code. In Debug builds it checks for leaks and
//! `finish` exits the process with `exit_code_leak` when anything leaked, so a leak can never
//! go unnoticed by a script or a build step. In other builds it is the process allocator.
//!
//! Usage, in `main`:
//!     var process_allocator: ProcessAllocator = .init(init.gpa);
//!     defer process_allocator.finish();
//!     const gpa = process_allocator.allocator();

const std = @import("std");
const builtin = @import("builtin");
const ProcessAllocator = @This();

/// Exit code of a Debug process that leaked memory (EX_SOFTWARE from sysexits.h).
pub const exit_code_leak = 70;

const checking = builtin.mode == .debug;

debug: if (checking) std.heap.DebugAllocator(.{}) else void,
fallback: std.mem.Allocator,

pub fn init(fallback: std.mem.Allocator) ProcessAllocator {
    return .{ .debug = if (checking) .init else {}, .fallback = fallback };
}

pub fn allocator(self: *ProcessAllocator) std.mem.Allocator {
    return if (checking) self.debug.allocator() else self.fallback;
}

/// Reports leaks (Debug only) and exits with `exit_code_leak` if there were any.
pub fn finish(self: *ProcessAllocator) void {
    if (checking and self.debug.deinit() == .leak) std.process.exit(exit_code_leak);
}
