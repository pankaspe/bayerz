const std = @import("std");
const core = @import("bz_core");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const Sidecar = @import("../Sidecar.zig");
const Variant = Sidecar.Variant;
const testing = std.testing;
const gpa = testing.allocator;
const Diagnostic = core.Diagnostic;
const Component = pipe.mask.Component;

const t0 = 1795515120; // 2026-11-24T10:12:00Z

const sky: []const Component = &.{
    .{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0.5, 0.6 }, .to = .{ 0.5, 0.2 } } } },
    .{ .op = .intersect, .source = .{ .range = .{ .channel = .luminance, .points = .{ 40, 55, 100, 100 } } } },
};
const sky_minus_sun: []const Component = &.{
    .{ .op = .add, .source = .{ .named = "sky" } },
    .{ .op = .subtract, .source = .{ .ellipse = .{ .centre = .{ 0.3, 0.3 }, .radii = .{ 0.1, 0.05 }, .angle = 30 } } },
};

fn sample(a: std.mem.Allocator, s: *Sidecar) !void {
    // Changes go to the current variant.
    try s.active().apply(a, .{ .set = "exposure.ev=0.7" }, t0, null);
    try s.active().apply(a, .{ .named_mask = .{ .name = "sky", .components = sky } }, t0 + 60, null);
    try s.active().apply(a, .{ .set = "exposure:sky.ev=-0.5" }, t0 + 120, null);
    try s.active().apply(a, .{ .mask = .{ .instance = "exposure:sky", .components = sky_minus_sun, .opacity = 0.8 } }, t0 + 180, null);
}

const sample_text =
    \\.{
    \\    .schema = 17,
    \\
++ "    .written_by = \"" ++ Sidecar.writer ++ "\",\n" ++
    \\    .current = "default",
    \\    .variants = .{
    \\        .{
    \\            .name = "default",
    \\            .edit = .{
    \\                .instances = .{
    \\                    .{ .module = .exposure, .params = .{ .ev = 0.7 } },
    \\                    .{ .module = .exposure, .name = "sky", .params = .{ .ev = -0.5 }, .opacity = 0.8, .mask = .{
    \\                        .{ .op = .add, .named = "sky" },
    \\                        .{ .op = .subtract, .ellipse = .{ .centre = .{ 0.3, 0.3 }, .radii = .{ 0.1, 0.05 }, .angle = 30, .feather = 0.5 } },
    \\                    } },
    \\                },
    \\                .masks = .{
    \\                    .{ .name = "sky", .components = .{
    \\                        .{ .op = .add, .gradient = .{ .from = .{ 0.5, 0.6 }, .to = .{ 0.5, 0.2 } } },
    \\                        .{ .op = .intersect, .range = .{ .channel = .luminance, .points = .{ 40, 55, 100, 100 }, .invert = false } },
    \\                    } },
    \\                },
    \\            },
    \\            .history = .{
    \\                .{ .at = "2026-11-24T10:12:00Z", .set = "exposure.ev=0.7" },
    \\                .{ .at = "2026-11-24T10:13:00Z", .named_mask = .{ .name = "sky", .components = .{
    \\                    .{ .op = .add, .gradient = .{ .from = .{ 0.5, 0.6 }, .to = .{ 0.5, 0.2 } } },
    \\                    .{ .op = .intersect, .range = .{ .channel = .luminance, .points = .{ 40, 55, 100, 100 }, .invert = false } },
    \\                } } },
    \\                .{ .at = "2026-11-24T10:14:00Z", .set = "exposure:sky.ev=-0.5" },
    \\                .{ .at = "2026-11-24T10:15:00Z", .mask = .{ .instance = "exposure:sky", .opacity = 0.8, .components = .{
    \\                    .{ .op = .add, .named = "sky" },
    \\                    .{ .op = .subtract, .ellipse = .{ .centre = .{ 0.3, 0.3 }, .radii = .{ 0.1, 0.05 }, .angle = 30, .feather = 0.5 } },
    \\                } } },
    \\            },
    \\        },
    \\    },
    \\}
    \\
;

/// The same, as 0.5.2 wrote it (schema 1).
const sample_v1 =
    \\.{
    \\    .schema = 1,
    \\    .edit = .{
    \\        .instances = .{
    \\            .{ .module = .exposure, .params = .{ .ev = 0.7 } },
    \\            .{ .module = .exposure, .name = "sky", .params = .{ .ev = -0.5 }, .opacity = 0.8, .mask = .{
    \\                .{ .op = .add, .named = "sky" },
    \\                .{ .op = .subtract, .ellipse = .{ .centre = .{ 0.3, 0.3 }, .radii = .{ 0.1, 0.05 }, .angle = 30, .feather = 0.5 } },
    \\            } },
    \\        },
    \\        .masks = .{
    \\            .{ .name = "sky", .components = .{
    \\                .{ .op = .add, .gradient = .{ .from = .{ 0.5, 0.6 }, .to = .{ 0.5, 0.2 } } },
    \\                .{ .op = .intersect, .range = .{ .channel = .luminance, .points = .{ 40, 55, 100, 100 }, .invert = false } },
    \\            } },
    \\        },
    \\    },
    \\    .history = .{
    \\        .{ .at = "2026-11-24T10:12:00Z", .set = "exposure.ev=0.7" },
    \\        .{ .at = "2026-11-24T10:13:00Z", .named_mask = .{ .name = "sky", .components = .{
    \\            .{ .op = .add, .gradient = .{ .from = .{ 0.5, 0.6 }, .to = .{ 0.5, 0.2 } } },
    \\            .{ .op = .intersect, .range = .{ .channel = .luminance, .points = .{ 40, 55, 100, 100 }, .invert = false } },
    \\        } } },
    \\        .{ .at = "2026-11-24T10:14:00Z", .set = "exposure:sky.ev=-0.5" },
    \\        .{ .at = "2026-11-24T10:15:00Z", .mask = .{ .instance = "exposure:sky", .opacity = 0.8, .components = .{
    \\            .{ .op = .add, .named = "sky" },
    \\            .{ .op = .subtract, .ellipse = .{ .centre = .{ 0.3, 0.3 }, .radii = .{ 0.1, 0.05 }, .angle = 30, .feather = 0.5 } },
    \\        } } },
    \\    },
    \\}
    \\
;

fn written(a: std.mem.Allocator, s: *const Sidecar) ![]u8 {
    return s.serialize(a);
}

test "a path in a mask: written, read back the same, its nodes owned" {
    const nodes = [_]pipe.mask.Node{
        .{ .at = .{ 0.2, 0.2 } },
        .{ .at = .{ 0.8, 0.3 }, .in = .{ 0.05, -0.1 }, .out = .{ -0.05, 0.1 } },
        .{ .at = .{ 0.4, 0.9 } },
    };
    const parts: []const Component = &.{.{ .op = .add, .source = .{ .path = .{ .nodes = &nodes, .feather = 0.05 } } }};
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    try s.active().apply(gpa, .{ .set = "exposure:sub.ev=1" }, t0, null);
    try s.active().apply(gpa, .{ .mask = .{ .instance = "exposure:sub", .components = parts } }, t0 + 60, null);
    const text = try written(gpa, &s);
    defer gpa.free(text);
    try testing.expect(std.mem.indexOf(u8, text, ".path = .{ .feather = 0.05, .nodes = .{ .{ .at = .{ 0.2, 0.2 } }, .{ .at = .{ 0.8, 0.3 }, .in = .{ 0.05, -0.1 }, .out = .{ -0.05, 0.1 } }, .{ .at = .{ 0.4, 0.9 } } } }") != null);
    var back = try Sidecar.parse(gpa, text, null);
    defer back.deinit(gpa);
    const again = try written(gpa, &back);
    defer gpa.free(again);
    try testing.expectEqualStrings(text, again);
    try testing.expectEqual(s.active().edit.hash(), back.active().edit.hash());
    const got = back.active().edit.find(.exposure, "sub").?.mask[0].source.path;
    try testing.expectEqual(@as(usize, 3), got.nodes.len);
    try testing.expectEqual(nodes[1], got.nodes[1]);
    // Out of memory anywhere while reading it: nothing leaks.
    const Read = struct {
        fn run(a: std.mem.Allocator, bytes: []const u8) !void {
            var r = try Sidecar.parse(a, bytes, null);
            r.deinit(a);
        }
    };
    try testing.checkAllAllocationFailures(gpa, Read.run, .{text});
    // A path the edit refuses: two points.
    const bad = ".{ .schema = 12, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{ .instances = .{ .{ .module = .exposure, .name = \"b\", .mask = .{ .{ .op = .add, .path = .{ .nodes = .{ .{ .at = .{ 0, 0 } }, .{ .at = .{ 1, 1 } } } } } } } } } } } }";
    var why: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.InvalidEdit, Sidecar.parse(gpa, bad, &why));
    try testing.expectEqualStrings("a path needs three points at least", why.reason);
}

test "canonical form, and it reads back to the same bytes" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    try sample(gpa, &s);
    const text = try written(gpa, &s);
    defer gpa.free(text);
    try testing.expectEqualStrings(sample_text, text);

    var back = try Sidecar.parse(gpa, text, null);
    defer back.deinit(gpa);
    const again = try written(gpa, &back);
    defer gpa.free(again);
    try testing.expectEqualStrings(text, again);
    try testing.expect(try back.active().recorded(gpa));
    try testing.expectEqual(s.active().edit.hash(), back.active().edit.hash());
    try testing.expectEqual(@as(i64, t0 + 180), back.active().history.items[3].at);

    // An empty sidecar.
    var empty = try Sidecar.init(gpa);
    defer empty.deinit(gpa);
    const e = try written(gpa, &empty);
    defer gpa.free(e);
    try testing.expectEqualStrings(
        \\.{
        \\    .schema = 17,
        \\
    ++ "    .written_by = \"" ++ Sidecar.writer ++ "\",\n" ++
        \\    .current = "default",
        \\    .variants = .{
        \\        .{
        \\            .name = "default",
        \\            .edit = .{
        \\                .instances = .{},
        \\                .masks = .{},
        \\            },
        \\            .history = .{},
        \\        },
        \\    },
        \\}
        \\
    , e);

    // What 0.5.2 wrote reads as the variant `default`, and is written in the new form.
    var old = try Sidecar.parse(gpa, sample_v1, null);
    defer old.deinit(gpa);
    const upgraded = try written(gpa, &old);
    defer gpa.free(upgraded);
    try testing.expectEqualStrings(sample_text, upgraded);
}

