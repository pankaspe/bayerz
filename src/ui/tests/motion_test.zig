const std = @import("std");
const font = @import("bz_font");
const Ui = @import("../Ui.zig");
const w = @import("../widgets.zig");
const motion = @import("../motion.zig");
const Draw = Ui.Draw;

const testing = std.testing;
const ms = std.time.ns_per_ms;

/// A layer over a box, a mask panel's like at the right, a menu and a sheet: what is asked for
/// is open.
const Scene = struct {
    layer: bool = false,
    side: bool = false,
    menu: bool = false,
    sheet: bool = false,
    cut: bool = false,
    was_menu: bool = false,
    /// The box under the layer, the one beside the panel, and the menu's row, in the packet.
    const under = 0xff112233;
    const beside = 0xff223344;
    const inside = 0xff334455;
    const panel = 0xff445566;

    fn build(s: *Scene, ui: *Ui) !void {
        if (s.cut) ui.cut();
        const root = ui.id(@src());
        try ui.open(root, .{ .width = .fill, .height = .fill });
        try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
        const body = try w.layer(ui, ui.id(@src()), .{ .data = "Exposure" }, .{ .shown = s.layer, .tint = 0xff808080, .strong = 0xff808080 });
        if (body) |b| {
            try ui.leaf(.none, .{ .width = .fill, .height = .px(78), .fill = inside });
            try ui.text(.none, .{ .data = "inside" }, .{});
            b.end();
        }
        try ui.leaf(.none, .{ .width = .fill, .height = .px(20), .fill = under });
        try ui.leaf(.none, .{ .width = .fill, .height = .fill, .fill = beside });
        ui.close();
        const pid = ui.id(@src());
        if (try ui.beginFold(pid, s.side, .row)) {
            try ui.leaf(pid, .{ .motion = .fold, .width = .px(100), .height = .fill, .fill = panel });
            ui.endFold();
        }
        ui.close();
        const mid = ui.id(@src());
        if (s.menu and !s.was_menu) try w.openMenu(ui, mid);
        s.was_menu = s.menu;
        if (s.menu) if (try w.menu(ui, mid, .{ .anchor = .{ .point = .{ .x = 20, .y = 20 } } })) |m_| {
            var m = m_;
            _ = try m.item(.{ .data = "Rename" }, .{});
            m.end();
        };
        if (try w.sheet(ui, ui.id(@src()), &s.sheet, .{ .data = "Settings" }, .{ .width = 200 })) |sh| sh.end();
    }
};

const Rig = struct {
    regular: font.Font,
    semibold: font.Font,
    ui: Ui,
    scene: Scene = .{},
    now: u64 = 1000 * ms,
    /// Frames built in the last turn.
    built: u32 = 0,

    fn init(r: *Rig, gpa: std.mem.Allocator) !void {
        r.* = .{ .regular = try .init(font.plex.regular), .semibold = try .init(font.plex.semibold), .ui = undefined };
        r.ui = .init(gpa, .{ .regular = &r.regular, .semibold = &r.semibold }, try .fromLogical(400, 300, .one), .{});
        r.ui.animate = true;
    }

    /// A turn of the window's loop `after` later.
    fn turn(r: *Rig, after: u64) !void {
        r.now += after;
        r.ui.turn();
        r.built = 0;
        while (r.ui.needsFrame(r.now)) : (r.built += 1) {
            if (r.built > 12) return error.NeverSettles;
            try r.ui.begin(r.now);
            try r.scene.build(&r.ui);
            _ = try r.ui.end();
            try balanced(r.ui.packet());
        }
    }

    /// The scene changed: a turn at once.
    fn change(r: *Rig) !void {
        r.ui.requestFrame();
        try r.turn(0);
    }

    fn area(r: *const Rig, color: u32) ?@FieldType(@FieldType(Draw, "rect"), "area") {
        for (r.ui.packet()) |d| switch (d) {
            .rect => |v| if (v.color == color) return v.area,
            else => {},
        };
        return null;
    }

    /// How opaque text `s` is; null: not drawn.
    fn alpha(r: *const Rig, s: []const u8) ?u32 {
        for (r.ui.packet()) |d| switch (d) {
            .text => |v| if (std.mem.eql(u8, v.s, s)) return v.color >> 24,
            else => {},
        };
        return null;
    }
};

/// Every clip ends, none twice.
fn balanced(draws: []const Draw) !void {
    var depth: i32 = 0;
    for (draws) |d| switch (d) {
        .push_clip => depth += 1,
        .pop_clip => {
            depth -= 1;
            try testing.expect(depth >= 0);
        },
        else => {},
    };
    try testing.expectEqual(0, depth);
}

