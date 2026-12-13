//! bz_modules: the processing modules, one file each, in pipeline order, and the edit that
//! says how they are used on one picture.

const std = @import("std");
const pipe = @import("bz_pipe");

/// Every module, in the order the pipeline runs them.
pub const list = .{
    @import("hot_pixels.zig"),
    @import("highlights.zig"),
    @import("chromatic_aberration.zig"),
    @import("denoise.zig"),
    @import("demosaic.zig"),
    @import("retouch.zig"),
    @import("lens.zig"),
    @import("crop.zig"),
    @import("white_balance.zig"),
    @import("capture_sharpening.zig"),
    @import("exposure.zig"),
    @import("graduated_density.zig"),
    @import("vignette.zig"),
    @import("local_contrast.zig"),
    @import("colour_equalizer.zig"),
    @import("black_white.zig"),
    @import("colour_grading.zig"),
    @import("agx.zig"),
    @import("sharpen.zig"),
};

/// A module, by name.
pub const Id = blk: {
    var names: [list.len][:0]const u8 = undefined;
    for (list, 0..) |M, i| {
        names[i] = M.name;
        for (names[0..i]) |n| if (std.mem.eql(u8, n, M.name)) @compileError("two modules named " ++ M.name);
    }
    const Tag = std.math.IntFittingRange(0, list.len - 1);
    break :blk @Enum(Tag, .exhaustive, &names, &std.simd.iota(Tag, list.len));
};

/// The parameters of any module, tagged by which.
pub const Params = blk: {
    var names: [list.len][:0]const u8 = undefined;
    var types: [list.len]type = undefined;
    for (list, 0..) |M, i| {
        names[i] = M.name;
        types[i] = M.Params;
    }
    const attrs: [list.len]std.builtin.Type.Union.FieldAttributes = @splat(.{});
    break :blk @Union(.auto, Id, &names, &types, &attrs);
};

/// What each module declares, indexed by `Id`.
pub const infos: [list.len]pipe.Info = blk: {
    var out: [list.len]pipe.Info = undefined;
    for (list, 0..) |M, i| out[i] = pipe.info(M);
    break :blk out;
};

pub fn info(id: Id) pipe.Info {
    return infos[@backingInt(id)];
}

/// The levels of a module's presets: a module may declare `presets: [3]Params`, low, medium and
/// high, its medium being its defaults.
pub const Level = enum { low, medium, high };

/// Module `id`'s presets, by `Level`; empty for a module without.
pub fn presets(id: Id) []const Params {
    switch (id) {
        inline else => |tag| {
            const M = list[@backingInt(tag)];
            if (!@hasDecl(M, "presets")) return &.{};
            const out = comptime blk: {
                if (M.presets.len != std.enums.values(Level).len) @compileError(M.name ++ ": presets low, medium and high");
                if (!std.meta.eql(M.presets[1], M.Params{})) @compileError(M.name ++ ": the medium preset is the defaults");
                var ps: [M.presets.len]Params = undefined;
                for (M.presets, &ps) |p, *d| d.* = @unionInit(Params, M.name, p);
                const final = ps;
                break :blk final;
            };
            return &out;
        },
    }
}

/// The preset `params` are, if any (else they were set by hand).
pub fn presetOf(params: Params) ?Level {
    for (presets(std.meta.activeTag(params)), 0..) |p, i| if (std.meta.eql(p, params)) return @fromBackingInt(@intCast(i));
    return null;
}

/// The module called `name`, if any.
pub fn byName(name: []const u8) ?Id {
    return std.meta.stringToEnum(Id, name);
}

/// Module `id`'s defaults.
pub fn defaults(id: Id) Params {
    switch (id) {
        inline else => |tag| return @unionInit(Params, @tagName(tag), .{}),
    }
}

