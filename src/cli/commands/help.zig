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
    var buf: [1024]u8 = undefined;
    for (commands.list) |c| try wrap(w, std.fmt.bufPrint(&buf, "  {s:<10} {s}", .{ c.name, c.summary }) catch unreachable, 11);
    try w.writeAll("\nOptions:\n");
    inline for (cli.global_options) |o| try wrap(w, std.fmt.bufPrint(&buf, "  {s:<16} {s}", .{ comptime o.display(), o.help }) catch unreachable, 17);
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
    var buf: [1024]u8 = undefined;
    const usage = std.fmt.bufPrint(&buf, "Usage: bayerz {s}{s}{s}", .{ c.name, if (c.usage.len > 0) " " else "", c.usage }) catch unreachable;
    try wrap(w, usage, 4);
    try w.writeByte('\n');
    try wrap(w, c.summary, 0);
    if (c.description.len > 0) {
        try w.writeByte('\n');
        try wrap(w, c.description, 0);
    }
    return .ok;
}

/// Columns of the text help.
pub const width = 80;

/// Writes `text` line by line, each broken between words to fit `width` columns (the spaces
/// within a line kept), its next lines indented as it is plus `hang`.
pub fn wrap(w: *std.Io.Writer, text: []const u8, hang: usize) std.Io.Writer.Error!void {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const indent = line.len - std.mem.trimStart(u8, line, " ").len;
        var words = std.mem.splitScalar(u8, line, ' ');
        var col: usize = 0;
        var spaces: usize = 0;
        var first = true;
        while (words.next()) |word| : (spaces += 1) {
            if (word.len == 0) continue;
            const len = std.unicode.utf8CountCodepoints(word) catch word.len;
            if (first) {
                try w.splatByteAll(' ', indent);
                col = indent;
                first = false;
            } else if (col + spaces + len > width) {
                try w.writeByte('\n');
                try w.splatByteAll(' ', indent + hang);
                col = indent + hang;
            } else {
                try w.splatByteAll(' ', spaces);
                col += spaces;
            }
            try w.writeAll(word);
            col += len;
            spaces = 0;
        }
        try w.writeByte('\n');
    }
}

test {
    _ = @import("tests/help_test.zig");
}
