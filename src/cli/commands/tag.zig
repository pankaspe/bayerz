//! `bayerz tag`: a photo's tags, kept in its sidecar beside its edit: shown, added or taken
//! away.

const std = @import("std");
const core = @import("bz_core");
const edit = @import("bz_edit");
const cli = @import("../root.zig");

/// The `tag` command.
pub const command: cli.commands.Command = .{
    .name = "tag",
    .summary = "show a photo's tags, add some or take them away",
    .usage = "FILE [add TAG... | remove TAG... | clear]",
    .description = "A photo's tags live in its sidecar, FILE.bz, beside its rating and its edit. " ++
        "Alone it shows them, one a line; add gives it the tags named, remove takes them away, " ++
        "clear takes them all. A tag is 1 to 32 characters, spaces too (between quotes for the " ++
        "shell), commas and double quotes not; capitals make no difference between two tags. " ++
        "The sidecar is made when needed, deleted when it would hold nothing, never written over " ++
        "when it cannot be read, and replaced only once the new one is complete. In the Library " ++
        "the key T does the same, and the filters find photos by their tags.",
    .run = run,
};

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    if (ctx.args.len == 0) return ctx.fail(.usage, "tag: missing FILE", .{});
    const file = ctx.args[0];
    if (std.mem.startsWith(u8, file, "-") and file.len > 1) return ctx.fail(.usage, "tag: unknown option '{s}'", .{file});
    const dir = std.Io.Dir.cwd();
    if (ctx.args.len > 1) {
        const what = std.meta.stringToEnum(enum { add, remove, clear }, ctx.args[1]) orelse
            return ctx.fail(.usage, "tag: '{f}' is not add, remove or clear", .{cli.text(ctx.args[1])});
        const named = ctx.args[2..];
        if (what == .clear and named.len > 0) return ctx.fail(.usage, "tag: clear takes no TAG", .{});
        if (what != .clear and named.len == 0) return ctx.fail(.usage, "tag: {t}: missing TAG", .{what});
        for (named) |t| if (!core.tags.valid(t))
            return ctx.fail(.usage, "tag: '{f}' is no tag: 1 to {d} characters, no commas nor double quotes, no spaces at the ends", .{ cli.text(t), core.tags.max_chars });
        const set = if (what == .clear) blk: {
            const now = edit.rating.said(ctx.gpa, ctx.io, dir, file) catch |err| return refuse(ctx, file, err);
            break :blk now.tags;
        } else try std.mem.join(ctx.gpa, "\n", named);
        defer ctx.gpa.free(set);
        const change: edit.rating.Change = if (what == .add) .{ .add = set } else .{ .remove = set };
        edit.rating.change(ctx.gpa, ctx.io, dir, file, change) catch |err| return refuse(ctx, file, err);
    }
    _ = dir.statFile(ctx.io, file, .{}) catch |err| return refuse(ctx, file, err);
    const now = edit.rating.said(ctx.gpa, ctx.io, dir, file) catch |err| return refuse(ctx, file, err);
    defer ctx.gpa.free(now.tags);
    var it = core.tags.iterate(now.tags);
    if (ctx.json) {
        var jw: std.json.Stringify = .{ .writer = ctx.out };
        try jw.beginObject();
        try jw.objectField("file");
        try jw.write(cli.text(file));
        try jw.objectField("tags");
        try jw.beginArray();
        while (it.next()) |t| try jw.write(t);
        try jw.endArray();
        try jw.endObject();
        try ctx.out.writeByte('\n');
    } else if (now.tags.len == 0) {
        try ctx.out.print("{f}: no tags\n", .{cli.text(file)});
    } else while (it.next()) |t| try ctx.out.print("{f}\n", .{cli.text(t)});
    return .ok;
}

fn refuse(ctx: *const cli.Context, file: []const u8, err: anyerror) cli.Error!cli.ExitCode {
    return switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        error.FileNotFound => ctx.fail(.failure, "{f}: no such file", .{cli.text(file)}),
        error.TooManyTags => ctx.fail(.failure, "{f}: too many tags: {d} bytes at most in all", .{ cli.text(file), core.tags.max_set }),
        error.NewerSchema => ctx.fail(.unsupported, "{f}.bz: written by a newer Bayerz; left as it is", .{cli.text(file)}),
        error.InvalidSidecar => ctx.fail(.invalid_input, "{f}.bz: not a sidecar this Bayerz reads (bayerz get shows why); left as it is", .{cli.text(file)}),
        error.TooLarge => ctx.fail(.invalid_input, "{f}.bz: sidecar over {d} bytes", .{ cli.text(file), edit.Sidecar.max_bytes }),
        else => ctx.fail(.failure, "{f}: cannot tag ({t})", .{ cli.text(file), err }),
    };
}

test {
    _ = @import("tests/tag_test.zig");
}
