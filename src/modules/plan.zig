//! From an edit to what the chain of the kernels runs (`kernels.develop.Options`, the same on
//! the CPU and the GPU). The unnamed exposure is the picture's own (the camera's without it).
//! Exposures without a mask scale every pixel alike: those before the first one with a mask
//! are one factor, folded into the input colour matrix with the picture's own; from that one
//! on, each instance is a stage of its own, in order, so every mask reads the picture its
//! instance gets. Named masks are evaluated once, before any exposure. Instances switched off
//! are left out.
//!
//! White balance instances without a mask, at full opacity, set the picture's balance, folded
//! into the input colour matrix (the last one wins); one with a mask or a lower opacity is a
//! stage that rebalances its part from the picture's balance (mixed light).
//!
//! Hot pixels are fixed unless switched off, first of the base.
//!
//! Capture sharpening, on unless switched off, follows the white balance: after the input
//! colour and after any white balance stage. Denoise, when on, is part of the base (on the
//! mosaic, before the demosaic): the first instance, unmasked at full opacity, denoises the
//! mosaic; every other one (`Options.denoised`) denoises the mosaic as it was and takes its
//! part of the result, its mask read with the picture's balance and own exposure. Colour
//! equalizers, black and whites' mixes, then colour gradings, follow the exposures, each a
//! stage. Sharpen instances and black and whites' finishes run on the formed picture, after AgX
//! (`Options.post`).

const std = @import("std");
const kernels = @import("bz_kernels");
const core = @import("bz_core");
const pipe = @import("bz_pipe");
const Edit = @import("Edit.zig");
const modules = @import("root.zig");
const kmask = kernels.mask;
const Stage = kernels.develop.Stage;
const white_balance = @import("white_balance.zig");
const agx = @import("agx.zig");
const capture_sharpening = @import("capture_sharpening.zig");
const denoise = @import("denoise.zig");
const hot_pixels = @import("hot_pixels.zig");
const sharpen = @import("sharpen.zig");
const colour_equalizer = @import("colour_equalizer.zig");
const colour_grading = @import("colour_grading.zig");
const black_white = @import("black_white.zig");
const local_contrast = @import("local_contrast.zig");
const graduated_density = @import("graduated_density.zig");
const vignette = @import("vignette.zig");
const crop = @import("crop.zig");
const Post = kernels.develop.Post;
const White = kernels.white_point.White;

pub const Error = error{OutOfMemory};

/// The options for an edit, owning what they point to.
pub const Plan = struct {
    arena: std.heap.ArenaAllocator,
    options: kernels.develop.Options,
    /// The instance names of `options.denoised`, one each.
    denoised_names: []const []const u8 = &.{},

    pub fn deinit(p: *Plan) void {
        p.arena.deinit();
        p.* = undefined;
    }
};

/// Whether instance `i` acts on some pixels more than on others.
fn isMasked(i: Edit.Instance) bool {
    return i.mask.len != 0;
}

pub fn make(gpa: std.mem.Allocator, e: *const Edit) Error!Plan {
    return makeShowing(gpa, e, null);
}

/// An instance whose mask is shown, by module and name; for a colour grading, with `zone`, the
/// part of its mask in that zone (shown even when it has no mask).
pub const Shown = struct { module: modules.Id, name: []const u8, zone: ?colour_grading.Zone = null };

/// `make`, with the mask of instance `shown` over the picture as it leaves that instance
/// (`Options.show_mask`; what comes after it left out). An instance that has no mask, or none
/// by that name, shows nothing: the plan is `make`'s.
pub fn makeShowing(gpa: std.mem.Allocator, e: *const Edit, shown: ?Shown) Error!Plan {
    return build(gpa, e, shown, .show);
}

/// What instance `at`'s mask reads: the plan of what comes before it, without it (`make`'s
/// when the edit lacks it).
pub fn makeBefore(gpa: std.mem.Allocator, e: *const Edit, at: Shown) Error!Plan {
    return build(gpa, e, at, .before);
}

fn build(gpa: std.mem.Allocator, e: *const Edit, shown: ?Shown, mode: enum { show, before }) Error!Plan {
    var plan: Plan = .{ .arena = .init(gpa), .options = .{} };
    errdefer plan.arena.deinit();
    var b: Builder = .{ .arena = plan.arena.allocator(), .edit = e };
    b.options.crop = crop.of(e);
    const zone: ?colour_grading.Zone = if (shown) |sh| (if (sh.module == .colour_grading) sh.zone else null) else null;
    const showing: ?*const Edit.Instance = if (shown) |sh| if (e.find(sh.module, sh.name)) |i| (if (mode == .before or isMasked(i.*) or zone != null) i else null) else null else null;
    if (showing) |i| if (i.id() == .denoise) {
        // Its mask reads the picture before any denoise, with the picture's balance and own
        // exposure: what comes after it is left out, but those.
        if (mainWhite(e)) |p| {
            b.options.white = whiteOf(p);
            b.options.adaptation = p.adaptation / 100;
        }
        b.options.exposure = mainExposure(e);
    };
    var stopped = false;
    var sharpened = false;
    for (e.instances.items) |*i| {
        // Capture sharpening runs with its defaults when the edit lacks it.
        if (!sharpened and @backingInt(i.id()) > @backingInt(modules.Id.capture_sharpening)) {
            try b.stages.append(b.arena, capturedAt(.{}));
            sharpened = true;
        }
        if (i.id() == .capture_sharpening) sharpened = true;
        // Hot pixels are fixed unless switched off.
        if (i.id() == .hot_pixels and !i.enabled) b.options.hot_pixels = null;
        // Highlights switched off: nothing done to them.
        if (i.id() == .highlights and !i.enabled) b.options.highlights = null;
        // Chromatic aberration switched off: neither part.
        if (i.id() == .chromatic_aberration and !i.enabled) {
            b.options.lateral_ca = false;
            b.options.fringe = .off;
        }
        // Lens corrections switched off: neither.
        if (i.id() == .lens and !i.enabled) b.options.lens = .none;
        if (showing == i) {
            stopped = true;
            if (i.id() == .denoise) {
                b.options.denoise = null;
                b.denoised.clearRetainingCapacity();
                b.denoised_names.clearRetainingCapacity();
                b.raw_named.clearRetainingCapacity();
                b.raw_names.clearRetainingCapacity();
                if (mode == .before) break;
                try b.stages.append(b.arena, .{ .raw = .{ .mask = try b.maskOf(i.*) } });
                b.options.show_mask = true;
                break;
            }
            if (mode == .before) break;
            // Shown even while off: its mask is what is looked at. Nothing after AgX runs
            // under a mask shown: the post stages before it are left out, and a black and
            // white's finish (its mask is its mix's, shown as a stage's).
            b.staged = true;
            b.post.clearRetainingCapacity();
            try b.add(i.*);
            if (i.id() == .black_white) b.post.clearRetainingCapacity();
            if (zone) |z| try b.zoneShown(i.params.colour_grading, z);
            b.options.show_mask = true;
            break;
        }
        if (i.enabled) try b.add(i.*);
    }
    if (!sharpened and !stopped) try b.stages.append(b.arena, capturedAt(.{}));
    b.options.ev = @floatCast(b.ev);
    b.options.named = b.named.items;
    b.options.stages = b.stages.items;
    b.options.post = b.post.items;
    b.options.denoised = b.denoised.items;
    b.options.raw_named = b.raw_named.items;
    plan.options = b.options;
    plan.denoised_names = b.denoised_names.items;
    return plan;
}

