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
        "standard output, until the input ends. Each tool is a command of this CLI (info, " ++
        "modules, get, edit_set, edit_remove, edit_undo, edit_redo, edit_mask, edit_named_mask, edit_off, edit_on, variants, " ++
        "preset_list, preset_show, preset_save, preset_apply, analyze, compare, " ++
        "render, preview): its arguments are the command's, its result is what the command " ++
        "prints with --json, and preview also returns the picture. To use it, register " ++
        "'bayerz mcp' as a stdio server in the agent (for example: claude mcp add bayerz -- " ++
        "bayerz mcp).",
    .run = run,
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
