const std = @import("std");
const core = @import("bz_core");
const pipe = @import("bz_pipe");
const modules = @import("../root.zig");
const Edit = modules.Edit;
const Component = pipe.mask.Component;
const testing = std.testing;
const gpa = testing.allocator;

fn ids(e: *const Edit, buf: []u8) []const u8 {
    // One letter per instance: d, e, a.
    for (e.instances.items, 0..) |i, n| buf[n] = @tagName(i.id())[0];
    return buf[0..e.instances.items.len];
}

test "keys" {
    const k = try Edit.parseKey("exposure:sky.ev", null);
    try testing.expectEqual(modules.Id.exposure, k.module);
    try testing.expectEqualStrings("sky", k.instance);
    try testing.expectEqualStrings("ev", k.field);
    const u = try Edit.parseKey("exposure", null);
    try testing.expectEqualStrings("", u.instance);
    try testing.expectEqualStrings("", u.field);

    var d: core.Diagnostic = undefined;
    try testing.expectError(error.UnknownModule, Edit.parseKey("exposur.ev", &d));
    try testing.expectEqualStrings("unknown module", d.reason);
    try testing.expectError(error.NotRepeatable, Edit.parseKey("agx:a", null));
    for ([_][]const u8{ "exposure:.ev", "exposure:Sky.ev", "exposure:a b", "exposure.", "exposure:sky." }) |bad| {
        try testing.expectError(error.InvalidKey, Edit.parseKey(bad, null));
    }
    try testing.expectError(error.UnknownModule, Edit.parseKey("", null));
    try testing.expectError(error.UnknownModule, Edit.parseKey(".ev", null));
}

test "set adds instances in pipeline order, the user's order within a module" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    var buf: [8]u8 = undefined;
    try e.set(gpa, "exposure:face.ev", "0.5", null);
    try e.set(gpa, "exposure:sky.ev", "-1", null);
    try e.set(gpa, "exposure.ev", "0.25", null);
    try testing.expectEqualStrings("eee", ids(&e, &buf));
    // The picture's own exposure first, the others in the order they came.
    try testing.expectEqualStrings("", e.instances.items[0].name);
    try testing.expectEqualStrings("face", e.instances.items[1].name);
    try testing.expectEqualStrings("sky", e.instances.items[2].name);
    try testing.expectEqual(@as(f32, -1), e.find(.exposure, "sky").?.params.exposure.ev);
    try testing.expectEqual(@as(f32, 0.25), e.find(.exposure, "").?.params.exposure.ev);
    try testing.expectEqual(null, e.find(.exposure, "none"));
    // Setting again changes, does not add.
    try e.set(gpa, "exposure:sky.ev", "2", null);
    try testing.expectEqual(3, e.instances.items.len);
    try testing.expectEqual(@as(f32, 2), e.find(.exposure, "sky").?.params.exposure.ev);
    try e.check(null);
}

test "a module's own instance goes before its named ones, also when added after them" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "sharpen:face.amount", "30", null);
    try e.set(gpa, "sharpen:sky.amount", "40", null);
    try e.set(gpa, "sharpen.amount", "50", null);
    try testing.expectEqual(3, e.instances.items.len);
    try testing.expectEqualStrings("", e.instances.items[0].name);
    try testing.expectEqualStrings("face", e.instances.items[1].name);
    try testing.expectEqualStrings("sky", e.instances.items[2].name);
    try e.check(null);
}

test "a failed set changes nothing" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    var d: core.Diagnostic = undefined;
    try testing.expectError(error.OutOfRange, e.set(gpa, "exposure:sky.ev", "11", &d));
    try testing.expectEqualStrings("out of range", d.reason);
    try testing.expectError(error.UnknownParameter, e.set(gpa, "exposure.stops", "1", null));
    try testing.expectError(error.InvalidKey, e.set(gpa, "exposure:sky", "1", null));
    try testing.expectError(error.UnknownParameter, e.set(gpa, "agx.look", "1", null));
    try testing.expectEqual(0, e.instances.items.len);
    try e.set(gpa, "exposure.ev", "1", null);
    try testing.expectError(error.InvalidValue, e.set(gpa, "exposure.ev", "nan", null));
    try testing.expectEqual(@as(f32, 1), e.instances.items[0].params.exposure.ev);
}