test "a short sidecar written by hand, in any field order, with comments" {
    var s = try Sidecar.parse(gpa,
        \\// my edit
        \\.{
        \\    .edit = .{ .instances = .{
        \\        .{ .module = .exposure, .params = .{ .ev = 0.5e1 } }, // brighter
        \\        .{ .module = .agx },
        \\    } },
        \\    .schema = 1,
        \\}
    , null);
    defer s.deinit(gpa);
    try testing.expectEqual(2, s.active().edit.instances.items.len);
    try testing.expectEqual(@as(f32, 5), s.active().edit.instances.items[0].params.exposure.ev);
    try testing.expectEqual(0, s.active().history.items.len);
    // Its history does not give the edit: it was made elsewhere.
    try testing.expect(!try s.active().recorded(gpa));
    // A `+` does not start a number in ZON.
    try testing.expectError(error.Syntax, Sidecar.parse(gpa, ".{ .schema = +1, .edit = .{} }", null));
}

test "instances read in pipeline order: what an older order wrote still reads" {
    // 0.10.2 ran capture sharpening before white balance, and wrote it so; by hand, any order.
    var s = try Sidecar.parse(gpa,
        \\.{ .schema = 1, .edit = .{ .instances = .{
        \\    .{ .module = .agx },
        \\    .{ .module = .exposure },
        \\    .{ .module = .capture_sharpening },
        \\    .{ .module = .white_balance, .name = "lamp" },
        \\    .{ .module = .white_balance },
        \\} } }
    , null);
    defer s.deinit(gpa);
    const items = s.active().edit.instances.items;
    // The picture's own white balance first among its module's.
    try testing.expectEqual(.white_balance, items[0].id());
    try testing.expectEqualStrings("", items[0].name);
    try testing.expectEqual(.white_balance, items[1].id());
    try testing.expectEqualStrings("lamp", items[1].name);
    try testing.expectEqual(.capture_sharpening, items[2].id());
    try testing.expectEqual(.exposure, items[3].id());
    try testing.expectEqual(.agx, items[4].id());
    try s.active().edit.check(null);
}

test "what is refused, and why" {
    const cases = [_]struct { text: []const u8, err: Sidecar.Error, reason: []const u8 }{
        .{ .text = ".{ .edit = .{} }", .err = error.Schema, .reason = "missing field .schema" },
        .{ .text = ".{ .schema = 1 }", .err = error.Schema, .reason = "missing field .edit" },
        .{ .text = ".{ .schema = 0, .edit = .{} }", .err = error.Schema, .reason = "schema version 0" },
        .{ .text = ".{ .schema = 1.5, .edit = .{} }", .err = error.Schema, .reason = "expected a whole number" },
        .{ .text = ".{ .schema = 18, .variants = .{} }", .err = error.NewerSchema, .reason = "written by a newer Bayerz" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .colour = 1 }", .err = error.Schema, .reason = "unknown field" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .edit = .{} }", .err = error.Schema, .reason = "field given twice" },
        .{ .text = ".{ .schema = 1, .edit = .{ 1 } }", .err = error.Schema, .reason = "expected .{ .field = value, ... }" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = 1 } }", .err = error.Schema, .reason = "expected a list" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .watermark } } } }", .err = error.Schema, .reason = "unknown module" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .params = .{} } } } }", .err = error.Schema, .reason = "missing field .module" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .evv = 1 } } } } }", .err = error.Schema, .reason = "unknown parameter" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = true } } } } }", .err = error.Schema, .reason = "expected a number" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 11 } } } } }", .err = error.InvalidEdit, .reason = "out of range" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 1e99 } } } } }", .err = error.InvalidEdit, .reason = "not a number" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 1, .ev = 2 } } } } }", .err = error.Schema, .reason = "field given twice" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure }, .{ .module = .exposure } } } }", .err = error.InvalidEdit, .reason = "two instances of one name" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .agx, .name = \"x\" } } } }", .err = error.InvalidEdit, .reason = "invalid instance name" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .name = \"Sky\" } } } }", .err = error.InvalidEdit, .reason = "invalid instance name" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .agx, .opacity = 0.5 } } } }", .err = error.InvalidEdit, .reason = "module takes no mask" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .opacity = 2 } } } }", .err = error.InvalidEdit, .reason = "opacity out of 0 to 1" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .name = \"a\", .mask = .{ .{ .op = .add, .named = \"sky\" } } } } } }", .err = error.InvalidEdit, .reason = "no named mask of that name" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .opacity = 0.5 } } } }", .err = error.InvalidEdit, .reason = "the picture's own white balance or exposure takes no mask: give another instance one" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .agx, .enabled = false } } } }", .err = error.InvalidEdit, .reason = "always on: it cannot be switched off" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .mask = .{ .{ .op = .add } } } } } }", .err = error.Schema, .reason = "a component needs one of .range, .gradient, .ellipse, .path, .named" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .mask = .{ .{ .op = .add, .named = \"a\", .gradient = .{} } } } } } }", .err = error.Schema, .reason = "a component needs one of .range, .gradient, .ellipse, .path, .named" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .mask = .{ .{ .op = .xor, .named = \"a\" } } } } } }", .err = error.Schema, .reason = "op is .add, .intersect or .subtract" },
        .{ .text = ".{ .schema = 1, .edit = .{ .masks = .{ .{ .name = \"a\", .components = .{ .{ .op = .add, .range = .{ .channel = .red, .points = .{ 50, 40, 60, 70 } } } } } } } }", .err = error.InvalidEdit, .reason = "the four points of a range must not go down: P0 ≤ P1 ≤ P2 ≤ P3" },
        .{ .text = ".{ .schema = 1, .edit = .{ .masks = .{ .{ .name = \"a\", .components = .{ .{ .op = .add, .range = .{ .channel = .red, .points = .{ 50, 60, 70 } } } } } } } }", .err = error.Schema, .reason = "wrong count of numbers" },
        .{ .text = ".{ .schema = 1, .edit = .{ .masks = .{ .{ .name = \"a\", .components = .{ .{ .op = .add, .named = \"b\" } } } } } }", .err = error.InvalidEdit, .reason = "a named mask cannot use another" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-02-30T00:00:00Z\", .set = \"exposure.ev=1\" } } }", .err = error.Schema, .reason = "time not YYYY-MM-DDTHH:MM:SSZ from 1970" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\" } } }", .err = error.Schema, .reason = "an entry needs .at and one of .set, .mask, .named_mask, .rename_mask, .delete_mask, .detach_mask, .spot, .remove, .reset, .replace, .preset, .paste" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure.ev=1\", .replace = .{} } } }", .err = error.Schema, .reason = "an entry needs .at and one of .set, .mask, .named_mask, .rename_mask, .delete_mask, .detach_mask, .spot, .remove, .reset, .replace, .preset, .paste" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure.ev=99\" } } }", .err = error.InvalidEdit, .reason = "out of range" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure.ev\" } } }", .err = error.InvalidEdit, .reason = "a change that is not KEY=VALUE" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .mask = .{ .instance = \"exposure:a\", .components = .{ .{ .op = .add, .named = \"sky\" } } } } } }", .err = error.InvalidEdit, .reason = "no named mask of that name" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"agx.enabled=false\" } } }", .err = error.InvalidEdit, .reason = "always on: it cannot be switched off" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure } } }", .err = error.Syntax, .reason = "unclosed '.{'" },
    };
    for (cases) |c| {
        var d: Diagnostic = .{ .reason = "none" };
        if (Sidecar.parse(gpa, c.text, &d)) |s| {
            var x = s;
            x.deinit(gpa);
            std.log.err("accepted: {s}", .{c.text});
            return error.TestUnexpectedResult;
        } else |err| {
            testing.expectEqual(c.err, err) catch |e| {
                std.log.err("{s}: {s}", .{ c.text, d.reason });
                return e;
            };
            try testing.expectEqualStrings(c.reason, d.reason);
            try testing.expect(d.offset != null);
        }
    }

    var d: Diagnostic = undefined;
    const huge = try gpa.alloc(u8, Sidecar.max_bytes + 1);
    defer gpa.free(huge);
    try testing.expectError(error.TooLarge, Sidecar.parse(gpa, huge, &d));
    try testing.expectEqual(@as(?u64, Sidecar.max_bytes), d.expected);
}

test "variants: create copies with the history, select, delete" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    try sample(gpa, &s);
    try s.create(gpa, "punchy", "default");
    try testing.expectEqualStrings("punchy", s.currentName());
    try s.active().apply(gpa, .{ .set = "exposure.ev=1.5" }, t0 + 300, null);
    // The copy has the history of its source and its own change; the source is untouched.
    try testing.expectEqual(5, s.active().history.items.len);
    const default = &s.variants.items[s.find("default").?].variant;
    try testing.expectEqual(4, default.history.items.len);
    try testing.expectEqual(@as(f32, 0.7), default.edit.find(.exposure, "").?.params.exposure.ev);

    try testing.expectError(error.Exists, s.create(gpa, "punchy", "default"));
    try testing.expectError(error.NotFound, s.create(gpa, "x", "nope"));
    try testing.expectError(error.InvalidName, s.create(gpa, "Punchy", "default"));
    try testing.expectError(error.NotFound, s.select("nope"));
    try s.select("default");
    try s.create(gpa, "natural", "punchy");
    try testing.expectEqual(2, s.current);

    // Deleting before the current one keeps it current; deleting it makes the first current.
    try s.delete(gpa, "punchy");
    try testing.expectEqualStrings("natural", s.currentName());
    try s.delete(gpa, "natural");
    try testing.expectEqualStrings("default", s.currentName());
    try testing.expectError(error.LastVariant, s.delete(gpa, "default"));
    try testing.expectError(error.NotFound, s.delete(gpa, "natural"));

    for (1..Sidecar.max_variants) |i| {
        var buf: [8]u8 = undefined;
        try s.create(gpa, try std.fmt.bufPrint(&buf, "v{d}", .{i}), "default");
    }
    try testing.expectError(error.TooMany, s.create(gpa, "one-more", "default"));

    // All of it reads back.
    const text = try written(gpa, &s);
    defer gpa.free(text);
    var back = try Sidecar.parse(gpa, text, null);
    defer back.deinit(gpa);
    const again = try written(gpa, &back);
    defer gpa.free(again);
    try testing.expectEqualStrings(text, again);
    try testing.expectEqualStrings(s.currentName(), back.currentName());
}

