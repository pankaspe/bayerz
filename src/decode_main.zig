//! `bayerz-decode` entry point: the sandboxed decoder helper (design_doc/architecture.md §6).
//! Static and libc-free. Until roadmap phase 2 it only reports its version.

const std = @import("std");
const core = @import("bz_core");

/// Exit codes of the helper. Its real protocol (phase 2) talks over a socket; these only
/// cover being started wrongly.
const ExitCode = enum(u8) {
    ok = 0,
    usage = 2,
};

pub fn main(init: std.process.Init) !u8 {
    var process_allocator: core.ProcessAllocator = .init(init.gpa);
    defer process_allocator.finish();

    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var buf: [256]u8 = undefined;
    var out: std.Io.File.Writer = .init(.stdout(), init.io, &buf);
    if (args.len == 2 and std.mem.eql(u8, args[1], "--version")) {
        try out.interface.print("bayerz-decode {s}\n", .{core.version});
        try out.interface.flush();
        return @backingInt(ExitCode.ok);
    }
    return @backingInt(ExitCode.usage);
}
