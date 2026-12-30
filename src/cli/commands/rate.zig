//! `bayerz rate`: a photo's rating, kept in its sidecar beside its edit: shown, or set to 1 to 5
//! stars, rejected, or none.

const std = @import("std");
const edit = @import("bz_edit");
const cli = @import("../root.zig");
const Rating = edit.Sidecar.Rating;

/// The `rate` command.
pub const command: cli.commands.Command = .{
    .name = "rate",
    .summary = "show or set a photo's rating: 1 to 5 stars, reject, or none",
    .usage = "FILE [1-5 | reject | none]",
    .description = "A photo's rating lives in its sidecar, FILE.bz, beside its edit and whatever " ++
        "its variants: 1 to 5 stars, or rejected (never both). Without a rating it shows the " ++
        "one the photo has; with one it sets it (0 and none take it away). The sidecar is made " ++
        "when needed, deleted when it would hold nothing, never written over when it cannot be " ++
        "read, and replaced only once the new one is complete. The Library sets it with the " ++
        "keys 1 to 5, 0 and X.",
    .run = run,
};

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var positional: [2][]const u8 = undefined;
    var count: usize = 0;
    for (ctx.args) |arg| {
        if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) return ctx.fail(.usage, "rate: unknown option '{s}'", .{arg});
        if (count == positional.len) return ctx.fail(.usage, "rate: too many arguments", .{});
        positional[count] = arg;
        count += 1;
    }
    if (count == 0) return ctx.fail(.usage, "rate: missing FILE", .{});
    const file = positional[0];
    const dir = std.Io.Dir.cwd();
    if (count == 2) {
        const r = parse(positional[1]) orelse return ctx.fail(.usage, "rate: '{f}' is not 0 to 5, reject or none", .{cli.text(positional[1])});
        edit.rating.write(ctx.gpa, ctx.io, dir, file, r) catch |err| return refuse(ctx, file, err);
    }
    _ = dir.statFile(ctx.io, file, .{}) catch |err| return refuse(ctx, file, err);
    const r = edit.rating.read(ctx.gpa, ctx.io, dir, file) catch |err| return refuse(ctx, file, err);
    if (ctx.json) {
        try std.json.Stringify.value(.{ .file = cli.text(file), .stars = r.stars(), .rejected = r == .rejected }, .{}, ctx.out);
        try ctx.out.writeByte('\n');
    } else {
        try ctx.out.print("{f}: {s}\n", .{ cli.text(file), words(r) });
    }
    return .ok;
}

/// A rating as typed: 0 to 5, reject, none.
pub fn parse(text: []const u8) ?Rating {
    if (std.mem.eql(u8, text, "reject") or std.mem.eql(u8, text, "rejected")) return .rejected;
    if (std.mem.eql(u8, text, "none")) return .none;
    if (text.len != 1) return null;
    return if (text[0] >= '0' and text[0] <= '5') Rating.ofStars(text[0] - '0') else null;
}

fn words(r: Rating) []const u8 {
    return switch (r) {
        .none => "not rated",
        .one => "1 star",
        .two => "2 stars",
        .three => "3 stars",
        .four => "4 stars",
        .five => "5 stars",
        .rejected => "rejected",
    };
}

fn refuse(ctx: *const cli.Context, file: []const u8, err: anyerror) cli.Error!cli.ExitCode {
    return switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        error.FileNotFound => ctx.fail(.failure, "{f}: no such file", .{cli.text(file)}),
        error.NewerSchema => ctx.fail(.unsupported, "{f}.bz: written by a newer Bayerz; left as it is", .{cli.text(file)}),
        error.InvalidSidecar => ctx.fail(.invalid_input, "{f}.bz: not a sidecar this Bayerz reads (bayerz get shows why); left as it is", .{cli.text(file)}),
        error.TooLarge => ctx.fail(.invalid_input, "{f}.bz: sidecar over {d} bytes", .{ cli.text(file), edit.Sidecar.max_bytes }),
        else => ctx.fail(.failure, "{f}: cannot rate ({t})", .{ cli.text(file), err }),
    };
}

test {
    _ = @import("tests/rate_test.zig");
}
