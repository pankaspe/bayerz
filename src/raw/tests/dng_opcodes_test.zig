//! Tests of the DNG opcode lists: lists written here byte by byte, as the DNG specification
//! lays them out, then read, made on samples, and turned into the lens correction.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const ops = @import("../dng_opcodes.zig");
const SensorImage = @import("../SensorImage.zig");
const Tiff = @import("../Tiff.zig");
const load = @import("../load.zig");
const raw_testing = @import("../testing.zig");
const T = Tiff.tag;

/// A list written as the specification lays it out: big-endian, a count, then each opcode's
/// id, version, flags, size and parameters.
const List = struct {
    gpa: Allocator,
    bytes: std.ArrayList(u8) = .empty,
    count: u32 = 0,
    /// Where the open opcode's size goes.
    size_at: usize = 0,

    fn init(gpa: Allocator) !List {
        var l: List = .{ .gpa = gpa };
        try l.u32_(0);
        return l;
    }

    fn deinit(l: *List) void {
        l.bytes.deinit(l.gpa);
    }

    fn u32_(l: *List, v: u32) !void {
        var b: [4]u8 = undefined;
        std.mem.writeInt(u32, &b, v, .big);
        try l.bytes.appendSlice(l.gpa, &b);
    }

    fn f64_(l: *List, v: f64) !void {
        var b: [8]u8 = undefined;
        std.mem.writeInt(u64, &b, @bitCast(v), .big);
        try l.bytes.appendSlice(l.gpa, &b);
    }

    fn f32_(l: *List, v: f32) !void {
        try l.u32_(@bitCast(v));
    }

    fn begin(l: *List, id: ops.Id, flags: u32) !void {
        l.count += 1;
        try l.u32_(@backingInt(id));
        try l.u32_(0x01030000);
        try l.u32_(flags);
        l.size_at = l.bytes.items.len;
        try l.u32_(0);
    }

    fn end(l: *List) void {
        const size = l.bytes.items.len - l.size_at - 4;
        std.mem.writeInt(u32, l.bytes.items[l.size_at..][0..4], @intCast(size), .big);
    }

    fn area(l: *List, a: ops.Area) !void {
        inline for (.{ a.top, a.left, a.bottom, a.right, a.plane, a.planes, a.row_pitch, a.column_pitch }) |v| try l.u32_(v);
    }

    fn badPixels(l: *List, points: []const [2]u32, rects: []const [4]u32) !void {
        try l.begin(.fix_bad_pixels_list, 0);
        try l.u32_(0);
        try l.u32_(@intCast(points.len));
        try l.u32_(@intCast(rects.len));
        for (points) |p| for (p) |v| try l.u32_(v);
        for (rects) |r| for (r) |v| try l.u32_(v);
        l.end();
    }

    fn badConstant(l: *List, constant: u32) !void {
        try l.begin(.fix_bad_pixels_constant, 0);
        try l.u32_(constant);
        try l.u32_(0);
        l.end();
    }

    fn gainMap(l: *List, a: ops.Area, points: [2]u32, spacing: [2]f64, origin: [2]f64, planes: u32, gains: []const f32) !void {
        try l.begin(.gain_map, 0);
        try l.area(a);
        try l.u32_(points[0]);
        try l.u32_(points[1]);
        try l.f64_(spacing[0]);
        try l.f64_(spacing[1]);
        try l.f64_(origin[0]);
        try l.f64_(origin[1]);
        try l.u32_(planes);
        for (gains) |g| try l.f32_(g);
        l.end();
    }

    fn polynomial(l: *List, a: ops.Area, coefficients: []const f64) !void {
        try l.begin(.map_polynomial, 0);
        try l.area(a);
        try l.u32_(@intCast(coefficients.len - 1));
        for (coefficients) |c| try l.f64_(c);
        l.end();
    }

    fn table(l: *List, a: ops.Area, entries: []const u16) !void {
        try l.begin(.map_table, 0);
        try l.area(a);
        try l.u32_(@intCast(entries.len));
        for (entries) |e| {
            var b: [2]u8 = undefined;
            std.mem.writeInt(u16, &b, e, .big);
            try l.bytes.appendSlice(l.gpa, &b);
        }
        l.end();
    }

    fn perLine(l: *List, id: ops.Id, a: ops.Area, values: []const f32) !void {
        try l.begin(id, 0);
        try l.area(a);
        try l.u32_(@intCast(values.len));
        for (values) |v| try l.f32_(v);
        l.end();
    }

    fn vignette(l: *List, k: [5]f64, cx: f64, cy: f64) !void {
        try l.begin(.fix_vignette_radial, 0);
        for (k) |v| try l.f64_(v);
        try l.f64_(cx);
        try l.f64_(cy);
        l.end();
    }

    fn warp(l: *List, planes: []const [6]f64, cx: f64, cy: f64) !void {
        try l.begin(.warp_rectilinear, 0);
        try l.u32_(@intCast(planes.len));
        for (planes) |p| for (p) |v| try l.f64_(v);
        try l.f64_(cx);
        try l.f64_(cy);
        l.end();
    }

    fn other(l: *List, id: u32, params: []const u8) !void {
        try l.begin(@fromBackingInt(@intCast(id)), 1);
        try l.bytes.appendSlice(l.gpa, params);
        l.end();
    }

    /// The list, its count written.
    fn done(l: *List) []const u8 {
        std.mem.writeInt(u32, l.bytes.items[0..4], l.count, .big);
        return l.bytes.items;
    }
};

