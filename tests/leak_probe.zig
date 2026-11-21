//! Leaks on purpose, to prove that `core.ProcessAllocator` turns a leak into exit code 70.
//! Run by `zig build memcheck` in builds with runtime safety; never installed.

const std = @import("std");
const core = @import("bz_core");

pub fn main(init: std.process.Init) !u8 {
    var process_allocator: core.ProcessAllocator = .init(init.gpa);
    defer process_allocator.finish();
    _ = try process_allocator.allocator().alloc(u8, 1); // the deliberate leak
    return 0;
}
