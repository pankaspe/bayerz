const std = @import("std");
const core = @import("bz_core");
const pipe = @import("bz_pipe");
const Sidecar = @import("../Sidecar.zig");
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
    try s.apply(a, .{ .set = "exposure.ev=0.7" }, t0, null);
    try s.apply(a, .{ .named_mask = .{ .name = "sky", .components = sky } }, t0 + 60, null);
    try s.apply(a, .{ .set = "exposure:sky.ev=-0.5" }, t0 + 120, null);
    try s.apply(a, .{ .mask = .{ .instance = "exposure:sky", .components = sky_minus_sun, .opacity = 0.8 } }, t0 + 180, null);
}

const sample_text =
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
    var w: std.Io.Writer.Allocating = .init(a);
    defer w.deinit();
    s.write(&w.writer) catch return error.OutOfMemory;
    return w.toOwnedSlice();
}

test "canonical form, and it reads back to the same bytes" {
    var s: Sidecar = .{};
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
    try testing.expect(try back.recorded(gpa));
    try testing.expectEqual(s.edit.hash(), back.edit.hash());
    try testing.expectEqual(@as(i64, t0 + 180), back.history.items[3].at);

    // An empty sidecar.
    var empty: Sidecar = .{};
    const e = try written(gpa, &empty);
    defer gpa.free(e);
    try testing.expectEqualStrings(
        \\.{
        \\    .schema = 1,
        \\    .edit = .{
        \\        .instances = .{},
        \\        .masks = .{},
        \\    },
        \\    .history = .{},
        \\}
        \\
    , e);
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
    try testing.expectEqual(2, s.edit.instances.items.len);
    try testing.expectEqual(@as(f32, 5), s.edit.instances.items[0].params.exposure.ev);
    try testing.expectEqual(0, s.history.items.len);
    // Its history does not give the edit: it was made elsewhere.
    try testing.expect(!try s.recorded(gpa));
    // A `+` does not start a number in ZON.
    try testing.expectError(error.Syntax, Sidecar.parse(gpa, ".{ .schema = +1, .edit = .{} }", null));
}