const all: ops.Area = .{ .top = 0, .left = 0, .bottom = 1 << 20, .right = 1 << 20, .plane = 0, .planes = 1, .row_pitch = 1, .column_pitch = 1 };

test "every opcode read back as written, unknown ones kept by id" {
    const gpa = testing.allocator;
    var l = try List.init(gpa);
    defer l.deinit();
    try l.badPixels(&.{ .{ 1, 2 }, .{ 3, 4 } }, &.{.{ 0, 0, 2, 2 }});
    try l.gainMap(all, .{ 2, 3 }, .{ 1, 0.5 }, .{ 0, 0 }, 1, &.{ 1, 2, 3, 4, 5, 6 });
    try l.vignette(.{ 0.1, 0.2, 0.3, 0.4, 0.5 }, 0.5, 0.25);
    try l.warp(&.{.{ 1, 0.1, 0.01, 0.001, 0, 0 }}, 0.5, 0.5);
    try l.other(99, "abc");
    try l.other(6, &(@as([16]u8, @splat(0)))); // TrimBounds
    const data = l.done();
    try testing.expect(ops.check(data));
    var it = try ops.Iterator.init(data);
    const bad = (try it.next()).?.op.fix_bad_pixels_list;
    try testing.expectEqual(2, bad.pointCount());
    try testing.expectEqual(1, bad.rectCount());
    const m = (try it.next()).?.op.gain_map;
    try testing.expectEqual(2, m.points_v);
    try testing.expectEqual(3, m.points_h);
    // Rows 0 and 1 a whole picture apart, columns half of it: the middle of row 0 is point 1.
    try testing.expectEqual(@as(f64, 2), m.at(0, 0.5, 0));
    try testing.expectEqual(@as(f64, 3), m.at(0.5, 0.25, 0));
    try testing.expectEqual(@as(f64, 6), m.at(2, 2, 0)); // the edge held
    try testing.expectEqual(@as(f64, 0.25), (try it.next()).?.op.fix_vignette_radial.cy);
    try testing.expectEqual(@as(f64, 0.01), (try it.next()).?.op.warp_rectilinear.coefficients[0][2]);
    const unknown = (try it.next()).?;
    try testing.expectEqual(@as(ops.Id, @fromBackingInt(@intCast(99))), unknown.op.other);
    try testing.expect(unknown.optional);
    try testing.expectEqual(ops.Id.trim_bounds, (try it.next()).?.op.other);
    try testing.expectEqual(null, try it.next());
}