test "a slide: eased, turned back from where it is, over at its length" {
    var s: motion.Slide = .rest(0);
    try testing.expect(!s.moving(5));
    s.aim(1, 100);
    try testing.expectEqual(0, s.at(100));
    const half = s.at(100 + motion.fold_ns / 2);
    try testing.expectApproxEqAbs(0.875, half, 1e-5);
    s.aim(0, 100 + motion.fold_ns / 2);
    try testing.expectApproxEqAbs(half, s.at(100 + motion.fold_ns / 2), 1e-6);
    try testing.expectEqual(0, s.at(100 + 2 * motion.fold_ns));
    try testing.expect(!s.moving(100 + 2 * motion.fold_ns));
}

test "a glide: shares of what is left add up to the whole way" {
    var g: motion.Glide = .{};
    var left: f32 = 200;
    var t: u64 = 50;
    while (t < 50 + motion.fold_ns) : (t += 10 * ms) {
        const share = g.step(t);
        try testing.expect(share >= 0 and share < 1);
        left -= left * share;
        // Asked again at the same moment: nothing more.
        try testing.expectEqual(0, g.step(t));
    }
    try testing.expect(left < 2);
    try testing.expectEqual(1, g.step(t));
}

test "a layer unfolds and folds: what is under it goes along, its picture stays till the end" {
    var r: Rig = undefined;
    try r.init(testing.allocator);
    defer r.ui.deinit();
    try r.turn(0);
    const closed = r.area(Scene.under).?.y0;
    try testing.expectEqual(null, r.ui.timeout(r.now));
    r.scene.layer = true;
    try r.change();
    try testing.expectEqual(closed, r.area(Scene.under).?.y0);
    var last = closed;
    for (0..5) |_| {
        try r.turn(20 * ms);
        const y = r.area(Scene.under).?.y0;
        try testing.expect(y > last);
        last = y;
    }
    try r.turn(100 * ms);
    const open = r.area(Scene.under).?.y0;
    try testing.expect(open >= last and open > closed + 78);
    try testing.expectEqual(null, r.ui.timeout(r.now));

    // Closed: its words are drawn on, moving with nothing, while the box under comes back.
    r.scene.layer = false;
    try r.change();
    try testing.expectEqual(open, r.area(Scene.under).?.y0);
    try r.turn(30 * ms);
    const y = r.area(Scene.under).?.y0;
    try testing.expect(y < open and y > closed);
    try testing.expect(r.alpha("inside") != null);
    // Opened again half way: from there, not from nothing.
    r.scene.layer = true;
    try r.change();
    try testing.expectApproxEqAbs(y, r.area(Scene.under).?.y0, 1);
    r.scene.layer = false;
    try r.change();
    try r.turn(200 * ms);
    try testing.expectEqual(closed, r.area(Scene.under).?.y0);
    try testing.expectEqual(null, r.alpha("inside"));
    try testing.expectEqual(null, r.ui.timeout(r.now));
    try r.change();
    try testing.expectEqual(0, r.ui.folded.items.len);
}

test "a panel at the side slides in: what is beside it gives way, no part of it off its edge" {
    var r: Rig = undefined;
    try r.init(testing.allocator);
    defer r.ui.deinit();
    try r.turn(0);
    r.scene.side = true;
    try r.change();
    try r.turn(40 * ms);
    const x = r.area(Scene.beside).?.x1;
    try testing.expect(x < 400 and x > 300);
    try testing.expectEqual(x, r.area(Scene.panel).?.x0);
    try r.turn(200 * ms);
    try testing.expectEqual(300, r.area(Scene.beside).?.x1);
    r.scene.side = false;
    try r.change();
    try r.turn(40 * ms);
    try testing.expectEqual(r.area(Scene.beside).?.x1, r.area(Scene.panel).?.x0);
    try r.turn(200 * ms);
    try testing.expectEqual(400, r.area(Scene.beside).?.x1);
    try testing.expectEqual(null, r.area(Scene.panel));
}