test "named masks: defined once, used by instances, checked" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    const sky: []const Component = &.{
        .{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0.5, 0.6 }, .to = .{ 0.5, 0.2 } } } },
        .{ .op = .intersect, .source = .{ .range = .{ .channel = .luminance, .points = .{ 40, 55, 100, 100 } } } },
    };
    var name_buf = "sky".*; // the edit keeps copies, not the caller's memory
    const uses_sky: []const Component = &.{
        .{ .op = .add, .source = .{ .named = &name_buf } },
        .{ .op = .intersect, .source = .{ .range = .{ .channel = .hue, .points = .{ 180, 200, 240, 260 } } } },
    };
    try testing.expectError(error.InvalidMask, e.setInstanceMask(gpa, "exposure:sky", uses_sky, .{}, 1, null));
    try e.setMask(gpa, "sky", sky, .{}, null);
    try e.setInstanceMask(gpa, "exposure:sky", uses_sky, .{}, 0.8, null);
    name_buf[0] = 'x';
    try testing.expectEqualStrings("sky", e.find(.exposure, "sky").?.mask[0].source.named);
    try testing.expectEqual(@as(f32, 0.8), e.find(.exposure, "sky").?.opacity);
    try e.check(null);

    var d: core.Diagnostic = undefined;
    try testing.expectError(error.InvalidMask, e.setInstanceMask(gpa, "agx", sky, .{}, 1, &d));
    try testing.expectEqualStrings("module takes no mask", d.reason);
    try testing.expectError(error.InvalidMask, e.setMask(gpa, "both", uses_sky, .{}, null)); // a mask naming a mask
    try testing.expectError(error.InvalidKey, e.setMask(gpa, "Sky", sky, .{}, null));
    try testing.expectError(error.OutOfRange, e.setInstanceMask(gpa, "exposure:sky", sky, .{}, 1.5, null));
    try testing.expectError(error.InvalidKey, e.setInstanceMask(gpa, "exposure.ev", sky, .{}, 1, null));
    try testing.expectError(error.InvalidMask, e.setInstanceMask(gpa, "exposure:sky", &.{
        .{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 40, 60, 70 } } } },
    }, .{}, 1, null));

    // The picture's own white balance and exposure take none.
    try testing.expectError(error.InvalidMask, e.setInstanceMask(gpa, "exposure", sky, .{}, 1, &d));
    try testing.expectEqualStrings("the picture's own white balance or exposure takes no mask: give another instance one", d.reason);
    try testing.expectError(error.InvalidMask, e.setInstanceMask(gpa, "white_balance", &.{}, .{}, 0.5, null));
    try testing.expectEqual(null, e.find(.exposure, ""));

    // Replacing a mask keeps one of that name.
    try e.setMask(gpa, "sky", sky[0..1], .{}, null);
    try testing.expectEqual(1, e.masks.items.len);
    try testing.expectEqual(1, e.findMask("sky").?.components.len);
}

test "check refuses what the setters never make" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "exposure:a.ev", "1", null);
    try e.set(gpa, "exposure:b.ev", "1", null);
    const items = e.instances.items;

    items[1].params.exposure.ev = 20;
    try testing.expectError(error.OutOfRange, e.check(null));
    items[1].params.exposure.ev = 1;

    const name = items[1].name;
    items[1].name = "a";
    try testing.expectError(error.InvalidEdit, e.check(null));
    items[1].name = "B";
    try testing.expectError(error.InvalidEdit, e.check(null));
    items[1].name = name;

    items[1].opacity = std.math.nan(f32);
    try testing.expectError(error.OutOfRange, e.check(null));
    items[1].opacity = 1;
    try e.check(null);

    // The picture's own exposure after another, or masked.
    try e.set(gpa, "exposure.ev", "1", null);
    std.mem.swap(Edit.Instance, &e.instances.items[0], &e.instances.items[1]);
    try testing.expectError(error.InvalidEdit, e.check(null));
    std.mem.swap(Edit.Instance, &e.instances.items[0], &e.instances.items[1]);
    e.instances.items[0].opacity = 0.5;
    try testing.expectError(error.InvalidMask, e.check(null));
    e.instances.items[0].opacity = 1;
    try e.check(null);

    // Out of pipeline order: AgX before an exposure.
    try e.instances.insert(gpa, 0, .{ .name = try gpa.dupe(u8, ""), .params = modules.defaults(.agx) });
    try testing.expectError(error.InvalidEdit, e.check(null));
    const moved = e.instances.orderedRemove(0);
    e.instances.appendAssumeCapacity(moved);
    try e.check(null);
}