test "malformed lists are refused whole" {
    const gpa = testing.allocator;
    var l = try List.init(gpa);
    defer l.deinit();
    try l.vignette(.{ 0.1, 0.2, 0.3, 0.4, 0.5 }, 0.5, 0.5);
    const good = try gpa.dupe(u8, l.done());
    defer gpa.free(good);
    try testing.expect(ops.check(good));
    // Every cut short.
    for (0..good.len) |n| try testing.expect(!ops.check(good[0..n]));
    // A count beyond the opcodes, bytes after the last one.
    var bent = try gpa.dupe(u8, good);
    defer gpa.free(bent);
    bent[3] = 2;
    try testing.expect(!ops.check(bent));
    const longer = try std.mem.concat(gpa, u8, &.{ good, "x" });
    defer gpa.free(longer);
    try testing.expect(!ops.check(longer));
    // A parameter that is not a number.
    @memcpy(bent, good);
    std.mem.writeInt(u64, bent[20..28], @bitCast(std.math.nan(f64)), .big);
    try testing.expect(!ops.check(bent));
    // Wrong sizes for what an opcode holds.
    var w = try List.init(gpa);
    defer w.deinit();
    try w.perLine(.delta_per_row, .{ .top = 0, .left = 0, .bottom = 4, .right = 4, .plane = 0, .planes = 1, .row_pitch = 2, .column_pitch = 1 }, &.{ 1, 2, 3 });
    try testing.expect(!ops.check(w.done()));
    var g = try List.init(gpa);
    defer g.deinit();
    try g.gainMap(all, .{ 2, 2 }, .{ 0, 1 }, .{ 0, 0 }, 1, &.{ 1, 1, 1, 1 }); // no spacing
    try testing.expect(!ops.check(g.done()));
    // Point and plane counts whose product overflows: refused, not wrapped.
    var huge = try List.init(gpa);
    defer huge.deinit();
    try huge.gainMap(all, .{ 1 << 31, 1 << 31 }, .{ 1, 1 }, .{ 0, 0 }, 1 << 31, &.{ 1, 1, 1, 1 });
    try testing.expect(!ops.check(huge.done()));
    var a = try List.init(gpa);
    defer a.deinit();
    try a.polynomial(.{ .top = 3, .left = 0, .bottom = 2, .right = 4, .plane = 0, .planes = 1, .row_pitch = 1, .column_pitch = 1 }, &.{ 0, 1 });
    try testing.expect(!ops.check(a.done()));
}

/// A 6 × 6 RGGB mosaic of `v` everywhere.
fn flat(comptime v: u16) [36]u16 {
    return @splat(v);
}

test "bad pixels: listed sites and rectangles take the mean of their colour around them" {
    const gpa = testing.allocator;
    var px: [36]u16 = undefined;
    for (&px, 0..) |*p, i| p.* = @intCast(100 + (i % 6) * 10 + (i / 6)); // smooth, never constant
    const want_at_14 = (px[2] + px[0] + px[4] + px[12] + px[16] + px[24] + px[26] + px[28]) / 8; // (2, 2): red
    px[14] = 9999;
    px[35] = 9999; // (5, 5): blue, a corner
    var l = try List.init(gpa);
    defer l.deinit();
    try l.badPixels(&.{ .{ 2, 2 }, .{ 5, 5 } }, &.{});
    try ops.applyRaw(gpa, testing.io, l.done(), .{ .pixels = &px, .stride = 6, .channels = 1, .width = 6, .height = 6, .cfa = .bayer("RGGB") });
    try testing.expectEqual(want_at_14, px[14]);
    try testing.expectEqual((px[21] + px[23] + px[33] + 1) / 3, px[35]);

    // A whole rectangle bad: each of its sites from the good ones only.
    var flat_px = flat(500);
    flat_px[7] = 0;
    flat_px[8] = 0;
    var r = try List.init(gpa);
    defer r.deinit();
    try r.badPixels(&.{}, &.{.{ 1, 1, 2, 3 }});
    try ops.applyRaw(gpa, testing.io, r.done(), .{ .pixels = &flat_px, .stride = 6, .channels = 1, .width = 6, .height = 6, .cfa = .bayer("RGGB") });
    try testing.expectEqual(flat(500), flat_px);

    // A constant marks them, and only them.
    var c_px = flat(300);
    c_px[20] = 65535;
    var c = try List.init(gpa);
    defer c.deinit();
    try c.badConstant(65535);
    try ops.applyRaw(gpa, testing.io, c.done(), .{ .pixels = &c_px, .stride = 6, .channels = 1, .width = 6, .height = 6, .cfa = .bayer("RGGB") });
    try testing.expectEqual(flat(300), c_px);
}