/// A plan being made, instance after instance.
const Builder = struct {
    arena: std.mem.Allocator,
    edit: *const Edit,
    options: kernels.develop.Options = .{},
    stages: std.ArrayList(Stage) = .empty,
    post: std.ArrayList(Post) = .empty,
    named: std.ArrayList(kmask.Mask) = .empty,
    names: std.ArrayList([]const u8) = .empty,
    denoised: std.ArrayList(kernels.develop.MaskedDenoise) = .empty,
    denoised_names: std.ArrayList([]const u8) = .empty,
    /// The named masks the masked denoising uses: read on the mosaic, apart.
    raw_named: std.ArrayList(kmask.Mask) = .empty,
    raw_names: std.ArrayList([]const u8) = .empty,
    /// The exposures folded so far, beyond the picture's own.
    ev: f64 = 0,
    /// Whether an exposure with a mask came: every exposure from there is a stage.
    staged: bool = false,

    /// What instance `i`, on, adds.
    fn add(b: *Builder, i: Edit.Instance) Error!void {
        switch (i.params) {
            .exposure => |p| {
                // The picture's own: first and unmasked (the edit's rules).
                if (i.name.len == 0) {
                    b.options.exposure = p.ev;
                    return;
                }
                b.staged = b.staged or isMasked(i);
                if (!b.staged) {
                    // Without a mask, opacity blends the scaled light with the light itself: a
                    // factor of 1 + (2^ev − 1)·opacity, which stays a factor. At full opacity
                    // the stops add.
                    b.ev += if (i.opacity == 1) p.ev else std.math.log2(1 + (std.math.exp2(@as(f64, p.ev)) - 1) * i.opacity);
                    return;
                }
                try b.stages.append(b.arena, .{ .exposure = .{ .ev = p.ev, .mask = try b.maskOf(i), .opacity = i.opacity } });
            },
            .white_balance => |p| {
                if (!isMasked(i) and i.opacity == 1) {
                    b.options.white = whiteOf(p);
                    b.options.adaptation = p.adaptation / 100;
                    return;
                }
                // White balance comes before every exposure: its masks read the picture before
                // them, so exposures still fold into the matrix after it.
                try b.stages.append(b.arena, .{ .white_balance = .{ .white = whiteOf(p), .adaptation = p.adaptation / 100, .mask = try b.maskOf(i), .opacity = i.opacity } });
            },
            .capture_sharpening => |p| {
                var st = capturedAt(p);
                st.sharpen.mask = try b.maskOf(i);
                st.sharpen.opacity = i.opacity;
                try b.stages.append(b.arena, st);
            },
            .graduated_density => |p| try b.stages.append(b.arena, .{ .graduated = .{ .settings = graduated_density.settingsOf(p), .mask = try b.maskOf(i), .opacity = i.opacity } }),
            .vignette => |p| try b.stages.append(b.arena, .{ .vignette = .{ .settings = vignette.settingsOf(p), .mask = try b.maskOf(i), .opacity = i.opacity } }),
            .local_contrast => |p| try b.stages.append(b.arena, .{ .local_contrast = .{ .settings = local_contrast.settingsOf(p), .mask = try b.maskOf(i), .opacity = i.opacity } }),
            .colour_equalizer => |p| try b.stages.append(b.arena, .{ .colour_equalizer = .{ .settings = colour_equalizer.settingsOf(p), .mask = try b.maskOf(i), .opacity = i.opacity } }),
            .colour_grading => |p| try b.stages.append(b.arena, .{ .colour_grading = .{ .settings = colour_grading.settingsOf(p), .mask = try b.maskOf(i), .opacity = i.opacity } }),
            .black_white => |p| {
                const m = try b.maskOf(i);
                try b.stages.append(b.arena, .{ .black_white = .{ .mix = black_white.mixOf(p), .mask = m, .opacity = i.opacity } });
                // The finish after AgX, through the mask the mix read; none when it does nothing.
                const f = black_white.finishOf(p);
                if (!f.neutral()) try b.post.append(b.arena, .{ .finish = f, .mask = m, .opacity = i.opacity, .stage = b.stages.items.len - 1 });
            },
            .sharpen => |p| try b.post.append(b.arena, .{ .settings = sharpen.settingsOf(p), .mask = try b.maskOf(i), .opacity = i.opacity }),
            .hot_pixels => |p| b.options.hot_pixels = hot_pixels.settingsOf(p),
            .highlights => |p| b.options.highlights = p.method,
            .chromatic_aberration => |p| {
                b.options.lateral_ca = p.lateral;
                b.options.fringe = p.fringe;
            },
            .lens => |p| b.options.lens = .{ .distortion = p.distortion, .vignetting = p.vignetting },
            .retouch => b.options.retouch = try spotsOf(b.arena, i.spots),
            // Read before any instance (`build`): the same whatever is shown.
            .crop => {},
            .denoise => |p| {
                const settings = denoise.settingsOf(p);
                if (b.options.denoise == null and b.denoised.items.len == 0 and !isMasked(i) and i.opacity == 1) {
                    b.options.denoise = settings;
                    return;
                }
                const m: ?kmask.Mask = if (isMasked(i)) try kernelMask(b.arena, b.edit, i.mask, i.refine, &b.raw_named, &b.raw_names) else null;
                try b.denoised.append(b.arena, .{ .settings = settings, .mask = m, .opacity = i.opacity });
                try b.denoised_names.append(b.arena, try b.arena.dupe(u8, i.name));
            },
            .agx => |p| b.options.look = agx.lookOf(p),
            .demosaic => |p| b.options.false_colour = p.false_colour,
        }
    }

    /// The last stage, a colour grading, masked by its zone `z` as well: what is shown.
    fn zoneShown(b: *Builder, p: colour_grading.Params, z: colour_grading.Zone) Error!void {
        const st = &b.stages.items[b.stages.items.len - 1].colour_grading;
        const own: []const kmask.Part = if (st.mask) |m| m.parts else &.{};
        const parts = try b.arena.alloc(kmask.Part, own.len + 1);
        @memcpy(parts[0..own.len], own);
        parts[own.len] = .{ .op = if (own.len == 0) .add else .intersect, .source = .{ .range = .{ .channel = .luminance, .points = colour_grading.zoneRange(p, z) } } };
        st.mask = .{ .parts = parts, .refine = if (st.mask) |m| m.refine else .{} };
    }

    /// The kernels' form of `i`'s mask; null when it has none.
    fn maskOf(b: *Builder, i: Edit.Instance) Error!?kmask.Mask {
        if (!isMasked(i)) return null;
        return try kernelMask(b.arena, b.edit, i.mask, i.refine, &b.named, &b.names);
    }
};