test "an agx with a name or a mask is refused" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.instances.append(gpa, .{ .name = try gpa.dupe(u8, ""), .params = modules.defaults(.agx), .opacity = 0.5 });
    try testing.expectError(error.InvalidMask, e.check(null));
    e.instances.items[0].opacity = 1;
    try e.check(null);
}

test "the hash: same picture, same hash" {
    var a: Edit = .{};
    defer a.deinit(gpa);
    var b: Edit = .{};
    defer b.deinit(gpa);
    try testing.expectEqual(a.hash(), b.hash());

    try a.set(gpa, "exposure.ev", "1", null);
    try testing.expect(a.hash() != b.hash());
    try b.set(gpa, "exposure.ev", "1.0", null);
    try testing.expectEqual(a.hash(), b.hash());

    // Masks nobody uses, in any order, change nothing; a used one does, and so does its content.
    const g: []const Component = &.{.{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0, 1 }, .to = .{ 0, 0 } } } }};
    const r: []const Component = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .red, .points = .{ 0, 10, 20, 30 } } } }};
    try a.setMask(gpa, "g", g, .{}, null);
    try a.setMask(gpa, "r", r, .{}, null);
    try b.setMask(gpa, "r", r, .{}, null);
    try b.setMask(gpa, "g", g, .{}, null);
    try testing.expectEqual(a.hash(), b.hash());
    try a.setInstanceMask(gpa, "exposure:sky", &.{.{ .op = .add, .source = .{ .named = "g" } }}, .{}, 1, null);
    try testing.expect(a.hash() != b.hash());
    try b.setInstanceMask(gpa, "exposure:sky", &.{.{ .op = .add, .source = .{ .named = "g" } }}, .{}, 1, null);
    try testing.expectEqual(a.hash(), b.hash());
    try b.setMask(gpa, "g", &.{.{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0, 1 }, .to = .{ 0, 0.5 } } } }}, .{}, null);
    try testing.expect(a.hash() != b.hash());
    try b.setMask(gpa, "g", g, .{}, null);
    try testing.expectEqual(a.hash(), b.hash());

    // The order of a module's instances is part of the picture.
    var c: Edit = .{};
    defer c.deinit(gpa);
    var d: Edit = .{};
    defer d.deinit(gpa);
    try c.set(gpa, "exposure:x.ev", "1", null);
    try c.set(gpa, "exposure:y.ev", "2", null);
    try d.set(gpa, "exposure:y.ev", "2", null);
    try d.set(gpa, "exposure:x.ev", "1", null);
    try testing.expect(c.hash() != d.hash());
}

test "limits" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    var key_buf: [32]u8 = undefined;
    for (0..Edit.max_instances) |n| {
        const key = try std.fmt.bufPrint(&key_buf, "exposure:i{d}.ev", .{n});
        try e.set(gpa, key, "0.1", null);
    }
    try testing.expectError(error.TooMany, e.set(gpa, "exposure:last.ev", "0.1", null));
    try testing.expectEqual(Edit.max_instances, e.instances.items.len);
    for (0..Edit.max_masks) |n| {
        const name = try std.fmt.bufPrint(&key_buf, "m{d}", .{n});
        try e.setMask(gpa, name, &.{}, .{}, null);
    }
    try testing.expectError(error.TooMany, e.setMask(gpa, "last", &.{}, .{}, null));
    try e.check(null);
}

/// Lines `key=value` set on an edit, which must stay well formed whatever they say.
fn parseLines(alloc: std.mem.Allocator, bytes: []const u8) !void {
    var e: Edit = .{};
    defer e.deinit(alloc);
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    while (lines.next()) |line| {
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        e.set(alloc, line[0..eq], line[eq + 1 ..], null) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {},
        };
        if (std.mem.startsWith(u8, line, "mask ")) {
            e.setMask(alloc, line[5..eq], &.{}, .{}, null) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {},
            };
        }
    }
    e.check(null) catch @panic("an edit made by its setters is not well formed");
    _ = e.hash();
}

