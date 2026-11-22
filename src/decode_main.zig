//! `bayerz-decode` entry point: the decoder helper, static and libc-free.
//! `bayerz-decode --serve` enters its sandbox, then answers requests on its standard input,
//! one end of a `SOCK_SEQPACKET` socket pair, until the other end closes.
//! `bayerz-decode --check NAME` enters the sandbox and tries something it forbids: it must
//! be killed (or, for the checks of one layer, see the attempt fail). For tests, and to check
//! the sandbox on a machine.

const std = @import("std");
const linux = std.os.linux;
const core = @import("bz_core");
const isolate = @import("bz_isolate");
const sandbox = isolate.sandbox;

/// Exit codes of the helper.
const ExitCode = enum(u8) {
    ok = 0,
    /// The channel failed, or a check found the sandbox open.
    failure = 1,
    usage = 2,
    /// The sandbox could not be entered: the helper does not serve unconfined.
    no_sandbox = sandbox.exit_no_sandbox,
};

pub fn main(init: std.process.Init) !u8 {
    var process_allocator: core.ProcessAllocator = .init(init.gpa);
    defer process_allocator.finish();

    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len == 2 and std.mem.eql(u8, args[1], "--serve")) {
        // Before anything starts a thread.
        _ = sandbox.enter(.{}) catch return @backingInt(ExitCode.no_sandbox);
        isolate.helper.serve(process_allocator.allocator(), init.io, .{ .fd = sandbox.channel_fd }) catch
            return @backingInt(ExitCode.failure);
        return @backingInt(ExitCode.ok);
    }
    if (args.len == 3 and std.mem.eql(u8, args[1], "--check")) {
        const check = std.meta.stringToEnum(Check, args[2]) orelse return @backingInt(ExitCode.usage);
        return @backingInt(runCheck(check));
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

/// What a check tries. Each one but the last three must be killed by seccomp (SIGSYS).
const Check = enum {
    open,
    stat,
    socket,
    exec,
    fork,
    exec_memory,
    write_channel,
    signal,
    /// Landlock alone: opening a directory must fail.
    landlock,
    /// The limits alone: more address space than allowed must fail, raising a limit too.
    limits,
    /// What the helper does (threads, payloads) must work in the full sandbox.
    allowed,
};

fn runCheck(check: Check) ExitCode {
    const layers: sandbox.Layers = switch (check) {
        .landlock => .{ .limits = false, .seccomp = false },
        .limits => .{ .landlock = false, .seccomp = false },
        else => .{},
    };
    const report = sandbox.enter(layers) catch return .no_sandbox;
    switch (check) {
        .open => _ = linux.openat(linux.AT.FDCWD, "/etc/passwd", .{}, 0),
        .stat => {
            var st: linux.Statx = undefined;
            _ = linux.statx(linux.AT.FDCWD, "/etc/passwd", linux.AT.EMPTY_PATH, .{ .SIZE = true }, &st);
        },
        .socket => _ = linux.socket(linux.AF.INET, linux.SOCK.STREAM, 0),
        .exec => _ = linux.execve("/bin/true", &.{null}, &.{null}),
        .fork => _ = linux.syscall5(.clone, @backingInt(linux.SIG.CHLD), 0, 0, 0, 0),
        .exec_memory => _ = linux.mmap(null, 4096, .{ .READ = true, .EXEC = true }, .{ .TYPE = .PRIVATE, .ANONYMOUS = true }, -1, 0),
        .write_channel => _ = linux.write(sandbox.channel_fd, "x", 1),
        .signal => _ = linux.kill(1, @fromBackingInt(@intCast(0))),
        .landlock => {
            if (report.landlock == null) return .failure;
            const rc = linux.openat(linux.AT.FDCWD, "/", .{ .DIRECTORY = true }, 0);
            return if (linux.errno(rc) == .ACCES) .ok else .failure;
        },
        .limits => {
            const too_much = linux.mmap(null, sandbox.max_address_space + 4096, .{ .READ = true }, .{ .TYPE = .PRIVATE, .ANONYMOUS = true, .NORESERVE = true }, -1, 0);
            if (linux.errno(too_much) == .SUCCESS) return .failure;
            const raise: linux.rlimit = .{ .cur = linux.RLIM.INFINITY, .max = linux.RLIM.INFINITY };
            if (linux.errno(linux.setrlimit(.NOFILE, &raise)) == .SUCCESS) return .failure;
            return .ok;
        },
        .allowed => return allowed(),
    }
    // Still alive: the sandbox let it through.
    return .failure;
}

/// Threads and a sealed payload, as serving does.
fn allowed() ExitCode {
    const Worker = struct {
        fn run(m: *isolate.SharedMemory) void {
            @memset(m.bytes, 7);
        }
    };
    var m = isolate.SharedMemory.create(1 << 20) catch return .failure;
    const t = std.Thread.spawn(.{}, Worker.run, .{&m}) catch return .failure;
    t.join();
    const fd = m.seal() catch return .failure;
    _ = linux.close(fd);
    return .ok;
}
