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
    try d.change("capture_sharpening.enabled", "false");
    var s2 = try readSidecar(tmp.dir);
    defer s2.deinit(testing.allocator);
    const h = s2.active().history.items;
    try testing.expectEqual(4, h.len);
    try testing.expectEqualStrings("exposure.ev=1.5", h[1].op.set);
    try testing.expectEqualStrings("agx.contrast=10", h[2].op.set);
    try testing.expectEqualStrings("capture_sharpening.enabled=false", h[3].op.set);
    try testing.expect(!d.edit.find(.capture_sharpening, "").?.enabled);
    // The picture's own exposure has no switch.
    try testing.expectError(error.AlwaysOn, d.change("exposure.enabled", "false"));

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
    try d.change("exposure:sky.enabled", "false");
    try d.set("exposure:sky.ev", "1.5");
    try d.reset("exposure:sky");
    try testing.expectEqual(null, d.pending);
    const sky = d.edit.find(.exposure, "sky").?;
    try testing.expectEqual(@as(f32, 0), sky.params.exposure.ev);
    try testing.expect(!sky.enabled);
    var s = try readSidecar(tmp.dir);
    defer s.deinit(testing.allocator);
    const h = s.active().history.items;
    try testing.expectEqual(3, h.len);
    try testing.expectEqualStrings("exposure:sky.ev=1.5", h[1].op.set);
    try testing.expectEqualStrings("exposure:sky", h[2].op.reset);
    // An instance the edit lacks: nothing recorded.
    try d.reset("capture_sharpening");
    var s2 = try readSidecar(tmp.dir);
    defer s2.deinit(testing.allocator);
    try testing.expectEqual(3, s2.active().history.items.len);
    // The picture's own exposure goes back to the camera's: the edit no longer has it.
    try d.change("exposure.ev", "1");
    try d.reset("exposure");
    try testing.expectEqual(null, d.edit.find(.exposure, ""));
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

test "a rating and tags taken away in the Library do not come back with the next change" {
    const gpa = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf", .data = "raw" });
    try edit.rating.change(gpa, testing.io, tmp.dir, "shot.orf", .{ .rating = .three, .add = "alba" });
    var d = try Document.open(gpa, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    // The sidecar holds nothing more: deleted.
    try edit.rating.change(gpa, testing.io, tmp.dir, "shot.orf", .{ .rating = .none, .remove = "alba" });
    try testing.expectError(error.FileNotFound, tmp.dir.access(testing.io, "shot.orf.bz", .{}));
    try d.change("exposure.ev", "1");
    {
        const now = try edit.rating.said(gpa, testing.io, tmp.dir, "shot.orf");
        defer gpa.free(now.tags);
        try testing.expectEqual(.none, now.rating);
        try testing.expectEqualStrings("", now.tags);
    }
    // One with an edit, deleted by hand: all of it saved again.
    try edit.rating.change(gpa, testing.io, tmp.dir, "shot.orf", .{ .add = "neve" });
    try d.change("exposure.ev", "2");
    try tmp.dir.deleteFile(testing.io, "shot.orf.bz");
    try d.change("exposure.ev", "1.5");
    const now = try edit.rating.said(gpa, testing.io, tmp.dir, "shot.orf");
    defer gpa.free(now.tags);
    try testing.expectEqualStrings("neve", now.tags);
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

test "a sidecar grown too large to read while open is never written over" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    try d.change("exposure.ev", "1");
    const big = try testing.allocator.alloc(u8, edit.Sidecar.max_bytes + 1);
    defer testing.allocator.free(big);
    @memset(big, ' ');
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = big });
    try d.change("exposure.ev", "2");
    try testing.expectEqualStrings("over 16 MB", d.locked.?);
    const kept = try tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited);
    defer testing.allocator.free(kept);
    try testing.expectEqualSlices(u8, big, kept);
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

test "undo, redo and a point chosen walk the history; each saved" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    try testing.expectError(error.NothingToUndo, d.undo());
    try d.change("exposure.ev", "1");
    try d.change("exposure.ev", "2");
    // A change pending is recorded before it is undone.
    try d.set("exposure.ev", "3");
    try d.undo();
    try testing.expectEqual(@as(?f32, 2), ev(&d.edit));
    try d.undo();
    try testing.expectEqual(@as(?f32, 1), ev(&d.edit));
    try d.redo();
    try testing.expectEqual(@as(?f32, 2), ev(&d.edit));
    {
        var s = try readSidecar(tmp.dir);
        defer s.deinit(testing.allocator);
        try testing.expectEqual(3, s.active().history.items.len);
        try testing.expectEqual(1, s.active().undone);
    }
    const g = d.generation;
    try d.goTo(0);
    try testing.expectEqual(0, d.edit.instances.items.len);
    try testing.expect(d.generation > g);
    try d.goTo(3);
    try testing.expectEqual(@as(?f32, 3), ev(&d.edit));
    try testing.expectError(error.NothingToRedo, d.redo());
    try testing.expectError(error.NothingToRedo, d.goTo(4));
}

