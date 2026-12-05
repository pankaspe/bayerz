//! `bayerz mcp`: the MCP server for AI agents, on standard input and output.

const std = @import("std");
const cli = @import("../root.zig");
const mcp = @import("../mcp.zig");

/// The `mcp` command.
pub const command: cli.commands.Command = .{
    .name = "mcp",
    .summary = "serve the commands to AI agents (Model Context Protocol, over stdio)",
    .usage = "",
    .description = "Reads JSON-RPC 2.0 requests from standard input, one per line, and answers on " ++
        "standard output, until the input ends. Each tool is a command of this CLI (" ++ tool_names ++
        "): its arguments are the command's, its result is what the command " ++
        "prints with --json, and preview also returns the picture. To use it, register " ++
        "'bayerz mcp' as a stdio server in the agent (for example: claude mcp add bayerz -- " ++
        "bayerz mcp).",
    .run = run,
};

/// Every tool served, by name, so the help never falls behind the server.
const tool_names = blk: {
    var text: []const u8 = "";
    for (mcp.tools, 0..) |t, i| text = text ++ (if (i == 0) "" else ", ") ++ t.name;
    break :blk text;
};

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    if (ctx.args.len != 0) return ctx.fail(.usage, "mcp takes no arguments", .{});
    const in = ctx.in orelse return ctx.fail(.failure, "mcp: no standard input", .{});
    var server: mcp.Server = .{ .gpa = ctx.gpa, .io = ctx.io, .decoder = ctx.decoder, .temp_dir = ctx.temp_dir, .config_dir = ctx.config_dir };
    mcp.serve(&server, in, ctx.out) catch |err| switch (err) {
        error.WriteFailed => return error.WriteFailed,
        error.ReadFailed => return ctx.fail(.failure, "mcp: cannot read standard input", .{}),
    };
    return .ok;
}