fn blackOf(_: *const anyopaque, x: u32, y: u32, _: u32) f64 {
    return 100 + @as(f64, @floatFromInt(x % 2 + y % 2)); // 100 to 102 by site
}

test "list 2: gain maps, tables, polynomials, deltas and scales act on the linear value, within the active area" {
    const gpa = testing.allocator;
    const dummy: u8 = 0;
    const levels: ops.Levels = .{ .context = &dummy, .black = blackOf, .white = @splat(1100) };
    // A 4 × 4 active area at (1, 1) of a 6 × 6 image, every value 600.
    const area_of = struct {
        fn f(planes: u32, pitch: u32) ops.Area {
            return .{ .top = 0, .left = 0, .bottom = 4, .right = 4, .plane = 0, .planes = planes, .row_pitch = pitch, .column_pitch = pitch };
        }
    }.f;
    const Case = struct { list: []const u8, want: *const fn (x: u32, y: u32, n: f64) f64 };
    var gain = try List.init(gpa);
    defer gain.deinit();
    // Gains 1, 2 across the picture: the left half of each pixel row's centre between.
    try gain.gainMap(area_of(1, 1), .{ 1, 2 }, .{ 1, 1 }, .{ 0, 0 }, 1, &.{ 1, 2 });
    var poly = try List.init(gpa);
    defer poly.deinit();
    try poly.polynomial(area_of(1, 2), &.{ 0.1, 0.5 });
    var table = try List.init(gpa);
    defer table.deinit();
    var entries: [65536]u16 = undefined;
    for (&entries, 0..) |*e, i| e.* = @intCast(i / 2);
    try table.table(area_of(1, 1), &entries);
    var delta = try List.init(gpa);
    defer delta.deinit();
    try delta.perLine(.delta_per_row, area_of(1, 1), &.{ 0, 0.1, 0.2, 0.3 });
    var scale = try List.init(gpa);
    defer scale.deinit();
    try scale.perLine(.scale_per_column, area_of(1, 1), &.{ 1, 2, 3, 0.5 });
    const cases = [_]Case{
        .{ .list = gain.done(), .want = struct {
            fn f(x: u32, _: u32, n: f64) f64 {
                return n * (1 + (@as(f64, @floatFromInt(x)) + 0.5) / 4);
            }
        }.f },
        .{ .list = poly.done(), .want = struct {
            fn f(x: u32, y: u32, n: f64) f64 {
                return if (x % 2 == 0 and y % 2 == 0) 0.1 + 0.5 * n else n;
            }
        }.f },
        .{ .list = table.done(), .want = struct {
            fn f(_: u32, _: u32, n: f64) f64 {
                return @as(f64, @floatFromInt(@as(u32, @intFromFloat(@round(n * 65535))) / 2)) / 65535;
            }
        }.f },
        .{ .list = delta.done(), .want = struct {
            fn f(_: u32, y: u32, n: f64) f64 {
                return n + @as(f64, @as(f32, @floatFromInt(y)) * 0.1);
            }
        }.f },
        .{ .list = scale.done(), .want = struct {
            fn f(x: u32, _: u32, n: f64) f64 {
                return @min(1, n * @as(f64, ([_]f32{ 1, 2, 3, 0.5 })[x]));
            }
        }.f },
    };
    for (cases) |c| {
        var px = flat(600);
        try testing.expect(ops.check(c.list));
        try ops.applyRaw(gpa, testing.io, c.list, .{ .pixels = &px, .stride = 6, .channels = 1, .x = 1, .y = 1, .width = 4, .height = 4, .cfa = .bayer("RGGB"), .levels = levels });
        for (0..6) |iy| for (0..6) |ix| {
            const v = px[iy * 6 + ix];
            if (ix == 0 or iy == 0 or ix == 5 or iy == 5) {
                try testing.expectEqual(600, v); // outside the active area
                continue;
            }
            const x: u32 = @intCast(ix - 1);
            const y: u32 = @intCast(iy - 1);
            const b = blackOf(&dummy, x, y, 0);
            const n = (600 - b) / (1100 - b);
            const want = @round(b + @min(1, c.want(x, y, n)) * (1100 - b));
            try testing.expectApproxEqAbs(want, @as(f64, @floatFromInt(v)), 1);
        };
    }
}