test "a snapshot becomes the before; a variant made from it; variants switched, renamed, deleted" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    try testing.expectEqual(null, d.beforeEdit());
    try testing.expectEqual(0, d.before_key);
    try d.change("exposure.ev", "1");
    try d.pin(null);
    try testing.expectEqual(Document.Compare{ .snapshot = 0 }, d.compare);
    try testing.expectEqual(@as(?f32, 1), ev(d.beforeEdit().?));
    const key = d.before_key;
    try testing.expect(key != 0);
    // Later changes leave the before as it was.
    try d.change("exposure.ev", "2");
    try testing.expectEqual(key, d.before_key);
    try testing.expectEqual(@as(?f32, 1), ev(d.beforeEdit().?));
    try d.pin(0);
    try testing.expectEqual(Document.Compare{ .snapshot = 1 }, d.compare);
    try testing.expectEqual(null, ev(d.beforeEdit().?));
    try d.unpin(0);
    try testing.expectEqual(Document.Compare{ .snapshot = 0 }, d.compare);
    try d.unpin(0);
    try testing.expectEqual(Document.Compare.original, d.compare);
    try testing.expectError(error.NotFound, d.unpin(0));

    try d.pin(1);
    try d.nameSnapshot(0, "warm");
    try testing.expectEqualStrings("warm", d.sidecar.active().snapshots.items[0].name);
    try testing.expectError(error.InvalidName, d.nameSnapshot(0, "\\"));
    try testing.expectError(error.NotFound, d.nameSnapshot(5, "x"));
    var buf: [40]u8 = undefined;
    const name = try d.promote(0, &buf);
    try testing.expectEqualStrings("variant", name);
    try testing.expectEqualStrings("variant", d.sidecar.currentName());
    try testing.expectEqual(@as(?f32, 1), ev(&d.edit));
    try testing.expectEqual(1, d.sidecar.active().history.items.len);

    d.compareWith(.{ .variant = .of("default") });
    try testing.expectEqual(@as(?f32, 2), ev(d.beforeEdit().?));
    try d.renameVariant("default", "natural");
    try testing.expectEqualStrings("natural", d.compare.variant.slice());
    try testing.expectEqual(@as(?f32, 2), ev(d.beforeEdit().?));
    const copy = try d.newVariant(&buf);
    try testing.expectEqualStrings("variant-2", copy);
    try d.selectVariant("natural");
    try testing.expectEqual(@as(?f32, 2), ev(&d.edit));
    try d.deleteVariant("natural");
    try testing.expectEqual(Document.Compare.original, d.compare);
    try testing.expectError(error.NotFound, d.selectVariant("natural"));
    try testing.expectError(error.Exists, d.renameVariant("variant", "variant-2"));

    var s = try readSidecar(tmp.dir);
    defer s.deinit(testing.allocator);
    try testing.expectEqual(2, s.variants.items.len);
    try testing.expectEqualStrings("variant", s.currentName());
}

test "a locked sidecar is not walked" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = ".{ .schema = 99 }" });
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    try testing.expectError(error.Locked, d.undo());
    try testing.expectError(error.Locked, d.pin(null));
    var buf: [40]u8 = undefined;
    try testing.expectError(error.Locked, d.newVariant(&buf));
}

fn walk(gpa: std.mem.Allocator, dir: std.Io.Dir) !void {
    // Each run from no sidecar.
    dir.deleteFile(testing.io, "shot.orf.bz") catch {};
    var d = try Document.open(gpa, testing.io, dir, "shot.orf");
    defer d.deinit();
    try d.change("exposure.ev", "1");
    try d.undo();
    try d.redo();
    try d.pin(null);
    try d.goTo(0);
    var buf: [40]u8 = undefined;
    _ = try d.promote(0, &buf);
    d.compareWith(.{ .variant = .of("default") });
    try d.renameVariant("default", "natural");
    try d.deleteVariant("natural");
}

test "allocation failures walking the history leak nothing" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try testing.checkAllAllocationFailures(testing.allocator, walk, .{tmp.dir});
}

