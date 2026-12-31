//! `bayerz-decode --check NAME`, on Linux: the sandbox entered, then something it forbids tried.

const std = @import("std");
const linux = @import("bz_core").linux;
const isolate = @import("bz_isolate");
const sandbox = isolate.sandbox;
const ExitCode = @import("decode_main.zig").ExitCode;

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

pub fn run(name: []const u8) ExitCode {
    const check = std.meta.stringToEnum(Check, name) orelse return .usage;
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