test "list 2 clips at white, list 1 works on the stored value" {
    const gpa = testing.allocator;
    var l = try List.init(gpa);
    defer l.deinit();
    try l.gainMap(all, .{ 1, 1 }, .{ 1, 1 }, .{ 0, 0 }, 1, &.{3});
    const dummy: u8 = 0;
    var px = flat(1000);
    try ops.applyRaw(gpa, testing.io, l.done(), .{ .pixels = &px, .stride = 6, .channels = 1, .width = 6, .height = 6, .cfa = .bayer("RGGB"), .levels = .{ .context = &dummy, .black = blackOf, .white = @splat(1100) } });
    for (px) |v| try testing.expectEqual(1100, v);
    var stored = flat(1000);
    try ops.applyRaw(gpa, testing.io, l.done(), .{ .pixels = &stored, .stride = 6, .channels = 1, .width = 6, .height = 6, .cfa = .bayer("RGGB") });
    try testing.expectEqual(flat(3000), stored);
}

test "a column pitch near 2^32 touches its first column only, never wraps" {
    const gpa = testing.allocator;
    var l = try List.init(gpa);
    defer l.deinit();
    try l.perLine(.scale_per_column, .{ .top = 0, .left = 1, .bottom = 2, .right = 16, .plane = 0, .planes = 1, .row_pitch = 1, .column_pitch = 0xFFFF_FFFF }, &.{2});
    try testing.expect(ops.check(l.done()));
    var px: [32]u16 = @splat(100);
    try ops.applyRaw(gpa, testing.io, l.done(), .{ .pixels = &px, .stride = 16, .channels = 1, .width = 16, .height = 2, .cfa = .bayer("RGGB") });
    for (px, 0..) |v, i| try testing.expectEqual(@as(u16, if (i % 16 == 1) 200 else 100), v);
}

/// The radius, in the DNG's terms (the farthest corner of `active` from its centre 1), of the
/// crop's point (`x`, `y`) of a centre at fractions `c` of `active`.
fn dngRadius(active: core.Rect, crop: core.Rect, c: [2]f64, x: f64, y: f64) [3]f64 {
    const w: f64 = @floatFromInt(active.width);
    const h: f64 = @floatFromInt(active.height);
    const cx = c[0] * w;
    const cy = c[1] * h;
    const px = x + @as(f64, @floatFromInt(crop.x - active.x));
    const py = y + @as(f64, @floatFromInt(crop.y - active.y));
    const dx = @max(cx, w - cx);
    const dy = @max(cy, h - cy);
    return .{ @sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy)) / @sqrt(dx * dx + dy * dy), px - cx, py - cy };
}