test "variants: what is refused" {
    const cases = [_]struct { text: []const u8, err: Sidecar.Error, reason: []const u8 }{
        .{ .text = ".{ .schema = 2, .edit = .{} }", .err = error.Schema, .reason = "unknown field" },
        .{ .text = ".{ .schema = 1, .current = \"a\", .edit = .{} }", .err = error.Schema, .reason = "unknown field" },
        .{ .text = ".{ .schema = 2, .current = \"a\" }", .err = error.Schema, .reason = "missing field .variants" },
        .{ .text = ".{ .schema = 2, .current = \"a\", .variants = .{} }", .err = error.Schema, .reason = "no variants" },
        .{ .text = ".{ .schema = 2, .variants = .{ .{ .name = \"a\", .edit = .{} } } }", .err = error.Schema, .reason = "missing field .current" },
        .{ .text = ".{ .schema = 2, .current = \"b\", .variants = .{ .{ .name = \"a\", .edit = .{} } } }", .err = error.InvalidEdit, .reason = "no variant of that name" },
        .{ .text = ".{ .schema = 2, .current = \"a\", .variants = .{ .{ .edit = .{} } } }", .err = error.Schema, .reason = "missing field .name" },
        .{ .text = ".{ .schema = 2, .current = \"a\", .variants = .{ .{ .name = \"a\" } } }", .err = error.Schema, .reason = "missing field .edit" },
        .{ .text = ".{ .schema = 2, .current = \"A\", .variants = .{ .{ .name = \"A\", .edit = .{} } } }", .err = error.InvalidEdit, .reason = "variant name not of 1 to 32 a-z 0-9 _ -, from a letter" },
        .{ .text = ".{ .schema = 2, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{} }, .{ .name = \"a\", .edit = .{} } } }", .err = error.InvalidEdit, .reason = "two variants of one name" },
        .{ .text = ".{ .schema = 2, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .colour = 1 } } }", .err = error.Schema, .reason = "unknown field" },
        .{ .text = ".{ .schema = 2, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure.ev=99\" } } } } }", .err = error.InvalidEdit, .reason = "out of range" },
    };
    for (cases) |c| {
        var d: Diagnostic = .{ .reason = "none" };
        if (Sidecar.parse(gpa, c.text, &d)) |s| {
            var x = s;
            x.deinit(gpa);
            return error.TestUnexpectedResult;
        } else |err| {
            try testing.expectEqual(c.err, err);
            try testing.expectEqualStrings(c.reason, d.reason);
        }
    }
    // The limit on variants.
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(gpa);
    try text.appendSlice(gpa, ".{ .schema = 2, .current = \"v0\", .variants = .{");
    for (0..Sidecar.max_variants + 1) |i| try text.print(gpa, " .{{ .name = \"v{d}\", .edit = .{{}} }},", .{i});
    try text.appendSlice(gpa, " } }");
    var d: Diagnostic = undefined;
    try testing.expectError(error.InvalidEdit, Sidecar.parse(gpa, text.items, &d));
    try testing.expectEqualStrings("too many variants", d.reason);
}

fn variantsAll(a: std.mem.Allocator) !void {
    var s = try Sidecar.init(a);
    defer s.deinit(a);
    try sample(a, &s);
    try s.create(a, "punchy", "default");
    try s.create(a, "natural", "default");
    try s.delete(a, "punchy");
    const text = try written(a, &s);
    a.free(text);
}

test "allocation failures with variants" {
    try testing.checkAllAllocationFailures(gpa, variantsAll, .{});
}

test "a change made elsewhere enters the history as a replace" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    try sample(gpa, &s);
    const text = try written(gpa, &s);
    defer gpa.free(text);
    // The edit is changed by hand; the history is left alone.
    const edited = try std.mem.replaceOwned(u8, gpa, text, ".params = .{ .ev = 0.7 } }", ".params = .{ .ev = 1 } }");
    defer gpa.free(edited);
    var h = try Sidecar.parse(gpa, edited, null);
    defer h.deinit(gpa);
    try testing.expect(!try h.active().recorded(gpa));
    try testing.expectEqual(@as(f32, 1), h.active().edit.find(.exposure, "").?.params.exposure.ev);

    try h.active().apply(gpa, .{ .set = "exposure:sky.ev=-1" }, t0 + 600, null);
    try testing.expect(try h.active().recorded(gpa));
    try testing.expectEqual(6, h.active().history.items.len);
    try testing.expect(h.active().history.items[4].op == .replace);
    try testing.expectEqual(@as(f32, 1), h.active().history.items[4].op.replace.find(.exposure, "").?.params.exposure.ev);
    try testing.expectEqual(@as(f32, -1), h.active().edit.find(.exposure, "sky").?.params.exposure.ev);
    // The hand edit is kept, and so is what came before it.
    try testing.expectEqual(@as(f32, 1), h.active().edit.find(.exposure, "").?.params.exposure.ev);
    var before = try h.active().replay(gpa, 4);
    defer before.deinit(gpa);
    try testing.expectEqual(@as(f32, 0.7), before.find(.exposure, "").?.params.exposure.ev);

    // And it all reads back.
    const t = try written(gpa, &h);
    defer gpa.free(t);
    var back = try Sidecar.parse(gpa, t, null);
    defer back.deinit(gpa);
    try testing.expect(try back.active().recorded(gpa));
}

test "replay walks the history; a failed apply changes nothing" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    try sample(gpa, &s);
    var none = try s.active().replay(gpa, 0);
    defer none.deinit(gpa);
    try testing.expectEqual(0, none.instances.items.len);
    var two = try s.active().replay(gpa, 2);
    defer two.deinit(gpa);
    try testing.expectEqual(1, two.instances.items.len);
    try testing.expectEqual(1, two.masks.items.len);

    const before = try written(gpa, &s);
    defer gpa.free(before);
    var d: Diagnostic = undefined;
    try testing.expectError(error.OutOfRange, s.active().apply(gpa, .{ .set = "exposure.ev=12" }, t0, &d));
    try testing.expectError(error.UnknownModule, s.active().apply(gpa, .{ .set = "watermark.amount=1" }, t0, &d));
    try testing.expectError(error.InvalidMask, s.active().apply(gpa, .{ .mask = .{ .instance = "agx", .components = &.{} } }, t0, &d));
    try testing.expectError(error.InvalidMask, s.active().apply(gpa, .{ .named_mask = .{ .name = "loop", .components = &.{.{ .op = .add, .source = .{ .named = "sky" } }} } }, t0, &d));
    const after = try written(gpa, &s);
    defer gpa.free(after);
    try testing.expectEqualStrings(before, after);
}

test "old entries fold into the base past the limits" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    var buf: [32]u8 = undefined;
    for (0..Variant.max_history + 5) |i| {
        const op = try std.fmt.bufPrint(&buf, "exposure.ev={d}", .{@as(f32, @floatFromInt(i % 20)) / 4});
        try s.active().apply(gpa, .{ .set = op }, t0 + @as(i64, @intCast(i)), null);
    }
    try testing.expectEqual(Variant.max_history, s.active().history.items.len);
    try testing.expectEqual(@as(f32, 1), s.active().base.find(.exposure, "").?.params.exposure.ev); // the 5th: 4 / 4
    try testing.expectEqual(@as(i64, t0 + 5), s.active().history.items[0].at);
    try testing.expect(try s.active().recorded(gpa));
    const text = try written(gpa, &s);
    defer gpa.free(text);
    try testing.expect(std.mem.indexOf(u8, text, "    .base = .{\n") != null);
    var back = try Sidecar.parse(gpa, text, null);
    defer back.deinit(gpa);
    try testing.expect(try back.active().recorded(gpa));

    // Hand edits, each followed by a change: at most `max_replaces` replaces are kept.
    var r = try Sidecar.init(gpa);
    defer r.deinit(gpa);
    for (0..Variant.max_replaces + 3) |i| {
        const hand = try std.fmt.bufPrint(&buf, "{d}", .{@as(f32, @floatFromInt(i)) / 8});
        try r.active().edit.set(gpa, "exposure.ev", hand, null);
        try r.active().apply(gpa, .{ .set = "exposure:sky.ev=1" }, t0, null);
    }
    var replaces: usize = 0;
    for (r.active().history.items) |e| replaces += @intFromBool(e.op == .replace);
    try testing.expectEqual(Variant.max_replaces, replaces);
    try testing.expect(r.active().history.items[0].op == .set and r.active().history.items[1].op == .replace);
    try testing.expect(try r.active().recorded(gpa));
    const rt = try written(gpa, &r);
    defer gpa.free(rt);
    var rb = try Sidecar.parse(gpa, rt, null);
    rb.deinit(gpa);
}

test "times" {
    try testing.expectEqual(@as(?i64, 0), Variant.parseTime("1970-01-01T00:00:00Z"));
    try testing.expectEqual(@as(?i64, t0), Variant.parseTime("2026-11-24T10:12:00Z"));
    try testing.expectEqual(@as(?i64, 951825600), Variant.parseTime("2000-02-29T12:00:00Z"));
    try testing.expectEqual(@as(?i64, Variant.max_time), Variant.parseTime("9999-12-31T23:59:59Z"));
    for ([_][]const u8{ "1969-12-31T23:59:59Z", "2001-02-29T00:00:00Z", "1900-02-29T00:00:00Z", "2026-13-01T00:00:00Z", "2026-00-01T00:00:00Z", "2026-01-00T00:00:00Z", "2026-01-01T24:00:00Z", "2026-01-01T00:60:00Z", "2026-01-01T00:00:60Z", "2026-01-01 00:00:00Z", "2026-01-01T00:00:00", "2026-1-01T00:00:00Z", "" }) |bad| {
        try testing.expectEqual(null, Variant.parseTime(bad));
    }
    // Every time written reads back.
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const ats = [_]i64{ 0, 951825600, 4107542399, Variant.max_time, -5, Variant.max_time + 1 };
    for (ats) |at| try s.active().apply(gpa, .{ .set = "exposure.ev=1" }, at, null);
    const text = try written(gpa, &s);
    defer gpa.free(text);
    try testing.expect(std.mem.indexOf(u8, text, "\"2100-02-28T23:59:59Z\"") != null);
    var back = try Sidecar.parse(gpa, text, null);
    defer back.deinit(gpa);
    for (back.active().history.items, ats) |e, at| try testing.expectEqual(std.math.clamp(at, 0, Variant.max_time), e.at);
}

test "numbers keep their value through the file" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const values = [_][]const u8{ "1e-30", "-1.4e-45", "0.1", "3.3333333", "-0", "9.999999" };
    var buf: [32]u8 = undefined;
    for (values, 0..) |v, i| {
        const key = try std.fmt.bufPrint(&buf, "exposure:e{d}.ev={s}", .{ i, v });
        try s.active().apply(gpa, .{ .set = key }, t0, null);
    }
    const text = try written(gpa, &s);
    defer gpa.free(text);
    try testing.expect(std.mem.indexOf(u8, text, ".ev = 1e-30 }") != null);
    try testing.expect(std.mem.indexOf(u8, text, ".ev = 0 }") != null); // -0
    var back = try Sidecar.parse(gpa, text, null);
    defer back.deinit(gpa);
    for (s.active().edit.instances.items, back.active().edit.instances.items) |a, b| {
        try testing.expectEqual(@as(u32, @bitCast(a.params.exposure.ev)), @as(u32, @bitCast(b.params.exposure.ev)));
    }
}