const corpus = [_][]const u8{
    "exposure.ev=1\nexposure:sky.ev=-0.5\nagx.x=1",
    "exposure:a.ev=1e1\nexposure:b.ev=+0\nmask sky=\nexposure:sky.ev=10.0000001",
    "demosaic.ev=1\nexposure:.ev=1\n=\n\n",
    "exposure:sky.ev=1\nexposure:sky.label=Blue sky\nexposure:*.enabled=false\nexposure.label=x\nagx:*.enabled=true",
};

test "allocation failures end cleanly" {
    for (corpus) |c| try core.testing.expectAllocationFailureSafe(parseLines, c);
}

test "fuzz edit keys and values" {
    try core.testing.fuzzParser(parseLines, &corpus);
}

test "normalize spells values one way and checks them" {
    const cases = [_]struct { key: []const u8, value: []const u8, want: []const u8 }{
        .{ .key = "exposure.ev", .value = "+0.50", .want = "exposure.ev=0.5" },
        .{ .key = "exposure:sky.ev", .value = "-0", .want = "exposure:sky.ev=0" },
        .{ .key = "exposure.ev", .value = "1e0", .want = "exposure.ev=1" },
    };
    for (cases) |c| {
        const got = try Edit.normalize(gpa, c.key, c.value, null);
        defer gpa.free(got);
        try testing.expectEqualStrings(c.want, got);
    }
    var d: core.Diagnostic = undefined;
    try testing.expectError(error.OutOfRange, Edit.normalize(gpa, "exposure.ev", "11", &d));
    try testing.expectEqualStrings("out of range", d.reason);
    try testing.expectError(error.InvalidKey, Edit.normalize(gpa, "exposure", "1", null));
    try testing.expectError(error.UnknownParameter, Edit.normalize(gpa, "exposure.stops", "1", null));
    try std.testing.checkAllAllocationFailures(gpa, struct {
        fn f(a: std.mem.Allocator) !void {
            a.free(try Edit.normalize(a, "exposure:sky.ev", "0.25", null));
        }
    }.f, .{});
}

test "remove takes an instance out, and only one the edit has" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "exposure.ev", "1", null);
    try e.set(gpa, "exposure:sky.ev", "-1", null);
    try e.setInstanceMask(gpa, "exposure:sky", &.{.{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0, 1 }, .to = .{ 0, 0 } } } }}, .{}, 0.5, null);
    try e.remove(gpa, "exposure:sky", null);
    try testing.expectEqual(1, e.instances.items.len);
    try testing.expectEqual(null, e.find(.exposure, "sky"));

    var d: core.Diagnostic = undefined;
    try testing.expectError(error.NoSuchInstance, e.remove(gpa, "exposure:sky", &d));
    try testing.expectEqualStrings("the edit has no such instance", d.reason);
    try testing.expectError(error.InvalidKey, e.remove(gpa, "exposure.ev", null));
    try testing.expectError(error.NoSuchInstance, e.remove(gpa, "agx", null));
    try e.remove(gpa, "exposure", null);
    try testing.expectEqual(0, e.instances.items.len);
}

test "keys of instances" {
    var buf: [64]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try Edit.writeKey(.{ .name = "", .params = modules.defaults(.agx) }, &w);
    try w.writeByte(' ');
    try Edit.writeKey(.{ .name = "sky", .params = modules.defaults(.exposure) }, &w);
    try testing.expectEqualStrings("agx exposure:sky", w.buffered());
}

fn setOne(a: std.mem.Allocator, bytes: []const u8) !void {
    // KEY=VALUE as the command line gives it: whatever is accepted is spelled one way, and that
    // spelling is accepted again, unchanged, by both `normalize` and `set`.
    const eq = std.mem.indexOfScalar(u8, bytes, '=') orelse return;
    const text = try Edit.normalize(a, bytes[0..eq], bytes[eq + 1 ..], null);
    defer a.free(text);
    const at = std.mem.indexOfScalar(u8, text, '=').?;
    const again = Edit.normalize(a, text[0..at], text[at + 1 ..], null) catch @panic("a normalized change is refused");
    defer a.free(again);
    if (!std.mem.eql(u8, text, again)) @panic("normalizing is not stable");
    var e: Edit = .{};
    defer e.deinit(a);
    e.set(a, text[0..at], text[at + 1 ..], null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => @panic("set refuses what normalize accepts"),
    };
    e.check(null) catch @panic("a set gives an edit that does not check");
}