test "list 3: the rectilinear warp and the radial falloff as the lens model, off-centre and in a crop" {
    const gpa = testing.allocator;
    const active: core.Rect = .{ .x = 4, .y = 2, .width = 400, .height = 300 };
    const crop: core.Rect = .{ .x = 14, .y = 12, .width = 360, .height = 270 };
    const c = [2]f64{ 0.52, 0.47 };
    const kr = [6]f64{ 0.98, 0.12, -0.3, 0.17, 0, 0 };
    const kv = [5]f64{ 0.8, -0.4, 0.3, -0.1, 0.05 };
    var l = try List.init(gpa);
    defer l.deinit();
    try l.vignette(kv, c[0], c[1]);
    try l.warp(&.{ .{ 2, 0, 0, 0, 0, 0 }, kr, .{ 2, 0, 0, 0, 0, 0 } }, c[0], c[1]); // the green plane's taken
    const o = try ops.optics(gpa, l.done(), active, crop);
    try testing.expect(!o.shading.any());
    const lens = o.lens;
    try testing.expect(lens.valid());
    // The model's centre and unit, as the lens correction builds them.
    const w: f64 = @floatFromInt(crop.width);
    const h: f64 = @floatFromInt(crop.height);
    const mcx = w * (0.5 + lens.centre[0]);
    const mcy = h * (0.5 + lens.centre[1]);
    const ux = @max(mcx, w - mcx);
    const uy = @max(mcy, h - mcy);
    const unit = @sqrt(ux * ux + uy * uy);
    for ([_][2]f64{ .{ 0, 0 }, .{ 360, 270 }, .{ 100, 200 }, .{ 300, 10 } }) |p| {
        const d = dngRadius(active, crop, c, p[0], p[1]);
        // The DNG's source of this point.
        const r2 = d[0] * d[0];
        const ratio = kr[0] + r2 * (kr[1] + r2 * (kr[2] + r2 * kr[3]));
        // The lens model's.
        const dx = p[0] - mcx;
        const dy = p[1] - mcy;
        try testing.expectApproxEqAbs(d[1], dx, 1e-3);
        try testing.expectApproxEqAbs(d[2], dy, 1e-3);
        const r = @sqrt(dx * dx + dy * dy) / unit;
        const dist = lens.distortion.?;
        const q = dist[3] * r;
        const q2 = q * q;
        const k = dist[3] * (1 + q2 * (dist[0] + q2 * (dist[1] + q2 * dist[2])));
        try testing.expectApproxEqRel(ratio, k, 1e-5);
    }
    for (lens.vignetting.?, 0..) |g, i| {
        const r = @as(f64, @floatFromInt(i)) / 15 * unit;
        // Along any direction from the centre, r pixels: the DNG's radius.
        const d = dngRadius(active, crop, c, mcx + r, mcy);
        const t = d[0] * d[0];
        const want = 1 + t * (kv[0] + t * (kv[1] + t * (kv[2] + t * (kv[3] + t * kv[4]))));
        try testing.expectApproxEqRel(want, @as(f64, g), 1e-5);
    }
}

test "list 3: a centre too far from the crop's, or a warp beyond the model, left out" {
    const gpa = testing.allocator;
    const active: core.Rect = .sized(400, 300);
    var l = try List.init(gpa);
    defer l.deinit();
    try l.vignette(.{ 0.8, 0, 0, 0, 0 }, 0.9, 0.5);
    try l.warp(&.{.{ 0.2, 0, 0, 0, 0, 0 }}, 0.5, 0.5);
    const o = try ops.optics(gpa, l.done(), active, active);
    try testing.expectEqual(null, o.lens.vignetting);
    try testing.expectEqual(null, o.lens.distortion);
}

test "list 3: gain maps multiplied on a grid over the crop, per colour" {
    const gpa = testing.allocator;
    const active: core.Rect = .sized(400, 300);
    const crop: core.Rect = .{ .x = 100, .y = 75, .width = 200, .height = 150 };
    var l = try List.init(gpa);
    defer l.deinit();
    const whole: ops.Area = .{ .top = 0, .left = 0, .bottom = 300, .right = 400, .plane = 0, .planes = 3, .row_pitch = 1, .column_pitch = 1 };
    // 2 × 2 points, 3 planes: red rises left to right, green top to bottom, blue flat 1.5.
    try l.gainMap(whole, .{ 2, 2 }, .{ 1, 1 }, .{ 0, 0 }, 3, &.{ 1, 1, 1.5, 3, 1, 1.5, 1, 2, 1.5, 3, 2, 1.5 });
    // A second, green only: doubles it.
    var green = whole;
    green.plane = 1;
    green.planes = 1;
    try l.gainMap(green, .{ 1, 1 }, .{ 1, 1 }, .{ 0, 0 }, 1, &.{2});
    // One over part of the picture: left out.
    var part = whole;
    part.right = 200;
    try l.gainMap(part, .{ 1, 1 }, .{ 1, 1 }, .{ 0, 0 }, 1, &.{5});
    const o = try ops.optics(gpa, l.done(), active, crop);
    defer gpa.free(o.shading.gains);
    const s = o.shading;
    try testing.expect(s.valid());
    try testing.expectEqual(3, s.planes);
    // The crop's corners: a quarter and three quarters of the picture.
    try testing.expectApproxEqAbs(@as(f32, 1.5), s.at(0, 0, 0), 1e-5);
    try testing.expectApproxEqAbs(@as(f32, 2.5), s.at(1, 0, 0), 1e-5);
    try testing.expectApproxEqAbs(@as(f32, 2 * 1.25), s.at(0, 0, 1), 1e-5);
    try testing.expectApproxEqAbs(@as(f32, 2 * 1.75), s.at(0.5, 1, 1), 1e-5);
    try testing.expectApproxEqAbs(@as(f32, 1.5), s.at(0.3, 0.6, 2), 1e-5);
    try testing.expectApproxEqAbs(@as(f32, 2), s.at(0.5, 0.5, 0), 1e-5);
}