fn parseAndUse(a: std.mem.Allocator, bytes: []const u8) !void {
    var s = try Sidecar.parse(a, bytes, null);
    defer s.deinit(a);
    const text = try written(a, &s);
    a.free(text);
    _ = try s.active().recorded(a);
    var e = try s.active().replay(a, 2);
    e.deinit(a);
}

test "allocation failures while reading" {
    try core.testing.expectAllocationFailureSafe(parseAndUse, sample_text);
    try core.testing.expectAllocationFailureSafe(parseAndUse, sample_v1);
    try core.testing.expectAllocationFailureSafe(parseAndUse, ".{ .schema = 2, .current = \"b\", .variants = .{ .{ .name = \"a\", .edit = .{} }, .{ .name = \"b\", .edit = .{} }, .{ .name = \"b\", .edit = .{} } } }");
    try core.testing.expectAllocationFailureSafe(parseAndUse, ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .replace = .{ .instances = .{ .{ .module = .exposure, .name = \"a\" } } } } } }");
    try core.testing.expectAllocationFailureSafe(parseAndUse, ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .agx }, .{ .module = .exposure } } } }");
    try core.testing.expectAllocationFailureSafe(parseAndUse, ".{ .schema = 7, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 1 } } } }, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .paste = .{ .from = \"b.orf\", .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 1 } } } } } } } } } }");
    try core.testing.expectAllocationFailureSafe(parseAndUse, ".{ .schema = 6, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure.ev=1\" } }, .snapshots = .{ .{ .at = \"2026-01-30T00:00:00Z\", .step = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 1 } } } } } } } } }");
}

fn applyAll(a: std.mem.Allocator) !void {
    var s = try Sidecar.init(a);
    defer s.deinit(a);
    try sample(a, &s);
    try s.active().edit.set(a, "exposure.ev", "2", null); // by hand: the next change adds a replace
    try s.active().apply(a, .{ .set = "exposure:sky.ev=1" }, t0, null);
}

test "allocation failures while changing" {
    try testing.checkAllAllocationFailures(gpa, applyAll, .{});
}

fn evOf(v: *const Variant, name: []const u8) ?f32 {
    const i = v.edit.find(.exposure, name) orelse return null;
    return i.params.exposure.ev;
}

test "undo and redo walk the history; a new change drops what was undone" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const v = s.active();
    try testing.expectError(error.NothingToUndo, v.undo(gpa, 1, t0));
    try testing.expectError(error.NothingToRedo, v.redo(gpa, 1));
    try v.apply(gpa, .{ .set = "exposure.ev=1" }, t0, null);
    try v.apply(gpa, .{ .set = "exposure.ev=2" }, t0 + 1, null);
    try v.apply(gpa, .{ .set = "exposure:sky.ev=-1" }, t0 + 2, null);
    try v.apply(gpa, .{ .remove = "exposure:sky" }, t0 + 3, null);
    try testing.expectEqual(null, evOf(v, "sky"));

    try v.undo(gpa, 1, t0 + 4);
    try testing.expectEqual(@as(?f32, -1), evOf(v, "sky"));
    try v.undo(gpa, 2, t0 + 4);
    try testing.expectEqual(@as(?f32, 1), evOf(v, ""));
    try testing.expectEqual(null, evOf(v, "sky"));
    try testing.expectEqual(3, v.undone);
    try testing.expectEqual(1, try v.undoable(gpa));
    try testing.expectEqual(3, try v.redoable(gpa));
    try testing.expectError(error.NothingToUndo, v.undo(gpa, 2, t0));
    try testing.expectError(error.NothingToRedo, v.redo(gpa, 4));
    try testing.expectEqual(3, v.undone); // refused: nothing changed
    try testing.expect(try v.recorded(gpa));

    // What is undone is kept in the file, and reads back.
    {
        const text = try written(gpa, &s);
        defer gpa.free(text);
        try testing.expect(std.mem.indexOf(u8, text, "            .undone = 3,\n") != null);
        try testing.expect(std.mem.indexOf(u8, text, ".remove = \"exposure:sky\"") != null);
        var back = try Sidecar.parse(gpa, text, null);
        defer back.deinit(gpa);
        try testing.expectEqual(3, back.active().undone);
        try back.active().redo(gpa, 3);
        try testing.expectEqual(null, evOf(back.active(), "sky"));
        try testing.expectEqual(@as(?f32, 2), evOf(back.active(), ""));
    }

    try v.redo(gpa, 1);
    try testing.expectEqual(@as(?f32, 2), evOf(v, ""));
    try v.apply(gpa, .{ .set = "exposure.ev=0.5" }, t0 + 5, null);
    try testing.expectEqual(0, v.undone);
    try testing.expectEqual(3, v.history.items.len);
    try testing.expectError(error.NothingToRedo, v.redo(gpa, 1));
    try v.undo(gpa, 3, t0 + 6);
    try testing.expectEqual(0, v.edit.instances.items.len);
}

test "undo after a change made elsewhere takes that change back first" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const v = s.active();
    try v.apply(gpa, .{ .set = "exposure.ev=1" }, t0, null);
    try v.undo(gpa, 1, t0 + 1);
    try v.edit.set(gpa, "exposure.ev", "3", null); // by hand
    try testing.expectEqual(1, try v.undoable(gpa));
    try testing.expectEqual(0, try v.redoable(gpa)); // the hand change dropped it
    try v.undo(gpa, 1, t0 + 2);
    try testing.expectEqual(0, v.edit.instances.items.len);
    // Recorded as a replace (the change undone before it is dropped), which redo brings back.
    try testing.expectEqual(1, v.history.items.len);
    try testing.expect(v.history.items[0].op == .replace);
    try v.redo(gpa, 1);
    try testing.expectEqual(@as(?f32, 3), evOf(v, ""));
}

test "a reset entry puts an instance's values back, keeps its switch, reads back" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const v = s.active();
    try v.apply(gpa, .{ .set = "exposure:sky.ev=-1" }, t0, null);
    try v.apply(gpa, .{ .set = "exposure:sky.enabled=false" }, t0 + 1, null);
    try v.apply(gpa, .{ .reset = "exposure:sky" }, t0 + 2, null);
    try testing.expectEqual(@as(?f32, 0), evOf(v, "sky"));
    try testing.expect(!v.edit.find(.exposure, "sky").?.enabled);
    const text = try written(gpa, &s);
    defer gpa.free(text);
    try testing.expect(std.mem.indexOf(u8, text, ".reset = \"exposure:sky\"") != null);
    var back = try Sidecar.parse(gpa, text, null);
    defer back.deinit(gpa);
    try back.active().undo(gpa, 1, t0 + 3);
    try testing.expectEqual(@as(?f32, -1), evOf(back.active(), "sky"));
}

test "undone and remove entries that cannot be" {
    const cases = [_]struct { text: []const u8, err: anyerror, reason: []const u8 }{
        .{ .text = ".{ .schema = 3, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .undone = 1 } } }", .err = error.InvalidEdit, .reason = "more changes undone than in the history" },
        .{ .text = ".{ .schema = 3, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .undone = -1 } } }", .err = error.Schema, .reason = "expected a whole number" },
        .{ .text = ".{ .schema = 3, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .remove = \"exposure\" } } } } }", .err = error.InvalidEdit, .reason = "the edit has no such instance" },
        .{ .text = ".{ .schema = 3, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .remove = \"exposure.ev\" } } } } }", .err = error.InvalidEdit, .reason = "key names a parameter, not an instance" },
        .{ .text = ".{ .schema = 5, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .reset = \"exposure:sky\" } } } } }", .err = error.InvalidEdit, .reason = "the edit has no such instance" },
    };
    for (cases) |c| {
        var d: Diagnostic = .{ .reason = "" };
        try testing.expectError(c.err, Sidecar.parse(gpa, c.text, &d));
        try testing.expectEqualStrings(c.reason, d.reason);
    }
    // An undone entry is still a change the history must replay.
    const ok = ".{ .schema = 3, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure.ev=1\" } }, .undone = 1 } } }";
    var s = try Sidecar.parse(gpa, ok, null);
    defer s.deinit(gpa);
    try testing.expect(try s.active().recorded(gpa));
    try testing.expectError(error.InvalidEdit, Sidecar.parse(gpa, ".{ .schema = 3, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure.ev=11\" } }, .undone = 1 } } }", null));
}

fn undoAll(a: std.mem.Allocator) !void {
    var s = try Sidecar.init(a);
    defer s.deinit(a);
    try sample(a, &s);
    try s.active().apply(a, .{ .remove = "exposure:sky" }, t0, null);
    try s.active().undo(a, 2, t0);
    try s.active().redo(a, 1);
    try s.active().edit.set(a, "exposure.ev", "2", null); // by hand: undo records it first
    try s.active().undo(a, 1, t0);
    const text = try written(a, &s);
    a.free(text);
}

test "allocation failures while undoing" {
    try testing.checkAllAllocationFailures(gpa, undoAll, .{});
}

fn fuzzOne(a: std.mem.Allocator, bytes: []const u8) !void {
    var s = try Sidecar.parse(a, bytes, null);
    defer s.deinit(a);
    // Whatever is accepted is written canonically, reads back, and writes the same again.
    const text = try written(a, &s);
    defer a.free(text);
    var back = Sidecar.parse(a, text, null) catch @panic("a written sidecar does not read back");
    defer back.deinit(a);
    const again = try written(a, &back);
    defer a.free(again);
    if (!std.mem.eql(u8, text, again)) @panic("writing is not canonical");
}

test "fuzz sidecars" {
    try core.testing.fuzzParserUpTo(4096, fuzzOne, &.{
        sample_text,
        ".{ .schema = 2, .current = \"b\", .variants = .{ .{ .name = \"a\", .edit = .{} }, .{ .name = \"b\", .edit = .{ .instances = .{ .{ .module = .exposure } } } } } }",
        ".{ .schema = 1, .edit = .{} }",
        ".{ .schema = 3, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure:b.ev=1\" }, .{ .at = \"2026-01-30T00:00:01Z\", .remove = \"exposure:b\" } }, .undone = 1 } } }",
        ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 1 } } } }, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure.ev=1\" } } }",
        ".{ .schema = 6, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure.ev=1\" } }, .snapshots = .{ .{ .at = \"2026-01-30T00:00:00Z\", .step = 0, .edit = .{} }, .{ .at = \"2026-01-30T00:00:00Z\", .edit = .{ .instances = .{ .{ .module = .exposure } } } } } } } }",
        ".{ .schema = 7, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 1 } } } }, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .paste = .{ .from = \"b.orf\", .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 1 } } } } } } } } } }",
        mask_ops_text,
    });
}

