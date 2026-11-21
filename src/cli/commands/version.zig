//! `bayerz version`: the program version (and, with `--json`, the toolchain that built it).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("bz_core");
const cli = @import("../root.zig");

/// The `version` command.
pub const command: cli.commands.Command = .{
    .name = "version",
    .summary = "print the version",
    .usage = "",
    .description = "With --json also reports the Zig version Bayerz was built with.",
    .run = run,
};

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    if (ctx.args.len != 0) return ctx.fail(.usage, "version takes no arguments", .{});
    if (ctx.json) {
        try std.json.Stringify.value(.{ .version = core.version, .zig = builtin.zig_version_string }, .{}, ctx.out);
        try ctx.out.writeByte('\n');
    } else {
        try ctx.out.print("bayerz {s}\n", .{core.version});
    }
    return .ok;
}