test "an edit copied from one photo is pasted on another as one entry, undone by one undo" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var a = try Document.open(testing.allocator, testing.io, tmp.dir, "first.orf");
    defer a.deinit();
    var b = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer b.deinit();
    try a.change("exposure.ev", "1");
    try a.change("exposure:sky.ev", "-0.5");
    // A change still held is part of the copy.
    try a.set("agx.contrast", "12");
    var c = try a.copy();
    defer c.deinit(testing.allocator);
    try testing.expectEqual(null, a.pending);
    try testing.expectEqualStrings("first.orf", c.from());
    try testing.expect(c.edit.find(.agx, "") != null);

    try b.change("exposure.ev", "-2");
    try b.set("white_balance.temperature", "4000");
    const g = b.generation;
    try testing.expect(try b.paste(&c));
    try testing.expect(b.generation > g);
    try testing.expect(try edit.Variant.same(testing.allocator, &b.edit, &c.edit));
    var s = try readSidecar(tmp.dir);
    defer s.deinit(testing.allocator);
    const h = s.active().history.items;
    // The change pending recorded first, then the paste.
    try testing.expectEqual(3, h.len);
    try testing.expectEqualStrings("white_balance.temperature=4000", h[1].op.set);
    try testing.expectEqualStrings("first.orf", h[2].op.paste.from);

    // The same edit again: nothing recorded.
    try testing.expect(!try b.paste(&c));
    var s2 = try readSidecar(tmp.dir);
    defer s2.deinit(testing.allocator);
    try testing.expectEqual(3, s2.active().history.items.len);

    // One undo brings this photo's edit back.
    try b.undo();
    try testing.expectEqual(@as(?f32, -2), ev(&b.edit));
    try testing.expect(b.edit.find(.exposure, "sky") == null);
    try testing.expectEqual(4000, b.edit.find(.white_balance, "").?.params.white_balance.temperature);

    // A locked sidecar takes no paste; its edit can still be copied.
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "locked.orf.bz", .data = ".{ .schema = 99 }" });
    var l = try Document.open(testing.allocator, testing.io, tmp.dir, "locked.orf");
    defer l.deinit();
    try testing.expectError(error.Locked, l.paste(&c));
    var lc = try l.copy();
    lc.deinit(testing.allocator);
}

fn copyAndPaste(gpa: std.mem.Allocator, dir: std.Io.Dir) !void {
    dir.deleteFile(testing.io, "shot.orf.bz") catch {};
    var a = try Document.open(gpa, testing.io, dir, "first.orf");
    defer a.deinit();
    var b = try Document.open(gpa, testing.io, dir, "shot.orf");
    defer b.deinit();
    var c = try a.copy();
    defer c.deinit(gpa);
    try b.change("exposure.ev", "1");
    _ = try b.paste(&c);
    try b.undo();
}

test "allocation failures copying and pasting leak nothing" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "first.orf");
    try d.change("exposure:sky.ev", "-1");
    d.deinit();
    try testing.checkAllAllocationFailures(testing.allocator, copyAndPaste, .{tmp.dir});
}

test "a mask dragged is shown at once and recorded once let go, as one entry" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    try d.change("exposure:sky.ev", "-0.7");
    const Component = @import("bz_pipe").mask.Component;
    var parts = [_]Component{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 50, 60, 100, 100 } } } }};
    const g0 = d.generation;
    try d.setMask("exposure:sky", &parts, .{}, 0.8);
    parts[0].source.range.points[0] = 55;
    try d.setMask("exposure:sky", &parts, .{ .blur = 4 }, 0.8);
    try testing.expect(d.generation > g0);
    const shown = d.edit.find(.exposure, "sky").?;
    try testing.expectEqual(@as(f32, 55), shown.mask[0].source.range.points[0]);
    try testing.expectEqual(@as(f32, 4), shown.refine.blur);
    {
        var s = try readSidecar(tmp.dir);
        defer s.deinit(testing.allocator);
        try testing.expectEqual(1, s.active().history.items.len);
    }
    // A slider's change records the mask pending first.
    try d.set("exposure:sky.ev", "-0.5");
    try d.commit();
    var s = try readSidecar(tmp.dir);
    defer s.deinit(testing.allocator);
    const h = s.active().history.items;
    try testing.expectEqual(3, h.len);
    try testing.expectEqualStrings("exposure:sky", h[1].op.mask.instance);
    try testing.expectEqual(@as(f32, 0.8), h[1].op.mask.opacity);
    try testing.expectEqual(@as(f32, 55), s.active().edit.find(.exposure, "sky").?.mask[0].source.range.points[0]);
    try testing.expectEqual(null, d.pending_mask);

    // The picture's own exposure takes no mask; nothing is left pending.
    try testing.expectError(error.InvalidMask, d.setMask("exposure", &parts, .{}, 1));
    try testing.expectEqual(null, d.pending_mask);
    // Left pending when the document closes: freed.
    try d.setMask("exposure:sky", &parts, .{}, 0.5);
}

