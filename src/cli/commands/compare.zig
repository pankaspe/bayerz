//! `bayerz compare`: one RAW file developed two ways (the original and its edit, or two
//! variants), and how the two pictures differ: ΔE 2000, where, and what clipped.

const std = @import("std");
const core = @import("bz_core");
const codec = @import("bz_codec");
const modules = @import("bz_modules");
const edit = @import("bz_edit");
const analysis = @import("bz_analysis");
const cli = @import("../root.zig");
const sidecars = @import("../sidecar.zig");
const developing = @import("../developing.zig");
const percent = @import("analyze.zig").percent;
const Rect = core.Rect;

/// The `compare` command.
pub const command: cli.commands.Command = .{
    .name = "compare",
    .summary = "show how an edit changes a picture: original against edit, or two variants",
    .usage = "FILE [VARIANT [VARIANT]] [--set KEY=VALUE]... [--threshold DE] [--ignore X,Y,W,H]... [-o DIFF.png] " ++ developing.usage,
    .description = "Develops FILE twice and compares the two pictures pixel by pixel. With no " ++
        "VARIANT: the original (no edit) against the current variant of FILE.bz; with one: the " ++
        "original against that variant; with two: the first against the second. --set changes " ++
        "the second for this run only (try a change before making it). Reports the colour " ++
        "difference (CIE ΔE 2000; about 1 is just noticeable, 2 visible side by side): mean, " ++
        "median, the level 95 % of the pixels are under, the largest; the mean change of " ++
        "lightness; the pixels that differ by more than --threshold (2 by default), their share " ++
        "and the rectangle they lie in; and the highlights and shadows of each picture (pixels " ++
        "with a channel over 98 % or under 2 % of the scale, as analyze counts them). " ++
        "--ignore leaves a rectangle out (in the upright picture's pixels; may repeat). -o " ++
        "writes a PNG of the difference: the second picture in dim grey where the two agree, " ++
        "yellow to red where they differ. 'match' is true when no pixel differs by more than the " ++
        "threshold. " ++ developing.description,
    .run = run,
};