test "fuzz KEY=VALUE" {
    try core.testing.fuzzParser(setOne, &.{
        "exposure.ev=0.5",
        "exposure:sky.ev=-1e1",
        "exposure:a-b_2.ev=+.25",
        "agx.look=x",
        "exposure.ev=1e-45",
    });
}

test "a named mask is removed when nothing uses it" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    const r: pipe.mask.Component = .{ .op = .add, .source = .{ .range = .{ .channel = .red, .points = .{ 0, 10, 20, 30 } } } };
    try e.setMask(gpa, "sky", &.{r}, .{}, null);
    try e.setInstanceMask(gpa, "exposure:a", &.{.{ .op = .add, .source = .{ .named = "sky" } }}, .{}, 1, null);
    try testing.expectError(error.InvalidMask, e.remove(gpa, "named-mask:sky", null));
    try testing.expectError(error.NoSuchInstance, e.remove(gpa, "named-mask:sea", null));
    try e.setInstanceMask(gpa, "exposure:a", &.{}, .{}, 1, null);
    try e.remove(gpa, "named-mask:sky", null);
    try testing.expectEqual(@as(usize, 0), e.masks.items.len);
}

test "an instance switched off keeps its values and does nothing; the base cannot be" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "exposure.ev", "1", null);
    try e.set(gpa, "exposure:sky.ev", "-0.5", null);
    try e.setInstanceMask(gpa, "exposure:sky", &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 60, 100, 100 } } } }}, .{}, 1, null);
    const on = e.hash();
    var plan_on = try modules.plan.make(gpa, &e);
    defer plan_on.deinit();
    // The exposure and capture sharpening, on unless switched off.
    try testing.expectEqual(@as(usize, 2), plan_on.options.stages.len);

    try e.set(gpa, "exposure:sky.enabled", "false", null);
    try testing.expect(!e.find(.exposure, "sky").?.enabled);
    try testing.expectEqual(@as(f32, -0.5), e.find(.exposure, "sky").?.params.exposure.ev);
    var plan_off = try modules.plan.make(gpa, &e);
    defer plan_off.deinit();
    try testing.expectEqual(@as(usize, 1), plan_off.options.stages.len);
    try testing.expectEqual(@as(?f32, 1), plan_off.options.exposure);
    // Off, its values change nothing; on again, the edit is what it was.
    const off = e.hash();
    try testing.expect(off != on);
    try e.set(gpa, "exposure:sky.ev", "-2", null);
    try testing.expectEqual(off, e.hash());
    try e.set(gpa, "exposure:sky.ev", "-0.5", null);
    try e.set(gpa, "exposure:sky.enabled", "true", null);
    try testing.expectEqual(on, e.hash());
    var why: core.Diagnostic = .{ .reason = "" };
    try testing.expectError(error.AlwaysOn, e.set(gpa, "agx.enabled", "false", &why));
    try testing.expectEqualStrings("always on: it cannot be switched off", why.reason);
    // Nor the picture's own white balance and exposure; switching them on changes nothing.
    try testing.expectError(error.AlwaysOn, e.set(gpa, "exposure.enabled", "false", null));
    try testing.expectError(error.AlwaysOn, e.set(gpa, "white_balance.enabled", "false", null));
    try e.set(gpa, "white_balance.enabled", "true", null);
    try testing.expectEqual(null, e.find(.white_balance, ""));
    try testing.expectError(error.InvalidValue, e.set(gpa, "exposure.enabled", "no", null));
    // Normalized as `set` stores it.
    const text = try Edit.normalize(gpa, "exposure:sky.enabled", "false", null);
    defer gpa.free(text);
    try testing.expectEqualStrings("exposure:sky.enabled=false", text);
    try testing.expectError(error.AlwaysOn, Edit.normalize(gpa, "demosaic.enabled", "false", null));
    // A copy keeps the switch; `check` refuses a base switched off.
    try e.set(gpa, "exposure:sky.enabled", "false", null);
    var copy = try e.clone(gpa);
    defer copy.deinit(gpa);
    try testing.expect(!copy.find(.exposure, "sky").?.enabled);
    try copy.set(gpa, "agx.contrast", "10", null);
    copy.find(.agx, "").?.enabled = false;
    try testing.expectError(error.AlwaysOn, copy.check(null));
    copy.find(.agx, "").?.enabled = true;
    copy.find(.exposure, "").?.enabled = false;
    try testing.expectError(error.AlwaysOn, copy.check(null));
}