test "switches and presets in the history: written, read back, replayed, undone" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const v = s.active();
    try v.apply(gpa, .{ .set = "exposure:face.ev=0.3" }, 100, null);
    var p: modules.Edit = .{};
    defer p.deinit(gpa);
    try p.setMask(gpa, "top", &.{.{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0.5, 0.6 }, .to = .{ 0.5, 0.2 } } } }}, .{}, null);
    try p.set(gpa, "exposure:sky.ev", "-1", null);
    try p.setInstanceMask(gpa, "exposure:sky", &.{.{ .op = .add, .source = .{ .named = "top" } }}, .{}, 1, null);
    try v.apply(gpa, .{ .preset = .{ .name = "moody", .edit = p } }, 200, null);
    try v.apply(gpa, .{ .set = "exposure:face.enabled=false" }, 300, null);
    try testing.expect(!v.edit.find(.exposure, "face").?.enabled);
    try testing.expect(v.edit.find(.exposure, "sky") != null);
    try testing.expect(v.edit.findMask("top") != null);

    const bytes = try s.serialize(gpa);
    defer gpa.free(bytes);
    try testing.expect(std.mem.indexOf(u8, bytes, ".enabled = false") != null);
    try testing.expect(std.mem.indexOf(u8, bytes, ".preset = .{ .name = \"moody\", .edit = .{") != null);
    var back = try Sidecar.parse(gpa, bytes, null);
    defer back.deinit(gpa);
    const again = try back.serialize(gpa);
    defer gpa.free(again);
    try testing.expectEqualStrings(bytes, again);
    try testing.expect(try back.active().recorded(gpa));

    // The preset is one step: two undos take back the switch and the preset.
    try back.active().undo(gpa, 2, 400);
    try testing.expect(back.active().edit.find(.exposure, "sky") == null);
    try testing.expect(back.active().edit.find(.exposure, "face").?.enabled);
    try back.active().redo(gpa, 2);
    try testing.expect(back.active().edit.find(.exposure, "sky") != null);
}

test "presets fold like replaces: a sidecar given many stays within its limits" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const v = s.active();
    var p: modules.Edit = .{};
    defer p.deinit(gpa);
    try p.set(gpa, "exposure:look.ev", "0.5", null);
    for (0..Variant.max_replaces + 5) |i| {
        try v.apply(gpa, .{ .set = "exposure.ev=1" }, @intCast(1000 + 2 * i), null);
        try v.apply(gpa, .{ .preset = .{ .name = "look", .edit = p } }, @intCast(1001 + 2 * i), null);
    }
    var held: usize = 0;
    for (v.history.items) |e| held += @intFromBool(e.op == .preset or e.op == .replace);
    try testing.expect(held <= Variant.max_replaces);
    try testing.expect(try v.recorded(gpa));
    const bytes = try s.serialize(gpa);
    defer gpa.free(bytes);
    var back = try Sidecar.parse(gpa, bytes, null);
    defer back.deinit(gpa);
    // A sidecar written by hand with more of them is refused.
    var w: std.Io.Writer.Allocating = .init(gpa);
    defer w.deinit();
    try w.writer.writeAll(".{ .schema = 4, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .history = .{ ");
    for (0..Variant.max_replaces + 1) |_| try w.writer.writeAll(".{ .at = \"2026-01-30T00:00:00Z\", .preset = .{ .name = \"x\", .edit = .{ .instances = .{ .{ .module = .exposure } } } } }, ");
    try w.writer.writeAll("} } } }");
    var why: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.InvalidEdit, Sidecar.parse(gpa, w.written(), &why));
    try testing.expectEqualStrings("too many replace, preset or paste entries", why.reason);
}

test "snapshots: pinned, written, read back, kept when their point goes" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const v = s.active();
    try v.apply(gpa, .{ .set = "exposure.ev=1" }, t0, null);
    try v.apply(gpa, .{ .set = "exposure.ev=2" }, t0 + 1, null);
    try v.apply(gpa, .{ .set = "exposure.ev=3" }, t0 + 2, null);
    try testing.expectEqual(@as(usize, 0), try v.pin(gpa, 1, t0 + 3));
    try testing.expectEqual(@as(usize, 1), try v.pin(gpa, 3, t0 + 4));
    // The same point again: the snapshot it has.
    try testing.expectEqual(@as(usize, 0), try v.pin(gpa, 1, t0 + 5));
    try testing.expectError(error.NoSuchStep, v.pin(gpa, 4, t0));
    try testing.expectEqual(@as(f32, 1), v.snapshots.items[0].edit.find(.exposure, "").?.params.exposure.ev);

    const text = try written(gpa, &s);
    defer gpa.free(text);
    try testing.expect(std.mem.indexOf(u8, text,
        \\            .snapshots = .{
        \\                .{ .at = "2026-11-24T10:12:03Z", .step = 1, .edit = .{
    ) != null);
    var back = try Sidecar.parse(gpa, text, null);
    defer back.deinit(gpa);
    const again = try written(gpa, &back);
    defer gpa.free(again);
    try testing.expectEqualStrings(text, again);
    try testing.expectEqual(@as(?usize, 3), back.active().snapshots.items[1].step);

    // Undo to the first point and change: the point of the second is dropped, its edit kept.
    try v.seek(gpa, 1, t0 + 6);
    try testing.expectEqual(@as(?f32, 1), evOf(v, ""));
    try v.seek(gpa, 2, t0 + 6);
    try testing.expectEqual(@as(?f32, 2), evOf(v, ""));
    try testing.expectError(error.NothingToRedo, v.seek(gpa, 9, t0 + 6));
    try v.seek(gpa, 1, t0 + 6);
    try v.apply(gpa, .{ .set = "exposure.ev=5" }, t0 + 7, null);
    try testing.expectEqual(@as(?usize, 1), v.snapshots.items[0].step);
    try testing.expectEqual(@as(?usize, null), v.snapshots.items[1].step);
    try testing.expectEqual(@as(f32, 3), v.snapshots.items[1].edit.find(.exposure, "").?.params.exposure.ev);
    try testing.expectEqual(@as(?usize, null), v.pinnedAt(3));

    // A variant from each: the history up to an attached point, the edit alone otherwise.
    var a = try v.branch(gpa, 0);
    defer a.deinit(gpa);
    try testing.expectEqual(@as(usize, 1), a.history.items.len);
    try testing.expect(try a.recorded(gpa));
    try testing.expectEqual(@as(usize, 0), a.snapshots.items.len);
    var b = try v.branch(gpa, 1);
    defer b.deinit(gpa);
    try testing.expectEqual(@as(usize, 0), b.history.items.len);
    try testing.expectEqual(@as(?f32, 3), evOf(&b, ""));
    try testing.expect(try b.recorded(gpa));

    v.unpin(gpa, 0);
    try testing.expectEqual(@as(usize, 1), v.snapshots.items.len);
}

test "snapshots fold with the history" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const v = s.active();
    for (0..Variant.max_history) |i| {
        var buf: [32]u8 = undefined;
        try v.apply(gpa, .{ .set = try std.fmt.bufPrint(&buf, "exposure.ev={d}", .{@as(f32, @floatFromInt(i % 10))}) }, t0, null);
    }
    _ = try v.pin(gpa, 0, t0);
    _ = try v.pin(gpa, 2, t0);
    _ = try v.pin(gpa, Variant.max_history, t0);
    try v.apply(gpa, .{ .set = "exposure.ev=9" }, t0, null);
    try v.apply(gpa, .{ .set = "exposure.ev=8" }, t0, null);
    // Two entries folded: the base's point is gone, the others move down.
    try testing.expectEqual(@as(?usize, null), v.snapshots.items[0].step);
    try testing.expectEqual(@as(?usize, 0), v.snapshots.items[1].step);
    try testing.expectEqual(@as(?usize, Variant.max_history - 2), v.snapshots.items[2].step);
    var replayed = try v.replay(gpa, 0);
    defer replayed.deinit(gpa);
    try testing.expect(try Variant.same(gpa, &replayed, &v.snapshots.items[1].edit));
}

test "snapshots: what is refused, and one whose point no longer gives its edit" {
    const head = ".{ .schema = 6, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 1 } } } }, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure.ev=1\" } }, .snapshots = .{ ";
    const tail = " } } } }";
    const cases = [_]struct { text: []const u8, err: anyerror, reason: []const u8 }{
        .{ .text = head ++ ".{ .at = \"2026-01-30T00:00:00Z\", .step = 2, .edit = .{} }" ++ tail, .err = error.InvalidEdit, .reason = "a snapshot past the history" },
        .{ .text = head ++ ".{ .at = \"2026-01-30T00:00:00Z\", .step = 0, .edit = .{} }, .{ .at = \"2026-01-30T00:00:00Z\", .step = 0, .edit = .{} }" ++ tail, .err = error.InvalidEdit, .reason = "two snapshots of one point" },
        .{ .text = head ++ ".{ .at = \"yesterday\", .edit = .{} }" ++ tail, .err = error.Schema, .reason = "time not YYYY-MM-DDTHH:MM:SSZ from 1970" },
        .{ .text = head ++ ".{ .at = \"2026-01-30T00:00:00Z\" }" ++ tail, .err = error.Schema, .reason = "missing field .edit" },
        .{ .text = head ++ ".{ .at = \"2026-01-30T00:00:00Z\", .edit = .{}, .label = \"x\" }" ++ tail, .err = error.Schema, .reason = "unknown field" },
    };
    for (cases) |c| {
        var d: Diagnostic = .{ .reason = "" };
        try testing.expectError(c.err, Sidecar.parse(gpa, c.text, &d));
        try testing.expectEqualStrings(c.reason, d.reason);
    }
    var s = try Sidecar.parse(gpa, head ++ ".{ .at = \"2026-01-30T00:00:00Z\", .step = 1, .edit = .{} }" ++ tail, null);
    defer s.deinit(gpa);
    try testing.expectEqual(@as(?usize, null), s.active().snapshots.items[0].step);
}

test "variants: adopt, rename, a free name" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    var buf: [40]u8 = undefined;
    try testing.expectEqualStrings("variant", s.freeName(&buf, "variant").?);
    try s.adopt(gpa, "variant", .{});
    try testing.expectEqualStrings("variant-2", s.freeName(&buf, "variant").?);
    try testing.expectEqual(@as(?[]const u8, null), s.freeName(&buf, "Bad"));
    try testing.expectError(error.Exists, s.adopt(gpa, "default", .{}));
    try testing.expectError(error.InvalidName, s.adopt(gpa, "No", .{}));
    try s.rename(gpa, "variant", "punchy");
    try testing.expectEqualStrings("punchy", s.currentName());
    try s.rename(gpa, "punchy", "punchy");
    try testing.expectError(error.Exists, s.rename(gpa, "punchy", "default"));
    try testing.expectError(error.NotFound, s.rename(gpa, "gone", "x"));
    try testing.expectError(error.InvalidName, s.rename(gpa, "punchy", "-x"));
}

