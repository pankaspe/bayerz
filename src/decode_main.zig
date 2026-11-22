//! `bayerz-decode` entry point: the decoder helper, static and libc-free.
//! `bayerz-decode --serve` answers requests on its standard input, which must be one end of
//! a `SOCK_SEQPACKET` socket pair, until the other end closes. Not sandboxed yet.

const std = @import("std");
const core = @import("bz_core");
const isolate = @import("bz_isolate");

/// Exit codes of the helper.
const ExitCode = enum(u8) {
    ok = 0,
    /// The channel failed (not a socket, or a system error).
    failure = 1,
    usage = 2,
};

pub fn main(init: std.process.Init) !u8 {
    var process_allocator: core.ProcessAllocator = .init(init.gpa);
    defer process_allocator.finish();

    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len == 2 and std.mem.eql(u8, args[1], "--serve")) {
        isolate.helper.serve(process_allocator.allocator(), init.io, .{ .fd = std.posix.STDIN_FILENO }) catch
            return @backingInt(ExitCode.failure);
        return @backingInt(ExitCode.ok);
    }
    var buf: [256]u8 = undefined;
    var out: std.Io.File.Writer = .init(.stdout(), init.io, &buf);
    if (args.len == 2 and std.mem.eql(u8, args[1], "--version")) {
        try out.interface.print("bayerz-decode {s}\n", .{core.version});
        try out.interface.flush();
        return @backingInt(ExitCode.ok);
    }
    return @backingInt(ExitCode.usage);
}