/// The picture's own exposure: the unnamed instance's, when on.
fn mainExposure(e: *const Edit) ?f32 {
    for (e.instances.items) |i| switch (i.params) {
        .exposure => |p| if (i.enabled and i.name.len == 0) return p.ev,
        else => {},
    };
    return null;
}

/// The white balance that sets the picture's: the last one on, unmasked, at full opacity.
fn mainWhite(e: *const Edit) ?white_balance.Params {
    var out: ?white_balance.Params = null;
    for (e.instances.items) |i| switch (i.params) {
        .white_balance => |p| if (i.enabled and !isMasked(i) and i.opacity == 1) {
            out = p;
        },
        else => {},
    };
    return out;
}

/// Capture sharpening's stage for `p`, everywhere.
fn capturedAt(p: capture_sharpening.Params) Stage {
    return .{ .sharpen = .{ .settings = capture_sharpening.settingsOf(p), .auto = p.auto_radius } };
}

/// The kernels' form of a white balance choice.
pub fn whiteOf(p: white_balance.Params) White {
    return switch (p.preset) {
        .as_shot => .as_shot,
        .auto => .auto,
        .custom => .{ .custom = .{ .kelvin = p.temperature, .tint = p.tint } },
        inline else => |preset| .{ .preset = @field(kernels.white_point.Preset, @tagName(preset)) },
    };
}

fn refineOf(r: pipe.mask.Refine) kmask.Refine {
    return .{ .feather = r.feather, .blur = r.blur, .contrast = r.contrast };
}

/// The kernels' form of a mask; named masks it uses are added to `named` once each.
fn kernelMask(arena: std.mem.Allocator, e: *const Edit, components: []const pipe.mask.Component, refine: pipe.mask.Refine, named: *std.ArrayList(kmask.Mask), names: *std.ArrayList([]const u8)) Error!kmask.Mask {
    const parts = try arena.alloc(kmask.Part, components.len);
    for (components, parts) |c, *part| {
        const op: kmask.Op = switch (c.op) {
            .add => .add,
            .intersect => .intersect,
            .subtract => .subtract,
        };
        part.* = .{
            .op = op,
            .source = switch (c.source) {
                .range => |r| .{ .range = rangeOf(r) },
                .named => |n| .{
                    .plane = for (names.items, 0..) |have, k| {
                        if (std.mem.eql(u8, have, n)) break @intCast(k);
                    } else blk: {
                        const m = e.findMask(n) orelse unreachable; // the edit's check keeps references good
                        const own = try kernelMask(arena, e, m.components, m.refine, named, names);
                        try named.append(arena, own);
                        try names.append(arena, n);
                        break :blk @intCast(named.items.len - 1);
                    },
                },
                .gradient => |g| .{ .shape = .{ .gradient = .{ .from = g.from, .to = g.to } } },
                .ellipse => |el| .{ .shape = .{ .ellipse = .{ .centre = el.centre, .radii = el.radii, .angle = el.angle, .feather = el.feather } } },
                .path => |pa| .{ .shape = .{ .path = .{ .segments = try flatPath(arena, pa.nodes), .feather = pa.feather } } },
            },
        };
    }
    return .{ .parts = parts, .refine = refineOf(refine) };
}

/// Retouching's spots as the kernels take them: paths as straight segments.
pub fn kernelSpots(arena: std.mem.Allocator, spots: []const pipe.retouch.Spot) Error![]const kernels.retouch.Spot {
    return spotsOf(arena, spots);
}

fn spotsOf(arena: std.mem.Allocator, spots: []const pipe.retouch.Spot) Error![]const kernels.retouch.Spot {
    const out = try arena.alloc(kernels.retouch.Spot, spots.len);
    for (spots, out) |s, *o| o.* = .{
        .shape = switch (s.shape) {
            .circle => |c| .{ .circle = .{ .centre = c.centre, .radius = c.radius } },
            .path => |nodes| .{ .path = try flatPath(arena, nodes) },
        },
        .source = s.source,
        .feather = s.feather,
        .mode = switch (s.mode) {
            .heal => .heal,
            .clone => .clone,
        },
        .opacity = s.opacity,
    };
    return out;
}