pub const Edit = @import("Edit.zig");
/// The highlights' own: how clipped light is rebuilt.
pub const highlights = @import("highlights.zig");
/// The white balance's own: what a picked light becomes.
pub const white_balance = @import("white_balance.zig");
/// AgX's own: a range read from a picture as its parameters take it.
pub const agx = @import("agx.zig");
/// The colour equalizer's own: its nodes and looks.
pub const colour_equalizer = @import("colour_equalizer.zig");
/// Black and white's own: its colours and looks.
pub const black_white = @import("black_white.zig");
/// Colour grading's own: its zones and looks.
pub const colour_grading = @import("colour_grading.zig");
/// Local contrast's own: its looks.
pub const local_contrast = @import("local_contrast.zig");
/// Graduated density's own: its band.
pub const graduated_density = @import("graduated_density.zig");
/// Vignetting's own: its oval.
pub const vignette = @import("vignette.zig");
/// Chromatic aberration's own.
pub const chromatic_aberration = @import("chromatic_aberration.zig");
/// Retouching's own.
pub const retouch = @import("retouch.zig");
/// Lens corrections' own.
pub const lens = @import("lens.zig");
/// Crop and straighten's own: its shapes.
pub const crop = @import("crop.zig");
/// What the fixed chain of the kernels needs from an edit.
pub const plan = @import("plan.zig");

test {
    std.testing.refAllDecls(@This());
    _ = @import("tests/edit_test.zig");
}

test "the registry" {
    try std.testing.expectEqual(Id.exposure, byName("exposure").?);
    try std.testing.expectEqual(null, byName("exposures"));
    try std.testing.expectEqualStrings("demosaic", info(.demosaic).name);
    try std.testing.expect(info(.exposure).masks and info(.exposure).repeatable);
    try std.testing.expect(!info(.agx).masks and !info(.agx).repeatable);
    try std.testing.expectEqual(@as(f32, 0), defaults(.exposure).exposure.ev);
    try std.testing.expectEqualStrings("ev", info(.exposure).fields[0].name);
    try std.testing.expect(info(.highlights).presence == .on and !info(.highlights).masks);
    try std.testing.expect(info(.exposure).fixed("") and !info(.exposure).fixed("sky") and info(.white_balance).fixed(""));
    try std.testing.expect(!info(.capture_sharpening).fixed("") and info(.capture_sharpening).implied());
    try std.testing.expectEqual(.reconstruct, defaults(.highlights).highlights.method);
    try std.testing.expect(info(.white_balance).masks and info(.white_balance).repeatable);
    try std.testing.expect(info(.white_balance).fields[3].advanced and !info(.white_balance).fields[0].advanced);
    try std.testing.expect(info(.capture_sharpening).masks and !info(.capture_sharpening).repeatable and info(.capture_sharpening).presence == .on);
    try std.testing.expectEqual(@as(f32, 100), defaults(.capture_sharpening).capture_sharpening.amount);
    try std.testing.expect(info(.denoise).masks and info(.denoise).repeatable and info(.denoise).presence == .off and !info(.denoise).implied());
}

test presetOf {
    try std.testing.expectEqual(Level.medium, presetOf(defaults(.denoise)).?);
    try std.testing.expectEqual(Level.medium, presetOf(defaults(.sharpen)).?);
    try std.testing.expectEqual(Level.high, presetOf(presets(.sharpen)[2]).?);
    var p = defaults(.denoise);
    p.denoise.luminance = 81;
    try std.testing.expectEqual(null, presetOf(p));
    try std.testing.expectEqual(null, presetOf(defaults(.exposure)));
    try std.testing.expectEqual(0, presets(.agx).len);
}

/// What a module does after one of its fields is set (a module may declare `afterSet`).
pub fn afterSet(params: *Params, field: []const u8) void {
    switch (params.*) {
        inline else => |*p, tag| {
            const M = list[@backingInt(tag)];
            if (@hasDecl(M, "afterSet")) M.afterSet(p, field);
        },
    }
}