/// A DNG 16 × 12 of `v` with opcode lists `lists` (list 1, 2, 3; empty: none) in its raw IFD.
fn dngWith(gpa: Allocator, v: []const u16, lists: [3][]const u8) ![]u8 {
    var extra: std.ArrayList(raw_testing.TiffBuilder.Field) = .empty;
    defer extra.deinit(gpa);
    for (lists, [_]u16{ T.opcode_list1, T.opcode_list2, T.opcode_list3 }) |list, t| {
        if (list.len != 0) try extra.append(gpa, .{ .tag = t, .value = .{ .undef = list } });
    }
    try extra.append(gpa, .{ .tag = T.black_level, .value = .{ .shorts = &.{100} } });
    try extra.append(gpa, .{ .tag = T.white_level, .value = .{ .shorts = &.{4000} } });
    return raw_testing.dngFile(gpa, v, .{ .width = 16, .height = 12, .bits = 12, .extra = extra.items, .ifd0_extra = &.{
        .{ .tag = T.color_matrix1, .value = .{ .srationals = &.{ .{ 1, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 1, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 1, 1 } } } },
        .{ .tag = T.calibration_illuminant1, .value = .{ .shorts = &.{21} } },
    } });
}

test "a DNG's lists made when it is read: bad pixels, a gain map, the lens and its shading" {
    const gpa = testing.allocator;
    var v: [16 * 12]u16 = @splat(1000);
    v[5 * 16 + 6] = 4000; // a stuck site
    var l1 = try List.init(gpa);
    defer l1.deinit();
    try l1.badPixels(&.{.{ 5, 6 }}, &.{});
    var l2 = try List.init(gpa);
    defer l2.deinit();
    try l2.gainMap(all, .{ 1, 1 }, .{ 1, 1 }, .{ 0, 0 }, 1, &.{1.5});
    var l3 = try List.init(gpa);
    defer l3.deinit();
    try l3.vignette(.{ 0.5, 0, 0, 0, 0 }, 0.5, 0.5);
    try l3.gainMap(.{ .top = 0, .left = 0, .bottom = 12, .right = 16, .plane = 0, .planes = 3, .row_pitch = 1, .column_pitch = 1 }, .{ 1, 2 }, .{ 1, 1 }, .{ 0, 0 }, 1, &.{ 1, 2 });
    const file = try dngWith(gpa, &v, .{ l1.done(), l2.done(), l3.done() });
    defer gpa.free(file);
    var image = try load.load(gpa, testing.io, .init(file), null);
    defer image.deinit(gpa);
    // 100 + 900 · 1.5 everywhere, the stuck site too.
    for (image.pixels) |p| try testing.expectEqual(1450, p);
    try testing.expect(image.lens.vignetting != null);
    try testing.expect(image.shading.any());
    // The crop is the whole picture: its left edge 1, its right 2.
    try testing.expectApproxEqAbs(@as(f32, 1), image.shading.at(0, 0.5, 0), 1e-4);
    try testing.expectApproxEqAbs(@as(f32, 1.5), image.shading.at(0.5, 0.5, 2), 1e-4);
    try testing.expectApproxEqAbs(@as(f32, 2), image.shading.at(1, 0.5, 1), 1e-4);

    // A list that is not well-formed is left out, the rest of the file read.
    const broken = try gpa.dupe(u8, l3.done());
    defer gpa.free(broken);
    broken[3] = 9;
    const file2 = try dngWith(gpa, &v, .{ "", "", broken });
    defer gpa.free(file2);
    var image2 = try load.load(gpa, testing.io, .init(file2), null);
    defer image2.deinit(gpa);
    try testing.expect(!image2.lens.any());
    try testing.expect(!image2.shading.any());
}

