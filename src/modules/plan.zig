//! From an edit to what the chain of the kernels runs (`kernels.develop.Options`, the same on
//! the CPU and the GPU). Exposures without a mask scale every pixel alike: those before the
//! first one with a mask are one factor, folded into the input colour matrix; from that one on,
//! each instance is a stage of its own, in order, so every mask reads the picture its instance
//! gets. Named masks are evaluated once, before any exposure. Instances switched off are left out.
//!
//! White balance instances without a mask, at full opacity, set the picture's balance, folded
//! into the input colour matrix (the last one wins); one with a mask or a lower opacity is a
//! stage that rebalances its part from the picture's balance (mixed light).
//!
//! Capture sharpening, when on, follows the white balance: after the input colour and after
//! any white balance stage.

const std = @import("std");
const kernels = @import("bz_kernels");
const pipe = @import("bz_pipe");
const Edit = @import("Edit.zig");
const kmask = kernels.mask;
const Stage = kernels.develop.Stage;
const white_balance = @import("white_balance.zig");
const agx = @import("agx.zig");
const capture_sharpening = @import("capture_sharpening.zig");
const White = kernels.white_point.White;

pub const Error = error{OutOfMemory};

/// The options for an edit, owning what they point to.
pub const Plan = struct {
    arena: std.heap.ArenaAllocator,
    options: kernels.develop.Options,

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
    var plan: Plan = .{ .arena = .init(gpa), .options = .{} };
    errdefer plan.arena.deinit();
    const arena = plan.arena.allocator();
    var stages: std.ArrayList(Stage) = .empty;
    var named: std.ArrayList(kmask.Mask) = .empty;
    var names: std.ArrayList([]const u8) = .empty;
    var ev: f64 = 0;
    var staged = false;
    var method: kernels.highlights.Method = .reconstruct;
    var white: White = .as_shot;
    var adaptation: f32 = 1;
    var look: kernels.agx.Look = .{};
    for (e.instances.items) |i| if (i.enabled) switch (i.params) {
        .exposure => |p| {
            staged = staged or isMasked(i);
            if (!staged) {
                // Without a mask, opacity blends the scaled light with the light itself: a factor
                // of 1 + (2^ev − 1)·opacity, which stays a factor. At full opacity the stops add.
                ev += if (i.opacity == 1) p.ev else std.math.log2(1 + (std.math.exp2(@as(f64, p.ev)) - 1) * i.opacity);
                continue;
            }
            const m: ?kmask.Mask = if (isMasked(i)) try maskOf(arena, e, i.mask, i.refine, &named, &names) else null;
            try stages.append(arena, .{ .exposure = .{ .ev = p.ev, .mask = m, .opacity = i.opacity } });
        },
        .white_balance => |p| {
            if (!isMasked(i) and i.opacity == 1) {
                white = whiteOf(p);
                adaptation = p.adaptation / 100;
                continue;
            }
            // White balance comes before every exposure: its masks read the picture before
            // them, so exposures still fold into the matrix after it.
            const m: ?kmask.Mask = if (isMasked(i)) try maskOf(arena, e, i.mask, i.refine, &named, &names) else null;
            try stages.append(arena, .{ .white_balance = .{ .white = whiteOf(p), .adaptation = p.adaptation / 100, .mask = m, .opacity = i.opacity } });
        },
        .capture_sharpening => |p| {
            const m: ?kmask.Mask = if (isMasked(i)) try maskOf(arena, e, i.mask, i.refine, &named, &names) else null;
            try stages.append(arena, .{ .sharpen = .{ .settings = capture_sharpening.settingsOf(p), .mask = m, .opacity = i.opacity } });
        },
        .highlights => |p| method = p.method,
        .agx => |p| look = agx.lookOf(p),
        .demosaic => {},
    };
    plan.options = .{ .highlights = method, .white = white, .adaptation = adaptation, .ev = @floatCast(ev), .named = named.items, .stages = stages.items, .look = look };
    return plan;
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
fn maskOf(arena: std.mem.Allocator, e: *const Edit, components: []const pipe.mask.Component, refine: pipe.mask.Refine, named: *std.ArrayList(kmask.Mask), names: *std.ArrayList([]const u8)) Error!kmask.Mask {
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
                        const own = try maskOf(arena, e, m.components, m.refine, named, names);
                        try named.append(arena, own);
                        try names.append(arena, n);
                        break :blk @intCast(named.items.len - 1);
                    },
                },
                .gradient => |g| .{ .shape = .{ .gradient = .{ .from = g.from, .to = g.to } } },
                .ellipse => |el| .{ .shape = .{ .ellipse = .{ .centre = el.centre, .radii = el.radii, .angle = el.angle, .feather = el.feather } } },
            },
        };
    }
    return .{ .parts = parts, .refine = refineOf(refine) };
}

fn rangeOf(r: pipe.mask.Range) kmask.Range {
    const channel: kmask.Channel = switch (r.channel) {
        inline else => |c| @field(kmask.Channel, @tagName(c)),
    };
    return .{ .channel = channel, .points = r.points, .invert = r.invert };
}

const testing = std.testing;

test "exposures add up, opacity scales the light" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        try testing.expectEqual(@as(f32, 0), p.options.ev);
        try testing.expectEqual(@as(usize, 0), p.options.stages.len);
    }
    try e.set(gpa, "exposure.ev", "1.5", null);
    try e.set(gpa, "exposure:sky.ev", "-0.5", null);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        try testing.expectEqual(@as(f32, 1), p.options.ev);
    }
    // Half of a doubling: a factor of 1.5.
    try e.set(gpa, "exposure:sky.ev", "1", null);
    try e.setInstanceMask(gpa, "exposure:sky", &.{}, .{}, 0.5, null);
    var p = try make(gpa, &e);
    defer p.deinit();
    try testing.expectApproxEqAbs(@as(f32, 1.5 + std.math.log2(1.5)), p.options.ev, 1e-6);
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
    var p = try make(gpa, &e);
    defer p.deinit();
    const o = p.options;
    try testing.expectEqual(@as(f32, 1), o.ev);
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

test "the highlight method reaches the kernels" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        try testing.expectEqual(kernels.highlights.Method.reconstruct, p.options.highlights);
    }
    try e.set(gpa, "highlights.method", "clip", null);
    var p = try make(gpa, &e);
    defer p.deinit();
    try testing.expectEqual(kernels.highlights.Method.clip, p.options.highlights);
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
    try testing.expectEqual(@as(f32, 1.5), o.ev);
    try testing.expectEqual(@as(usize, 1), o.stages.len);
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

test "capture sharpening: off unless asked, then a stage after white balance" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "white_balance:lamp.temperature", "3000", null);
    try e.setInstanceMask(gpa, "white_balance:lamp", &.{.{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0, 1 }, .to = .{ 0, 0 } } } }}, .{}, 1, null);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        try testing.expectEqual(@as(usize, 1), p.options.stages.len);
    }
    try e.set(gpa, "capture_sharpening.amount", "150", null);
    try e.set(gpa, "capture_sharpening.radius", "0.9", null);
    try e.setInstanceMask(gpa, "capture_sharpening", &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 20, 30, 100, 100 } } } }}, .{}, 0.5, null);
    {
        var p = try make(gpa, &e);
        defer p.deinit();
        const o = p.options;
        try testing.expectEqual(@as(usize, 2), o.stages.len);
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
    try testing.expectEqual(@as(usize, 1), p.options.stages.len);
}