fn snapshotAll(a: std.mem.Allocator) !void {
    var s = try Sidecar.init(a);
    defer s.deinit(a);
    try sample(a, &s);
    const v = s.active();
    _ = try v.pin(a, 2, t0);
    _ = try v.pin(a, 4, t0);
    try v.seek(a, 1, t0);
    try v.apply(a, .{ .set = "exposure.ev=3" }, t0, null);
    try v.nameSnapshot(a, 0, "first look");
    try s.adopt(a, "branch", try v.branch(a, 1));
    try s.rename(a, "branch", "other");
    var copy = try s.active().clone(a);
    copy.deinit(a);
    const text = try written(a, &s);
    defer a.free(text);
    var back = try Sidecar.parse(a, text, null);
    back.deinit(a);
}

test "allocation failures with snapshots" {
    try testing.checkAllAllocationFailures(gpa, snapshotAll, .{});
}

test "a snapshot of an empty history is written and read back" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    _ = try s.active().pin(gpa, 0, t0);
    const text = try written(gpa, &s);
    defer gpa.free(text);
    try testing.expect(std.mem.indexOf(u8, text, "            .history = .{},\n            .snapshots = .{\n") != null);
    var back = try Sidecar.parse(gpa, text, null);
    defer back.deinit(gpa);
    try testing.expectEqual(1, back.active().snapshots.items.len);
    try testing.expectEqual(@as(?usize, 0), back.active().snapshots.items[0].step);
}

test "a snapshot's name: given, written, read back, taken away; what is refused" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const v = s.active();
    try v.apply(gpa, .{ .set = "exposure.ev=1" }, t0, null);
    _ = try v.pin(gpa, 1, t0);
    try v.nameSnapshot(gpa, 0, "Before the sky (v2)");
    try testing.expectError(error.InvalidName, v.nameSnapshot(gpa, 0, "a \"quote\""));
    try testing.expectError(error.InvalidName, v.nameSnapshot(gpa, 0, " padded"));
    try testing.expectError(error.InvalidName, v.nameSnapshot(gpa, 0, "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"));
    try testing.expectError(error.InvalidName, v.nameSnapshot(gpa, 0, "caff\xc3"));
    try testing.expectError(error.InvalidName, v.nameSnapshot(gpa, 0, "caff\u{200b}è"));
    // Accented, written and read back as UTF-8.
    try v.nameSnapshot(gpa, 0, "Caffè all'alba");
    {
        const accented = try written(gpa, &s);
        defer gpa.free(accented);
        try testing.expect(std.mem.indexOf(u8, accented, ".name = \"Caffè all'alba\"") != null);
        var read = try Sidecar.parse(gpa, accented, null);
        defer read.deinit(gpa);
        try testing.expectEqualStrings("Caffè all'alba", read.active().snapshots.items[0].name);
    }
    try v.nameSnapshot(gpa, 0, "Before the sky (v2)");
    const text = try written(gpa, &s);
    defer gpa.free(text);
    try testing.expect(std.mem.indexOf(u8, text, ".{ .at = \"2026-11-24T10:12:00Z\", .name = \"Before the sky (v2)\", .step = 1, .edit = ") != null);
    var back = try Sidecar.parse(gpa, text, null);
    defer back.deinit(gpa);
    try testing.expectEqualStrings("Before the sky (v2)", back.active().snapshots.items[0].name);
    var copy = try back.active().clone(gpa);
    defer copy.deinit(gpa);
    try testing.expectEqualStrings("Before the sky (v2)", copy.snapshots.items[0].name);
    try v.nameSnapshot(gpa, 0, "");
    try testing.expectEqualStrings("", v.snapshots.items[0].name);

    var d: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.InvalidEdit, Sidecar.parse(gpa, ".{ .schema = 6, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .snapshots = .{ .{ .at = \"2026-01-30T00:00:00Z\", .name = \"\", .edit = .{} } } } } }", &d));
    try testing.expectEqualStrings("snapshot name not of 1 to 32 printable characters", d.reason);
    try core.testing.expectAllocationFailureSafe(parseAndUse, ".{ .schema = 6, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .snapshots = .{ .{ .at = \"2026-01-30T00:00:00Z\", .name = \"x\", .step = 0, .edit = .{} } } } } }");
}

test "a paste: the edit becomes the one pasted, one step; written, read back, undone" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const v = s.active();
    try v.apply(gpa, .{ .set = "exposure:face.ev=0.3" }, 100, null);
    var other: modules.Edit = .{};
    defer other.deinit(gpa);
    try other.setMask(gpa, "top", sky, .{}, null);
    try other.set(gpa, "exposure.ev", "1.5", null);
    try other.set(gpa, "exposure:sky.ev", "-1", null);
    try other.setInstanceMask(gpa, "exposure:sky", &.{.{ .op = .add, .source = .{ .named = "top" } }}, .{}, 1, null);
    try v.apply(gpa, .{ .paste = .{ .from = "_7230017.ORF", .edit = other } }, 200, null);
    try testing.expect(try Variant.same(gpa, &v.edit, &other));
    try testing.expect(v.edit.find(.exposure, "face") == null);

    const bytes = try s.serialize(gpa);
    defer gpa.free(bytes);
    try testing.expect(std.mem.indexOf(u8, bytes, ".schema = 17,") != null);
    try testing.expect(std.mem.indexOf(u8, bytes, ".paste = .{ .from = \"_7230017.ORF\", .edit = .{") != null);
    var back = try Sidecar.parse(gpa, bytes, null);
    defer back.deinit(gpa);
    const again = try back.serialize(gpa);
    defer gpa.free(again);
    try testing.expectEqualStrings(bytes, again);
    try testing.expect(try back.active().recorded(gpa));
    try testing.expectEqualStrings("_7230017.ORF", back.active().history.items[1].op.paste.from);

    // One step: one undo brings the edit back.
    try back.active().undo(gpa, 1, 300);
    try testing.expectEqual(0.3, back.active().edit.find(.exposure, "face").?.params.exposure.ev);
    try testing.expect(back.active().edit.find(.exposure, "sky") == null);
    try back.active().redo(gpa, 1);
    try testing.expect(try Variant.same(gpa, &back.active().edit, &other));

    // What is refused: a name the history cannot keep, written or applied.
    const head = ".{ .schema = 7, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .paste = .{ ";
    const tail = " } } } } } }";
    var why: Diagnostic = .{ .reason = "" };
    inline for (.{ ".from = \"\", .edit = .{}", ".from = \" a\", .edit = .{}", ".from = \"" ++ rep(65, 'a') ++ "\", .edit = .{}" }) |mid| {
        try testing.expectError(error.InvalidEdit, Sidecar.parse(gpa, head ++ mid ++ tail, &why));
        try testing.expectEqualStrings("pasted from a name not of 1 to 64 printable characters", why.reason);
    }
    try testing.expectError(error.Schema, Sidecar.parse(gpa, head ++ ".from = \"a\"" ++ tail, &why));
    try testing.expectError(error.InvalidValue, v.apply(gpa, .{ .paste = .{ .from = "", .edit = other } }, 400, &why));
    try testing.expect(try Variant.same(gpa, &v.edit, &other));
}

test "pastes fold like replaces" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const v = s.active();
    var p: modules.Edit = .{};
    defer p.deinit(gpa);
    try p.set(gpa, "exposure:look.ev", "0.5", null);
    for (0..Variant.max_replaces + 5) |i| {
        try v.apply(gpa, .{ .set = "exposure.ev=1" }, @intCast(1000 + 2 * i), null);
        try v.apply(gpa, .{ .paste = .{ .from = "a.orf", .edit = p } }, @intCast(1001 + 2 * i), null);
    }
    var held: usize = 0;
    for (v.history.items) |e| held += @intFromBool(e.op == .paste);
    try testing.expect(held <= Variant.max_replaces);
    try testing.expect(try v.recorded(gpa));
}

test "the name a paste keeps of the photo" {
    var buf: [Variant.max_from]u8 = undefined;
    try testing.expectEqualStrings("_7230017.ORF", Variant.fromLabel(&buf, "/photos/piramide vincent/_7230017.ORF"));
    try testing.expectEqualStrings("a.nef", Variant.fromLabel(&buf, "C:\\photos\\a.nef"));
    try testing.expectEqualStrings("citt_ _a__.cr3", Variant.fromLabel(&buf, "citt\xc3\xa0 \"a\"\x01.cr3"));
    try testing.expectEqualStrings("photo", Variant.fromLabel(&buf, "dir/"));
    try testing.expectEqualStrings("x", Variant.fromLabel(&buf, "  x  "));
    const long = Variant.fromLabel(&buf, rep(70, 'a') ++ ".orf");
    try testing.expectEqual(Variant.max_from, long.len);
    try testing.expectEqualStrings(rep(59, 'a') ++ "~.orf", long);
    try testing.expectEqualStrings(rep(63, 'b') ++ "~", Variant.fromLabel(&buf, rep(80, 'b') ++ ".averylongextension"));
    for ([_][]const u8{ "/photos/_7230017.ORF", "citt\xc3\xa0.cr3", "", "\xff\xfe", rep(300, 'a'), " . " }) |path|
        try testing.expect(Variant.validFrom(Variant.fromLabel(&buf, path)));
}

fn rep(comptime n: usize, comptime c: u8) *const [n]u8 {
    const a: [n]u8 = @splat(c);
    return &a;
}

test "an AgX of schema 7 reads with the fields it lacks at their defaults, and is written whole" {
    var s = try Sidecar.parse(gpa, ".{ .schema = 7, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{ .instances = .{ .{ .module = .agx, .params = .{ .contrast = 20, .saturation = -10, .pivot = 0.5 } } } } } } }", null);
    defer s.deinit(gpa);
    const p = s.active().edit.find(.agx, "").?.params.agx;
    try testing.expectEqual(@as(f32, 20), p.contrast);
    try testing.expectEqual(@as(f32, -10), p.saturation);
    try testing.expectEqual(@as(f32, 0.5), p.pivot);
    try testing.expectEqual(@as(f32, 6.5), p.white);
    try testing.expectEqual(@as(f32, 100), p.target_white);
    const bytes = try s.serialize(gpa);
    defer gpa.free(bytes);
    try testing.expect(std.mem.indexOf(u8, bytes, ".schema = 17,") != null);
    try testing.expect(std.mem.indexOf(u8, bytes, ".params = .{ .white = 6.5, .black = -10, .range_scaling = 0, .contrast = 20,") != null);
}