/// A path's curves as the kernels' straight segments.
fn flatPath(arena: std.mem.Allocator, nodes: []const pipe.mask.Node) Error![]const core.Pixel {
    const own = try arena.alloc(kmask.PathNode, nodes.len);
    for (nodes, own) |n, *o| o.* = .{ .at = n.at, .in = n.in, .out = n.out };
    const segments = try arena.alloc(core.Pixel, kmask.flatLen(own));
    kmask.flatten(own, segments);
    return segments;
}

fn rangeOf(r: pipe.mask.Range) kmask.Range {
    const channel: kmask.Channel = switch (r.channel) {
        inline else => |c| @field(kmask.Channel, @tagName(c)),
    };
    return .{ .channel = channel, .points = r.points, .invert = r.invert };
}

const testing = std.testing;

test "the picture's own exposure, the camera's without it; others add up, opacity scales the light" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        try testing.expectEqual(@as(?f32, null), p.options.exposure);
        try testing.expectEqual(@as(f32, 0), p.options.ev);
        // Capture sharpening only, at its defaults.
        try testing.expectEqual(@as(usize, 1), p.options.stages.len);
        try testing.expectEqual(capture_sharpening.settingsOf(.{}), p.options.stages[0].sharpen.settings);
        try testing.expect(p.options.stages[0].sharpen.auto);
        try testing.expectEqual(@as(usize, 0), p.options.post.len);
    }
    try e.set(gpa, "exposure.ev", "1.5", null);
    try e.set(gpa, "exposure:sky.ev", "-0.5", null);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        try testing.expectEqual(@as(?f32, 1.5), p.options.exposure);
        try testing.expectEqual(@as(f32, -0.5), p.options.ev);
    }
    // Half of a doubling: a factor of 1.5.
    try e.set(gpa, "exposure:sky.ev", "1", null);
    try e.setInstanceMask(gpa, "exposure:sky", &.{}, .{}, 0.5, null);
    var p = try make(gpa, &e);
    defer p.deinit();
    try testing.expectApproxEqAbs(@as(f32, std.math.log2(1.5)), p.options.ev, 1e-6);
}

test "from the first masked instance on, stages in order; named masks once each" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    const bright: pipe.mask.Component = .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 60, 100, 100 } } } };
    try e.setMask(gpa, "sky", &.{bright}, .{ .blur = 2 }, null);
    try e.set(gpa, "exposure.ev", "1", null);
    try e.set(gpa, "exposure:a.ev", "-1", null);
    try e.setInstanceMask(gpa, "exposure:a", &.{ .{ .op = .add, .source = .{ .named = "sky" } }, .{ .op = .intersect, .source = .{ .range = .{ .channel = .hue, .points = .{ 180, 200, 240, 260 }, .invert = true } } } }, .{ .feather = 4 }, 0.8, null);
    try e.set(gpa, "exposure:b.ev", "0.5", null);
    try e.set(gpa, "exposure:c.ev", "0.25", null);
    try e.setInstanceMask(gpa, "exposure:c", &.{.{ .op = .subtract, .source = .{ .named = "sky" } }}, .{}, 1, null);
    try e.set(gpa, "capture_sharpening.enabled", "false", null);
    var p = try make(gpa, &e);
    defer p.deinit();
    const o = p.options;
    try testing.expectEqual(@as(?f32, 1), o.exposure);
    try testing.expectEqual(@as(f32, 0), o.ev);
    try testing.expectEqual(@as(usize, 1), o.named.len);
    try testing.expectEqual(@as(f32, 2), o.named[0].refine.blur);
    try testing.expectEqual(kmask.Channel.luminance, o.named[0].parts[0].source.range.channel);
    try testing.expectEqual(@as(usize, 3), o.stages.len);
    const a = o.stages[0].exposure;
    try testing.expectEqual(@as(f32, -1), a.ev);
    try testing.expectEqual(@as(f32, 0.8), a.opacity);
    try testing.expectEqual(@as(f32, 4), a.mask.?.refine.feather);
    try testing.expectEqual(@as(u32, 0), a.mask.?.parts[0].source.plane);
    try testing.expect(a.mask.?.parts[1].source.range.invert);
    try testing.expectEqual(kmask.Op.intersect, a.mask.?.parts[1].op);
    try testing.expectEqual(@as(?kmask.Mask, null), o.stages[1].exposure.mask);
    try testing.expectEqual(@as(u32, 0), o.stages[2].exposure.mask.?.parts[0].source.plane);
}

test "a mask shown: the plan stops at its instance, even off; one without a mask shows nothing" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    const bright: pipe.mask.Component = .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 60, 100, 100 } } } };
    try e.set(gpa, "exposure:a.ev", "-1", null);
    try e.setInstanceMask(gpa, "exposure:a", &.{bright}, .{}, 0.8, null);
    try e.set(gpa, "exposure:a.enabled", "false", null);
    try e.set(gpa, "exposure:b.ev", "0.5", null);
    try e.setInstanceMask(gpa, "exposure:b", &.{bright}, .{}, 1, null);
    try e.set(gpa, "exposure:c.ev", "0.25", null);
    {
        var p = try makeShowing(gpa, &e, .{ .module = .exposure, .name = "a" });
        defer p.deinit();
        try testing.expect(p.options.show_mask);
        const st = p.options.stages;
        // Capture sharpening at its defaults, then the instance shown, nothing after it.
        try testing.expectEqual(@as(usize, 2), st.len);
        try testing.expectEqual(@as(f32, -1), st[1].exposure.ev);
        try testing.expect(st[1].exposure.mask != null);
    }
    for ([_]Shown{ .{ .module = .exposure, .name = "c" }, .{ .module = .exposure, .name = "none" } }) |sh| {
        var p = try makeShowing(gpa, &e, sh);
        defer p.deinit();
        var q = try make(gpa, &e);
        defer q.deinit();
        try testing.expect(!p.options.show_mask);
        try testing.expectEqual(q.options.stages.len, p.options.stages.len);
    }
}

