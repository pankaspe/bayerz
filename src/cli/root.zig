//! bz_cli: the command-line front-end. Contains no image logic: it parses arguments, dispatches to a command and reports the
//! outcome. Commands, global options and exit codes are each declared once, as data; usage,
//! help (text and JSON) and dispatch are derived from those declarations.

const std = @import("std");
const core = @import("bz_core");
const describe = @import("bz_describe");
const dist = @import("bz_dist");
const Writer = std.Io.Writer;
const Allocator = std.mem.Allocator;

/// The command table.
pub const commands = @import("commands.zig");

/// Process exit codes. Stable: scripts and agents rely on them. Adding one requires a
/// `meaning` (the switch below is exhaustive), so the help can never miss it.
pub const ExitCode = enum(u8) {
    ok = 0,
    failure = 1,
    usage = 2,
    invalid_input = 3,
    unsupported = 4,

    /// One line for the help: what the code means.
    pub fn meaning(code: ExitCode) []const u8 {
        return switch (code) {
            .ok => "success",
            .failure => "the operation failed (I/O, out of memory, ...)",
            .usage => "the command line could not be understood",
            .invalid_input => "an input file is malformed or damaged",
            .unsupported => "valid input that Bayerz does not handle (yet)",
        };
    }
};

/// Every exit code, in numeric order: what help and tests iterate.
pub const exit_codes: []const ExitCode = blk: {
    const names = @typeInfo(ExitCode).@"enum".field_names;
    var all: [names.len]ExitCode = undefined;
    for (names, &all) |name, *code| code.* = @field(ExitCode, name);
    const final = all;
    break :blk &final;
};

/// An exit code Bayerz never returns on purpose, documented in the help all the same.
pub const ReservedExitCode = struct {
    code: u8,
    meaning: []const u8,
};

/// Exit codes reserved for conditions outside a command's control.
pub const reserved_exit_codes = [_]ReservedExitCode{
    .{ .code = core.ProcessAllocator.exit_code_leak, .meaning = "a build with safety checks leaked memory (a bug in Bayerz)" },
};

comptime {
    // exit_codes is declared in ascending order, and reserved codes are never reused.
    for (exit_codes[1..], exit_codes[0 .. exit_codes.len - 1]) |code, previous| {
        if (@backingInt(code) <= @backingInt(previous)) @compileError("ExitCode values must ascend");
    }
    for (reserved_exit_codes) |reserved| {
        for (exit_codes) |code| {
            if (@backingInt(code) == reserved.code) @compileError("ExitCode reuses a reserved exit code");
        }
    }
}

/// A global option, accepted anywhere before `--`.
pub const GlobalOption = struct {
    /// Short form ("-h"), if any.
    short: ?[]const u8,
    /// Long form ("--help").
    long: []const u8,
    /// One line for the help.
    help: []const u8,
    /// The `Flags` field the option sets.
    flag: std.meta.FieldEnum(Flags),

    /// "-h, --help" or "    --json", for aligned help output.
    pub fn display(comptime o: GlobalOption) []const u8 {
        return if (o.short) |s| s ++ ", " ++ o.long else "    " ++ o.long;
    }
};

/// The global options, in help order.
pub const global_options = [_]GlobalOption{
    .{ .short = null, .long = "--json", .help = "machine-readable output: exactly one JSON document on stdout", .flag = .json },
    .{ .short = "-h", .long = "--help", .help = "show help (for a command when one is given)", .flag = .help },
    .{ .short = "-V", .long = "--version", .help = "print the version", .flag = .version },
};

/// Which global options were given.
pub const Flags = struct {
    json: bool = false,
    help: bool = false,
    version: bool = false,
};

/// Errors a command may return besides its exit code.
pub const Error = Writer.Error || Allocator.Error;

/// How RAW files are decoded.
pub const Decoder = union(enum) {
    /// In this process: tests, and platforms without a sandbox.
    in_process,
    /// By sandboxed helpers: the path of `bayerz-decode`.
    helper: []const u8,
};

/// Ctrl-C, as the process sees it. A command that can stop cleanly (a batch) `arm`s it: Ctrl-C
/// then only sets `requested`, and the command finishes what it started; otherwise Ctrl-C ends
/// the process as usual. The signal handler lives in `main`.
pub const Interrupt = struct {
    armed: std.atomic.Value(bool) = .init(false),
    requested: std.atomic.Value(bool) = .init(false),

    pub fn arm(i: *Interrupt) void {
        i.armed.store(true, .release);
    }

    pub fn disarm(i: *Interrupt) void {
        i.armed.store(false, .release);
    }

    pub fn isRequested(i: *const Interrupt) bool {
        return i.requested.load(.acquire);
    }
};