test "an older sidecar's picture's own white balance and exposure switched off read as on" {
    // Before 0.11.1 they had a switch: an edit and a history that used it still read, on.
    var s = try Sidecar.parse(gpa,
        \\.{ .schema = 8, .current = "a", .variants = .{ .{ .name = "a",
        \\    .edit = .{ .instances = .{ .{ .module = .white_balance, .enabled = false }, .{ .module = .exposure, .name = "sky", .enabled = false } } },
        \\    .history = .{
        \\        .{ .at = "2026-12-04T22:53:48Z", .set = "white_balance.enabled=false" },
        \\        .{ .at = "2026-12-04T22:53:49Z", .set = "exposure.enabled=false" },
        \\        .{ .at = "2026-12-04T22:53:50Z", .set = "exposure:sky.enabled=false" },
        \\    },
        \\} } }
    , null);
    defer s.deinit(gpa);
    const v = s.active();
    try testing.expect(v.edit.find(.white_balance, "").?.enabled);
    try testing.expect(v.edit.find(.exposure, "") == null);
    try testing.expect(!v.edit.find(.exposure, "sky").?.enabled);
    try testing.expectEqualStrings("white_balance.enabled=true", v.history.items[0].op.set);
    try testing.expectEqualStrings("exposure.enabled=true", v.history.items[1].op.set);
    try testing.expectEqualStrings("exposure:sky.enabled=false", v.history.items[2].op.set);
    // From now on they are refused.
    var why: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.AlwaysOn, v.apply(gpa, .{ .set = "exposure.enabled=false" }, t0, &why));
    try testing.expectEqualStrings("always on: it cannot be switched off", why.reason);
}

test "an older sidecar's denoise grain reads as its luminance, in the edit and the history" {
    // Before 0.11.3b denoise kept a share of the luminance noise ("grain"); now it takes out a
    // share ("luminance"): the same picture, the other way round.
    var s = try Sidecar.parse(gpa,
        \\.{ .schema = 9, .current = "a", .variants = .{ .{ .name = "a",
        \\    .edit = .{ .instances = .{ .{ .module = .denoise, .params = .{ .strength = 116, .grain = 56 } } } },
        \\    .history = .{
        \\        .{ .at = "2026-12-05T20:26:58Z", .set = "denoise.enabled=true" },
        \\        .{ .at = "2026-12-05T20:27:06Z", .set = "denoise.grain=79.3" },
        \\        .{ .at = "2026-12-05T20:27:07Z", .set = "denoise.grain=56" },
        \\        .{ .at = "2026-12-05T20:31:17Z", .set = "denoise.strength=116" },
        \\    },
        \\} } }
    , null);
    defer s.deinit(gpa);
    const v = s.active();
    const p = v.edit.find(.denoise, "").?.params.denoise;
    try testing.expectEqual(@as(f32, 44), p.luminance);
    try testing.expectEqual(@as(f32, 116), p.strength);
    try testing.expectApproxEqAbs(@as(f32, 20.7), try std.fmt.parseFloat(f32, v.history.items[1].op.set["denoise.luminance=".len..]), 1e-4);
    try testing.expect(std.mem.startsWith(u8, v.history.items[1].op.set, "denoise.luminance="));
    try testing.expectEqualStrings("denoise.luminance=44", v.history.items[2].op.set);
    try testing.expectEqualStrings("denoise.strength=116", v.history.items[3].op.set);
    try testing.expect(try v.recorded(gpa));
    // Written back in today's words.
    const bytes = try s.serialize(gpa);
    defer gpa.free(bytes);
    try testing.expect(std.mem.indexOf(u8, bytes, "grain") == null);
}

test "an older sidecar's capture sharpening keeps its radius, in the edit and the history" {
    // Before schema 10 the radius was always the one set: it stays so, and the history,
    // replayed, still gives the edit.
    var s = try Sidecar.parse(gpa,
        \\.{ .schema = 9, .current = "a", .variants = .{ .{ .name = "a",
        \\    .edit = .{ .instances = .{ .{ .module = .capture_sharpening, .params = .{ .amount = 150, .radius = 0.7, .threshold = 1 } } } },
        \\    .history = .{ .{ .at = "2026-12-05T20:26:58Z", .set = "capture_sharpening.amount=150" } },
        \\    .snapshots = .{ .{ .at = "2026-12-05T20:27:00Z", .step = 1, .edit = .{ .instances = .{ .{ .module = .capture_sharpening, .params = .{ .amount = 150, .radius = 0.7, .threshold = 1 } } } } } },
        \\} } }
    , null);
    defer s.deinit(gpa);
    const v = s.active();
    const p = v.edit.find(.capture_sharpening, "").?.params.capture_sharpening;
    try testing.expect(!p.auto_radius);
    try testing.expectEqual(@as(f32, 150), p.amount);
    try testing.expect(try v.recorded(gpa));
    // The snapshot still sits at its step.
    try testing.expectEqual(@as(?usize, 1), v.snapshots.items[0].step);
    // An older edit without it: the photo's radius, like a new one.
    var plain = try Sidecar.parse(gpa,
        \\.{ .schema = 9, .current = "a", .variants = .{ .{ .name = "a",
        \\    .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 0.5 } } } },
        \\    .history = .{ .{ .at = "2026-12-05T20:26:58Z", .set = "exposure.ev=0.5" } },
        \\} } }
    , null);
    defer plain.deinit(gpa);
    try testing.expectEqual(null, plain.active().edit.find(.capture_sharpening, ""));
    try testing.expect(try plain.active().recorded(gpa));
    // Today's: read as written.
    var now = try Sidecar.parse(gpa,
        \\.{ .schema = 10, .current = "a", .variants = .{ .{ .name = "a",
        \\    .edit = .{ .instances = .{ .{ .module = .capture_sharpening, .params = .{ .amount = 150, .radius = 0.7, .auto_radius = true } } } },
        \\} } }
    , null);
    defer now.deinit(gpa);
    try testing.expect(now.active().edit.find(.capture_sharpening, "").?.params.capture_sharpening.auto_radius);
}

test "labels and groups: written, read back; an older sidecar reads without them; what is refused" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    try s.active().apply(gpa, .{ .set = "exposure:sky.ev=-0.5" }, t0, null);
    try s.active().apply(gpa, .{ .set = "exposure:sky.label=Blue sky" }, t0 + 60, null);
    try s.active().apply(gpa, .{ .set = "exposure:*.enabled=false" }, t0 + 120, null);
    s.active().groups.insert(.exposure);
    const text = try written(gpa, &s);
    defer gpa.free(text);
    try testing.expect(std.mem.indexOf(u8, text, ".{ .module = .exposure, .name = \"sky\", .label = \"Blue sky\", .params = .{ .ev = -0.5 }, .enabled = false },") != null);
    try testing.expect(std.mem.indexOf(u8, text, ".set = \"exposure:*.enabled=false\"") != null);
    try testing.expect(std.mem.indexOf(u8, text, ".groups = .{ .exposure },") != null);
    var back = try Sidecar.parse(gpa, text, null);
    defer back.deinit(gpa);
    try testing.expectEqualStrings("Blue sky", back.active().edit.find(.exposure, "sky").?.label);
    try testing.expect(back.active().groups.contains(.exposure));
    try testing.expect(try back.active().recorded(gpa));
    const again = try written(gpa, &back);
    defer gpa.free(again);
    try testing.expectEqualStrings(text, again);
    // A variant made from it keeps its groups.
    var copy = try back.active().clone(gpa);
    defer copy.deinit(gpa);
    try testing.expect(copy.groups.contains(.exposure));
    // Schema 10: none of either.
    var old = try Sidecar.parse(gpa, ".{ .schema = 10, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{ .instances = .{ .{ .module = .exposure, .name = \"sky\" } } } } } }", null);
    defer old.deinit(gpa);
    try testing.expectEqualStrings("", old.active().edit.find(.exposure, "sky").?.label);
    try testing.expectEqual(@as(usize, 0), old.active().groups.count());
    const cases = [_]struct { text: []const u8, err: Sidecar.Error, reason: []const u8 }{
        .{ .text = ".{ .schema = 11, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .groups = .{ .agx } } } }", .err = error.InvalidEdit, .reason = "a group of a module that runs once" },
        .{ .text = ".{ .schema = 11, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .groups = .{ .watermark } } } }", .err = error.Schema, .reason = "unknown module" },
        .{ .text = ".{ .schema = 11, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{ .instances = .{ .{ .module = .exposure, .label = \"x\" } } } } } }", .err = error.InvalidEdit, .reason = "invalid label (a named instance's, 1 to 32 printable characters)" },
        .{ .text = ".{ .schema = 11, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{ .instances = .{ .{ .module = .exposure, .name = \"b\", .label = \" x\" } } } } } }", .err = error.InvalidEdit, .reason = "invalid label (a named instance's, 1 to 32 printable characters)" },
    };
    for (cases) |c| {
        var d: Diagnostic = undefined;
        try testing.expectError(c.err, Sidecar.parse(gpa, c.text, &d));
        try testing.expectEqualStrings(c.reason, d.reason);
    }
    try core.testing.expectAllocationFailureSafe(parseAndUse, text);
}

test "a preset entry written without the named mask its layer uses (0.11.30 and before) reads" {
    const text =
        \\.{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .name = "a", .mask = .{ .{ .op = .add, .named = "sky" } } } },
        \\  .masks = .{ .{ .name = "sky", .components = .{ .{ .op = .add, .range = .{ .channel = .red, .points = .{ 0, 10, 20, 30 } } } } } } },
        \\  .history = .{
        \\  .{ .at = "2026-01-30T00:00:00Z", .named_mask = .{ .name = "sky", .components = .{ .{ .op = .add, .range = .{ .channel = .red, .points = .{ 0, 10, 20, 30 } } } } } },
        \\  .{ .at = "2026-01-30T00:00:00Z", .mask = .{ .instance = "exposure:a", .components = .{ .{ .op = .add, .named = "sky" } } } },
        \\  .{ .at = "2026-01-30T00:00:00Z", .preset = .{ .name = "low", .edit = .{
        \\    .instances = .{ .{ .module = .exposure, .name = "a", .mask = .{ .{ .op = .add, .named = "sky" } } } }, .masks = .{} } } } } }
    ;
    var d: Diagnostic = .{ .reason = "none" };
    var s = Sidecar.parse(gpa, text, &d) catch |err| {
        std.log.err("{s}", .{d.reason});
        return err;
    };
    defer s.deinit(gpa);
    try testing.expectEqual(0, s.active().history.items[2].op.preset.edit.masks.items.len);
}

