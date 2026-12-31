//! `bayerz` entry point: the CLI, and the darkroom's window (`bayerz darkroom`).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("bz_core");
const cli = @import("bz_cli");
const darkroom = @import("bz_darkroom");

const logging = darkroom.logging;

pub const std_options: std.Options = .{
    .logFn = logging.logFn,
    // A release has no symbols, but its unwind tables give a crash's addresses.
    .allow_stack_tracing = true,
    .enable_segfault_handler = std.debug.have_segfault_handling_support,
};

/// A panic goes to the darkroom's log, then ends the program as ever.
pub const panic = std.debug.FullPanic(onPanic);

fn onPanic(message: []const u8, first: ?usize) noreturn {
    @branchHint(.cold);
    logging.crashed(message, .{ .first = first orelse @returnAddress() });
    std.debug.defaultPanic(message, first orelse @returnAddress());
}

pub const debug = struct {
    /// So does a bad memory access.
    pub fn handleSegfault(address: ?usize, name: []const u8, context: ?std.debug.CpuContextPtr) noreturn {
        logging.crashed(name, .{ .fault = address, .context = context });
        std.debug.defaultHandleSegfault(address, name, context);
    }
};

/// What `bayerz darkroom` needs, kept for the CLI's call.
const Room = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    env: darkroom.app.Env,
    helper: []const u8,

    fn run(ctx: *const anyopaque, args: []const []const u8) u8 {
        const r: *const Room = @ptrCast(@alignCast(ctx));
        return darkroom.app.main(r.gpa, r.io, r.env, r.helper, args) catch |err| {
            std.log.err("darkroom: {t}", .{err});
            return 1;
        };
    }
};

/// Ctrl-C: the signal handler can reach only what is global.
var interrupt: cli.Interrupt = .{};

/// A command that can stop cleanly is told; a second Ctrl-C, or any other command, ends now.
fn interrupted() void {
    if (interrupt.armed.load(.acquire) and !interrupt.requested.swap(true, .acq_rel)) return;
    // Not `exit`: its handlers (the GPU driver's threads joined, stdio's locks) may wait on
    // what this interrupted.
    if (on_windows) std.os.windows.ntdll.RtlExitUserProcess(130) else std.c._exit(130);
}

const on_windows = builtin.os.tag == .windows;

/// Has the system call `interrupted` on Ctrl-C: a signal, or on Windows a thread of its own.
const catchInterrupt = if (on_windows) struct {
    extern "kernel32" fn SetConsoleCtrlHandler(handler: *const fn (u32) callconv(.winapi) c_int, add: c_int) callconv(.winapi) c_int;

    fn handler(event: u32) callconv(.winapi) c_int {
        const ctrl_c = 0;
        if (event != ctrl_c) return 0;
        interrupted();
        return 1;
    }

    fn set() void {
        _ = SetConsoleCtrlHandler(handler, 1);
    }
}.set else struct {
    fn handler(_: std.posix.SIG) callconv(.c) void {
        interrupted();
    }

    fn set() void {
        const action: std.posix.Sigaction = .{
            .handler = .{ .handler = handler },
            .mask = std.posix.sigemptyset(),
            .flags = 0,
        };
        std.posix.sigaction(.INT, &action, null);
    }
}.set;