test "the picture's own exposure and white balance reset to the camera's: out of the edit" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.reset(gpa, "exposure", null); // nothing to do
    try e.set(gpa, "exposure.ev", "1.2", null);
    try e.set(gpa, "exposure:sky.ev", "-1", null);
    try e.set(gpa, "white_balance.preset", "shade", null);
    try e.reset(gpa, "exposure", null);
    try e.reset(gpa, "white_balance", null);
    try testing.expectEqual(null, e.find(.exposure, ""));
    try testing.expectEqual(null, e.find(.white_balance, ""));
    // Another instance keeps its place, its values back to its module's defaults.
    try e.reset(gpa, "exposure:sky", null);
    try testing.expectEqual(@as(f32, 0), e.find(.exposure, "sky").?.params.exposure.ev);
    try testing.expectError(error.NoSuchInstance, e.reset(gpa, "exposure:nope", null));
}

test "a named instance's label: set, taken away, kept by clone and merge; never the picture's" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    try e.set(gpa, "exposure:sky.ev", "-0.5", null);
    try e.set(gpa, "exposure.ev", "0.2", null);
    const before = e.hash();
    try e.set(gpa, "exposure:sky.label", "Blue sky", null);
    try testing.expectEqualStrings("Blue sky", e.find(.exposure, "sky").?.label);
    // Words only: the picture is the same.
    try testing.expectEqual(before, e.hash());
    try e.check(null);
    var copy = try e.clone(gpa);
    defer copy.deinit(gpa);
    try testing.expectEqualStrings("Blue sky", copy.find(.exposure, "sky").?.label);
    // A preset without labels keeps the edit's; one with a label gives it.
    var preset: Edit = .{};
    defer preset.deinit(gpa);
    try preset.set(gpa, "exposure:sky.ev", "1", null);
    try copy.merge(gpa, &preset, null);
    try testing.expectEqualStrings("Blue sky", copy.find(.exposure, "sky").?.label);
    try preset.set(gpa, "exposure:sky.label", "Sky", null);
    try copy.merge(gpa, &preset, null);
    try testing.expectEqualStrings("Sky", copy.find(.exposure, "sky").?.label);
    // Empty: none.
    try e.set(gpa, "exposure:sky.label", "", null);
    try testing.expectEqualStrings("", e.find(.exposure, "sky").?.label);
    // Refused: the unnamed instance, an instance the edit lacks, quotes, spaces at an end, too long.
    var d: core.Diagnostic = undefined;
    try testing.expectError(error.InvalidKey, e.set(gpa, "exposure.label", "Main", &d));
    try testing.expectEqualStrings("only a named instance takes a label", d.reason);
    try testing.expectError(error.NoSuchInstance, e.set(gpa, "exposure:other.label", "x", null));
    try testing.expectError(error.InvalidValue, e.set(gpa, "exposure:sky.label", "a\"b", null));
    try testing.expectError(error.InvalidValue, e.set(gpa, "exposure:sky.label", " sky", null));
    try testing.expectError(error.InvalidValue, e.set(gpa, "exposure:sky.label", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", null));
    // Any script, by characters: 32 accented letters are taken, 33 are not; an override that
    // reorders what is shown, or bytes that are not UTF-8, are refused.
    try e.set(gpa, "exposure:sky.label", "Ciel é", null);
    try testing.expectEqualStrings("Ciel é", e.find(.exposure, "sky").?.label);
    try e.set(gpa, "exposure:sky.label", "èèèèèèèèèèèèèèèèèèèèèèèèèèèèèèèè", null);
    try testing.expectError(error.InvalidValue, e.set(gpa, "exposure:sky.label", "èèèèèèèèèèèèèèèèèèèèèèèèèèèèèèèèè", null));
    try testing.expectError(error.InvalidValue, e.set(gpa, "exposure:sky.label", "sky\u{202e}", null));
    try testing.expectError(error.InvalidValue, e.set(gpa, "exposure:sky.label", "ciel \xc3", null));
    try e.set(gpa, "exposure:sky.label", "Blue sky", null);
    const n = try Edit.normalize(gpa, "exposure:sky.label", "Blue sky", null);
    defer gpa.free(n);
    try testing.expectEqualStrings("exposure:sky.label=Blue sky", n);
    try testing.expectError(error.InvalidKey, Edit.normalize(gpa, "exposure.label", "x", null));
    // `check` refuses a label on an unnamed instance.
    e.find(.exposure, "").?.label = "Main";
    defer e.find(.exposure, "").?.label = "";
    try testing.expectError(error.InvalidEdit, e.check(null));
}

test "every instance of a module switched at once: those that can be" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    var d: core.Diagnostic = undefined;
    try testing.expectError(error.NoSuchInstance, e.set(gpa, "sharpen:*.enabled", "false", &d));
    try e.set(gpa, "exposure.ev", "0.3", null);
    try e.set(gpa, "exposure:a.ev", "1", null);
    try e.set(gpa, "exposure:b.ev", "1", null);
    try e.set(gpa, "white_balance:c.temperature", "4000", null);
    try e.set(gpa, "exposure:*.enabled", "false", null);
    // The picture's own exposure is always on; the white balance is another module.
    try testing.expect(e.find(.exposure, "").?.enabled);
    try testing.expect(!e.find(.exposure, "a").?.enabled and !e.find(.exposure, "b").?.enabled);
    try testing.expect(e.find(.white_balance, "c").?.enabled);
    try e.set(gpa, "exposure:*.enabled", "true", null);
    try testing.expect(e.find(.exposure, "a").?.enabled and e.find(.exposure, "b").?.enabled);
    const n = try Edit.normalize(gpa, "exposure:*.enabled", "false", null);
    defer gpa.free(n);
    try testing.expectEqualStrings("exposure:*.enabled=false", n);
    try testing.expectError(error.InvalidValue, e.set(gpa, "exposure:*.enabled", "maybe", null));
    // Only a switch, of a module that has several instances.
    try testing.expectError(error.InvalidKey, e.set(gpa, "exposure:*.ev", "1", null));
    try testing.expectError(error.NotRepeatable, e.set(gpa, "agx:*.enabled", "false", null));
    try testing.expectEqual(@as(?modules.Id, .sharpen), Edit.parseEvery("sharpen:*.enabled"));
    try testing.expectEqual(@as(?modules.Id, null), Edit.parseEvery("agx:*.enabled"));
}