const max_sets = 256;
const max_ignore = 64;

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var positional: [3][]const u8 = undefined;
    var count: usize = 0;
    var sets: [max_sets][]const u8 = undefined;
    var set_count: usize = 0;
    var ignore: [max_ignore]Rect = undefined;
    var ignore_count: usize = 0;
    var threshold: f32 = 2;
    var diff_path: ?[]const u8 = null;
    var backend: developing.Backend = .auto;
    var device: ?usize = null;
    var k: usize = 0;
    while (k < ctx.args.len) : (k += 1) {
        const arg = ctx.args[k];
        if (try developing.option(ctx, "compare", &k, &backend, &device)) |o| switch (o) {
            .taken => continue,
            .failed => |code| return code,
        };
        const takes_value = std.mem.eql(u8, arg, "--set") or std.mem.eql(u8, arg, "--threshold") or
            std.mem.eql(u8, arg, "--ignore") or std.mem.eql(u8, arg, "-o");
        if (takes_value) {
            k += 1;
            if (k == ctx.args.len) return ctx.fail(.usage, "compare: {s} needs a value", .{arg});
            const value = ctx.args[k];
            if (std.mem.eql(u8, arg, "--set")) {
                if (set_count == max_sets) return ctx.fail(.usage, "compare: {d} --set at most", .{max_sets});
                sets[set_count] = value;
                set_count += 1;
            } else if (std.mem.eql(u8, arg, "--threshold")) {
                const t = @import("bz_pipe").param.parseNumber(value);
                if (t == null or !(t.? >= 0 and t.? <= 100)) return ctx.fail(.usage, "compare: --threshold is a ΔE of 0 to 100, not '{f}'", .{cli.text(value)});
                threshold = t.?;
            } else if (std.mem.eql(u8, arg, "--ignore")) {
                if (ignore_count == max_ignore) return ctx.fail(.usage, "compare: {d} --ignore at most", .{max_ignore});
                ignore[ignore_count] = developing.parseRect(value) orelse
                    return ctx.fail(.usage, "compare: --ignore is X,Y,W,H in pixels, not '{f}'", .{cli.text(value)});
                ignore_count += 1;
            } else {
                diff_path = value;
            }
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            return ctx.fail(.usage, "compare: unknown option '{f}'", .{cli.text(arg)});
        } else {
            if (count == positional.len) return ctx.fail(.usage, "compare: FILE and at most two variants", .{});
            positional[count] = arg;
            count += 1;
        }
    }
    if (count == 0) return ctx.fail(.usage, "compare: missing FILE", .{});
    const path = positional[0];
    if (diff_path) |d| if (!std.ascii.endsWithIgnoreCase(d, ".png"))
        return ctx.fail(.usage, "compare: the difference is written as PNG: name it .png, not '{f}'", .{cli.text(d)});

    var opened = switch (try sidecars.open(ctx, path)) {
        .opened => |o| o,
        .failed => |code| return code,
    };
    defer opened.deinit(ctx.gpa);
    const s: ?*const edit.Sidecar = if (opened.exists) &opened.sidecar else null;

    // The two sides: null is the original.
    const first: ?[]const u8 = if (count == 3) positional[1] else null;
    const second: ?[]const u8 = if (count == 3) positional[2] else if (count == 2) positional[1] else null;
    var before = switch (try side(ctx, s, first, &.{}, count == 3)) {
        .edit => |e| e,
        .failed => |code| return code,
    };
    defer before.deinit(ctx.gpa);
    var after = switch (try side(ctx, s, second, sets[0..set_count], true)) {
        .edit => |e| e,
        .failed => |code| return code,
    };
    defer after.deinit(ctx.gpa);
    const before_name: []const u8 = if (count == 3) positional[1] else "original";
    const after_name: []const u8 = second orelse if (s) |sc| sc.currentName() else "original";
    var before_plan = modules.plan.make(ctx.gpa, &before) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.MasksUnsupported => return sidecars.refuseDrawn(ctx, "compare", &before),
    };
    defer before_plan.deinit();
    var after_plan = modules.plan.make(ctx.gpa, &after) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.MasksUnsupported => return sidecars.refuseDrawn(ctx, "compare", &after),
    };
    defer after_plan.deinit();
    const before_options = before_plan.options;
    const after_options = after_plan.options;

    var session = switch (try developing.open(ctx, path, backend, device)) {
        .session => |o| o,
        .failed => |code| return code,
    };
    defer session.deinit();
    // Two develops of one view: the second reuses the first half of the chain.
    session.keep = true;
    var a = switch (try session.develop(before_options, .@"16")) {
        .picture => |p| p,
        .failed => |code| return code,
    };
    defer a.deinit(ctx.gpa);
    var b = switch (try session.develop(after_options, .@"16")) {
        .picture => |p| p,
        .failed => |code| return code,
    };
    defer b.deinit(ctx.gpa);

    for (ignore[0..ignore_count]) |r| {
        if (r.right() > a.width or r.bottom() > a.height)
            return ctx.fail(.usage, "compare: --ignore {d},{d},{d},{d} is outside the {d} × {d} picture", .{ r.x, r.y, r.width, r.height, a.width, a.height });
    }
    const heat: ?[]u8 = if (diff_path != null) try ctx.gpa.alloc(u8, @as(usize, a.width) * a.height * 3) else null;
    defer if (heat) |h| ctx.gpa.free(h);
    const report = analysis.difference.compare(ctx.gpa, ctx.io, a.raster(), b.raster(), .{ .threshold = threshold, .ignore = ignore[0..ignore_count] }, heat) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return ctx.fail(.failure, "{f}: cannot compare ({t})", .{ cli.text(path), err }),
    };
    const tones_a = analysis.tones.measure(ctx.gpa, ctx.io, a.raster()) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return ctx.fail(.failure, "{f}: cannot measure ({t})", .{ cli.text(path), err }),
    };
    const tones_b = analysis.tones.measure(ctx.gpa, ctx.io, b.raster()) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return ctx.fail(.failure, "{f}: cannot measure ({t})", .{ cli.text(path), err }),
    };
    if (heat) |h| if (try writePng(ctx, diff_path.?, .{ .width = a.width, .height = a.height, .channels = .rgb, .samples = .{ .@"8" = h } })) |code| return code;

    const match = report.over == 0;
    if (ctx.json) {
        try std.json.Stringify.value(.{
            .file = cli.text(path),
            .before = before_name,
            .after = after_name,
            .backend = @tagName(session.used),
            .width = a.width,
            .height = a.height,
            .match = match,
            .threshold = threshold,
            .pixels = report.pixels,
            .delta_e = .{ .mean = report.mean, .median = report.median, .p95 = report.p95, .max = report.max },
            .lightness = report.lightness,
            .over = .{
                .count = report.over,
                .share = report.share(),
                .bounds = if (report.over != 0) report.bounds else null,
            },
            .highlights = .{ .before = tones_a.share(tones_a.highlights_any), .after = tones_b.share(tones_b.highlights_any) },
            .shadows = .{ .before = tones_a.share(tones_a.shadows_any), .after = tones_b.share(tones_b.shadows_any) },
            .difference = if (diff_path) |d| cli.text(d) else null,
        }, .{}, ctx.out);
        try ctx.out.writeByte('\n');
        return .ok;
    }
    const w = ctx.out;
    try w.print("{f}: {s} → {s}, {d} × {d}\n", .{ cli.text(path), before_name, after_name, a.width, a.height });
    if (match) {
        try w.print("match: no pixel differs by more than ΔE {d}", .{threshold});
    } else {
        const r = report.bounds;
        try w.print("differ: {f} of pixels by more than ΔE {d}, within x {d}-{d}, y {d}-{d}", .{ percent(report.share()), threshold, r.x, r.right() - 1, r.y, r.bottom() - 1 });
    }
    if (ignore_count != 0) try w.print(" ({d} pixels ignored)", .{@as(u64, a.width) * a.height - report.pixels});
    try w.writeByte('\n');
    try w.print("ΔE 2000:    mean {d:.2}, median {d:.2}, 95 % under {d:.2}, largest {d:.2}\n", .{ report.mean, report.median, report.p95, report.max });
    const dl = report.lightness;
    if (@abs(dl) < 0.05) {
        try w.writeAll("lightness:  the same on average\n");
    } else try w.print("lightness:  {d:.1} L* {s} on average\n", .{ @abs(dl), if (dl > 0) "brighter" else "darker" });
    try w.print("highlights: {f} → {f} of pixels with a channel near white\n", .{ percent(tones_a.share(tones_a.highlights_any)), percent(tones_b.share(tones_b.highlights_any)) });
    try w.print("shadows:    {f} → {f} of pixels with a channel near black\n", .{ percent(tones_a.share(tones_a.shadows_any)), percent(tones_b.share(tones_b.shadows_any)) });
    if (diff_path) |d| try w.print("difference: {f}\n", .{cli.text(d)});
    return .ok;
}