pub fn main(init: std.process.Init) !u8 {
    catchInterrupt();

    var process_allocator: core.ProcessAllocator = .init(init.gpa);
    defer process_allocator.finish();
    const gpa = process_allocator.allocator();

    const args = try init.minimal.args.toSlice(init.arena.allocator());

    var out_buf: [4096]u8 = undefined;
    var err_buf: [1024]u8 = undefined;
    var out_file: std.Io.File.Writer = .init(.stdout(), init.io, &out_buf);
    var err_file: std.Io.File.Writer = .init(.stderr(), init.io, &err_buf);

    // A closed stdout or stderr (e.g. `bayerz ... | head`) is a plain failure: no stack trace,
    // nothing written to stderr behind the back of a `--json` caller.
    const failure = @backingInt(cli.ExitCode.failure);
    // RAW files are decoded by sandboxed helpers: `bayerz-decode`, installed next to `bayerz`.
    const dir = std.process.executableDirPathAlloc(init.io, init.arena.allocator()) catch return failure;
    const helper = std.Io.Dir.path.join(init.arena.allocator(), &.{ dir, "bayerz-decode" }) catch return failure;
    const exe = std.process.executablePathAlloc(init.io, init.arena.allocator()) catch return failure;
    const terminal = std.Io.File.stdout().isTty(init.io) catch false;
    var in_buf: [64 * 1024]u8 = undefined;
    var in_file: std.Io.File.Reader = .init(.stdin(), init.io, &in_buf);
    const temp_dir = init.environ_map.get("TMPDIR") orelse "/tmp";
    const config_dir: ?[]const u8 = if (init.environ_map.get("XDG_CONFIG_HOME")) |x| (if (x.len != 0 and x[0] == '/')
        std.Io.Dir.path.join(init.arena.allocator(), &.{ x, "bayerz" }) catch return failure
    else
        null) else null;
    const home_config: ?[]const u8 = if (config_dir == null) (if (init.environ_map.get("HOME")) |h| (if (h.len != 0)
        std.Io.Dir.path.join(init.arena.allocator(), &.{ h, ".config", "bayerz" }) catch return failure
    else
        null) else null) else null;
    const data_dir: ?[]const u8 = if (init.environ_map.get("XDG_DATA_HOME")) |x| (if (x.len != 0 and x[0] == '/')
        std.Io.Dir.path.join(init.arena.allocator(), &.{ x, "bayerz" }) catch return failure
    else
        null) else null;
    const home_data: ?[]const u8 = if (data_dir == null) (if (init.environ_map.get("HOME")) |h| (if (h.len != 0 and h[0] == '/')
        std.Io.Dir.path.join(init.arena.allocator(), &.{ h, ".local", "share", "bayerz" }) catch return failure
    else
        null) else null) else null;
    const cache_dir: ?[]const u8 = if (init.environ_map.get("XDG_CACHE_HOME")) |x| (if (x.len != 0 and x[0] == '/')
        std.Io.Dir.path.join(init.arena.allocator(), &.{ x, "bayerz" }) catch return failure
    else
        null) else null;
    const home_cache: ?[]const u8 = if (cache_dir == null) (if (init.environ_map.get("HOME")) |h| (if (h.len != 0 and h[0] == '/')
        std.Io.Dir.path.join(init.arena.allocator(), &.{ h, ".cache", "bayerz" }) catch return failure
    else
        null) else null) else null;
    const env = init.environ_map;
    const state_dir: ?[]const u8 = if (absolute(env.get("XDG_STATE_HOME"))) |x|
        std.Io.Dir.path.join(init.arena.allocator(), &.{ x, "bayerz" }) catch return failure
    else if (absolute(env.get("HOME"))) |h|
        std.Io.Dir.path.join(init.arena.allocator(), &.{ h, ".local", "state", "bayerz" }) catch return failure
    else
        null;
    const share = if (data_dir orelse home_data) |d| std.Io.Dir.path.dirname(d) else null;
    const source: @FieldType(cli.Setup, "update") = .{ .exe = exe, .data_home = share };
    const room: Room = .{ .gpa = gpa, .io = init.io, .helper = helper, .env = .{
        .desktop = .of(env),
        .home = env.get("HOME"),
        .config_dir = config_dir orelse home_config,
        .data_dir = data_dir orelse home_data,
        .cache_dir = cache_dir orelse home_cache,
        .state_dir = state_dir,
        .user = env.get("USER"),
        .update = source,
        .language = .ofEnvironment(env.get("LC_ALL"), env.get("LC_MESSAGES"), env.get("LANG"), env.get("LANGUAGE")),
    } };
    const code = cli.run(gpa, init.io, .{ .darkroom = .{ .ctx = &room, .run = Room.run }, .decoder = .{ .helper = helper }, .terminal = terminal, .interrupt = &interrupt, .in = &in_file.interface, .temp_dir = temp_dir, .config_dir = config_dir orelse home_config, .update = source }, args[1..], &out_file.interface, &err_file.interface) catch return failure;
    out_file.interface.flush() catch return failure;
    err_file.interface.flush() catch return failure;
    return @backingInt(code);
}

fn absolute(path: ?[]const u8) ?[]const u8 {
    const p = path orelse return null;
    return if (p.len > 0 and p[0] == '/') p else null;
}

test "the darkroom's help names every option its window takes" {
    const command = cli.commands.byName("darkroom").?;
    try std.testing.expectEqualStrings(darkroom.app.usage, command.usage);
    // Each line of the description fits the help's width, so it is never wrapped twice.
    var lines = std.mem.splitScalar(u8, command.description, '\n');
    while (lines.next()) |line| try std.testing.expect(line.len <= 80);
}
