//! A helper's process as Bayerz sees it, on Linux: whether it ended, without waiting for it.

const std = @import("std");
const linux = @import("bz_core").linux;
const Id = std.process.Child.Id;

/// Whether the process `pid` has ended (still unreaped).
pub fn hasExited(pid: Id) bool {
    var info: linux.siginfo_t = std.mem.zeroes(linux.siginfo_t);
    const rc = linux.waitid(.PID, pid, &info, linux.W.EXITED | linux.W.NOHANG | linux.W.NOWAIT, null);
    return linux.errno(rc) != .SUCCESS or info.fields.common.first.piduid.pid != 0;
}

/// Ends `pid` at once; its status stays to be read.
pub fn kill(pid: Id) void {
    _ = linux.kill(pid, .KILL);
}

/// Leaves the core for `us` microseconds.
pub fn pause(us: u32) void {
    const step: linux.timespec = .{ .sec = us / std.time.us_per_s, .nsec = @as(isize, us % std.time.us_per_s) * std.time.ns_per_us };
    _ = linux.nanosleep(&step, null);
}

/// Whether `term` is the sandbox's doing: a system call it forbids.
pub fn killedBySandbox(term: std.process.Child.Term) bool {
    return term == .signal and term.signal == .SYS;
}
