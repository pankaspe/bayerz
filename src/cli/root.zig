//! bz_cli: the command-line front-end (design_doc/architecture.md §10).
//! Contains no image logic: it parses arguments, dispatches to a command and reports the
//! outcome. Commands, global options and exit codes are each declared once, as data; usage,
//! help (text and JSON) and dispatch are derived from those declarations.

const std = @import("std");
const core = @import("bz_core");
const Writer = std.Io.Writer;
const Allocator = std.mem.Allocator;

pub const commands = @import("commands.zig");

/// Process exit codes. Stable: scripts and agents rely on them. Adding one requires a
/// `meaning` (the switch below is exhaustive), so the help can never miss it.
pub const ExitCode = enum(u8) {
    ok = 0,
    failure = 1,
    usage = 2,
    invalid_input = 3,
    unsupported = 4,
    // 70 is reserved: a Debug build that leaked memory (core.ProcessAllocator.exit_code_leak).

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

/// A global option, accepted anywhere before `--`.
pub const GlobalOption = struct {
    short: ?[]const u8,
    long: []const u8,
    help: []const u8,
};

pub const global_options = [_]GlobalOption{
    .{ .short = null, .long = "--json", .help = "machine-readable output: exactly one JSON document on stdout" },
    .{ .short = "-h", .long = "--help", .help = "show help (for a command when one is given)" },
    .{ .short = "-V", .long = "--version", .help = "print the version" },
};

/// Errors a command may return besides its exit code.
pub const Error = Writer.Error || Allocator.Error;

/// What a command receives.
pub const Context = struct {
    gpa: Allocator,
    out: *Writer,
    err: *Writer,
    /// `--json` was given: write one JSON document to `out`, nothing to `err`.
    json: bool,
    /// The command's own arguments, global options removed.
    args: []const []const u8,

    /// Reports a failure and returns `code`: a line on `err`, or with `--json` an error
    /// document on `out`: `{"error":{"code":"usage","message":"..."}}`.
    pub fn fail(ctx: *const Context, code: ExitCode, comptime fmt: []const u8, args: anytype) Writer.Error!ExitCode {
        std.debug.assert(code != .ok);
        var buf: [1024]u8 = undefined;
        var w: Writer = .fixed(&buf);
        w.print(fmt, args) catch {}; // a message longer than the buffer is truncated
        const message = w.buffered();
        if (ctx.json) {
            try std.json.Stringify.value(.{ .@"error" = .{ .code = @tagName(code), .message = message } }, .{}, ctx.out);
            try ctx.out.writeByte('\n');
        } else {
            try ctx.err.print("bayerz: {s}\n", .{message});
        }
        return code;
    }
};

/// Runs the CLI with `args` (without the program name). Normal output goes to `out`,
/// human diagnostics to `err`. Returns the exit code; only write failures are errors.
pub fn run(gpa: Allocator, args: []const []const u8, out: *Writer, err: *Writer) Writer.Error!ExitCode {
    var parsed: Parsed = .{};
    var rest_buf: [max_args][]const u8 = undefined;
    const ctx_args = parse(args, &parsed, &rest_buf) catch {
        const ctx: Context = .{ .gpa = gpa, .out = out, .err = err, .json = parsed.json, .args = &.{} };
        return ctx.fail(.usage, "too many arguments (at most {d})", .{max_args});
    };

    var ctx: Context = .{ .gpa = gpa, .out = out, .err = err, .json = parsed.json, .args = ctx_args };
    if (parsed.version and ctx_args.len == 0) return dispatch(&ctx, commands.byName("version").?);
    if (ctx_args.len == 0) return dispatch(&ctx, commands.byName("help").?); // plain `bayerz`

    const name = ctx_args[0];
    ctx.args = ctx_args[1..];
    const command = commands.byName(name) orelse {
        if (commands.closest(name)) |guess| {
            return ctx.fail(.usage, "unknown command '{s}'; did you mean '{s}'? (bayerz help)", .{ name, guess.name });
        }
        return ctx.fail(.usage, "unknown command '{s}' (bayerz help)", .{name});
    };
    if (parsed.help) {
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

/// More arguments than this are refused; no command needs them.
const max_args = 4096;

const Parsed = struct {
    json: bool = false,
    help: bool = false,
    version: bool = false,
};

/// Removes global options (before `--`) from `args` into `parsed`; returns the rest.
fn parse(args: []const []const u8, parsed: *Parsed, buf: *[max_args][]const u8) error{TooManyArguments}![]const []const u8 {
    var n: usize = 0;
    var options_done = false;
    for (args) |arg| {
        if (!options_done) {
            if (std.mem.eql(u8, arg, "--")) {
                options_done = true;
                continue;
            }
            if (matchGlobal(arg)) |long| {
                if (std.mem.eql(u8, long, "--json")) parsed.json = true;
                if (std.mem.eql(u8, long, "--help")) parsed.help = true;
                if (std.mem.eql(u8, long, "--version")) parsed.version = true;
                continue;
            }
        }
        if (n == max_args) return error.TooManyArguments;
        buf[n] = arg;
        n += 1;
    }
    return buf[0..n];
}

fn matchGlobal(arg: []const u8) ?[]const u8 {
    for (global_options) |o| {
        if (std.mem.eql(u8, arg, o.long)) return o.long;
        if (o.short) |s| if (std.mem.eql(u8, arg, s)) return o.long;
    }
    return null;
}

comptime {
    // parse() handles exactly the options declared in global_options.
    for (global_options) |o| {
        if (!(std.mem.eql(u8, o.long, "--json") or std.mem.eql(u8, o.long, "--help") or std.mem.eql(u8, o.long, "--version")))
            @compileError("global option without a handler in parse(): " ++ o.long);
    }
}

// --- Tests ---------------------------------------------------------------------------------

const testing = std.testing;

/// Runs the CLI and returns exit code, stdout and stderr (owned by the caller's buffers).
const Run = struct {
    code: ExitCode,
    out: []const u8,
    err: []const u8,
    out_buf: [8192]u8 = undefined,
    err_buf: [2048]u8 = undefined,
};

fn runForTest(r: *Run, args: []const []const u8) !void {
    var out: Writer = .fixed(&r.out_buf);
    var err: Writer = .fixed(&r.err_buf);
    r.code = try run(testing.allocator, args, &out, &err);
    r.out = out.buffered();
    r.err = err.buffered();
}

fn expectJson(text: []const u8) !std.json.Parsed(std.json.Value) {
    return std.json.parseFromSlice(std.json.Value, testing.allocator, text, .{});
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
    try testing.expectEqual(exit_codes.len, root.get("exit_codes").?.array.items.len);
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

test {
    testing.refAllDecls(@This());
}
