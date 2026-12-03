const std = @import("std");
const testing = std.testing;
const edit = @import("bz_edit");
const modules = @import("bz_modules");
const Document = @import("../Document.zig");

fn readSidecar(dir: std.Io.Dir) !edit.Sidecar {
    const bytes = try dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited);
    defer testing.allocator.free(bytes);
    return edit.Sidecar.parse(testing.allocator, bytes, null);
}

fn ev(e: *const modules.Edit) ?f32 {
    const i = e.find(.exposure, "") orelse return null;
    return i.params.exposure.ev;
}

test "a change is shown at once and saved once made; a drag is one entry" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    try testing.expectEqual(null, d.locked);
    try testing.expectEqual(0, d.edit.instances.items.len);
    const g0 = d.generation;

    // Dragged: shown at each step, nothing written yet.
    try d.set("exposure.ev", "0.5");
    try d.set("exposure.ev", "0.8");
    try d.set("exposure.ev", "1");
    try testing.expectEqual(@as(?f32, 1), ev(&d.edit));
    try testing.expect(d.generation > g0);
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "shot.orf.bz", .{}));

    // Let go: one entry, saved.
    try d.commit();
    var s = try readSidecar(tmp.dir);
    defer s.deinit(testing.allocator);
    try testing.expectEqual(1, s.active().history.items.len);
    try testing.expectEqualStrings("exposure.ev=1", s.active().history.items[0].op.set);
    try testing.expectEqual(@as(?f32, 1), ev(&s.active().edit));
    try testing.expectEqual(null, d.pending);

    // Another key's change records the one pending first; a switch is recorded at once.
    try d.set("exposure.ev", "1.5");
    try d.set("agx.contrast", "10");
    try d.change("exposure.enabled", "false");
    var s2 = try readSidecar(tmp.dir);
    defer s2.deinit(testing.allocator);
    const h = s2.active().history.items;
    try testing.expectEqual(4, h.len);
    try testing.expectEqualStrings("exposure.ev=1.5", h[1].op.set);
    try testing.expectEqualStrings("agx.contrast=10", h[2].op.set);
    try testing.expectEqualStrings("exposure.enabled=false", h[3].op.set);
    try testing.expect(!d.edit.find(.exposure, "").?.enabled);

    // A value the module refuses changes nothing.
    const g = d.generation;
    try testing.expectError(error.OutOfRange, d.set("exposure.ev", "99"));
    try testing.expectEqual(g, d.generation);
    try testing.expectEqual(null, d.pending);
}

test "a reset is one entry, after the change pending; the switch stays" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    try d.change("exposure.enabled", "false");
    try d.set("exposure.ev", "1.5");
    try d.reset("exposure");
    try testing.expectEqual(null, d.pending);
    try testing.expectEqual(@as(?f32, 0), ev(&d.edit));
    try testing.expect(!d.edit.find(.exposure, "").?.enabled);
    var s = try readSidecar(tmp.dir);
    defer s.deinit(testing.allocator);
    const h = s.active().history.items;
    try testing.expectEqual(3, h.len);
    try testing.expectEqualStrings("exposure.ev=1.5", h[1].op.set);
    try testing.expectEqualStrings("exposure", h[2].op.reset);
    // An instance the edit lacks: nothing recorded.
    try d.reset("capture_sharpening");
    var s2 = try readSidecar(tmp.dir);
    defer s2.deinit(testing.allocator);
    try testing.expectEqual(3, s2.active().history.items.len);
}

test "a change made meanwhile by another program is kept, this one on top" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    try d.change("exposure.ev", "1");

    // The command line sets the contrast.
    var s = try readSidecar(tmp.dir);
    defer s.deinit(testing.allocator);
    try s.active().apply(testing.allocator, .{ .set = "agx.contrast=20" }, 0, null);
    const bytes = try s.serialize(testing.allocator);
    defer testing.allocator.free(bytes);
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = bytes });

    try d.change("exposure.ev", "2");
    try testing.expectEqual(@as(?f32, 2), ev(&d.edit));
    try testing.expectEqual(@as(f32, 20), d.edit.find(.agx, "").?.params.agx.contrast);
    var back = try readSidecar(tmp.dir);
    defer back.deinit(testing.allocator);
    try testing.expectEqual(3, back.active().history.items.len);
}

test "a sidecar that cannot be read is never written over" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const junk = ".{ .schema = 4, .what = 1 }";
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = junk });
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    try testing.expect(d.locked != null);
    try testing.expectError(error.Locked, d.set("exposure.ev", "1"));
    try testing.expectError(error.Locked, d.change("exposure.ev", "1"));
    try d.commit();
    const after = try tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited);
    defer testing.allocator.free(after);
    try testing.expectEqualStrings(junk, after);

    // Broken by another program while open: locked from then on, the file left as it is.
    var tmp2 = testing.tmpDir(.{});
    defer tmp2.cleanup();
    var d2 = try Document.open(testing.allocator, testing.io, tmp2.dir, "shot.orf");
    defer d2.deinit();
    try d2.change("exposure.ev", "1");
    try tmp2.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = junk });
    try d2.change("exposure.ev", "2");
    try testing.expect(d2.locked != null);
    const kept = try tmp2.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited);
    defer testing.allocator.free(kept);
    try testing.expectEqualStrings(junk, kept);
    // What is shown is what the sidecar held when last read.
    try testing.expectEqual(@as(?f32, 1), ev(&d2.edit));
}

test "a sidecar written by a newer Bayerz is locked" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = ".{ .schema = 99 }" });
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    try testing.expectEqualStrings("written by a newer Bayerz", d.locked.?);
}

fn openAndChange(gpa: std.mem.Allocator, dir: std.Io.Dir) !void {
    var d = try Document.open(gpa, testing.io, dir, "shot.orf");
    defer d.deinit();
    try d.set("exposure.ev", "0.5");
    try d.change("agx.contrast", "-10");
    try d.change("exposure.ev", "1");
}

test "allocation failures leak nothing" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    // A sidecar to read: one change made.
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    try d.change("white_balance.temperature", "4000");
    d.deinit();
    try testing.checkAllAllocationFailures(testing.allocator, openAndChange, .{tmp.dir});
}