test "a menu and a sheet fade in and out; what is closed takes no press meanwhile" {
    var r: Rig = undefined;
    try r.init(testing.allocator);
    defer r.ui.deinit();
    try r.turn(0);
    inline for (.{ "menu", "sheet" }, .{ "Rename", "Settings" }) |which, word| {
        @field(r.scene, which) = true;
        try r.change();
        try testing.expectEqual(0, r.alpha(word).?);
        try r.turn(30 * ms);
        const some = r.alpha(word).?;
        try testing.expect(some > 0 and some < 255);
        try r.turn(120 * ms);
        try testing.expectEqual(255, r.alpha(word).?);
        const hits = r.ui.hits.items.len;
        @field(r.scene, which) = false;
        try r.change();
        try r.turn(30 * ms);
        const less = r.alpha(word).?;
        try testing.expect(less > 0 and less < 255);
        try testing.expect(r.ui.hits.items.len < hits);
        try r.turn(120 * ms);
        try testing.expectEqual(null, r.alpha(word));
        try testing.expectEqual(null, r.ui.timeout(r.now));
        try testing.expectEqual(0, r.ui.pops.items.len);
    }
}

test "one step of a motion a turn, however late: the turn's other frames only settle" {
    var r: Rig = undefined;
    try r.init(testing.allocator);
    defer r.ui.deinit();
    try r.turn(0);
    r.scene.layer = true;
    try r.change();
    try r.turn(20 * ms);
    // The step, and one more for what measures it.
    try testing.expectEqual(2, r.built);
    // A frame that took longer than a step: no other is due before the next turn.
    try testing.expect(!r.ui.needsFrame(r.now + 50 * ms));
    try testing.expectEqual(0, r.ui.timeout(r.now + 50 * ms).?);
    r.ui.turn();
    try testing.expect(r.ui.needsFrame(r.now + 50 * ms));
}

test "another thing shown (cut), or animations reduced: all there at once, nothing kept" {
    var r: Rig = undefined;
    try r.init(testing.allocator);
    defer r.ui.deinit();
    try r.turn(0);
    const closed = r.area(Scene.under).?.y0;
    for ([_]bool{ true, false }) |animate| {
        r.ui.animate = animate;
        r.scene = .{ .layer = true, .side = true, .menu = true, .cut = animate };
        try r.change();
        try testing.expect(r.area(Scene.under).?.y0 > closed + 78);
        try testing.expectEqual(255, r.alpha("Rename").?);
        try testing.expectEqual(null, r.ui.timeout(r.now));
        r.scene = .{ .cut = animate };
        try r.change();
        try testing.expectEqual(closed, r.area(Scene.under).?.y0);
        try testing.expectEqual(null, r.alpha("Rename"));
        try testing.expectEqual(null, r.area(Scene.panel));
        try testing.expectEqual(null, r.ui.timeout(r.now));
    }
    // Reduced in the middle of a motion.
    r.ui.animate = true;
    r.scene = .{ .layer = true, .sheet = true };
    try r.change();
    try r.turn(200 * ms);
    r.scene = .{};
    try r.change();
    try r.turn(20 * ms);
    r.ui.animate = false;
    try r.change();
    try testing.expectEqual(closed, r.area(Scene.under).?.y0);
    try testing.expectEqual(null, r.alpha("Settings"));
}

test "pictures moved and made fainter: pixels of their own, clips along, a photo only moved" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const px = [_]u32{ 0xff102030, 0x80102030 };
    var draws = [_]Draw{
        .{ .image = .{ .box = .{ .x0 = 0, .y0 = 0, .x1 = 2, .y1 = 1 }, .width = 2, .height = 1, .pixels = &px } },
        .{ .push_clip = .{ .x0 = 1, .y0 = 1, .x1 = 5, .y1 = 5 } },
        .pop_clip,
    };
    try motion.change(arena.allocator(), &draws, 3, -2, 0.5);
    try testing.expectEqualSlices(u32, &.{ 0x80102030, 0x40102030 }, draws[0].image.pixels);
    try testing.expectEqual(0xff102030, px[0]);
    try testing.expectEqual(3, draws[0].image.box.x0);
    try testing.expectEqual(-1, draws[1].push_clip.y0);
}

test "memory running out in the middle of a motion leaks nothing" {
    const T = struct {
        fn run(gpa: std.mem.Allocator) !void {
            var r: Rig = undefined;
            try r.init(gpa);
            defer r.ui.deinit();
            try r.turn(0);
            r.scene = .{ .layer = true, .side = true, .sheet = true };
            try r.change();
            try r.turn(160 * ms);
            r.scene = .{};
            try r.change();
            try r.turn(30 * ms);
            r.scene.layer = true;
            try r.change();
            try r.turn(200 * ms);
        }
    };
    try testing.checkAllAllocationFailures(testing.allocator, T.run, .{});
}