test "colour grading: a stage after the equalizers; a zone shown, masked or not" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "colour_grading:a.shadows_strength", "40", null);
    try e.set(gpa, "colour_equalizer:b.saturation_1", "20", null);
    try e.set(gpa, "colour_grading:c.vibrance", "30", null);
    const bright: pipe.mask.Component = .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 60, 100, 100 } } } };
    try e.setInstanceMask(gpa, "colour_grading:c", &.{bright}, .{}, 0.5, null);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        const st = p.options.stages;
        try testing.expectEqual(@as(usize, 4), st.len);
        try testing.expect(st[1] == .colour_equalizer);
        try testing.expectEqual(@as(f32, 0.4), st[2].colour_grading.settings.zones[0].strength);
        try testing.expectEqual(null, st[2].colour_grading.mask);
        try testing.expectEqual(@as(f32, 0.5), st[3].colour_grading.opacity);
    }
    {
        // No mask of its own: the zone alone.
        var p = try makeShowing(gpa, &e, .{ .module = .colour_grading, .name = "a", .zone = .highlights });
        defer p.deinit();
        try testing.expect(p.options.show_mask);
        const m = p.options.stages[p.options.stages.len - 1].colour_grading.mask.?;
        try testing.expectEqual(@as(usize, 1), m.parts.len);
        try testing.expectEqual(kmask.Op.add, m.parts[0].op);
        try testing.expectEqual([4]f32{ 58, 82, 101, 101 }, m.parts[0].source.range.points);
    }
    {
        // Its own mask, and the zone within it.
        var p = try makeShowing(gpa, &e, .{ .module = .colour_grading, .name = "c", .zone = .shadows });
        defer p.deinit();
        const m = p.options.stages[p.options.stages.len - 1].colour_grading.mask.?;
        try testing.expectEqual(@as(usize, 2), m.parts.len);
        try testing.expectEqual(kmask.Op.intersect, m.parts[1].op);
    }
    {
        // Without a zone, one without a mask shows nothing.
        var p = try makeShowing(gpa, &e, .{ .module = .colour_grading, .name = "a" });
        defer p.deinit();
        try testing.expect(!p.options.show_mask);
    }
}

test "local contrast: a stage after the exposures, before the equalizers, masked" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "colour_equalizer:b.saturation_1", "20", null);
    try e.set(gpa, "local_contrast:a.coarse", "50", null);
    try e.set(gpa, "exposure:sky.ev", "-1", null);
    const bright: pipe.mask.Component = .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 60, 100, 100 } } } };
    try e.setInstanceMask(gpa, "exposure:sky", &.{bright}, .{}, 1, null);
    try e.setInstanceMask(gpa, "local_contrast:a", &.{bright}, .{}, 0.6, null);
    var p = try make(gpa, &e);
    defer p.deinit();
    const st = p.options.stages;
    // Capture sharpening, the masked exposure, local contrast, the equalizer.
    try testing.expectEqual(@as(usize, 4), st.len);
    try testing.expect(st[1] == .exposure);
    try testing.expectEqual(@as(f32, 0.5), st[2].local_contrast.settings.coarse);
    try testing.expectEqual(@as(f32, 0.25), st[2].local_contrast.settings.fine);
    try testing.expectEqual(@as(f32, 0.6), st[2].local_contrast.opacity);
    try testing.expect(st[2].local_contrast.mask != null);
    try testing.expect(st[3] == .colour_equalizer);
}

test "graduated density: a stage after the exposures, before local contrast, masked" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "local_contrast:a.coarse", "50", null);
    try e.set(gpa, "graduated_density:sky.density", "-2", null);
    try e.set(gpa, "graduated_density:sky.angle", "10", null);
    try e.set(gpa, "graduated_density:sky.y", "40", null);
    try e.set(gpa, "exposure:land.ev", "1", null);
    const bright: pipe.mask.Component = .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 60, 100, 100 } } } };
    try e.setInstanceMask(gpa, "exposure:land", &.{bright}, .{}, 1, null);
    try e.setInstanceMask(gpa, "graduated_density:sky", &.{bright}, .{}, 0.8, null);
    var p = try make(gpa, &e);
    defer p.deinit();
    const st = p.options.stages;
    // Capture sharpening, the masked exposure, the filter, local contrast.
    try testing.expectEqual(@as(usize, 4), st.len);
    try testing.expect(st[1] == .exposure);
    const g = st[2].graduated;
    try testing.expectEqual(@as(f32, -2), g.settings.density);
    try testing.expectEqual(@as(f32, 10), g.settings.angle);
    try testing.expectEqual([2]f32{ 0.5, 0.4 }, g.settings.centre);
    try testing.expectEqual(@as(f32, 0.8), g.opacity);
    try testing.expect(g.mask != null);
    try testing.expect(st[3] == .local_contrast);
}

test "vignette: a stage after the graduated filters, before local contrast, masked" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "local_contrast:a.coarse", "50", null);
    try e.set(gpa, "vignette:edges.amount", "-1.5", null);
    try e.set(gpa, "vignette:edges.roundness", "100", null);
    try e.set(gpa, "vignette:edges.x", "40", null);
    try e.set(gpa, "graduated_density:sky.density", "-2", null);
    const bright: pipe.mask.Component = .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 60, 100, 100 } } } };
    try e.setInstanceMask(gpa, "vignette:edges", &.{bright}, .{}, 0.6, null);
    var p = try make(gpa, &e);
    defer p.deinit();
    const st = p.options.stages;
    // Capture sharpening, the filter, the vignette, local contrast.
    try testing.expectEqual(@as(usize, 4), st.len);
    try testing.expect(st[1] == .graduated);
    const v = st[2].vignette;
    try testing.expectEqual(@as(f32, -1.5), v.settings.amount);
    try testing.expectEqual(@as(f32, 1), v.settings.round);
    try testing.expectEqual([2]f32{ 0.4, 0.5 }, v.settings.centre);
    try testing.expectEqual(@as(f32, 0.6), v.opacity);
    try testing.expect(v.mask != null);
    try testing.expect(st[3] == .local_contrast);
}

