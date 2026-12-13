//! `--profile NAME|FILE`: the colour space a picture is written in. A built-in space by name
//! (its profile is Bayerz's own, made here), or an ICC profile file (matrix/TRC RGB), which is
//! embedded as it is.

const std = @import("std");
const core = @import("bz_core");
const kernels = @import("bz_kernels");
const codec = @import("bz_codec");
const cli = @import("root.zig");

const Builtin = core.profile.Builtin;

/// The words `--profile` takes, for messages and help.
pub const words = "srgb, display-p3, adobe-rgb, prophoto, rec2020 or an ICC file";

/// The space chosen, ready for the develop and the encoders.
pub const Output = struct {
    /// The space's table for AgX; null for sRGB (AgX's own encoding).
    table: ?*kernels.output.Table = null,
    /// The profile embedded (owned).
    icc: []u8,
    /// The profile's name (owned).
    description: []u8,
    /// Built in, or read from a file.
    builtin: ?Builtin,

    /// sRGB, the default.
    pub fn srgb(gpa: std.mem.Allocator) std.mem.Allocator.Error!Output {
        return (ofBuiltin(gpa, .srgb) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.InvalidProfile => unreachable,
        });
    }

    fn ofBuiltin(gpa: std.mem.Allocator, b: Builtin) (std.mem.Allocator.Error || kernels.output.Error)!Output {
        const bytes = try codec.icc.write(gpa, .ofBuiltin(b));
        errdefer gpa.free(bytes);
        const description = try gpa.dupe(u8, b.title());
        errdefer gpa.free(description);
        var out: Output = .{ .icc = bytes, .description = description, .builtin = b };
        if (b != .srgb) {
            const t = try gpa.create(kernels.output.Table);
            errdefer gpa.destroy(t);
            try kernels.output.build(b.rgb(), t);
            out.table = t;
        }
        return out;
    }

    /// How the encoders tag the picture: PNG's own sRGB mark for sRGB, else the profile.
    pub fn color(o: Output, png: bool) codec.Color {
        if (png and o.builtin == .srgb) return .srgb;
        return .{ .icc = .{ .data = o.icc, .description = o.description } };
    }

    /// The name printed: the built-in word, or the profile's description.
    pub fn name(o: Output) []const u8 {
        return if (o.builtin) |b| b.word() else o.description;
    }

    pub fn deinit(o: *Output, gpa: std.mem.Allocator) void {
        if (o.table) |t| gpa.destroy(t);
        gpa.free(o.icc);
        gpa.free(o.description);
        o.* = undefined;
    }
};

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
    const bytes = std.Io.Dir.cwd().readFileAlloc(ctx.io, arg, ctx.gpa, .limited(codec.icc.max_size + 1)) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.FileNotFound => return .{ .failed = try ctx.fail(.usage, command ++ ": --profile is " ++ words ++ ", not '{f}' (no such file)", .{cli.text(arg)}) },
        error.StreamTooLong => return .{ .failed = try ctx.fail(.failure, "{f}: too large for an ICC profile", .{cli.text(arg)}) },
        else => return .{ .failed = try ctx.fail(.failure, "{f}: cannot read ({t})", .{ cli.text(arg), err }) },
    };
    // Kept only by a profile that is used.
    var kept = false;
    defer if (!kept) ctx.gpa.free(bytes);
    const read = codec.icc.read(ctx.gpa, bytes) catch |err| {
        const why: []const u8 = switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.InvalidProfile => "not an ICC profile Bayerz can read",
            error.NotRgb => "not an RGB profile (CMYK and grey are not supported yet)",
            error.LutOnly => "an RGB profile made of lookup tables, not supported yet (only matrix and curves)",
            error.NotOutput => "an input, abstract or link profile, not one to write pictures in",
        };
        return .{ .failed = try ctx.fail(.failure, "{f}: {s}", .{ cli.text(arg), why }) };
    };
    defer for (read.tables) |t| ctx.gpa.free(t);
    defer if (!kept) ctx.gpa.free(read.description);
    const t = try ctx.gpa.create(kernels.output.Table);
    defer if (!kept) ctx.gpa.destroy(t);
    kernels.output.build(read.rgb, t) catch
        return .{ .failed = try ctx.fail(.failure, "{f}: its colorants have no inverse", .{cli.text(arg)}) };
    // The encoders check the profile again: one they would refuse is refused here.
    (codec.Color{ .icc = .{ .data = bytes, .description = read.description } }).validate() catch
        return .{ .failed = try ctx.fail(.failure, "{f}: not an ICC profile Bayerz can read", .{cli.text(arg)}) };
    kept = true;
    return .{ .output = .{ .table = t, .icc = bytes, .description = read.description, .builtin = null } };
}