fn usesOf(e: *const Edit, key: []const u8) []const u8 {
    const k = Edit.parseKey(key, null) catch unreachable;
    for (e.find(k.module, k.instance).?.mask) |c| if (c.source == .named) return c.source.named;
    return "";
}

fn twoUsers(e: *Edit) !void {
    const sky: []const Component = &.{
        .{ .op = .add, .source = .{ .gradient = .{ .from = .{ 0.5, 0.6 }, .to = .{ 0.5, 0.2 } } } },
        .{ .op = .intersect, .source = .{ .range = .{ .channel = .luminance, .points = .{ 40, 55, 100, 100 } } } },
    };
    try e.setMask(gpa, "sky", sky, .{ .feather = 12 }, null);
    try e.setInstanceMask(gpa, "exposure:a", &.{.{ .op = .add, .source = .{ .named = "sky" } }}, .{}, 1, null);
    try e.setInstanceMask(gpa, "exposure:b", &.{
        .{ .op = .add, .source = .{ .named = "sky" } },
        .{ .op = .intersect, .source = .{ .range = .{ .channel = .hue, .points = .{ 180, 200, 240, 260 } } } },
    }, .{}, 0.5, null);
    try e.setInstanceMask(gpa, "exposure:c", &.{}, .{}, 1, null);
}

test "a named mask renamed: its users follow" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    try twoUsers(&e);
    try e.renameMask(gpa, "sky", "cielo", null);
    try testing.expectEqualStrings("cielo", e.masks.items[0].name);
    try testing.expectEqualStrings("cielo", usesOf(&e, "exposure:a"));
    try testing.expectEqualStrings("cielo", usesOf(&e, "exposure:b"));
    try e.check(null);
    // The same name: nothing; a taken one, a wrong one, a missing mask: refused.
    try e.renameMask(gpa, "cielo", "cielo", null);
    try e.setMask(gpa, "sea", &.{}, .{}, null);
    try testing.expectError(error.InvalidEdit, e.renameMask(gpa, "cielo", "sea", null));
    try testing.expectError(error.InvalidKey, e.renameMask(gpa, "cielo", "Sea", null));
    try testing.expectError(error.NoSuchInstance, e.renameMask(gpa, "sky", "land", null));
    try testing.expectEqualStrings("cielo", usesOf(&e, "exposure:a"));
}

