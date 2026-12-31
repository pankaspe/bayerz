//! The helper's cage, on Linux. Entered once, before any thread starts, and never left:
//! 1. resource limits: address space, file size, open files; no core dumps;
//! 2. no new privileges (no setuid gain through exec, which is denied anyway);
//! 3. landlock: no filesystem access at all, no TCP, no signals or abstract sockets outside;
//! 4. seccomp: an allowlist of the system calls the helper makes, some with their arguments
//!    checked; any other call kills the process.
//!
//! The helper is built without libc, so the allowlist is exactly the calls of our own code
//! and the standard library, measured with strace on the real helper.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("bz_core");
const linux = core.linux;
const protocol = @import("../protocol.zig");
const Channel = @import("Channel.zig");

pub const Error = error{
    /// Not a platform the sandbox knows.
    Unsupported,
    /// The kernel refused a step; the helper must not serve unconfined.
    Refused,
};

/// What the sandbox could enforce.
pub const Report = struct {
    /// Landlock ABI version in force; null when the kernel has no landlock (seccomp still
    /// denies every call that opens a file or a socket).
    landlock: ?u32,
};

/// Layers to enter; all of them by default. Checks enter fewer to observe one alone.
pub const Layers = struct {
    limits: bool = true,
    landlock: bool = true,
    seccomp: bool = true,
};

/// Descriptor the helper serves on.
pub const channel_fd: linux.fd_t = 0;

/// The channel the helper serves on.
pub fn channel() Channel {
    return .{ .fd = channel_fd };
}

/// Closes every descriptor but the channel and stderr, then enters `layers`. Call before
/// any other thread exists: landlock binds only the calling thread.
pub fn enter(layers: Layers) Error!Report {
    if (!supported) return error.Unsupported;
    // Inherited descriptors are capabilities the helper must not have.
    try ok(linux.close_range(1, 1, .{ .UNSHARE = false, .CLOEXEC = false }));
    try ok(linux.close_range(3, std.math.maxInt(linux.fd_t), .{ .UNSHARE = false, .CLOEXEC = false }));
    if (layers.limits) try setLimits();
    try ok(linux.prctl(@backingInt(linux.PR.SET_NO_NEW_PRIVS), 1, 0, 0, 0));
    var report: Report = .{ .landlock = null };
    if (layers.landlock) report.landlock = try enterLandlock();
    if (layers.seccomp) try enterSeccomp();
    return report;
}

pub const supported = builtin.os.tag == .linux and (builtin.cpu.arch == .x86_64 or builtin.cpu.arch == .aarch64);

fn ok(rc: usize) Error!void {
    if (linux.errno(rc) != .SUCCESS) return error.Refused;
}

// --- Resource limits

/// Largest payload a reply can need: every sample, every black table.
const max_payload: u64 = core.limits.max_samples * 2 + 3 * (@as(u64, core.limits.max_dimension) * 4 * 4);

/// The helper's address space: the file's region, the image, its copy into the payload and a
/// decoder's scratch as large as the image, plus room for thread stacks and the rest. A
/// 20 MP file needs less than a tenth of it.
pub const max_address_space: u64 = core.limits.max_file_size + 3 * max_payload + (1 << 30);

/// Open descriptors: the channel, stderr, a file being read, a payload, and a margin.
pub const max_open_files = 16;

fn setLimits() Error!void {
    const limits = [_]struct { linux.rlimit_resource, u64 }{
        .{ .AS, max_address_space },
        // Payloads are memory files: they count, nothing else is written.
        .{ .FSIZE, max_payload },
        .{ .NOFILE, max_open_files },
        .{ .CORE, 0 },
        .{ .MEMLOCK, 0 },
    };
    for (limits) |l| {
        const r: linux.rlimit = .{ .cur = l[1], .max = l[1] };
        try ok(linux.setrlimit(l[0], &r));
    }
}

// --- Landlock

const landlock = struct {
    const create_ruleset_version = 1 << 0;
    /// Filesystem rights by ABI version: each version adds the ones after the previous.
    const fs_v1: u64 = (1 << 13) - 1; // execute .. make_sym
    const fs_refer: u64 = 1 << 13; // v2
    const fs_truncate: u64 = 1 << 14; // v3
    const fs_ioctl_dev: u64 = 1 << 15; // v5
    const net_tcp: u64 = (1 << 0) | (1 << 1); // bind, connect: v4
    const scope_all: u64 = (1 << 0) | (1 << 1); // abstract unix sockets, signals: v6

    const RulesetAttr = extern struct {
        handled_access_fs: u64,
        handled_access_net: u64,
        scoped: u64,
    };
};

