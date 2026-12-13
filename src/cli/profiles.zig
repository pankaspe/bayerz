//! `--profile NAME|FILE`: the colour space a picture is written in. A built-in space by name
//! (its profile is Bayerz's own, made here: the RGB spaces, and `cmyk`, a generic coated
//! press), or an ICC profile file, embedded as it is: an RGB one of matrix and curves, or an RGB
//! or CMYK one of lookup tables.

const std = @import("std");
const core = @import("bz_core");
const kernels = @import("bz_kernels");
const codec = @import("bz_codec");
const cli = @import("root.zig");

const Builtin = core.profile.Builtin;

/// The words `--profile` takes, for messages and help.
pub const words = "srgb, display-p3, adobe-rgb, prophoto, rec2020, cmyk or an ICC file";

/// The generic press's word, and its profile's name.
pub const press_word = "cmyk";
pub const press_title = "Bayerz Generic Coated (CMYK)";

/// The space chosen, ready for the develop and the encoders.
pub const Output = struct {
    /// The space's table for AgX; null for sRGB (AgX's own encoding). Rec. 2020's when a cube
    /// follows.
    table: ?*kernels.output.Table = null,
    /// The cube to a device of lookup tables, last of all; null for spaces of matrix and curves.
    cube: ?*kernels.cube.Table = null,
    /// RGB, or CMYK.
    channels: codec.Raster.Channels = .rgb,
    /// The profile embedded (owned).
    icc: []u8,
    /// The profile's name (owned).
    description: []u8,
    /// Built in, or read from a file.
    builtin: ?Builtin,
    /// The generic press (`cmyk`).
    press: bool = false,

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
        if (b != .srgb) out.table = try tableOf(gpa, b.rgb());
        return out;
    }

    /// The generic press: its profile made, then read back as any file is.
    pub fn ofPress(gpa: std.mem.Allocator, io: std.Io) (std.mem.Allocator.Error || std.Io.Cancelable)!Output {
        const p = try core.press.Press.init(io);
        var t = try core.press.tables(gpa, io, &p);
        defer t.deinit(gpa);
        const bytes = try codec.icc.writePrinter(gpa, .{ .description = press_title, .media_white = core.press.paperWhite(), .tables = &t });
        var kept = false;
        defer if (!kept) gpa.free(bytes);
        var d = codec.icc.readDevice(gpa, bytes) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => unreachable,
        };
        defer d.deinit();
        var out = try ofDevice(gpa, io, &d, bytes);
        out.press = true;
        kept = true;
        return out;
    }

    /// The space of `d` (the profile `bytes`, which the result keeps).
    fn ofDevice(gpa: std.mem.Allocator, io: std.Io, d: *const codec.icc.Device, bytes: []u8) (std.mem.Allocator.Error || std.Io.Cancelable)!Output {
        const description = try gpa.dupe(u8, d.description);
        errdefer gpa.free(description);
        const table = tableOf(gpa, Builtin.rec2020.rgb()) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.InvalidProfile => unreachable,
        };
        errdefer gpa.destroy(table);
        const cube = try gpa.create(kernels.cube.Table);
        errdefer gpa.destroy(cube);
        try kernels.cube.build(io, &d.output, cube);
        return .{
            .table = table,
            .cube = cube,
            .channels = if (d.output.channels == 4) .cmyk else .rgb,
            .icc = bytes,
            .description = description,
            .builtin = null,
        };
    }

    /// How the encoders tag the picture: PNG's own sRGB mark for sRGB, else the profile.
    pub fn color(o: Output, png: bool) codec.Color {
        if (png and o.builtin == .srgb) return .srgb;
        return .{ .icc = .{ .data = o.icc, .description = o.description } };
    }

    /// So wide that 8 bits may band smooth skies: ProPhoto and Rec. 2020.
    pub fn wide(o: Output) bool {
        const b = o.builtin orelse return false;
        return b == .prophoto or b == .rec2020;
    }

    /// The name printed: the built-in word, or the profile's description.
    pub fn name(o: Output) []const u8 {
        if (o.press) return press_word;
        return if (o.builtin) |b| b.word() else o.description;
    }

    pub fn deinit(o: *Output, gpa: std.mem.Allocator) void {
        if (o.table) |t| gpa.destroy(t);
        if (o.cube) |c| gpa.destroy(c);
        gpa.free(o.icc);
        gpa.free(o.description);
        o.* = undefined;
    }
};

fn tableOf(gpa: std.mem.Allocator, rgb: core.profile.Rgb) (std.mem.Allocator.Error || kernels.output.Error)!*kernels.output.Table {
    const t = try gpa.create(kernels.output.Table);
    errdefer gpa.destroy(t);
    try kernels.output.build(rgb, t);
    return t;
}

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
    const t = tableOf(ctx.gpa, read.rgb) catch |err| switch (err) {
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
