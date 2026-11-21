//! `bayerz-decode` entry point: the sandboxed decoder helper (design_doc/architecture.md §6).
//! Static and libc-free. Until roadmap phase 2 it only reports its version.

const std = @import("std");
const core = @import("bz_core");

pub fn main(init: std.process.Init) !u8 {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var buf: [256]u8 = undefined;
    var out: std.Io.File.Writer = .init(.stdout(), init.io, &buf);
    if (args.len == 2 and std.mem.eql(u8, args[1], "--version")) {
        try out.interface.print("bayerz-decode {s}\n", .{core.version});
        try out.interface.flush();
        return 0;
    }
    return 2;
}