/// A domain that handles every right this kernel knows and grants none. Returns the ABI.
fn enterLandlock() Error!?u32 {
    const version_rc = linux.syscall3(.landlock_create_ruleset, 0, 0, landlock.create_ruleset_version);
    switch (linux.errno(version_rc)) {
        .SUCCESS => {},
        // Not built in, or disabled at boot.
        .NOSYS, .OPNOTSUPP => return null,
        else => return error.Refused,
    }
    const abi: u32 = @intCast(version_rc);
    var attr: landlock.RulesetAttr = .{ .handled_access_fs = landlock.fs_v1, .handled_access_net = 0, .scoped = 0 };
    if (abi >= 2) attr.handled_access_fs |= landlock.fs_refer;
    if (abi >= 3) attr.handled_access_fs |= landlock.fs_truncate;
    if (abi >= 5) attr.handled_access_fs |= landlock.fs_ioctl_dev;
    if (abi >= 4) attr.handled_access_net = landlock.net_tcp;
    if (abi >= 6) attr.scoped = landlock.scope_all;
    // Older kernels reject a structure larger than they know.
    const size: usize = if (abi >= 6) 24 else if (abi >= 4) 16 else 8;
    const fd_rc = linux.syscall3(.landlock_create_ruleset, @intFromPtr(&attr), size, 0);
    try ok(fd_rc);
    const fd: linux.fd_t = @intCast(fd_rc);
    defer _ = linux.close(fd);
    try ok(linux.syscall2(.landlock_restrict_self, @intCast(fd), 0));
    return abi;
}

// --- Seccomp

const Filter = extern struct {
    code: u16,
    jt: u8,
    jf: u8,
    k: u32,
};

const Program = extern struct {
    len: u16,
    filter: [*]const Filter,
};

const bpf = struct {
    const ld_w_abs = 0x20;
    const jeq_k = 0x15;
    const jge_k = 0x35;
    const jset_k = 0x45;
    const ret_k = 0x06;
};

/// Offsets in `struct seccomp_data`.
const data_nr = 0;
const data_arch = 4;
fn dataArg(n: u32) u32 {
    // The low half of the 64-bit argument (little-endian targets only).
    return 16 + 8 * n;
}

/// AUDIT_ARCH of this target: its ELF machine, 64-bit, little-endian. (std's `AUDIT.ARCH`
/// does not compile in 0.17.1.)
const audit_arch: u32 = switch (builtin.cpu.arch) {
    .x86_64 => 62 | 0x80000000 | 0x40000000,
    .aarch64 => 183 | 0x80000000 | 0x40000000,
    else => 0,
};

const ret_allow = linux.SECCOMP.RET.ALLOW;
const ret_kill = linux.SECCOMP.RET.KILL_PROCESS;

/// One rule: the call, and a condition on one argument (none: always allowed).
const Rule = struct {
    nr: linux.SYS,
    check: Check = .none,

    const Check = union(enum) {
        none,
        /// Argument `arg` equals `value`.
        equals: struct { arg: u32, value: u32 },
        /// Argument `arg` has every bit of `mask` set.
        has: struct { arg: u32, mask: u32 },
        /// Argument `arg` has no bit of `mask` set.
        lacks: struct { arg: u32, mask: u32 },
        /// Fails with ENOSYS instead of killing (callers fall back to another call).
        enosys,
    };
};

const prot_exec = 0x4;

/// The allowlist. Calls made only at start-up (before `enter`) are not in it.
const rules = [_]Rule{
    // The channel, on descriptor 0 only.
    .{ .nr = .recvmsg, .check = .{ .equals = .{ .arg = 0, .value = channel_fd } } },
    .{ .nr = .sendmsg, .check = .{ .equals = .{ .arg = 0, .value = channel_fd } } },
    // Reading the file it was given; its length by seeking (stat calls take paths).
    .{ .nr = .preadv },
    .{ .nr = .pread64 },
    .{ .nr = .lseek },
    // Payloads.
    .{ .nr = .memfd_create },
    .{ .nr = .ftruncate },
    .{ .nr = .fcntl, .check = .{ .equals = .{ .arg = 1, .value = linux.F.ADD_SEALS } } },
    .{ .nr = .close },
    // Memory, never executable.
    .{ .nr = .mmap, .check = .{ .lacks = .{ .arg = 2, .mask = prot_exec } } },
    .{ .nr = .mprotect, .check = .{ .lacks = .{ .arg = 2, .mask = prot_exec } } },
    .{ .nr = .munmap },
    .{ .nr = .mremap },
    .{ .nr = .madvise },
    // Threads of this process; never a new process.
    .{ .nr = .clone, .check = .{ .has = .{ .arg = 0, .mask = linux.CLONE.THREAD } } },
    .{ .nr = .clone3, .check = .enosys },
    .{ .nr = .set_tid_address },
    .{ .nr = .futex },
    .{ .nr = .sched_getaffinity },
    .{ .nr = .sched_yield },
    .{ .nr = .gettid },
    .{ .nr = .getpid },
    .{ .nr = .rt_sigprocmask },
    // The I/O layer restores its signal handlers on the way out.
    .{ .nr = .rt_sigaction },
    .{ .nr = .rt_sigreturn },
    .{ .nr = .sigaltstack },
    .{ .nr = .clock_gettime },
    .{ .nr = .exit },
    .{ .nr = .exit_group },
    // A panic's message, on stderr only.
    .{ .nr = .write, .check = .{ .equals = .{ .arg = 0, .value = 2 } } },
};

