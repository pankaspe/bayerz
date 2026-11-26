//! From an edit to what the chain of the kernels runs (`kernels.develop.Options`, the same on
//! the CPU and the GPU). Exposures without a mask scale every pixel alike: those before the
//! first one with a mask are one factor, folded into the input colour matrix; from that one on,
//! each instance is a stage of its own, in order, so every mask reads the picture its instance
//! gets. Named masks are evaluated once, before any exposure.

const std = @import("std");
const kernels = @import("bz_kernels");
const pipe = @import("bz_pipe");
const Edit = @import("Edit.zig");
const kmask = kernels.mask;
const Stage = kernels.develop.Stage;

pub const Error = error{
    OutOfMemory,
    /// A mask the chain cannot apply yet (drawn shapes).
    MasksUnsupported,
};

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
    for (e.instances.items) |i| switch (i.params) {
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
        .demosaic, .agx => {},
    };
    plan.options = .{ .ev = @floatCast(ev), .named = named.items, .stages = stages.items };
    return plan;
}

/// The first instance whose mask has a drawn shape, its own or a named mask's: what `make`
/// refuses with `MasksUnsupported`.
pub fn drawn(e: *const Edit) ?Edit.Instance {
    for (e.instances.items) |i| for (i.mask) |c| switch (c.source) {
        .gradient, .ellipse => return i,
        .named => |n| if (e.findMask(n)) |m| for (m.components) |mc| switch (mc.source) {
            .gradient, .ellipse => return i,
            else => {},
        },
        .range => {},
    };
    return null;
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
                .gradient, .ellipse => return error.MasksUnsupported,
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

test "drawn shapes wait" {
    const gpa = testing.allocator;
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.setInstanceMask(gpa, "exposure:sky", &.{.{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0, 0.5 }, .to = .{ 0, 0 } } } }}, .{}, 1, null);
    try testing.expectError(error.MasksUnsupported, make(gpa, &e));
    try testing.expectEqualStrings("sky", drawn(&e).?.name);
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