/// Reads any bytes as a list and, when well-formed, makes it on a small mosaic as lists 1, 2
/// and 3: the fuzz and allocation-failure tests run it.
fn applyAny(gpa: Allocator, bytes: []const u8) !void {
    if (!ops.check(bytes)) return;
    var px: [8 * 6]u16 = undefined;
    for (&px, 0..) |*p, i| p.* = @intCast(i * 1000);
    const dummy: u8 = 0;
    try ops.applyRaw(gpa, core.testing.fuzz_io, bytes, .{ .pixels = &px, .stride = 8, .channels = 1, .width = 8, .height = 6, .cfa = .bayer("GRBG") });
    try ops.applyRaw(gpa, core.testing.fuzz_io, bytes, .{ .pixels = &px, .stride = 8, .channels = 1, .x = 1, .y = 1, .width = 6, .height = 4, .cfa = .bayer("GRBG"), .levels = .{ .context = &dummy, .black = blackOf, .white = @splat(30000) } });
    const o = try ops.optics(gpa, bytes, .sized(8, 6), .{ .x = 1, .y = 1, .width = 6, .height = 4 });
    defer gpa.free(o.shading.gains);
    try testing.expect(o.lens.valid());
    try testing.expect(o.shading.valid());
}

fn seeds(gpa: Allocator) ![2][]u8 {
    var a = try List.init(gpa);
    defer a.deinit();
    try a.badPixels(&.{ .{ 1, 1 }, .{ 9, 9 } }, &.{.{ 2, 2, 4, 5 }});
    try a.badConstant(0);
    try a.gainMap(all, .{ 2, 2 }, .{ 1, 1 }, .{ 0, 0 }, 1, &.{ 1, 2, 3, 4 });
    try a.polynomial(all, &.{ 0, 1, 0.5 });
    var b = try List.init(gpa);
    defer b.deinit();
    try b.perLine(.scale_per_row, .{ .top = 0, .left = 0, .bottom = 6, .right = 8, .plane = 0, .planes = 1, .row_pitch = 3, .column_pitch = 1 }, &.{ 1, 2 });
    try b.table(all, &.{ 5, 6, 7 });
    try b.vignette(.{ 0.3, 0, 0, 0, 0 }, 0.5, 0.5);
    try b.warp(&.{.{ 1, 0.01, 0, 0, 0, 0 }}, 0.5, 0.5);
    try b.gainMap(.{ .top = 0, .left = 0, .bottom = 6, .right = 8, .plane = 0, .planes = 3, .row_pitch = 1, .column_pitch = 1 }, .{ 1, 2 }, .{ 1, 1 }, .{ 0, 0 }, 3, &.{ 1, 2, 3, 4, 5, 6 });
    const first = try gpa.dupe(u8, a.done());
    errdefer gpa.free(first);
    return .{ first, try gpa.dupe(u8, b.done()) };
}

test "every seed cut anywhere, or with any byte set to 0xFF: refused or made, never further" {
    const gpa = testing.allocator;
    const s = try seeds(gpa);
    defer for (s) |x| gpa.free(x);
    for (s) |list| {
        try testing.expect(ops.check(list));
        for (0..list.len) |n| try applyAny(gpa, list[0..n]);
        const bent = try gpa.dupe(u8, list);
        defer gpa.free(bent);
        for (0..list.len) |i| {
            bent[i] = 0xFF;
            try applyAny(gpa, bent);
            bent[i] = list[i];
        }
    }
}

test "allocation failure" {
    const gpa = testing.allocator;
    const s = try seeds(gpa);
    defer for (s) |x| gpa.free(x);
    for (s) |list| try core.testing.expectAllocationFailureSafe(applyAny, list);
}

test "fuzz: DNG opcode lists" {
    const gpa = testing.allocator;
    const s = try seeds(gpa);
    defer for (s) |x| gpa.free(x);
    try core.testing.fuzzParser(applyAny, &.{ s[0], s[1] });
}