test "a mask change fails cleanly when memory runs out" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    {
        var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
        defer d.deinit();
        try d.change("exposure:sky.ev", "-0.7");
    }
    const Component = @import("bz_pipe").mask.Component;
    const parts = [_]Component{.{ .op = .add, .source = .{ .range = .{ .channel = .hue, .points = .{ 340, 350, 370, 380 } } } }};
    const run = struct {
        fn f(gpa: std.mem.Allocator, dir: std.Io.Dir, p: []const Component) !void {
            var d = try Document.open(gpa, testing.io, dir, "shot.orf");
            defer d.deinit();
            try d.setMask("exposure:sky", p, .{}, 1);
            try d.changeMask("exposure:sky", p, .{ .feather = 2 }, 1);
        }
    }.f;
    try testing.checkAllAllocationFailures(testing.allocator, run, .{ tmp.dir, &parts });
}

test "an instance taken out and a named mask saved: one entry each" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    const Component = @import("bz_pipe").mask.Component;
    const dark = [_]Component{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 0, 0, 20, 40 } } } }};
    try d.changeNamedMask("dark", &dark, .{ .blur = 3 });
    try testing.expectEqualStrings("dark", d.edit.masks.items[0].name);
    try d.changeMask("exposure:a", &.{.{ .op = .add, .source = .{ .named = "dark" } }}, .{}, 1);
    try d.showMask("exposure:a");
    try d.remove("exposure:a");
    try testing.expectEqual(null, d.edit.find(.exposure, "a"));
    try testing.expectEqual(null, d.maskShown());
    var s = try readSidecar(tmp.dir);
    defer s.deinit(testing.allocator);
    try testing.expectEqual(3, s.active().history.items.len);
    try testing.expectEqualStrings("exposure:a", s.active().history.items[2].op.remove);
    // Wrong names change nothing.
    try testing.expectError(error.InvalidKey, d.changeNamedMask("Bad Name", &dark, .{}));
    try testing.expectError(error.NoSuchInstance, d.remove("exposure:none"));
}

test "a look or a preset on a layer masked by a named mask: the sidecar reads back, the entry carries the mask" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    const Component = @import("bz_pipe").mask.Component;
    const dark = [_]Component{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 0, 0, 20, 40 } } } }};
    const by_name = [_]Component{.{ .op = .add, .source = .{ .named = "dark" } }};
    try d.changeNamedMask("dark", &dark, .{});
    try d.changeMask("exposure:a", &by_name, .{}, 1);
    try d.changeMask("sharpen:b", &by_name, .{}, 1);
    // A look (values set as one entry) and a preset.
    try d.changeParams("exposure:a", "brighter", .{ .exposure = .{ .ev = 1 } });
    try d.applyPreset("sharpen:b", .low);
    var s = try readSidecar(tmp.dir);
    defer s.deinit(testing.allocator);
    const h = s.active().history.items;
    try testing.expectEqual(5, h.len);
    for (h[3..5]) |entry| {
        try testing.expectEqual(1, entry.op.preset.edit.masks.items.len);
        try testing.expectEqualStrings("dark", entry.op.preset.edit.masks.items[0].name);
    }
    try testing.expectEqual(1, s.active().edit.masks.items.len);
    // Undone and redone through those entries.
    try d.undo();
    try d.undo();
    try d.redo();
    try d.redo();
    try testing.expectEqual(1, d.edit.find(.exposure, "a").?.params.exposure.ev);
}

fn maskOps(gpa: std.mem.Allocator, dir: std.Io.Dir) !void {
    var d = try Document.open(gpa, testing.io, dir, "shot.orf");
    defer d.deinit();
    const range: []const @import("bz_pipe").mask.Component = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 40, 55, 100, 100 } } } }};
    const uses: []const @import("bz_pipe").mask.Component = &.{.{ .op = .add, .source = .{ .named = "sky" } }};
    try d.changeNamedMask("sky", range, .{});
    try d.changeMask("exposure:a", uses, .{}, 1);
    try d.changeMask("exposure:b", uses, .{}, 1);
    // Held, then let go: one entry.
    try d.setNamedMask("sky", range[0..1], .{ .feather = 4 });
    try d.setNamedMask("sky", range[0..1], .{ .feather = 8 });
    try d.commit();
    try d.renameMask("sky", "cielo");
    try d.detachMask("exposure:a", "cielo");
    try d.deleteMask("cielo");
}