/// Where the CLI runs.
pub const Setup = struct {
    decoder: Decoder,
    /// `out` is a terminal: output for people may be laid out for the eye (aligned columns).
    terminal: bool = false,
    /// Ctrl-C (see `Interrupt`); null where there is none (tests may make their own).
    interrupt: ?*Interrupt = null,
    /// Standard input, for a command that reads requests (`mcp`); null: none.
    in: ?*std.Io.Reader = null,
    /// Where a command may put a file for a moment (`TMPDIR`).
    temp_dir: []const u8 = "/tmp",
    /// Bayerz's own folder of settings and presets (`$XDG_CONFIG_HOME/bayerz`, else
    /// `~/.config/bayerz`); null: there is none (tests, a process without a home).
    config_dir: ?[]const u8 = null,
    update: Update = .{},
    /// The darkroom's window; null: none in this build (tests).
    darkroom: ?Darkroom = null,
};

/// Runs the darkroom with the command's arguments; returns its exit code (2: usage).
pub const Darkroom = struct {
    ctx: *const anyopaque,
    run: *const fn (ctx: *const anyopaque, args: []const []const u8) u8,
};

/// What `bayerz update` needs from outside.
pub const Update = struct {
    /// The real path of the running `bayerz`; null: not known.
    exe: ?[]const u8 = null,
    /// The key releases must be signed with; null: none built in.
    key: ?dist.minisign.PublicKey = dist.release_key,
    /// Downloads; null: the network, over HTTPS.
    fetcher: ?dist.fetch.Fetcher = null,
    /// Where releases are published (`/latest/download/FILE`, `/download/vX.Y.Z/FILE`).
    releases_url: []const u8 = dist.releases_url,
};

/// What a command receives.
pub const Context = struct {
    gpa: Allocator,
    io: std.Io,
    decoder: Decoder,
    /// `out` is a terminal (see `Setup`).
    terminal: bool = false,
    interrupt: ?*Interrupt = null,
    in: ?*std.Io.Reader = null,
    temp_dir: []const u8 = "/tmp",
    config_dir: ?[]const u8 = null,
    update: Update = .{},
    darkroom: ?Darkroom = null,
    /// Normal output (stdout).
    out: *Writer,
    /// Human diagnostics (stderr); unused with `--json`.
    err: *Writer,
    /// `--json` was given: write one JSON document to `out`, nothing to `err`.
    json: bool,
    /// The command's own arguments, global options removed.
    args: []const []const u8,

    /// Reports a failure and returns `code`: a line on `err`, or with `--json` an error
    /// document on `out`: `{"error":{"code":"usage","message":"..."}}`. The message is
    /// truncated to 1 KiB; in JSON, bytes that are not valid UTF-8 become U+FFFD, so the
    /// document is always valid whatever the user typed.
    pub fn fail(ctx: *const Context, code: ExitCode, comptime fmt: []const u8, args: anytype) Writer.Error!ExitCode {
        std.debug.assert(code != .ok);
        var buf: [1024]u8 = undefined;
        var w: Writer = .fixed(&buf);
        w.print(fmt, args) catch {}; // a longer message is truncated
        const message = w.buffered();
        if (ctx.json) {
            var clean_buf: [buf.len * 3]u8 = undefined; // each byte becomes at most 3 (U+FFFD)
            const clean = toValidUtf8(message, &clean_buf);
            try std.json.Stringify.value(.{ .@"error" = .{ .code = @tagName(code), .message = clean } }, .{}, ctx.out);
            try ctx.out.writeByte('\n');
        } else {
            try ctx.err.print("bayerz: {s}\n", .{message});
        }
        return code;
    }
};

/// Bytes from a file or the command line, as valid UTF-8 without control characters.
pub const Text = describe.Text;
/// `bytes` as `Text`.
pub const text = describe.text;

