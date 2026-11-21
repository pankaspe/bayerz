//! `bayerz help [COMMAND]`: generated from the command table, global options and exit codes.

const std = @import("std");
const core = @import("bz_core");
const cli = @import("../root.zig");
const commands = cli.commands;

/// The `help` command.
pub const command: commands.Command = .{
    .name = "help",
    .summary = "show help for bayerz or for one command",
    .usage = "[COMMAND]",
    .description = "With --json prints the full description of the CLI (commands, options, exit codes), meant for programs and AI agents.",
    .run = run,
};

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    switch (ctx.args.len) {
        0 => return overview(ctx),
        1 => {
            const c = commands.byName(ctx.args[0]) orelse
                return ctx.fail(.usage, "no command named '{s}' (bayerz help)", .{ctx.args[0]});
            return one(ctx, c);
        },
        else => return ctx.fail(.usage, "help takes at most one command name", .{}),
    }
}

fn overview(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    const w = ctx.out;
    if (ctx.json) {
        var jw: std.json.Stringify = .{ .writer = w };
        try jw.beginObject();
        try jw.objectField("version");
        try jw.write(core.version);
        try jw.objectField("commands");
        try jw.beginArray();
        for (commands.list) |c| try jw.write(.{ .name = c.name, .summary = c.summary, .usage = c.usage, .description = c.description });
        try jw.endArray();
        try jw.objectField("global_options");
        try jw.beginArray();
        for (cli.global_options) |o| try jw.write(.{ .short = o.short, .long = o.long, .help = o.help });
        try jw.endArray();
        try jw.objectField("exit_codes");
        try jw.beginArray();
        for (cli.exit_codes) |code| {
            try jw.write(.{ .code = @backingInt(code), .name = @tagName(code), .meaning = code.meaning(), .reserved = false });
        }
        for (cli.reserved_exit_codes) |r| try jw.write(.{ .code = r.code, .name = "reserved", .meaning = r.meaning, .reserved = true });
        try jw.endArray();
        try jw.endObject();
        try w.writeByte('\n');
        return .ok;
    }

    try w.print("bayerz {s}: RAW photo developer\n\nUsage: bayerz [OPTIONS] COMMAND [ARGS]\n\nCommands:\n", .{core.version});
    for (commands.list) |c| try w.print("  {s:<10} {s}\n", .{ c.name, c.summary });
    try w.writeAll("\nOptions:\n");
    inline for (cli.global_options) |o| try w.print("  {s:<16} {s}\n", .{ comptime o.display(), o.help });
    try w.writeAll("\nExit codes:\n");
    for (cli.exit_codes) |code| try w.print("  {d:<3} {s}\n", .{ @backingInt(code), code.meaning() });
    for (cli.reserved_exit_codes) |r| try w.print("  {d:<3} {s}\n", .{ r.code, r.meaning });
    try w.writeAll("\nRun 'bayerz help COMMAND' for details on a command.\n");
    return .ok;
}

fn one(ctx: *const cli.Context, c: commands.Command) cli.Error!cli.ExitCode {
    const w = ctx.out;
    if (ctx.json) {
        try std.json.Stringify.value(.{ .name = c.name, .summary = c.summary, .usage = c.usage, .description = c.description }, .{}, w);
        try w.writeByte('\n');
        return .ok;
    }
    try w.print("Usage: bayerz {s}{s}{s}\n\n{s}\n", .{ c.name, if (c.usage.len > 0) " " else "", c.usage, c.summary });
    if (c.description.len > 0) try w.print("\n{s}\n", .{c.description});
    return .ok;
}
