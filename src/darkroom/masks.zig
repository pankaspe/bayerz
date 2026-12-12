//! The sidebar's Masks tab: the edit's named masks first, each a row that unfolds on where it
//! is used and what can be done with it (edit it in the mask panel, rename, duplicate, delete:
//! the layers using it keep a copy each); then the layers' own masks, greyed, a click going to
//! the layer.

const std = @import("std");
const Allocator = std.mem.Allocator;
const bz_ui = @import("bz_ui");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const Document = @import("Document.zig");
const sidebar = @import("sidebar.zig");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const w = bz_ui.widgets;
const Sidebar = sidebar.Sidebar;
const Key = sidebar.Key;
const Edit = modules.Edit;

/// A mask's thumbnail in the tab: twice the stack's, the size it is read at.
const thumb_w = 2 * w.thumb_width;
const thumb_h = 2 * w.thumb_height;

pub fn tab(ui: *Ui, id: Id, s: *Sidebar, doc: *const Document) Ui.Error!void {
    const t = &ui.theme;
    const e = &doc.edit;
    const sc = try w.scroll(ui, id, .{ .height = .fill });
    try sidebar.caption(ui, Id.from(id, @src(), 0), .{ .str = .masks_named }, .{ .note = .{ .data = try ui.print("{d}", .{e.masks.items.len}) }, .tip = .{ .str = .tip_masks_named } });
    if (e.masks.items.len == 0) try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .masks_none }, .{ .size = t.small_size, .color = t.text_dim }, .{ .left = w.module_pad + 6, .right = w.module_pad + 6, .top = 10, .bottom = 10 });
    // The one unfolded must still be there.
    if (s.masks_open) |o| if (e.findMask(o.slice()) == null) {
        s.masks_open = null;
    };
    for (e.masks.items, 0..) |m, mi| try named(ui, Id.from(id, @src(), mi), s, doc, m.name);
    try sidebar.caption(ui, Id.from(id, @src(), 0), .{ .str = .masks_own }, .{ .note = .{ .str = .masks_own_note } });
    var any = false;
    for (e.instances.items, 0..) |inst, i| {
        if (!sidebar.isAdjustment(inst) or inst.mask.len == 0) continue;
        var uses = false;
        for (inst.mask) |c| if (c.source == .named) {
            uses = true;
        };
        if (uses) continue;
        any = true;
        try own(ui, Id.from(id, @src(), i), s, doc, i);
    }
    if (!any) try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = .masks_own_none }, .{ .size = t.small_size, .color = t.text_dim }, .{ .left = w.module_pad + 6, .right = w.module_pad + 6, .top = 10, .bottom = 10 });
    try sc.end();
}