/// The edit of one side: a variant, or the original (no edit) when `name` is null and
/// `current` is false; the current variant when `name` is null and `current` is true.
fn side(ctx: *const cli.Context, s: ?*const edit.Sidecar, name: ?[]const u8, sets: []const []const u8, current: bool) cli.Error!sidecars.Chosen {
    if (name == null and !current) return sidecars.chooseEdit(ctx, "compare", null, null, sets);
    return sidecars.chooseEdit(ctx, "compare", s, name, sets);
}

fn writePng(ctx: *const cli.Context, out: []const u8, raster: codec.Raster) cli.Error!?cli.ExitCode {
    var atomic = std.Io.Dir.cwd().createFileAtomic(ctx.io, out, .{ .replace = true }) catch |err|
        return try ctx.fail(.failure, "{f}: cannot create ({t})", .{ cli.text(out), err });
    defer atomic.deinit(ctx.io);
    var buf: [64 * 1024]u8 = undefined;
    var fw = atomic.file.writer(ctx.io, &buf);
    codec.png.encode(ctx.gpa, ctx.io, &fw.interface, raster, .{ .color = .srgb }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.WriteFailed => return try ctx.fail(.failure, "{f}: cannot write ({t})", .{ cli.text(out), fw.err orelse error.WriteFailed }),
        else => return try ctx.fail(.failure, "{f}: cannot encode ({t})", .{ cli.text(out), err }),
    };
    fw.interface.flush() catch return try ctx.fail(.failure, "{f}: cannot write ({t})", .{ cli.text(out), fw.err orelse error.WriteFailed });
    atomic.replace(ctx.io) catch |err| return try ctx.fail(.failure, "{f}: cannot replace ({t})", .{ cli.text(out), err });
    return null;
}

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;
const cli_testing = @import("../testing.zig");
const runCli = cli_testing.runCli;
const Fixture = cli_testing.Fixture;
const expectContains = cli_testing.expectContains;