test "what an instance's mask reads: the plan before it" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "exposure:a.ev", "-1", null);
    try e.setInstanceMask(gpa, "exposure:a", &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 60, 100, 100 } } } }}, .{}, 1, null);
    try e.set(gpa, "exposure:b.ev", "0.5", null);
    try e.setInstanceMask(gpa, "exposure:b", &.{.{ .op = .add, .source = .{ .range = .{ .channel = .hue, .points = .{ 0, 10, 20, 30 } } } }}, .{}, 1, null);
    var p = try makeBefore(gpa, &e, .{ .module = .exposure, .name = "b" });
    defer p.deinit();
    try testing.expect(!p.options.show_mask);
    try testing.expectEqual(@as(usize, 2), p.options.stages.len);
    try testing.expectEqual(@as(f32, -1), p.options.stages[1].exposure.ev);
    var all = try makeBefore(gpa, &e, .{ .module = .exposure, .name = "new" });
    defer all.deinit();
    try testing.expectEqual(@as(usize, 3), all.options.stages.len);
}

test "the highlight method reaches the kernels" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        try testing.expectEqual(@as(?kernels.highlights.Method, .reconstruct), p.options.highlights);
    }
    try e.set(gpa, "highlights.method", "clip", null);
    var p = try make(gpa, &e);
    defer p.deinit();
    try testing.expectEqual(@as(?kernels.highlights.Method, .clip), p.options.highlights);
    try e.set(gpa, "highlights.enabled", "false", null);
    var off = try make(gpa, &e);
    defer off.deinit();
    try testing.expectEqual(@as(?kernels.highlights.Method, null), off.options.highlights);
    try testing.expectEqual(@as(?kernels.highlights.Method, null), off.options.making().highlights);
}

test "drawn shapes reach the kernels as they are" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.setMask(gpa, "top", &.{.{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0, 0.5 }, .to = .{ 0, 0 } } } }}, .{}, null);
    try e.setInstanceMask(gpa, "exposure:sky", &.{
        .{ .op = .add, .source = .{ .named = "top" } },
        .{ .op = .subtract, .source = .{ .ellipse = .{ .centre = .{ 0.3, 0.4 }, .radii = .{ 0.1, 0.05 }, .angle = 30, .feather = 0.2 } } },
    }, .{}, 1, null);
    try e.set(gpa, "capture_sharpening.enabled", "false", null);
    var p = try make(gpa, &e);
    defer p.deinit();
    const g = p.options.named[0].parts[0].source.shape.gradient;
    try testing.expectEqual([2]f32{ 0, 0.5 }, g.from);
    try testing.expectEqual([2]f32{ 0, 0 }, g.to);
    const el = p.options.stages[0].exposure.mask.?.parts[1].source.shape.ellipse;
    try testing.expectEqual([2]f32{ 0.3, 0.4 }, el.centre);
    try testing.expectEqual([2]f32{ 0.1, 0.05 }, el.radii);
    try testing.expectEqual(@as(f32, 30), el.angle);
    try testing.expectEqual(@as(f32, 0.2), el.feather);
}

test "planning fails cleanly when memory runs out" {
    const Run = struct {
        fn run(gpa: std.mem.Allocator, e: *const Edit) !void {
            var p = try make(gpa, e);
            p.deinit();
        }
    };
    var e: Edit = .{};
    defer e.deinit(testing.allocator);
    try e.setMask(testing.allocator, "sky", &.{.{ .op = .add, .source = .{ .range = .{ .channel = .blue, .points = .{ 0, 10, 20, 30 } } } }}, .{}, null);
    try e.setInstanceMask(testing.allocator, "exposure:a", &.{.{ .op = .add, .source = .{ .named = "sky" } }}, .{}, 1, null);
    try testing.checkAllAllocationFailures(testing.allocator, Run.run, .{&e});
}

test "white balance: unmasked instances set the picture's, masked ones are stages" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        try testing.expectEqual(White.as_shot, p.options.white);
        try testing.expectEqual(@as(f32, 1), p.options.adaptation);
    }
    try e.set(gpa, "white_balance.preset", "tungsten", null);
    try e.set(gpa, "white_balance.adaptation", "80", null);
    try e.set(gpa, "exposure.ev", "1", null);
    try e.set(gpa, "white_balance:lamp.temperature", "3000", null);
    try e.setInstanceMask(gpa, "white_balance:lamp", &.{.{ .op = .add, .source = .{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.2, 0.2 }, .angle = 0, .feather = 0.5 } } }}, .{}, 0.7, null);
    try e.set(gpa, "exposure:after.ev", "0.5", null);
    var p = try make(gpa, &e);
    defer p.deinit();
    const o = p.options;
    try testing.expectEqual(White{ .preset = .tungsten }, o.white);
    try testing.expectApproxEqAbs(@as(f32, 0.8), o.adaptation, 1e-6);
    // White balance runs before exposure: the exposures still fold into the matrix.
    try testing.expectEqual(@as(?f32, 1), o.exposure);
    try testing.expectEqual(@as(f32, 0.5), o.ev);
    // The white balance stage, then capture sharpening at its defaults.
    try testing.expectEqual(@as(usize, 2), o.stages.len);
    try testing.expect(o.stages[1] == .sharpen);
    const lamp = o.stages[0].white_balance;
    // Setting the temperature made the instance custom.
    try testing.expectEqual(White{ .custom = .{ .kelvin = 3000, .tint = 0 } }, lamp.white);
    try testing.expectEqual(@as(f32, 0.7), lamp.opacity);
    try testing.expect(lamp.mask != null);
}

test "white balance: every preset reaches the kernels" {
    inline for (@typeInfo(white_balance.Preset).@"enum".field_names) |n| {
        const w = whiteOf(.{ .preset = @field(white_balance.Preset, n), .temperature = 4000, .tint = 10 });
        if (std.mem.eql(u8, n, "custom")) {
            try testing.expectEqual(White{ .custom = .{ .kelvin = 4000, .tint = 10 } }, w);
        } else if (std.mem.eql(u8, n, "as_shot") or std.mem.eql(u8, n, "auto")) {
            try testing.expectEqualStrings(n, @tagName(w));
        } else try testing.expectEqualStrings(n, @tagName(w.preset));
    }
}