/// The row of the named mask `name`, and unfolded what is under it.
fn named(ui: *Ui, rid: Id, s: *Sidebar, doc: *const Document, name: []const u8) Ui.Error!void {
    const t = &ui.theme;
    const e = &doc.edit;
    var buf: [Edit.max_instances]usize = undefined;
    const users = sidebar.usersOf(e, name, &buf);
    const open = if (s.masks_open) |o| std.mem.eql(u8, o.slice(), name) else false;
    const in = ui.interaction(rid);
    try ui.open(rid, .{
        .width = .fill,
        .height = .px(w.layer_height + 10),
        .padding = .{ .left = w.focus_edge + 4, .right = w.module_pad },
        .gap = 8,
        .align_y = .center,
        .hit = true,
        .fill = if (open) t.control else if (in.hovered) t.control_hover else 0,
        .paint = try ui.paintWith(Row, .{ .divider = t.divider, .stripe = if (open) t.accent else 0 }, paintRow),
    });
    try w.iconMark(ui, if (open) w.paintChevronDown else w.paintChevronRight, t.text_dim, .{ .width = 14, .height = w.layer_height });
    try thumbnail(ui, if (sidebar.namedThumb(&s.thumbs, e, name)) |m| .{ .mask = m } else .part, thumb_w, false);
    const renaming = if (s.mask_renaming) |r| std.mem.eql(u8, r.slice(), name) else false;
    if (renaming) {
        const fid = Id.from(rid, @src(), 0);
        if (s.mask_rename_focus) {
            ui.setFocus(fid);
            s.mask_rename_focus = false;
        }
        try ui.open(.none, .{ .width = .fill });
        if (try w.textField(ui, fid, &s.mask_typed, .{})) |done| {
            s.mask_renaming = null;
            ui.requestFrame();
            const to = s.mask_typed.slice();
            if (done and pipe.validName(to) and !std.mem.eql(u8, to, name) and e.findMask(to) == null)
                s.mask_ask = .{ .rename = .{ .name = .of(name), .to = .of(to) } };
        }
        ui.close();
        try w.tooltip(ui, fid, .{ .str = .tip_masks_rename_field });
    } else try ui.textIn(.none, .{ .data = try sidebar.displayName(ui, name) }, .{ .size = t.text_size, .weight = .semibold, .color = t.text }, .{ .width = .fill, .clip = true });
    const used: Ui.Label = if (users.len == 0) .{ .str = .masks_not_used } else try ui.format(if (users.len == 1) .masks_layer else .masks_layers, &.{try ui.print("{d}", .{users.len})});
    try ui.textIn(.none, used, .{ .size = t.small_size, .color = if (users.len == 0) t.text_off else t.text_dim }, .{ .width = .fit_content });
    ui.close();
    try w.tooltip(ui, rid, .{ .str = if (open) .tip_masks_fold else .tip_masks_unfold });
    if (in.clicks > 0 and !renaming) {
        s.masks_open = if (open) null else .of(name);
        s.mask_deleting = null;
        ui.requestFrame();
    }
    if (!open) return;

    try ui.open(.none, .{
        .width = .fill,
        .direction = .column,
        .gap = 6,
        .padding = .{ .left = w.module_pad + w.focus_edge, .right = w.module_pad, .top = 10, .bottom = 12 },
        .fill = t.module_body,
        .paint = try ui.paintWith(Row, .{ .divider = t.divider, .stripe = t.accent }, paintRow),
    });
    defer ui.close();
    try ui.textIn(.none, .{ .str = .masks_used_by }, .{ .size = t.small_size - 1, .weight = .semibold, .color = t.text_dim }, .{});
    if (users.len == 0) try w.paragraph(ui, Id.from(rid, @src(), 0), .{ .str = .masks_used_by_none }, .{ .size = t.small_size, .color = t.text_off }, .{});
    for (users, 0..) |u, k| {
        const inst = e.instances.items[u];
        const lid = Id.from(rid, @src(), k);
        const lin = ui.interaction(lid);
        try ui.open(lid, .{ .width = .fill, .height = .px(26), .gap = 6, .align_y = .center, .padding = .{ .left = 2, .right = 2 }, .hit = true, .radius = t.radius_sm, .fill = if (lin.hovered) t.control_hover else 0 });
        try thumbnail(ui, layerThumb(s, e, u), thumb_w * 2 / 3, false);
        try ui.textIn(.none, .{ .data = try sidebar.layerName(ui, inst) }, .{ .size = t.small_size, .color = t.text }, .{ .width = .fill, .clip = true });
        try w.iconMark(ui, paintGoTo, t.text_dim, .{ .width = 20, .height = 26 });
        ui.close();
        try w.tooltip(ui, lid, .{ .str = .tip_masks_go });
        if (lin.clicks > 0) goTo(ui, s, .of(inst), false);
    }
    if (s.mask_deleting) |d| if (std.mem.eql(u8, d.slice(), name)) {
        // Asked first: what a deletion leaves.
        try w.paragraph(ui, Id.from(rid, @src(), 0), try ui.format(.masks_delete_ask, &.{ try sidebar.displayName(ui, name), try ui.print("{d}", .{users.len}) }), .{ .size = t.small_size, .color = t.text }, .{ .top = 4 });
        try ui.open(.none, .{ .width = .fill, .gap = 6 });
        if (try w.button(ui, Id.from(rid, @src(), 0), .{ .str = .masks_delete }, .{ .kind = .primary })) s.mask_ask = .{ .delete = .of(name) };
        if (try w.button(ui, Id.from(rid, @src(), 0), .{ .str = .masks_cancel }, .{})) {
            s.mask_deleting = null;
            ui.requestFrame();
        }
        ui.close();
        return;
    };
    try ui.open(.none, .{ .width = .fill, .gap = 6, .padding = .{ .top = 6 } });
    const eid = Id.from(rid, @src(), 0);
    if (try w.button(ui, eid, .{ .str = .masks_edit }, .{ .kind = .primary, .enabled = users.len != 0 })) {
        // In the panel, on a layer made of it alone if there is one (there it is changed in
        // place), else on its first user.
        const at = sidebar.namedMaskLayer(e, name) orelse users[0];
        goTo(ui, s, .of(e.instances.items[at]), true);
    }
    try w.tooltip(ui, eid, .{ .str = if (users.len != 0) .tip_masks_edit else .tip_masks_edit_unused });
    const rnid = Id.from(rid, @src(), 0);
    if (try w.button(ui, rnid, .{ .str = .masks_rename }, .{})) {
        s.mask_renaming = .of(name);
        s.mask_typed = .{};
        s.mask_typed.set(name);
        s.mask_rename_focus = true;
        ui.requestFrame();
    }
    try w.tooltip(ui, rnid, .{ .str = .tip_masks_rename });
    const did = Id.from(rid, @src(), 0);
    if (try w.button(ui, did, .{ .str = .masks_duplicate }, .{ .enabled = e.masks.items.len < Edit.max_masks })) s.mask_ask = .{ .duplicate = .of(name) };
    try w.tooltip(ui, did, .{ .str = .tip_masks_duplicate });
    try ui.leaf(.none, .{ .width = .fill });
    const xid = Id.from(rid, @src(), 0);
    if (try w.iconButton(ui, xid, w.paintDelete, .{ .tip = .{ .str = if (users.len == 0) .tip_masks_delete_unused else .tip_masks_delete_used } })) {
        // Nothing uses it: gone at once (undone like any change); else asked first.
        if (users.len == 0) s.mask_ask = .{ .delete = .of(name) } else s.mask_deleting = .of(name);
        ui.requestFrame();
    }
    ui.close();
}