test "what is refused, and why" {
    const cases = [_]struct { text: []const u8, err: Sidecar.Error, reason: []const u8 }{
        .{ .text = ".{ .edit = .{} }", .err = error.Schema, .reason = "missing field .schema" },
        .{ .text = ".{ .schema = 1 }", .err = error.Schema, .reason = "missing field .edit" },
        .{ .text = ".{ .schema = 0, .edit = .{} }", .err = error.Schema, .reason = "schema version 0" },
        .{ .text = ".{ .schema = 1.5, .edit = .{} }", .err = error.Schema, .reason = "expected a whole number" },
        .{ .text = ".{ .schema = 2, .edit = .{} }", .err = error.NewerSchema, .reason = "written by a newer Bayerz" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .colour = 1 }", .err = error.Schema, .reason = "unknown field" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .edit = .{} }", .err = error.Schema, .reason = "field given twice" },
        .{ .text = ".{ .schema = 1, .edit = .{ 1 } }", .err = error.Schema, .reason = "expected .{ .field = value, ... }" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = 1 } }", .err = error.Schema, .reason = "expected a list" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .vignette } } } }", .err = error.Schema, .reason = "unknown module" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .params = .{} } } } }", .err = error.Schema, .reason = "missing field .module" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .evv = 1 } } } } }", .err = error.Schema, .reason = "unknown parameter" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = true } } } } }", .err = error.Schema, .reason = "expected a number" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 11 } } } } }", .err = error.InvalidEdit, .reason = "out of range" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 1e99 } } } } }", .err = error.InvalidEdit, .reason = "not a number" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 1, .ev = 2 } } } } }", .err = error.Schema, .reason = "field given twice" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .agx }, .{ .module = .exposure } } } }", .err = error.InvalidEdit, .reason = "instances out of pipeline order" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure }, .{ .module = .exposure } } } }", .err = error.InvalidEdit, .reason = "two instances of one name" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .agx, .name = \"x\" } } } }", .err = error.InvalidEdit, .reason = "invalid instance name" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .name = \"Sky\" } } } }", .err = error.InvalidEdit, .reason = "invalid instance name" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .agx, .opacity = 0.5 } } } }", .err = error.InvalidEdit, .reason = "module takes no mask" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .opacity = 2 } } } }", .err = error.InvalidEdit, .reason = "opacity out of 0 to 1" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .mask = .{ .{ .op = .add, .named = \"sky\" } } } } } }", .err = error.InvalidEdit, .reason = "no named mask of that name" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .mask = .{ .{ .op = .add } } } } } }", .err = error.Schema, .reason = "a component needs one of .range, .gradient, .ellipse, .named" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .mask = .{ .{ .op = .add, .named = \"a\", .gradient = .{} } } } } } }", .err = error.Schema, .reason = "a component needs one of .range, .gradient, .ellipse, .named" },
        .{ .text = ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .mask = .{ .{ .op = .xor, .named = \"a\" } } } } } }", .err = error.Schema, .reason = "op is .add, .intersect or .subtract" },
        .{ .text = ".{ .schema = 1, .edit = .{ .masks = .{ .{ .name = \"a\", .components = .{ .{ .op = .add, .range = .{ .channel = .red, .points = .{ 50, 40, 60, 70 } } } } } } } }", .err = error.InvalidEdit, .reason = "malformed mask" },
        .{ .text = ".{ .schema = 1, .edit = .{ .masks = .{ .{ .name = \"a\", .components = .{ .{ .op = .add, .range = .{ .channel = .red, .points = .{ 50, 60, 70 } } } } } } } }", .err = error.Schema, .reason = "wrong count of numbers" },
        .{ .text = ".{ .schema = 1, .edit = .{ .masks = .{ .{ .name = \"a\", .components = .{ .{ .op = .add, .named = \"b\" } } } } } }", .err = error.InvalidEdit, .reason = "malformed mask" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-02-30T00:00:00Z\", .set = \"exposure.ev=1\" } } }", .err = error.Schema, .reason = "time not YYYY-MM-DDTHH:MM:SSZ from 1970" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\" } } }", .err = error.Schema, .reason = "an entry needs .at and one of .set, .mask, .named_mask, .replace" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure.ev=1\", .replace = .{} } } }", .err = error.Schema, .reason = "an entry needs .at and one of .set, .mask, .named_mask, .replace" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure.ev=99\" } } }", .err = error.InvalidEdit, .reason = "out of range" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure.ev\" } } }", .err = error.InvalidEdit, .reason = "a change that is not KEY=VALUE" },
        .{ .text = ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .mask = .{ .instance = \"exposure\", .components = .{ .{ .op = .add, .named = \"sky\" } } } } } }", .err = error.InvalidEdit, .reason = "no named mask of that name" },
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

test "a change made elsewhere enters the history as a replace" {
    var s: Sidecar = .{};
    defer s.deinit(gpa);
    try sample(gpa, &s);
    const text = try written(gpa, &s);
    defer gpa.free(text);
    // The edit is changed by hand; the history is left alone.
    const edited = try std.mem.replaceOwned(u8, gpa, text, ".params = .{ .ev = 0.7 } }", ".params = .{ .ev = 1 } }");
    defer gpa.free(edited);
    var h = try Sidecar.parse(gpa, edited, null);
    defer h.deinit(gpa);
    try testing.expect(!try h.recorded(gpa));
    try testing.expectEqual(@as(f32, 1), h.edit.find(.exposure, "").?.params.exposure.ev);

    try h.apply(gpa, .{ .set = "exposure:sky.ev=-1" }, t0 + 600, null);
    try testing.expect(try h.recorded(gpa));
    try testing.expectEqual(6, h.history.items.len);
    try testing.expect(h.history.items[4].op == .replace);
    try testing.expectEqual(@as(f32, 1), h.history.items[4].op.replace.find(.exposure, "").?.params.exposure.ev);
    try testing.expectEqual(@as(f32, -1), h.edit.find(.exposure, "sky").?.params.exposure.ev);
    // The hand edit is kept, and so is what came before it.
    try testing.expectEqual(@as(f32, 1), h.edit.find(.exposure, "").?.params.exposure.ev);
    var before = try h.replay(gpa, 4);
    defer before.deinit(gpa);
    try testing.expectEqual(@as(f32, 0.7), before.find(.exposure, "").?.params.exposure.ev);

    // And it all reads back.
    const t = try written(gpa, &h);
    defer gpa.free(t);
    var back = try Sidecar.parse(gpa, t, null);
    defer back.deinit(gpa);
    try testing.expect(try back.recorded(gpa));
}

test "replay walks the history; a failed apply changes nothing" {
    var s: Sidecar = .{};
    defer s.deinit(gpa);
    try sample(gpa, &s);
    var none = try s.replay(gpa, 0);
    defer none.deinit(gpa);
    try testing.expectEqual(0, none.instances.items.len);
    var two = try s.replay(gpa, 2);
    defer two.deinit(gpa);
    try testing.expectEqual(1, two.instances.items.len);
    try testing.expectEqual(1, two.masks.items.len);

    const before = try written(gpa, &s);
    defer gpa.free(before);
    var d: Diagnostic = undefined;
    try testing.expectError(error.OutOfRange, s.apply(gpa, .{ .set = "exposure.ev=12" }, t0, &d));
    try testing.expectError(error.UnknownModule, s.apply(gpa, .{ .set = "vignette.amount=1" }, t0, &d));
    try testing.expectError(error.InvalidMask, s.apply(gpa, .{ .mask = .{ .instance = "agx", .components = &.{} } }, t0, &d));
    try testing.expectError(error.InvalidMask, s.apply(gpa, .{ .named_mask = .{ .name = "loop", .components = &.{.{ .op = .add, .source = .{ .named = "sky" } }} } }, t0, &d));
    const after = try written(gpa, &s);
    defer gpa.free(after);
    try testing.expectEqualStrings(before, after);
}

test "old entries fold into the base past the limits" {
    var s: Sidecar = .{};
    defer s.deinit(gpa);
    var buf: [32]u8 = undefined;
    for (0..Sidecar.max_history + 5) |i| {
        const op = try std.fmt.bufPrint(&buf, "exposure.ev={d}", .{@as(f32, @floatFromInt(i % 20)) / 4});
        try s.apply(gpa, .{ .set = op }, t0 + @as(i64, @intCast(i)), null);
    }
    try testing.expectEqual(Sidecar.max_history, s.history.items.len);
    try testing.expectEqual(@as(f32, 1), s.base.find(.exposure, "").?.params.exposure.ev); // the 5th: 4 / 4
    try testing.expectEqual(@as(i64, t0 + 5), s.history.items[0].at);
    try testing.expect(try s.recorded(gpa));
    const text = try written(gpa, &s);
    defer gpa.free(text);
    try testing.expect(std.mem.indexOf(u8, text, "    .base = .{\n") != null);
    var back = try Sidecar.parse(gpa, text, null);
    defer back.deinit(gpa);
    try testing.expect(try back.recorded(gpa));

    // Hand edits, each followed by a change: at most `max_replaces` replaces are kept.
    var r: Sidecar = .{};
    defer r.deinit(gpa);
    for (0..Sidecar.max_replaces + 3) |i| {
        const hand = try std.fmt.bufPrint(&buf, "{d}", .{@as(f32, @floatFromInt(i)) / 8});
        try r.edit.set(gpa, "exposure.ev", hand, null);
        try r.apply(gpa, .{ .set = "exposure:sky.ev=1" }, t0, null);
    }
    var replaces: usize = 0;
    for (r.history.items) |e| replaces += @intFromBool(e.op == .replace);
    try testing.expectEqual(Sidecar.max_replaces, replaces);
    try testing.expect(r.history.items[0].op == .set and r.history.items[1].op == .replace);
    try testing.expect(try r.recorded(gpa));
    const rt = try written(gpa, &r);
    defer gpa.free(rt);
    var rb = try Sidecar.parse(gpa, rt, null);
    rb.deinit(gpa);
}

test "times" {
    try testing.expectEqual(@as(?i64, 0), Sidecar.parseTime("1970-01-01T00:00:00Z"));
    try testing.expectEqual(@as(?i64, t0), Sidecar.parseTime("2026-11-24T10:12:00Z"));
    try testing.expectEqual(@as(?i64, 951825600), Sidecar.parseTime("2000-02-29T12:00:00Z"));
    try testing.expectEqual(@as(?i64, Sidecar.max_time), Sidecar.parseTime("9999-12-31T23:59:59Z"));
    for ([_][]const u8{ "1969-12-31T23:59:59Z", "2001-02-29T00:00:00Z", "1900-02-29T00:00:00Z", "2026-13-01T00:00:00Z", "2026-00-01T00:00:00Z", "2026-01-00T00:00:00Z", "2026-01-01T24:00:00Z", "2026-01-01T00:60:00Z", "2026-01-01T00:00:60Z", "2026-01-01 00:00:00Z", "2026-01-01T00:00:00", "2026-1-01T00:00:00Z", "" }) |bad| {
        try testing.expectEqual(null, Sidecar.parseTime(bad));
    }
    // Every time written reads back.
    var s: Sidecar = .{};
    defer s.deinit(gpa);
    const ats = [_]i64{ 0, 951825600, 4107542399, Sidecar.max_time, -5, Sidecar.max_time + 1 };
    for (ats) |at| try s.apply(gpa, .{ .set = "exposure.ev=1" }, at, null);
    const text = try written(gpa, &s);
    defer gpa.free(text);
    try testing.expect(std.mem.indexOf(u8, text, "\"2100-02-28T23:59:59Z\"") != null);
    var back = try Sidecar.parse(gpa, text, null);
    defer back.deinit(gpa);
    for (back.history.items, ats) |e, at| try testing.expectEqual(std.math.clamp(at, 0, Sidecar.max_time), e.at);
}

test "numbers keep their value through the file" {
    var s: Sidecar = .{};
    defer s.deinit(gpa);
    const values = [_][]const u8{ "1e-30", "-1.4e-45", "0.1", "3.3333333", "-0", "9.999999" };
    var buf: [32]u8 = undefined;
    for (values, 0..) |v, i| {
        const key = try std.fmt.bufPrint(&buf, "exposure:e{d}.ev={s}", .{ i, v });
        try s.apply(gpa, .{ .set = key }, t0, null);
    }
    const text = try written(gpa, &s);
    defer gpa.free(text);
    try testing.expect(std.mem.indexOf(u8, text, ".ev = 1e-30 }") != null);
    try testing.expect(std.mem.indexOf(u8, text, ".ev = 0 }") != null); // -0
    var back = try Sidecar.parse(gpa, text, null);
    defer back.deinit(gpa);
    for (s.edit.instances.items, back.edit.instances.items) |a, b| {
        try testing.expectEqual(@as(u32, @bitCast(a.params.exposure.ev)), @as(u32, @bitCast(b.params.exposure.ev)));
    }
}

fn parseAndUse(a: std.mem.Allocator, bytes: []const u8) !void {
    var s = try Sidecar.parse(a, bytes, null);
    defer s.deinit(a);
    const text = try written(a, &s);
    a.free(text);
    _ = try s.recorded(a);
    var e = try s.replay(a, 2);
    e.deinit(a);
}

test "allocation failures while reading" {
    try core.testing.expectAllocationFailureSafe(parseAndUse, sample_text);
    try core.testing.expectAllocationFailureSafe(parseAndUse, ".{ .schema = 1, .edit = .{}, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .replace = .{ .instances = .{ .{ .module = .exposure, .name = \"a\" } } } } } }");
    try core.testing.expectAllocationFailureSafe(parseAndUse, ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .agx }, .{ .module = .exposure } } } }");
}

fn applyAll(a: std.mem.Allocator) !void {
    var s: Sidecar = .{};
    defer s.deinit(a);
    try sample(a, &s);
    try s.edit.set(a, "exposure.ev", "2", null); // by hand: the next change adds a replace
    try s.apply(a, .{ .set = "exposure:sky.ev=1" }, t0, null);
}

test "allocation failures while changing" {
    try testing.checkAllAllocationFailures(gpa, applyAll, .{});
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
    try core.testing.fuzzParser(fuzzOne, &.{
        sample_text,
        ".{ .schema = 1, .edit = .{} }",
        ".{ .schema = 1, .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 1 } } } }, .history = .{ .{ .at = \"2026-01-30T00:00:00Z\", .set = \"exposure.ev=1\" } } }",
    });
}