/// Copies `bytes` into `out`, replacing every byte that is not part of a valid UTF-8 sequence
/// (including a sequence cut short at the end) with U+FFFD. `out` must be 3 × `bytes.len`.
fn toValidUtf8(bytes: []const u8, out: []u8) []const u8 {
    std.debug.assert(out.len >= bytes.len * 3);
    const replacement = "\u{FFFD}";
    var i: usize = 0;
    var n: usize = 0;
    while (i < bytes.len) {
        const len = std.unicode.utf8ByteSequenceLength(bytes[i]) catch 0;
        if (len != 0 and i + len <= bytes.len and std.unicode.utf8ValidateSlice(bytes[i..][0..len])) {
            @memcpy(out[n..][0..len], bytes[i..][0..len]);
            n += len;
            i += len;
        } else {
            @memcpy(out[n..][0..replacement.len], replacement);
            n += replacement.len;
            i += 1;
        }
    }
    return out[0..n];
}

/// Runs the CLI with `args` (without the program name). Normal output goes to `out`,
/// human diagnostics to `err`. Returns the exit code; only write failures are errors.
pub fn run(gpa: Allocator, io: std.Io, setup: Setup, args: []const []const u8, out: *Writer, err: *Writer) Writer.Error!ExitCode {
    var flags: Flags = .{};
    var ctx: Context = .{ .gpa = gpa, .io = io, .decoder = setup.decoder, .terminal = setup.terminal, .interrupt = setup.interrupt, .in = setup.in, .temp_dir = setup.temp_dir, .config_dir = setup.config_dir, .update = setup.update, .darkroom = setup.darkroom, .out = out, .err = err, .json = false, .args = &.{} };
    const rest = gpa.alloc([]const u8, args.len) catch return ctx.fail(.failure, "out of memory", .{});
    defer gpa.free(rest);
    ctx.args = parse(args, &flags, rest);
    ctx.json = flags.json;

    if (flags.version) {
        if (ctx.args.len != 0) return ctx.fail(.usage, "--version takes no command; use 'bayerz version'", .{});
        return dispatch(&ctx, commands.byName("version").?);
    }
    if (ctx.args.len == 0) return dispatch(&ctx, commands.byName("help").?); // plain `bayerz`

    const name = ctx.args[0];
    ctx.args = ctx.args[1..];
    const command = commands.byName(name) orelse {
        if (commands.closest(name)) |guess| {
            return ctx.fail(.usage, "unknown command '{s}'; did you mean '{s}'? (bayerz help)", .{ name, guess.name });
        }
        return ctx.fail(.usage, "unknown command '{s}' (bayerz help)", .{name});
    };
    if (flags.help) {
        ctx.args = &.{command.name};
        return dispatch(&ctx, commands.byName("help").?);
    }
    return dispatch(&ctx, command);
}

fn dispatch(ctx: *const Context, command: commands.Command) Writer.Error!ExitCode {
    return command.run(ctx) catch |e| switch (e) {
        error.OutOfMemory => ctx.fail(.failure, "out of memory", .{}),
        error.WriteFailed => error.WriteFailed,
    };
}

/// Moves global options (before `--`) from `args` into `flags`; the other arguments are
/// copied to `rest`, which must be as long as `args`. Returns the used part of `rest`.
fn parse(args: []const []const u8, flags: *Flags, rest: [][]const u8) []const []const u8 {
    var n: usize = 0;
    var options_done = false;
    next: for (args) |arg| {
        if (!options_done) {
            if (std.mem.eql(u8, arg, "--")) {
                options_done = true;
                continue;
            }
            inline for (global_options) |o| {
                const short_match = if (o.short) |s| std.mem.eql(u8, arg, s) else false;
                if (short_match or std.mem.eql(u8, arg, o.long)) {
                    @field(flags, @tagName(o.flag)) = true;
                    continue :next;
                }
            }
        }
        rest[n] = arg;
        n += 1;
    }
    return rest[0..n];
}

// --- Tests ---------------------------------------------------------------------------------

const testing = std.testing;

/// Runs the CLI and returns exit code, stdout and stderr (owned by the caller's buffers).
const Run = struct {
    code: ExitCode,
    out: []const u8,
    err: []const u8,
    out_buf: [32768]u8 = undefined,
    err_buf: [2048]u8 = undefined,
};

fn runForTest(r: *Run, args: []const []const u8) !void {
    var out: Writer = .fixed(&r.out_buf);
    var err: Writer = .fixed(&r.err_buf);
    r.code = try run(testing.allocator, testing.io, .{ .decoder = .in_process }, args, &out, &err);
    r.out = out.buffered();
    r.err = err.buffered();
}

fn expectJson(document: []const u8) !std.json.Parsed(std.json.Value) {
    return std.json.parseFromSlice(std.json.Value, testing.allocator, document, .{});
}