/// A layer whose mask is its own (no named mask): greyed, a click goes to it, its panel open.
fn own(ui: *Ui, rid: Id, s: *Sidebar, doc: *const Document, index: usize) Ui.Error!void {
    const t = &ui.theme;
    const e = &doc.edit;
    const inst = e.instances.items[index];
    const in = ui.interaction(rid);
    try ui.open(rid, .{
        .width = .fill,
        .height = .px(w.layer_height + 6),
        .padding = .{ .left = w.focus_edge + 26, .right = w.module_pad },
        .gap = 8,
        .align_y = .center,
        .hit = true,
        .fill = if (in.hovered) t.control_hover else 0,
        .paint = try ui.paintWith(Row, .{ .divider = t.divider, .stripe = 0 }, paintRow),
    });
    try thumbnail(ui, layerThumb(s, e, index), thumb_w, true);
    try ui.textIn(.none, .{ .data = try sidebar.layerName(ui, inst) }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    try w.iconMark(ui, paintGoTo, t.text_off, .{ .width = 20, .height = 24 });
    ui.close();
    try w.tooltip(ui, rid, .{ .str = .tip_masks_own_go });
    if (in.clicks > 0) goTo(ui, s, .of(inst), true);
}

/// Back to the layer stack on layer `key`, opened and brought into view; with its mask panel
/// open when `panel`.
fn goTo(ui: *Ui, s: *Sidebar, key: Key, panel: bool) void {
    s.tab = 0;
    s.filter = .all;
    s.last_layer = key;
    const k = Edit.parseKey(key.slice(), null) catch return;
    s.groups_open.insert(k.module);
    if (s.accordion and !s.opened(key)) s.fold(key, .toggle, false);
    s.bring = key;
    s.bring_frames = 3;
    if (panel) s.openPanel(key);
    ui.requestFrame();
}

fn layerThumb(s: *const Sidebar, e: *const Edit, index: usize) w.Thumb {
    const inst = e.instances.items[index];
    if (inst.mask.len == 0) return .whole;
    return if (s.thumbs.of(.of(inst), sidebar.thumbSum(e, index))) |m| .{ .mask = m } else .part;
}

const Thumb = struct { thumb: w.Thumb, grey: []const u32, edge: u32, width: f32 };

/// A mask's thumbnail `width` wide (the photo's shape inside), greyed when `dim`.
fn thumbnail(ui: *Ui, thumb: w.Thumb, width: f32, dim: bool) Ui.Error!void {
    const t = &ui.theme;
    const fade: u32 = if (dim) 0x90000000 else 0xff000000;
    const grey: []const u32 = switch (thumb) {
        .mask => |m| blk: {
            const out = try ui.arena().alloc(u32, m.values.len);
            for (m.values, out) |v, *d| {
                const c: u32 = v;
                d.* = fade | c << 16 | c << 8 | c;
            }
            break :blk out;
        },
        else => &.{},
    };
    try ui.leaf(.none, .{ .width = .px(width), .height = .fill, .paint = try ui.paintWith(Thumb, .{ .thumb = thumb, .grey = grey, .edge = t.text_off, .width = width }, paintThumb) });
}

fn paintThumb(v: *const Thumb, p: *Ui.Painter, a: Ui.Rect) Allocator.Error!void {
    const tw: f32 = @min(v.width, a.w);
    const th: f32 = @round(tw * thumb_h / thumb_w);
    var box: Ui.Rect = .{ .x = @round(a.x + (a.w - tw) / 2), .y = @round(a.y + (a.h - th) / 2), .w = tw, .h = th };
    switch (v.thumb) {
        .none => return,
        .whole => try p.rect(box, 0xffffffff, 3, 0),
        .part => {
            try p.rect(box, 0xff101010, 3, 0);
            try p.rect(.{ .x = box.x + tw * 0.27, .y = box.y + th * 0.2, .w = tw * 0.46, .h = th * 0.6 }, 0xff909090, th * 0.3, 0);
        },
        .mask => |m| {
            const aspect = @as(f32, @floatFromInt(m.width)) / @as(f32, @floatFromInt(@max(m.height, 1)));
            const bw = @round(@min(box.w, box.h * aspect));
            const bh = @round(@min(box.h, box.w / aspect));
            box = .{ .x = @round(box.x + (box.w - bw) / 2), .y = @round(box.y + (box.h - bh) / 2), .w = bw, .h = bh };
            try p.image(box, m.width, m.height, v.grey);
        },
    }
    try p.rect(box, v.edge, 3, 1);
}

/// An arrow to the right: goes to the layer.
fn paintGoTo(p: *Ui.Painter, a: Ui.Rect, color: u32) Allocator.Error!void {
    const cx = @round(a.x + a.w / 2);
    const cy = @round(a.y + a.h / 2);
    try p.line(.{ .x = cx - 5, .y = cy }, .{ .x = cx + 4, .y = cy }, 1.4, color);
    try p.line(.{ .x = cx + 1, .y = cy - 3 }, .{ .x = cx + 4, .y = cy }, 1.4, color);
    try p.line(.{ .x = cx + 4, .y = cy }, .{ .x = cx + 1, .y = cy + 3 }, 1.4, color);
}

const Row = struct { divider: u32, stripe: u32 };

/// A row's line under it, and the accent bar down an unfolded one.
fn paintRow(v: *const Row, p: *Ui.Painter, a: Ui.Rect) Allocator.Error!void {
    if (v.stripe >> 24 != 0) try p.rect(.{ .x = a.x, .y = a.y, .w = w.focus_edge, .h = a.h }, v.stripe, 0, 0);
    try p.rect(.{ .x = a.x, .y = a.y + a.h - 1, .w = a.w, .h = 1 }, v.divider, 0, 0);
}