test "AgX's look reaches the kernels; its own look is neutral" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        try testing.expect(p.options.look.isNeutral());
    }
    try e.set(gpa, "agx.contrast", "100", null);
    try e.set(gpa, "agx.saturation", "-100", null);
    try e.set(gpa, "agx.pivot", "1", null);
    try e.set(gpa, "agx.white", "3", null);
    var p = try make(gpa, &e);
    defer p.deinit();
    try testing.expectEqual(@as(f32, 2), p.options.look.contrast);
    try testing.expectEqual(@as(f32, 0), p.options.look.saturation);
    try testing.expectEqual(@as(f32, 1), p.options.look.pivot);
    try testing.expectEqual(@as(f32, 3), p.options.look.white);
}

test "capture sharpening: on unless switched off, a stage after white balance" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "white_balance:lamp.temperature", "3000", null);
    try e.setInstanceMask(gpa, "white_balance:lamp", &.{.{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0, 1 }, .to = .{ 0, 0 } } } }}, .{}, 1, null);
    try e.set(gpa, "exposure:sky.ev", "1", null);
    try e.setInstanceMask(gpa, "exposure:sky", &.{.{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0, 1 }, .to = .{ 0, 0 } } } }}, .{}, 1, null);
    {
        // The edit lacks it: at its defaults, between the white balance and the exposure.
        var p = try make(gpa, &e);
        defer p.deinit();
        const st = p.options.stages;
        try testing.expectEqual(@as(usize, 3), st.len);
        try testing.expect(st[0] == .white_balance and st[2] == .exposure);
        try testing.expectEqual(capture_sharpening.settingsOf(.{}), st[1].sharpen.settings);
        try testing.expectEqual(@as(?kmask.Mask, null), st[1].sharpen.mask);
    }
    try e.set(gpa, "capture_sharpening.amount", "150", null);
    try e.set(gpa, "capture_sharpening.radius", "0.9", null);
    try e.setInstanceMask(gpa, "capture_sharpening", &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 20, 30, 100, 100 } } } }}, .{}, 0.5, null);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        const o = p.options;
        try testing.expectEqual(@as(usize, 3), o.stages.len);
        try testing.expect(o.stages[0] == .white_balance);
        const s = o.stages[1].sharpen;
        try testing.expectEqual(@as(f32, 1.5), s.settings.amount);
        try testing.expectEqual(@as(f32, 0.9), s.settings.radius);
        try testing.expectEqual(@as(f32, 1), s.settings.threshold);
        try testing.expectEqual(@as(f32, 0.5), s.opacity);
        try testing.expect(s.mask != null);
    }
    try e.set(gpa, "capture_sharpening.enabled", "false", null);
    var p = try make(gpa, &e);
    defer p.deinit();
    try testing.expectEqual(@as(usize, 2), p.options.stages.len);
}

test "hot pixels are fixed unless switched off; denoise only when on, as its parameters say" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        try testing.expectEqual(@as(?kernels.hot_pixels.Settings, .{}), p.options.hot_pixels);
        try testing.expectEqual(@as(?kernels.denoise.Settings, null), p.options.denoise);
        try testing.expect(p.options.making().hot_pixels != null);
    }
    try e.set(gpa, "hot_pixels.threshold", "3", null);
    try e.set(gpa, "denoise.enabled", "true", null);
    try e.set(gpa, "denoise.luminance", "50", null);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        try testing.expectEqual(@as(f32, 3), p.options.hot_pixels.?.threshold);
        try testing.expectEqual(@as(f32, 0.5), p.options.denoise.?.luminance);
        try testing.expectEqual(@as(f32, 1), p.options.denoise.?.colour);
    }
    try e.set(gpa, "hot_pixels.enabled", "false", null);
    var p = try make(gpa, &e);
    defer p.deinit();
    try testing.expectEqual(@as(?kernels.hot_pixels.Settings, null), p.options.hot_pixels);
    try testing.expectEqual(@as(?kernels.hot_pixels.Settings, null), p.options.making().hot_pixels);
}

test "black and white: its mix a stage, its finish after AgX through the same mask; shown, its mix's mask" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "black_white:a.filter", "red", null);
    try e.set(gpa, "black_white:b.blue", "-1", null);
    try e.set(gpa, "black_white:b.grain", "30", null);
    try e.set(gpa, "sharpen:s.amount", "200", null);
    try e.setInstanceMask(gpa, "black_white:b", &.{.{ .op = .add, .source = .{ .range = .{ .channel = .hue, .points = .{ 180, 200, 240, 260 } } } }}, .{}, 0.7, null);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        const st = p.options.stages;
        // Capture sharpening, then the two mixes.
        try testing.expectEqual(@as(usize, 3), st.len);
        try testing.expectEqual(kernels.black_white.filter_weights[@backingInt(kernels.black_white.Filter.red)], st[1].black_white.mix.weights);
        try testing.expectEqual(@as(f32, -1), st[2].black_white.mix.colours[@backingInt(kernels.black_white.Colour.blue)]);
        // A's finish does nothing: none. B's reads B's mask, then the sharpening.
        const post = p.options.post;
        try testing.expectEqual(@as(usize, 2), post.len);
        try testing.expectEqual(@as(f32, 0.3), post[0].finish.?.grain);
        try testing.expectEqual(@as(?usize, 2), post[0].stage);
        try testing.expectEqual(@as(f32, 0.7), post[0].opacity);
        try testing.expect(post[0].mask != null);
        try testing.expectEqual(null, post[1].finish);
    }
    {
        var p = try makeShowing(gpa, &e, .{ .module = .black_white, .name = "b" });
        defer p.deinit();
        try testing.expect(p.options.show_mask and !p.options.showsPost());
        try testing.expect(p.options.stages[p.options.stages.len - 1].black_white.mask != null);
    }
}