test "copy names: the first free after the stem" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    var buf: [pipe.max_name]u8 = undefined;
    try testing.expectEqualStrings("sky_2", e.copyName("sky", &buf));
    try e.setMask(gpa, "sky_2", &.{}, .{}, null);
    try testing.expectEqualStrings("sky_3", e.copyName("sky", &buf));
    try testing.expectEqualStrings("sky_3", e.copyName("sky_2", &buf));
    try testing.expectEqualStrings("a_b_2", e.copyName("a_b", &buf));
    const long = "abcdefghijklmnopqrstuvwxyzabcdef"; // 32
    const copy = e.copyName(long, &buf);
    try testing.expectEqual(pipe.max_name, copy.len);
    try testing.expect(pipe.validName(copy));
    try testing.expect(std.mem.endsWith(u8, copy, "_2"));
}

test "a named mask detached: the layer gets its own copy, the picture the same" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    try twoUsers(&e);
    var plan_before = try modules.plan.make(gpa, &e);
    defer plan_before.deinit();
    try e.detachMask(gpa, "exposure:b", "sky", null);
    try testing.expectEqualStrings("sky", usesOf(&e, "exposure:a"));
    try testing.expectEqualStrings("sky_2", usesOf(&e, "exposure:b"));
    const copy = e.findMask("sky_2").?;
    const sky = e.findMask("sky").?;
    try testing.expectEqual(sky.components.len, copy.components.len);
    try testing.expectEqual(sky.refine, copy.refine);
    // Its own range stays, after the copy.
    try testing.expectEqual(@as(usize, 2), e.find(.exposure, "b").?.mask.len);
    try e.check(null);
    var after = try modules.plan.make(gpa, &e);
    defer after.deinit();
    try testing.expectEqual(plan_before.options.named.len + 1, after.options.named.len);
    // A layer that does not use it, a missing layer: refused, nothing changed.
    try testing.expectError(error.InvalidMask, e.detachMask(gpa, "exposure:c", "sky", null));
    try testing.expectError(error.NoSuchInstance, e.detachMask(gpa, "exposure:z", "sky", null));
    try testing.expectEqual(@as(usize, 2), e.masks.items.len);
}

test "a used named mask deleted: each user keeps a copy" {
    var e: Edit = .{};
    defer e.deinit(gpa);
    try twoUsers(&e);
    try e.deleteMask(gpa, "sky", null);
    try testing.expectEqual(null, e.findMask("sky"));
    try testing.expectEqualStrings("sky_2", usesOf(&e, "exposure:a"));
    try testing.expectEqualStrings("sky_3", usesOf(&e, "exposure:b"));
    try testing.expectEqual(@as(f32, 12), e.findMask("sky_3").?.refine.feather);
    try e.check(null);
    // Unused: just gone.
    try e.setMask(gpa, "sea", &.{}, .{}, null);
    try e.deleteMask(gpa, "sea", null);
    try testing.expectEqual(@as(usize, 2), e.masks.items.len);
    try testing.expectError(error.NoSuchInstance, e.deleteMask(gpa, "sea", null));
}

fn maskOps(a: std.mem.Allocator) !void {
    var e: Edit = .{};
    defer e.deinit(a);
    try e.setMask(a, "sky", &.{.{ .op = .add, .source = .{ .ellipse = .{ .centre = .{ 0.5, 0.5 }, .radii = .{ 0.2, 0.2 } } } }}, .{}, null);
    try e.setInstanceMask(a, "exposure:a", &.{.{ .op = .add, .source = .{ .named = "sky" } }}, .{}, 1, null);
    try e.setInstanceMask(a, "exposure:b", &.{.{ .op = .add, .source = .{ .named = "sky" } }}, .{}, 1, null);
    try e.renameMask(a, "sky", "cielo", null);
    try e.detachMask(a, "exposure:a", "cielo", null);
    try e.deleteMask(a, "cielo", null);
}

test "mask operations end cleanly when memory runs out" {
    try testing.checkAllAllocationFailures(gpa, maskOps, .{});
}