fn ruleLength(r: Rule) usize {
    return switch (r.check) {
        .none, .enosys => 1,
        .equals, .has, .lacks => 3,
    };
}

const program_len = blk: {
    var n: usize = 4; // arch check, load nr
    if (builtin.cpu.arch == .x86_64) n += 1; // x32 calls
    for (rules) |r| n += 2 + ruleLength(r); // load nr, compare, body
    break :blk n + 1; // default
};

fn stmt(code: u16, k: u32) Filter {
    return .{ .code = code, .jt = 0, .jf = 0, .k = k };
}

fn jump(code: u16, k: u32, jt: u8, jf: u8) Filter {
    return .{ .code = code, .jt = jt, .jf = jf, .k = k };
}

/// The filter: wrong architecture or ABI kills; each rule is "load nr; if not this call skip
/// the body; body ends in a return"; anything left kills.
fn program() [program_len]Filter {
    @setEvalBranchQuota(10_000);
    var p: [program_len]Filter = undefined;
    var n: usize = 0;
    p[n] = stmt(bpf.ld_w_abs, data_arch);
    n += 1;
    p[n] = jump(bpf.jeq_k, audit_arch, 1, 0);
    n += 1;
    p[n] = stmt(bpf.ret_k, ret_kill);
    n += 1;
    p[n] = stmt(bpf.ld_w_abs, data_nr);
    n += 1;
    if (builtin.cpu.arch == .x86_64) {
        // x32 numbers have bit 30 set: the same calls under other numbers.
        p[n] = jump(bpf.jge_k, 0x40000000, @intCast(program_len - n - 2), 0);
        n += 1;
    }
    for (rules) |r| {
        // An argument check overwrites the loaded number: every rule loads it again.
        p[n] = stmt(bpf.ld_w_abs, data_nr);
        n += 1;
        p[n] = jump(bpf.jeq_k, @intCast(@backingInt(r.nr)), 0, @intCast(ruleLength(r)));
        n += 1;
        switch (r.check) {
            .none => {
                p[n] = stmt(bpf.ret_k, ret_allow);
                n += 1;
            },
            .enosys => {
                p[n] = stmt(bpf.ret_k, @as(u32, linux.SECCOMP.RET.ERRNO) | @backingInt(linux.E.NOSYS));
                n += 1;
            },
            .equals => |c| {
                p[n] = stmt(bpf.ld_w_abs, dataArg(c.arg));
                p[n + 1] = jump(bpf.jeq_k, c.value, 0, 1);
                p[n + 2] = stmt(bpf.ret_k, ret_allow);
                n += 3;
            },
            .has => |c| {
                // jset: any bit; masks here are single bits.
                p[n] = stmt(bpf.ld_w_abs, dataArg(c.arg));
                p[n + 1] = jump(bpf.jset_k, c.mask, 0, 1);
                p[n + 2] = stmt(bpf.ret_k, ret_allow);
                n += 3;
            },
            .lacks => |c| {
                p[n] = stmt(bpf.ld_w_abs, dataArg(c.arg));
                p[n + 1] = jump(bpf.jset_k, c.mask, 1, 0);
                p[n + 2] = stmt(bpf.ret_k, ret_allow);
                n += 3;
            },
        }
        // A failed argument check falls through to the next rule's load, which matches no
        // other call (each call appears once) and so ends at the default.
    }
    p[n] = stmt(bpf.ret_k, ret_kill);
    n += 1;
    std.debug.assert(n == program_len);
    return p;
}

const filter = program();

comptime {
    // Jump offsets are 8 bits.
    if (program_len > 256) @compileError("seccomp program too long for its jumps");
}

comptime {
    // Each call appears once: a failed argument check must not reach a second rule for it.
    for (rules, 0..) |a, i| for (rules[i + 1 ..]) |b| if (a.nr == b.nr) @compileError("seccomp rule twice: " ++ @tagName(a.nr));
    if (builtin.cpu.arch == .x86_64 or builtin.cpu.arch == .aarch64) {} else if (supported) @compileError("seccomp rules unchecked for this architecture");
}

fn enterSeccomp() Error!void {
    const prog: Program = .{ .len = filter.len, .filter = &filter };
    // All threads (there should be none yet), atomically.
    try ok(linux.seccomp(linux.SECCOMP.SET_MODE_FILTER, linux.SECCOMP.FILTER_FLAG.TSYNC, &prog));
}

test "the filter is well formed" {
    // Every jump lands inside the program.
    for (filter, 0..) |f, k| {
        if (f.code == bpf.jeq_k or f.code == bpf.jge_k or f.code == bpf.jset_k) {
            try std.testing.expect(k + 1 + f.jt < filter.len);
            try std.testing.expect(k + 1 + f.jf < filter.len);
        }
    }
    try std.testing.expectEqual(@as(u32, ret_kill), filter[filter.len - 1].k);
}