test "sharpen: after AgX, each instance in order with its mask; shown, it stops there" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "sharpen.enabled", "true", null);
    try e.set(gpa, "sharpen.amount", "300", null);
    try e.set(gpa, "sharpen:sky.radius", "2", null);
    try e.setInstanceMask(gpa, "sharpen:sky", &.{.{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0, 1 }, .to = .{ 0, 0 } } } }}, .{}, 0.6, null);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        const post = p.options.post;
        try testing.expectEqual(@as(usize, 2), post.len);
        try testing.expectEqual(@as(f32, 3), post[0].settings.amount);
        try testing.expectEqual(@as(?kmask.Mask, null), post[0].mask);
        try testing.expectEqual(@as(f32, 2), post[1].settings.radius);
        try testing.expectEqual(@as(f32, 0.6), post[1].opacity);
        try testing.expect(post[1].mask != null);
        // Capture sharpening is still the only scene stage.
        try testing.expectEqual(@as(usize, 1), p.options.stages.len);
    }
    {
        var p = try makeShowing(gpa, &e, .{ .module = .sharpen, .name = "sky" });
        defer p.deinit();
        try testing.expect(p.options.show_mask and p.options.showsPost());
        // Nothing after AgX runs under a mask shown: the one shown alone.
        try testing.expectEqual(@as(usize, 1), p.options.post.len);
        try testing.expectEqual(@as(f32, 2), p.options.post[0].settings.radius);
    }
    try e.set(gpa, "sharpen.enabled", "false", null);
    var p = try make(gpa, &e);
    defer p.deinit();
    try testing.expectEqual(@as(usize, 1), p.options.post.len);
}

test "capture sharpening: its radius read from the photo until set by hand" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "capture_sharpening.iterations", "15", null);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        try testing.expect(p.options.stages[0].sharpen.auto);
        try testing.expectEqual(@as(u32, 15), p.options.stages[0].sharpen.settings.iterations);
    }
    try e.set(gpa, "capture_sharpening.radius", "0.9", null);
    var p = try make(gpa, &e);
    defer p.deinit();
    try testing.expect(!p.options.stages[0].sharpen.auto);
    try testing.expectEqual(@as(f32, 0.9), p.options.stages[0].sharpen.settings.radius);
}

test "denoise: the first instance unmasked denoises the mosaic, the others through their masks" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    const sky: pipe.mask.Component = .{ .op = .add, .source = .{ .named = "sky" } };
    try e.setMask(gpa, "sky", &.{.{ .op = .add, .source = .{ .range = .{ .channel = .hue, .points = .{ 180, 200, 250, 270 } } } }}, .{}, null);
    try e.set(gpa, "denoise:sky.luminance", "100", null);
    try e.setInstanceMask(gpa, "denoise:sky", &.{sky}, .{ .feather = 3 }, 0.7, null);
    {
        // No unnamed instance: the masked one alone, the main denoise off.
        var p = try make(gpa, &e);
        defer p.deinit();
        try testing.expectEqual(@as(?kernels.denoise.Settings, null), p.options.denoise);
        try testing.expectEqual(@as(usize, 1), p.options.denoised.len);
        try testing.expectEqual(@as(f32, 0.7), p.options.denoised[0].opacity);
        try testing.expectEqualStrings("sky", p.denoised_names[0]);
        try testing.expectEqual(@as(f32, 1), p.options.denoised[0].settings.luminance);
        // Its named mask is read on the mosaic, not with the scene's.
        try testing.expectEqual(@as(usize, 1), p.options.raw_named.len);
        try testing.expectEqual(@as(usize, 0), p.options.named.len);
        try testing.expectEqual(@as(u32, 0), p.options.denoised[0].mask.?.parts[0].source.plane);
    }
    try e.set(gpa, "denoise.enabled", "true", null);
    try e.set(gpa, "white_balance.preset", "shade", null);
    try e.set(gpa, "exposure.ev", "2", null);
    try e.set(gpa, "exposure:sky.ev", "-1", null);
    try e.setInstanceMask(gpa, "exposure:sky", &.{sky}, .{}, 1, null);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        try testing.expectEqual(@as(?kernels.denoise.Settings, .{}), p.options.denoise);
        try testing.expectEqual(@as(usize, 1), p.options.denoised.len);
        try testing.expectEqual(@as(usize, 1), p.options.named.len);
        // The masks read the picture's balance and own exposure.
        try testing.expectEqual(White{ .preset = .shade }, p.options.making().white);
        try testing.expectEqual(@as(?f32, 2), p.options.making().exposure);
    }
    {
        // Shown: no denoise at all, its mask a stage read with the picture's balance.
        var p = try makeShowing(gpa, &e, .{ .module = .denoise, .name = "sky" });
        defer p.deinit();
        try testing.expect(p.options.show_mask);
        try testing.expectEqual(@as(?kernels.denoise.Settings, null), p.options.denoise);
        try testing.expectEqual(@as(usize, 0), p.options.denoised.len);
        try testing.expectEqual(White{ .preset = .shade }, p.options.white);
        try testing.expectEqual(@as(?f32, 2), p.options.exposure);
        try testing.expectEqual(@as(usize, 1), p.options.stages.len);
        try testing.expectEqual(@as(u32, 0), p.options.stages[0].raw.mask.?.parts[0].source.plane);
        try testing.expectEqual(@as(usize, 1), p.options.named.len);
    }
    {
        // Its picker reads the picture before any denoise.
        var p = try makeBefore(gpa, &e, .{ .module = .denoise, .name = "sky" });
        defer p.deinit();
        try testing.expect(!p.options.show_mask);
        try testing.expectEqual(@as(?kernels.denoise.Settings, null), p.options.denoise);
        try testing.expectEqual(@as(usize, 0), p.options.stages.len);
        try testing.expectEqual(White{ .preset = .shade }, p.options.white);
        try testing.expectEqual(@as(?f32, 2), p.options.exposure);
    }
    try e.set(gpa, "denoise:sky.enabled", "false", null);
    var p = try make(gpa, &e);
    defer p.deinit();
    try testing.expectEqual(@as(usize, 0), p.options.denoised.len);
    try testing.expectEqual(@as(usize, 0), p.options.raw_named.len);
}