const mask_ops_text = ".{ .schema = 13, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .history = .{ " ++
    ".{ .at = \"2026-01-30T00:00:00Z\", .named_mask = .{ .name = \"sky\", .components = .{} } }, " ++
    ".{ .at = \"2026-01-30T00:00:01Z\", .mask = .{ .instance = \"exposure:a\", .opacity = 1, .components = .{ .{ .op = .add, .named = \"sky\" } } } }, " ++
    ".{ .at = \"2026-01-30T00:00:02Z\", .rename_mask = .{ .name = \"sky\", .to = \"cielo\" } }, " ++
    ".{ .at = \"2026-01-30T00:00:03Z\", .detach_mask = .{ .instance = \"exposure:a\", .name = \"cielo\" } }, " ++
    ".{ .at = \"2026-01-30T00:00:04Z\", .delete_mask = \"cielo_2\" } } } } }";

test "named masks renamed, detached, deleted: written, read back, replayed, undone" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const v = s.active();
    try sample(gpa, &s);
    try v.apply(gpa, .{ .mask = .{ .instance = "exposure:b", .components = &.{.{ .op = .add, .source = .{ .named = "sky" } }} } }, t0 + 200, null);
    try v.apply(gpa, .{ .rename_mask = .{ .name = "sky", .to = "cielo" } }, t0 + 240, null);
    try v.apply(gpa, .{ .detach_mask = .{ .instance = "exposure:b", .name = "cielo" } }, t0 + 300, null);
    try v.apply(gpa, .{ .delete_mask = "cielo" }, t0 + 360, null);
    try testing.expectEqual(null, v.edit.findMask("cielo"));
    try testing.expectEqualStrings("cielo_2", v.edit.find(.exposure, "b").?.mask[0].source.named);
    try testing.expectEqualStrings("cielo_3", v.edit.find(.exposure, "sky").?.mask[0].source.named);

    const bytes = try s.serialize(gpa);
    defer gpa.free(bytes);
    try testing.expect(std.mem.indexOf(u8, bytes, ".rename_mask = .{ .name = \"sky\", .to = \"cielo\" }") != null);
    try testing.expect(std.mem.indexOf(u8, bytes, ".detach_mask = .{ .instance = \"exposure:b\", .name = \"cielo\" }") != null);
    try testing.expect(std.mem.indexOf(u8, bytes, ".delete_mask = \"cielo\"") != null);
    var back = try Sidecar.parse(gpa, bytes, null);
    defer back.deinit(gpa);
    const again = try back.serialize(gpa);
    defer gpa.free(again);
    try testing.expectEqualStrings(bytes, again);
    try testing.expect(try back.active().recorded(gpa));
    // Undone one by one: the mask comes back, then it is shared again, then its old name.
    try back.active().undo(gpa, 1, t0 + 400);
    try testing.expect(back.active().edit.findMask("cielo") != null);
    try back.active().undo(gpa, 1, t0 + 400);
    try testing.expectEqualStrings("cielo", back.active().edit.find(.exposure, "b").?.mask[0].source.named);
    try back.active().undo(gpa, 1, t0 + 400);
    try testing.expectEqualStrings("sky", back.active().edit.find(.exposure, "b").?.mask[0].source.named);

    // What does not replay is refused.
    var why: Diagnostic = .{ .reason = "" };
    var ok = try Sidecar.parse(gpa, mask_ops_text, &why);
    ok.deinit(gpa);
    const head = ".{ .schema = 13, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", ";
    const tail = " } } } } }";
    inline for (.{ ".delete_mask = \"sky\"", ".rename_mask = .{ .name = \"sky\", .to = \"sea\" }", ".detach_mask = .{ .instance = \"exposure:a\", .name = \"sky\" }" }) |mid| {
        try testing.expectError(error.InvalidEdit, Sidecar.parse(gpa, head ++ mid ++ tail, &why));
    }
    try testing.expectError(error.Schema, Sidecar.parse(gpa, head ++ ".rename_mask = .{ .name = \"sky\" }" ++ tail, &why));
    try testing.expectError(error.Schema, Sidecar.parse(gpa, head ++ ".detach_mask = .{ .instance = \"exposure:a\" }" ++ tail, &why));
}

test "retouching's spots: added, moved, taken away; written, read back, undone" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const v = s.active();
    const dust: pipe.retouch.Spot = .{ .shape = .{ .circle = .{ .centre = .{ 0.25, 0.5 }, .radius = 0.004 } }, .source = .{ 0.01, -0.005 } };
    const trail_nodes = [_]pipe.mask.Node{ .{ .at = .{ 0.5, 0.1 } }, .{ .at = .{ 0.55, 0.1 }, .in = .{ -0.01, 0 }, .out = .{ 0.01, 0 } }, .{ .at = .{ 0.6, 0.4 } } };
    const trail: pipe.retouch.Spot = .{ .shape = .{ .path = &trail_nodes }, .source = .{ -0.05, 0 }, .mode = .clone, .opacity = 0.8, .feather = 0.003 };
    try v.apply(gpa, .{ .spot = .{ .index = 0, .spot = dust } }, t0, null);
    try v.apply(gpa, .{ .spot = .{ .index = 1, .spot = trail } }, t0 + 1, null);
    var moved = dust;
    moved.source = .{ -0.02, 0 };
    try v.apply(gpa, .{ .spot = .{ .index = 0, .spot = moved } }, t0 + 2, null);
    try testing.expectEqual(2, v.edit.find(.retouch, "").?.spots.len);
    try testing.expectEqual(@as(f32, -0.02), v.edit.find(.retouch, "").?.spots[0].source[0]);
    // Past the end, or taking away one that is not there: refused, nothing changes.
    try testing.expectError(error.NoSuchInstance, v.apply(gpa, .{ .spot = .{ .index = 3, .spot = dust } }, t0 + 3, null));
    try testing.expectError(error.NoSuchInstance, v.apply(gpa, .{ .spot = .{ .index = 2, .spot = null } }, t0 + 3, null));
    var bad = dust;
    bad.shape.circle.radius = 0.5;
    try testing.expectError(error.OutOfRange, v.apply(gpa, .{ .spot = .{ .index = 2, .spot = bad } }, t0 + 3, null));
    try v.apply(gpa, .{ .spot = .{ .index = 0, .spot = null } }, t0 + 4, null);
    try testing.expectEqual(pipe.retouch.Mode.clone, v.edit.find(.retouch, "").?.spots[0].mode);

    const bytes = try s.serialize(gpa);
    defer gpa.free(bytes);
    try testing.expect(std.mem.indexOf(u8, bytes, ".spot = .{ .index = 0 }") != null);
    try testing.expect(std.mem.indexOf(u8, bytes, ".spots = .{") != null);
    var back = try Sidecar.parse(gpa, bytes, null);
    defer back.deinit(gpa);
    const again = try back.serialize(gpa);
    defer gpa.free(again);
    try testing.expectEqualStrings(bytes, again);
    try testing.expect(try back.active().recorded(gpa));
    try testing.expect(pipe.retouch.eql(v.edit.find(.retouch, "").?.spots, back.active().edit.find(.retouch, "").?.spots));
    try back.active().undo(gpa, 1, t0 + 10);
    try testing.expectEqual(2, back.active().edit.find(.retouch, "").?.spots.len);
    // Reset: the spots go.
    try back.active().apply(gpa, .{ .reset = "retouch" }, t0 + 11, null);
    try testing.expectEqual(0, back.active().edit.find(.retouch, "").?.spots.len);

    // Spots only on retouching; a spot of a shape it lacks, or of two, is refused.
    var why: Diagnostic = .{ .reason = "" };
    const head = ".{ .schema = 14, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{ .instances = .{ .{ .module = .";
    const tail = " } } } } }";
    const circle = ".{ .circle = .{ .centre = .{ 0.5, 0.5 }, .radius = 0.01 }, .source = .{ 0.1, 0 } }";
    var fine = try Sidecar.parse(gpa, head ++ "retouch, .spots = .{ " ++ circle ++ " } }" ++ tail, &why);
    fine.deinit(gpa);
    try testing.expectError(error.InvalidEdit, Sidecar.parse(gpa, head ++ "exposure, .spots = .{ " ++ circle ++ " } }" ++ tail, &why));
    try testing.expectError(error.Schema, Sidecar.parse(gpa, head ++ "retouch, .spots = .{ .{ .source = .{ 0.1, 0 } } } }" ++ tail, &why));
    try testing.expectError(error.Schema, Sidecar.parse(gpa, head ++ "retouch, .spots = .{ .{ .circle = .{ .centre = .{ 0.5, 0.5 }, .radius = 0.01 }, .path = .{}, .source = .{ 0.1, 0 } } } }" ++ tail, &why));
    try testing.expectError(error.InvalidEdit, Sidecar.parse(gpa, head ++ "retouch, .spots = .{ .{ .circle = .{ .centre = .{ 0.5, 0.5 }, .radius = 0.01 }, .source = .{ 3, 0 } } } }" ++ tail, &why));
}

test "the Bayerz that wrote it: read from schema 15, refused before it, checked" {
    const body = ".current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{} } } }";
    var s = try Sidecar.parse(gpa, ".{ .schema = 15, .written_by = \"Bayerz 9.9.9\", " ++ body, null);
    defer s.deinit(gpa);
    try testing.expectEqualStrings("Bayerz 9.9.9", s.written_by.?);
    var old = try Sidecar.parse(gpa, ".{ .schema = 14, " ++ body, null);
    defer old.deinit(gpa);
    try testing.expectEqual(null, old.written_by);
    const bad = [_]struct { text: []const u8, err: anyerror }{
        .{ .text = ".{ .schema = 14, .written_by = \"Bayerz 0.11.36\", " ++ body, .err = error.Schema },
        .{ .text = ".{ .schema = 15, .written_by = \"\", " ++ body, .err = error.InvalidEdit },
        .{ .text = ".{ .schema = 15, .written_by = \"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\", " ++ body, .err = error.InvalidEdit },
        .{ .text = ".{ .schema = 15, .written_by = 3, " ++ body, .err = error.Schema },
    };
    for (bad) |b| try testing.expectError(b.err, Sidecar.parse(gpa, b.text, null));
}