test "compare: original against the edit, two variants, a change tried with --set" {
    var f: Fixture = .{ .tmp = undefined };
    try cli_testing.developableFile(&f);
    defer f.deinit();
    {
        // No sidecar: the original against itself.
        var r = try runCli(&.{ "compare", f.path, "--backend", "cpu" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), ": original → original, 24 × 16\nmatch: no pixel differs by more than ΔE 2\n");
    }
    {
        var e = try runCli(&.{ "edit", f.path, "set", "exposure.ev=1" });
        defer e.deinit();
        var v = try runCli(&.{ "variant", f.path, "create", "dark" });
        defer v.deinit();
        var d = try runCli(&.{ "edit", f.path, "set", "exposure.ev=-1" });
        defer d.deinit();
        var back = try runCli(&.{ "variant", f.path, "switch", "default" });
        defer back.deinit();
    }
    {
        var r = try runCli(&.{ "compare", f.path, "--backend", "cpu" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), ": original → default, 24 × 16\ndiffer: 100.0 % of pixels by more than ΔE 2, within x 0-23, y 0-15\n");
        try expectContains(r.out.written(), "L* brighter on average\n");
    }
    {
        var r = try runCli(&.{ "--json", "compare", f.path, "default", "dark", "--backend", "cpu" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const parsed = try std.json.parseFromSlice(std.json.Value, testing.allocator, r.out.written(), .{});
        defer parsed.deinit();
        const o = parsed.value.object;
        try testing.expectEqualStrings("default", o.get("before").?.string);
        try testing.expectEqualStrings("dark", o.get("after").?.string);
        try testing.expect(!o.get("match").?.bool);
        try testing.expect(o.get("lightness").?.float < 0);
        try testing.expectEqual(16, o.get("over").?.object.get("bounds").?.object.get("height").?.integer);
    }
    {
        // --set on the second side: undoing the edit's stop matches the original.
        var r = try runCli(&.{ "compare", f.path, "default", "--set", "exposure.ev=0", "--backend", "cpu" });
        defer r.deinit();
        try expectContains(r.out.written(), "match: no pixel differs");
    }
    {
        // Everything ignored, and the difference picture.
        var buf: [256]u8 = undefined;
        const diff = try cli_testing.sibling(&f, &buf, "diff.png");
        var r = try runCli(&.{ "compare", f.path, "--ignore", "0,0,24,8", "--ignore", "0,8,24,8", "-o", diff, "--backend", "cpu" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "match: no pixel differs by more than ΔE 2 (384 pixels ignored)\n");
        const png = try f.tmp.dir.readFileAlloc(testing.io, "diff.png", testing.allocator, .unlimited);
        defer testing.allocator.free(png);
        try testing.expect(std.mem.startsWith(u8, png, "\x89PNG"));
    }
}

test "compare: what is refused" {
    var f: Fixture = .{ .tmp = undefined };
    try cli_testing.developableFile(&f);
    defer f.deinit();
    const cases = [_]struct { args: []const []const u8, code: cli.ExitCode, says: []const u8 }{
        .{ .args = &.{"compare"}, .code = .usage, .says = "compare: missing FILE" },
        .{ .args = &.{ "compare", f.path, "a", "b", "c" }, .code = .usage, .says = "at most two variants" },
        .{ .args = &.{ "compare", f.path, "a" }, .code = .usage, .says = "no sidecar, so no variant 'a'" },
        .{ .args = &.{ "compare", f.path, "--threshold", "-1" }, .code = .usage, .says = "--threshold is a ΔE of 0 to 100" },
        .{ .args = &.{ "compare", f.path, "--ignore", "1,2,3" }, .code = .usage, .says = "--ignore is X,Y,W,H" },
        .{ .args = &.{ "compare", f.path, "--ignore", "1,2,0,4" }, .code = .usage, .says = "--ignore is X,Y,W,H" },
        .{ .args = &.{ "compare", f.path, "--ignore", "20,0,5,1", "--backend", "cpu" }, .code = .usage, .says = "is outside the 24 × 16 picture" },
        .{ .args = &.{ "compare", f.path, "-o", "d.jpg" }, .code = .usage, .says = "name it .png" },
        .{ .args = &.{ "compare", f.path, "--set", "x" }, .code = .usage, .says = "--set takes KEY=VALUE" },
        .{ .args = &.{ "compare", f.path, "-o" }, .code = .usage, .says = "-o needs a value" },
        .{ .args = &.{ "compare", f.path, "--quick" }, .code = .usage, .says = "unknown option" },
    };
    for (cases) |c| {
        var r = try runCli(c.args);
        defer r.deinit();
        try testing.expectEqual(c.code, r.code);
        try expectContains(r.err.written(), c.says);
    }
}

test "parseRect" {
    const parseRect = developing.parseRect;
    try testing.expectEqual(Rect{ .x = 1, .y = 2, .width = 3, .height = 4 }, parseRect("1,2,3,4").?);
    for ([_][]const u8{ "", "1,2,3", "1,2,3,4,5", "a,2,3,4", "1,2,0,4", "-1,2,3,4", "1, 2,3,4" }) |bad| {
        try testing.expectEqual(null, parseRect(bad));
    }
}