test "version: text and JSON, as command and as option" {
    var r: Run = undefined;
    for ([_][]const []const u8{ &.{"version"}, &.{"--version"}, &.{"-V"} }) |args| {
        try runForTest(&r, args);
        try testing.expectEqual(ExitCode.ok, r.code);
        try testing.expectEqualStrings("bayerz " ++ core.version ++ "\n", r.out);
        try testing.expectEqualStrings("", r.err);
    }
    try runForTest(&r, &.{ "version", "--json" });
    try testing.expectEqual(ExitCode.ok, r.code);
    const parsed = try expectJson(r.out);
    defer parsed.deinit();
    try testing.expectEqualStrings(core.version, parsed.value.object.get("version").?.string);
}

test "no arguments prints the help" {
    var r: Run = undefined;
    try runForTest(&r, &.{});
    try testing.expectEqual(ExitCode.ok, r.code);
    try testing.expect(std.mem.indexOf(u8, r.out, "Commands:") != null);
}

test "help lists every command, option and exit code" {
    var r: Run = undefined;
    for ([_][]const []const u8{ &.{"help"}, &.{"--help"}, &.{"-h"} }) |args| {
        try runForTest(&r, args);
        try testing.expectEqual(ExitCode.ok, r.code);
        for (commands.list) |c| try testing.expect(std.mem.indexOf(u8, r.out, c.name) != null);
        for (global_options) |o| try testing.expect(std.mem.indexOf(u8, r.out, o.long) != null);
        for (exit_codes) |code| try testing.expect(std.mem.indexOf(u8, r.out, code.meaning()) != null);
        for (reserved_exit_codes) |c| try testing.expect(std.mem.indexOf(u8, r.out, c.meaning) != null);
    }
}

test "help --json is a complete machine-readable description" {
    var r: Run = undefined;
    try runForTest(&r, &.{ "--json", "help" });
    try testing.expectEqual(ExitCode.ok, r.code);
    const parsed = try expectJson(r.out);
    defer parsed.deinit();
    const root = parsed.value.object;
    try testing.expectEqual(commands.list.len, root.get("commands").?.array.items.len);
    try testing.expectEqual(global_options.len, root.get("global_options").?.array.items.len);
    try testing.expectEqual(exit_codes.len + reserved_exit_codes.len, root.get("exit_codes").?.array.items.len);
}

test "help for one command, both ways" {
    var r: Run = undefined;
    try runForTest(&r, &.{ "help", "version" });
    try testing.expectEqual(ExitCode.ok, r.code);
    try testing.expect(std.mem.startsWith(u8, r.out, "Usage: bayerz version"));
    const by_command = try testing.allocator.dupe(u8, r.out);
    defer testing.allocator.free(by_command);
    try runForTest(&r, &.{ "version", "--help" });
    try testing.expectEqualStrings(by_command, r.out);

    try runForTest(&r, &.{ "help", "nope" });
    try testing.expectEqual(ExitCode.usage, r.code);
}

test "unknown command: suggestion, text and JSON error" {
    var r: Run = undefined;
    try runForTest(&r, &.{"verison"});
    try testing.expectEqual(ExitCode.usage, r.code);
    try testing.expectEqualStrings("bayerz: unknown command 'verison'; did you mean 'version'? (bayerz help)\n", r.err);
    try testing.expectEqualStrings("", r.out);

    try runForTest(&r, &.{ "--json", "frobnicate" });
    try testing.expectEqual(ExitCode.usage, r.code);
    try testing.expectEqualStrings("", r.err);
    const parsed = try expectJson(r.out);
    defer parsed.deinit();
    const e = parsed.value.object.get("error").?.object;
    try testing.expectEqualStrings("usage", e.get("code").?.string);
    try testing.expectEqualStrings("unknown command 'frobnicate' (bayerz help)", e.get("message").?.string);
}

test "arguments after -- are never options" {
    var r: Run = undefined;
    try runForTest(&r, &.{ "--", "--json" });
    try testing.expectEqual(ExitCode.usage, r.code);
    try testing.expect(std.mem.indexOf(u8, r.err, "unknown command '--json'") != null);
}

test "commands reject unexpected arguments" {
    var r: Run = undefined;
    try runForTest(&r, &.{ "version", "extra" });
    try testing.expectEqual(ExitCode.usage, r.code);
}

