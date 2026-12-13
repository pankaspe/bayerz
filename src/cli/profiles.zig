//! `--profile NAME|FILE`: the colour space a picture is written in. A built-in space by name
//! (`bz_export.space`), or an ICC profile file, embedded as it is: an RGB one of matrix and
//! curves, or an RGB or CMYK one of lookup tables.

const std = @import("std");
const codec = @import("bz_codec");
const space = @import("bz_export").space;
const cli = @import("root.zig");

const Builtin = @import("bz_core").profile.Builtin;
pub const Output = space.Output;
pub const words = space.words;
pub const press_word = space.press_word;

pub const Loaded = union(enum) {
    output: Output,
    failed: cli.ExitCode,
};

/// The space `arg` names, as `command`'s option; a failure is reported.
pub fn load(ctx: *const cli.Context, comptime command: []const u8, arg: []const u8) cli.Error!Loaded {
    if (Builtin.ofWord(arg)) |b| return .{ .output = Output.ofBuiltin(ctx.gpa, b) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidProfile => unreachable,
    } };
    if (std.ascii.eqlIgnoreCase(arg, press_word)) return .{ .output = Output.ofPress(ctx.gpa, ctx.io) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Canceled => return .{ .failed = try ctx.fail(.failure, "--profile cmyk: canceled", .{}) },
    } };
    const bytes = std.Io.Dir.cwd().readFileAlloc(ctx.io, arg, ctx.gpa, .limited(codec.icc.max_size + 1)) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.FileNotFound => return .{ .failed = try ctx.fail(.usage, command ++ ": --profile is " ++ words ++ ", not '{f}' (no such file)", .{cli.text(arg)}) },
        error.StreamTooLong => return .{ .failed = try ctx.fail(.failure, "{f}: too large for an ICC profile", .{cli.text(arg)}) },
        else => return .{ .failed = try ctx.fail(.failure, "{f}: cannot read ({t})", .{ cli.text(arg), err }) },
    };
    // Kept only by a profile that is used.
    var kept = false;
    defer if (!kept) ctx.gpa.free(bytes);
    const read = codec.icc.read(ctx.gpa, bytes) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        // Tables, or CMYK: read as such.
        error.LutOnly, error.NotRgb => {
            var d = codec.icc.readDevice(ctx.gpa, bytes) catch |e| return .{ .failed = try refused(ctx, arg, e) };
            defer d.deinit();
            if (try invalid(ctx, arg, bytes, d.description)) |code| return .{ .failed = code };
            const out = Output.ofDevice(ctx.gpa, ctx.io, &d, bytes) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                error.Canceled => return .{ .failed = try ctx.fail(.failure, "{f}: canceled", .{cli.text(arg)}) },
            };
            kept = true;
            return .{ .output = out };
        },
        else => return .{ .failed = try refused(ctx, arg, err) },
    };
    defer for (read.tables) |t| ctx.gpa.free(t);
    defer if (!kept) ctx.gpa.free(read.description);
    const t = space.tableOf(ctx.gpa, read.rgb) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidProfile => return .{ .failed = try ctx.fail(.failure, "{f}: its colorants have no inverse", .{cli.text(arg)}) },
    };
    defer if (!kept) ctx.gpa.destroy(t);
    if (try invalid(ctx, arg, bytes, read.description)) |code| return .{ .failed = code };
    kept = true;
    return .{ .output = .{ .table = t, .icc = bytes, .description = read.description, .builtin = null } };
}

/// The encoders check the profile again: one they would refuse is refused here.
fn invalid(ctx: *const cli.Context, arg: []const u8, bytes: []const u8, description: []const u8) cli.Error!?cli.ExitCode {
    (codec.Color{ .icc = .{ .data = bytes, .description = description } }).validate() catch
        return try ctx.fail(.failure, "{f}: not an ICC profile Bayerz can read", .{cli.text(arg)});
    return null;
}

fn refused(ctx: *const cli.Context, arg: []const u8, err: codec.icc.ReadError) cli.Error!cli.ExitCode {
    const why: []const u8 = switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidProfile => "not an ICC profile Bayerz can read",
        error.NotRgb, error.UnsupportedSpace => "not an RGB or CMYK profile (grey and multi-ink are not supported)",
        error.LutOnly, error.NoOutputTable => "a profile with no table to its device (B2A0 or B2A1)",
        error.NotOutput => "an input, abstract or link profile, not one to write pictures in",
    };
    return ctx.fail(.failure, "{f}: {s}", .{ cli.text(arg), why });
}
