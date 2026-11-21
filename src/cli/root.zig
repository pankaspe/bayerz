//! bz_cli: the command-line front-end (design_doc/architecture.md §10).
//! Contains no image logic; it parses arguments and calls the engine.

const std = @import("std");
const core = @import("bz_core");

/// Process exit codes. Stable: scripts and agents rely on them.
pub const ExitCode = enum(u8) {
    ok = 0,
    /// The command line could not be understood.
    usage = 2,
    // 70 is reserved: a Debug build that leaked memory (core.ProcessAllocator.exit_code_leak).
};

const usage_text =
    \\Usage: bayerz [--version] [--help]
    \\
    \\Bayerz is a RAW photo developer. Commands are added as the roadmap progresses.
    \\
;

/// Runs the CLI with `args` (without the program name). Normal output goes to `out`,
/// diagnostics to `err`. Returns the exit code; only write failures are errors.
pub fn run(gpa: std.mem.Allocator, args: []const []const u8, out: *std.Io.Writer, err: *std.Io.Writer) std.Io.Writer.Error!ExitCode {
    _ = gpa; // used by the commands added from roadmap 0.1.3 on
    if (args.len == 0) {
        try out.writeAll(usage_text);
        return .ok;
    }
    const arg = args[0];
    if (std.mem.eql(u8, arg, "--version") or std.mem.eql(u8, arg, "-V")) {
        try out.print("bayerz {s}\n", .{core.version});
        return .ok;
    }
    if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
        try out.writeAll(usage_text);
        return .ok;
    }
    try err.print("bayerz: unknown argument '{s}'\n\n", .{arg});
    try err.writeAll(usage_text);
    return .usage;
}

fn expectRun(args: []const []const u8, code: ExitCode, out_expected: []const u8, err_contains: []const u8) !void {
    var out_buf: [1024]u8 = undefined;
    var err_buf: [1024]u8 = undefined;
    var out: std.Io.Writer = .fixed(&out_buf);
    var err: std.Io.Writer = .fixed(&err_buf);
    try std.testing.expectEqual(code, try run(std.testing.allocator, args, &out, &err));
    try std.testing.expectEqualStrings(out_expected, out.buffered());
    try std.testing.expect(std.mem.indexOf(u8, err.buffered(), err_contains) != null);
}

test "--version prints the version" {
    try expectRun(&.{"--version"}, .ok, "bayerz " ++ core.version ++ "\n", "");
    try expectRun(&.{"-V"}, .ok, "bayerz " ++ core.version ++ "\n", "");
}

test "no arguments and --help print usage" {
    try expectRun(&.{}, .ok, usage_text, "");
    try expectRun(&.{"--help"}, .ok, usage_text, "");
}

test "unknown argument is a usage error" {
    try expectRun(&.{"--frobnicate"}, .usage, "", "unknown argument '--frobnicate'");
}