test "named masks: held then let go is one entry; renamed, detached, deleted each one; out of memory leaks nothing" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try maskOps(testing.allocator, tmp.dir);
    var s = try readSidecar(tmp.dir);
    defer s.deinit(testing.allocator);
    const h = s.active().history.items;
    try testing.expectEqual(@as(usize, 7), h.len);
    try testing.expectEqual(@as(f32, 8), h[3].op.named_mask.refine.feather);
    try testing.expect(h[4].op == .rename_mask and h[5].op == .detach_mask and h[6].op == .delete_mask);
    const e = &s.active().edit;
    try testing.expectEqual(null, e.findMask("cielo"));
    try testing.expect(e.findMask("cielo_2") != null and e.findMask("cielo_3") != null);
    // Refused: nothing recorded.
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    try testing.expectError(error.NoSuchInstance, d.deleteMask("sky"));
    try testing.expectError(error.InvalidEdit, d.renameMask("cielo_2", "cielo_3"));

    var fresh = testing.tmpDir(.{});
    defer fresh.cleanup();
    try testing.checkAllAllocationFailures(testing.allocator, maskOps, .{fresh.dir});
}

fn peekAround(gpa: std.mem.Allocator, dir: std.Io.Dir) !void {
    var d = try Document.open(gpa, testing.io, dir, "shot.orf");
    defer d.deinit();
    try d.setPeek(.{ .step = 0 });
    try d.setPeek(.{ .step = 1 });
    try d.setPeek(.{ .variant = .of("default") });
    try d.setPeek(null);
}

test "a point looked at is what before is developed with, nothing changed; gone with a change; allocation failures leak nothing" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    try d.change("exposure.ev", "0.5");
    try d.change("exposure.ev", "1");
    const generation = d.generation;
    try d.setPeek(.{ .step = 1 });
    try testing.expectEqual(@as(?f32, 0.5), ev(d.beforeEdit().?));
    try testing.expect(d.before_key != 0);
    try d.setPeek(.{ .step = 0 });
    try testing.expectEqual(0, d.beforeEdit().?.instances.items.len);
    try testing.expect(d.before_key != 0);
    // The edit shown, a point that is not there: "before" as it was.
    try d.setPeek(.{ .step = 2 });
    try testing.expectEqual(null, d.peek_edit);
    try d.setPeek(.{ .step = 9 });
    try d.setPeek(.{ .snapshot = 0 });
    try d.setPeek(.{ .variant = .of("nobody") });
    try testing.expectEqual(null, d.peek);
    try testing.expectEqual(0, d.before_key);
    try testing.expectEqual(generation, d.generation);
    try testing.expectEqual(2, d.sidecar.active().inEffect());
    // An undo moves what the steps are: asked again.
    try d.setPeek(.{ .step = 1 });
    try d.undo();
    try testing.expectEqual(null, d.peek);
    try testing.expectEqual(0, d.before_key);
    try testing.checkAllAllocationFailures(testing.allocator, peekAround, .{tmp.dir});
}

test "values given under a name switch the instance on, keep its mask, and are one entry" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var d = try Document.open(testing.allocator, testing.io, tmp.dir, "shot.orf");
    defer d.deinit();
    const range: []const @import("bz_pipe").mask.Component = &.{.{ .op = .add, .source = .{ .range = .{ .channel = .luminance, .points = .{ 40, 55, 100, 100 } } } }};
    try d.changeMask("exposure:a", range, .{}, 0.5);
    try d.change("exposure:a.enabled", "false");
    const n = d.sidecar.active().history.items.len;
    try d.applyValues("exposure:a", "own-brighter", .{ .exposure = .{ .ev = 1.5 } });
    const i = d.edit.find(.exposure, "a").?;
    try testing.expectEqual(1.5, i.params.exposure.ev);
    try testing.expect(i.enabled and i.mask.len == 1 and i.opacity == 0.5);
    try testing.expectEqual(n + 1, d.sidecar.active().history.items.len);
    // Another module's values, a value out of range, a name the history cannot hold.
    try testing.expectError(error.InvalidValue, d.applyValues("exposure:a", "own", .{ .sharpen = .{} }));
    try testing.expect(std.meta.isError(d.applyValues("exposure:a", "own", .{ .exposure = .{ .ev = 99 } })));
    try testing.expectError(error.InvalidValue, d.applyValues("exposure:a", "No name", .{ .exposure = .{} }));
    try d.undo();
    try testing.expect(!d.edit.find(.exposure, "a").?.enabled);
}
