//! `bayerz-decode` entry point: the decoder helper, static and libc-free.
//! `bayerz-decode --serve` enters its sandbox, then answers requests on its standard input,
//! one end of a `SOCK_SEQPACKET` socket pair, until the other end closes.
//! `bayerz-decode --check NAME` enters the sandbox and tries something it forbids: it must
//! be killed (or, for the checks of one layer, see the attempt fail). For tests, and to check
//! the sandbox on a machine.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("bz_core");
const isolate = @import("bz_isolate");
const sandbox = isolate.sandbox;

/// Exit codes of the helper.
pub const ExitCode = enum(u8) {
    ok = 0,
    /// The channel failed, or a check found the sandbox open.
    failure = 1,
    usage = 2,
    /// The sandbox could not be entered: the helper does not serve unconfined.
    no_sandbox = isolate.protocol.exit_no_sandbox,
};

pub fn main(init: std.process.Init) !u8 {
    var process_allocator: core.ProcessAllocator = .init(init.gpa);
    defer process_allocator.finish();

    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len == 2 and std.mem.eql(u8, args[1], "--serve")) {
        // Before anything starts a thread.
        _ = sandbox.enter(.{}) catch return @backingInt(ExitCode.no_sandbox);
        isolate.helper.serve(process_allocator.allocator(), init.io, sandbox.channel()) catch
            return @backingInt(ExitCode.failure);
        return @backingInt(ExitCode.ok);
    }
    if (args.len == 3 and std.mem.eql(u8, args[1], "--check")) {
        return @backingInt(if (builtin.os.tag == .linux) @import("decode_checks.zig").run(args[2]) else ExitCode.no_sandbox);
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