test "JSON errors stay valid JSON for any argument bytes" {
    var r: Run = undefined;
    // Not UTF-8 at all.
    try runForTest(&r, &.{ "--json", "\xffx" });
    try testing.expectEqual(ExitCode.usage, r.code);
    var parsed = try expectJson(r.out);
    var message = parsed.value.object.get("error").?.object.get("message").?.string;
    try testing.expectEqualStrings("unknown command '\u{FFFD}x' (bayerz help)", message);
    parsed.deinit();

    // Valid UTF-8, but long enough to be cut in the middle of a character.
    const long: [1200]u8 = @bitCast(@as([600][2]u8, @splat("é".*)));
    try runForTest(&r, &.{ "--json", &long });
    parsed = try expectJson(r.out);
    defer parsed.deinit();
    message = parsed.value.object.get("error").?.object.get("message").?.string;
    try testing.expect(std.unicode.utf8ValidateSlice(message));
    try testing.expect(message.len <= 1024 + 2);
}

test toValidUtf8 {
    var buf: [64]u8 = undefined;
    try testing.expectEqualStrings("abc", toValidUtf8("abc", &buf));
    try testing.expectEqualStrings("é", toValidUtf8("é", &buf));
    try testing.expectEqualStrings("a\u{FFFD}", toValidUtf8("a\xc3", &buf)); // cut sequence
    try testing.expectEqualStrings("\u{FFFD}\u{FFFD}", toValidUtf8("\xff\xfe", &buf));
    try testing.expectEqualStrings("\u{FFFD}", toValidUtf8("\xed\xa0\x80"[0..1], &buf));
}

test "--version with a command is a usage error" {
    var r: Run = undefined;
    try runForTest(&r, &.{ "--version", "help" });
    try testing.expectEqual(ExitCode.usage, r.code);
    try testing.expectEqualStrings("", r.out);
}

test "help for one command in JSON" {
    var r: Run = undefined;
    try runForTest(&r, &.{ "--json", "help", "version" });
    try testing.expectEqual(ExitCode.ok, r.code);
    const parsed = try expectJson(r.out);
    defer parsed.deinit();
    try testing.expectEqualStrings("version", parsed.value.object.get("name").?.string);
}

test "options after -- and repeated options" {
    var r: Run = undefined;
    try runForTest(&r, &.{ "--json", "--json", "version" });
    try testing.expectEqual(ExitCode.ok, r.code);
    try runForTest(&r, &.{ "version", "--", "--json" });
    try testing.expectEqual(ExitCode.usage, r.code); // "--json" is now an argument of version
}

test "darkroom: run through the setup's hook, its code passed on" {
    var r: Run = undefined;
    try runForTest(&r, &.{"darkroom"});
    try testing.expectEqual(ExitCode.unsupported, r.code);
    const Hook = struct {
        var seen: usize = 0;
        fn run(_: *const anyopaque, args: []const []const u8) u8 {
            seen = args.len;
            return if (args.len > 1) 2 else 0;
        }
    };
    var out_buf: [256]u8 = undefined;
    var err_buf: [256]u8 = undefined;
    var out: Writer = .fixed(&out_buf);
    var err: Writer = .fixed(&err_buf);
    const setup: Setup = .{ .decoder = .in_process, .darkroom = .{ .ctx = &Hook.seen, .run = Hook.run } };
    try testing.expectEqual(ExitCode.ok, try run(testing.allocator, testing.io, setup, &.{ "darkroom", "a.orf" }, &out, &err));
    try testing.expectEqual(@as(usize, 1), Hook.seen);
    try testing.expectEqual(ExitCode.usage, try run(testing.allocator, testing.io, setup, &.{ "darkroom", "a.orf", "--nope" }, &out, &err));
    try testing.expectEqual(ExitCode.usage, try run(testing.allocator, testing.io, setup, &.{ "--json", "darkroom" }, &out, &err));
}

test "out of memory is reported, not crashed on" {
    var failing: std.testing.FailingAllocator = .init(testing.allocator, .{ .fail_index = 0 });
    var out_buf: [256]u8 = undefined;
    var err_buf: [256]u8 = undefined;
    var out: Writer = .fixed(&out_buf);
    var err: Writer = .fixed(&err_buf);
    try testing.expectEqual(ExitCode.failure, try run(failing.allocator(), testing.io, .{ .decoder = .in_process }, &.{"version"}, &out, &err));
    try testing.expectEqualStrings("bayerz: out of memory\n", err.buffered());
}

test {
    testing.refAllDecls(@This());
    _ = @import("mask_words.zig");
    _ = @import("retouch_words.zig");
    _ = @import("metadata.zig");
}
