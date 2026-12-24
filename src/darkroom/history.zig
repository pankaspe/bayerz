//! The sidebar's History tab: the variants of the edit, what "before" shows, the snapshots and
//! the changes, the latest on top. A click on a change goes back (or forward again) to it; the
//! next change made drops what came after. A snapshot is a point of the history pinned: it can
//! be what "before" shows, or start a variant. Before/after, snapshots and variants are one
//! idea: a point of the edit to compare against. Ctrl+Z undoes, Ctrl+Shift+Z or Ctrl+Y redoes.
//! The pointer resting on a change, a snapshot or a variant (or the focus moved there with the
//! keys) shows the photo as it was there, until it leaves.
//! Ctrl+Shift+C copies the photo's edit (or the tab's button), Ctrl+Shift+V pastes it on the
//! photo shown, one change.

const std = @import("std");
const Allocator = std.mem.Allocator;
const bz_ui = @import("bz_ui");
const modules = @import("bz_modules");
const pipe = @import("bz_pipe");
const bz_edit = @import("bz_edit");
const Document = @import("Document.zig");
const own_presets = @import("own_presets.zig");
const words = @import("words.zig");
const sidebar = @import("sidebar.zig");
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Str = bz_ui.Str;
const w = bz_ui.widgets;
const Variant = bz_edit.Variant;
const Name = Document.Name;

/// What the tab (or a key) asks of the document, done once the sidebar is drawn.
pub const Action = union(enum) {
    undo,
    redo,
    /// The point after this many entries.
    go_to: usize,
    /// A point pinned (null: the edit as it is now).
    pin: ?usize,
    unpin: usize,
    /// A variant from a snapshot.
    promote: usize,
    compare: Document.Compare,
    new_variant,
    select: Name,
    delete: Name,
    rename: struct { from: Name, to: Name },
    /// A snapshot named (empty: back to its number).
    name_snapshot: struct { index: usize, to: Name },
    /// The edit copied, to paste on other photos.
    copy,
    /// The edit copied pasted on this photo.
    paste,
};

/// The edit copied, kept by the program for every photo.
pub const Clipboard = ?Document.Copied;

/// What is being named.
pub const Renaming = union(enum) { variant: Name, snapshot: usize };

/// What the tab keeps from frame to frame.
pub const State = struct {
    /// The variant or snapshot whose name is being typed, and the line typed.
    renaming: ?Renaming = null,
    typed: w.Edit = .{},
    /// The name's field takes the focus in the next frame.
    focus_name: bool = false,
    /// What the last action could not do, with the name it is about.
    note: ?Str = null,
    note_name: Name = .{},
    /// The row under the pointer (or focused by the keys), since when, and what is looked at:
    /// the program takes `peek` each frame, the tab says it again while it is shown.
    over: ?Document.Peek = null,
    over_since: u64 = 0,
    peek: ?Document.Peek = null,
    peek_last: ?Document.Peek = null,

    /// The point to look at now, `over` the row pointed at in this frame: once the pointer has
    /// rested, then from row to row almost at once; none as soon as it leaves the rows.
    fn look(st: *State, ui: *Ui, over: ?Document.Peek) void {
        const was = st.peek_last;
        if (!Document.Peek.eql(st.over, over)) {
            st.over = over;
            st.over_since = ui.now;
        }
        st.peek = if (over == null) null else blk: {
            const wait: u64 = if (was == null) peek_ns else peek_next_ns;
            if (ui.now -| st.over_since >= wait) break :blk over;
            ui.wakeAt(st.over_since + wait);
            break :blk was;
        };
        st.peek_last = st.peek;
        if (!Document.Peek.eql(was, st.peek)) ui.requestFrame();
    }

    /// Starts typing a new name for variant `name`.
    pub fn rename(st: *State, name: []const u8) void {
        st.renaming = .{ .variant = .of(name) };
        st.typed = .{};
        st.typed.set(name);
        st.focus_name = true;
    }

    /// Starts typing a name for snapshot `index`, from the one it has.
    pub fn nameSnapshot(st: *State, index: usize, name: []const u8) void {
        st.renaming = .{ .snapshot = index };
        st.typed = .{};
        st.typed.set(name);
        st.focus_name = true;
    }
};

/// Does `a` to `doc`, `clip` holding what is copied. What it cannot do is said under the
/// variants (`State.note`); a locked edit, or nothing to undo, is no news.
pub fn apply(st: *State, doc: *Document, clip: *Clipboard, a: Action) Allocator.Error!void {
    st.note = null;
    var buf: [pipe.max_name + 8]u8 = undefined;
    switch (a) {
        .undo => doc.undo() catch |err| return quiet(err),
        .redo => doc.redo() catch |err| return quiet(err),
        .go_to => |n| doc.goTo(n) catch |err| return quiet(err),
        .pin => |n| doc.pin(n) catch |err| return fail(st, err, ""),
        .unpin => |i| doc.unpin(i) catch |err| return quiet(err),
        .promote => |i| {
            const name = doc.promote(i, &buf) catch |err| return fail(st, err, "");
            st.rename(name);
        },
        .new_variant => {
            const name = doc.newVariant(&buf) catch |err| return fail(st, err, "");
            st.rename(name);
        },
        .compare => |c| doc.compareWith(c),
        .select => |n| doc.selectVariant(n.slice()) catch |err| return fail(st, err, n.slice()),
        .delete => |n| doc.deleteVariant(n.slice()) catch |err| return fail(st, err, n.slice()),
        .rename => |r| doc.renameVariant(r.from.slice(), r.to.slice()) catch |err| return fail(st, err, r.to.slice()),
        .name_snapshot => |r| doc.nameSnapshot(r.index, r.to.slice()) catch |err| return quiet(err),
        .copy => {
            const c = try doc.copy();
            if (clip.*) |*old| old.deinit(doc.gpa);
            clip.* = c;
        },
        .paste => {
            // The tab says nothing is copied.
            const c = if (clip.*) |*c| c else return;
            if (!(doc.paste(c) catch |err| return quiet(err))) st.note = .history_same;
        },
    }
}

fn quiet(err: anyerror) Allocator.Error!void {
    if (err == error.OutOfMemory) return error.OutOfMemory;
}

fn fail(st: *State, err: anyerror, name: []const u8) Allocator.Error!void {
    st.note = switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.TooMany => .history_too_many,
        error.Exists => .history_name_taken,
        error.InvalidName => .history_rename_hint,
        else => null,
    };
    st.note_name = .of(name);
}

/// Ctrl+Z undoes, Ctrl+Shift+Z and Ctrl+Y redo, Ctrl+Shift+C copies the edit and Ctrl+Shift+V
/// pastes it, unless something is typed.
pub fn keys(ui: *Ui, action: *?Action) void {
    if (ui.typing()) return;
    const k = ui.peekKey() orelse return;
    if (k.action == .release or !k.mods.ctrl or k.mods.alt) return;
    action.* = switch (k.key) {
        .z => if (k.mods.shift) .redo else .undo,
        .y => if (k.mods.shift) return else .redo,
        .c => if (k.mods.shift) .copy else return,
        .v => if (k.mods.shift) .paste else return,
        else => return,
    };
    ui.consumeKey();
    ui.requestFrame();
}

const row_height = 26;
/// The pointer rests this long on a row before the photo shows it; on the next one, this long.
const peek_ns = 200 * std.time.ns_per_ms;
const peek_next_ns = 60 * std.time.ns_per_ms;

/// Whether row `rid` is pointed at (first) or focused by the keys, nothing being held.
fn looked(ui: *const Ui, rid: Id, peek: Document.Peek, over: *?Document.Peek) void {
    if (ui.active != .none and ui.active != rid) return;
    if (ui.pointerOver(rid)) {
        over.* = peek;
    } else if (over.* == null and ui.interaction(rid).focus_visible) over.* = peek;
}

/// What a point looked at is called: the change that led there, the snapshot, the variant.
pub fn peekName(ui: *Ui, doc: *const Document, p: Document.Peek) Ui.Error![]const u8 {
    const v = doc.sidecar.active();
    return switch (p) {
        .step => |n| blk: {
            if (n == 0 or n > v.history.items.len) break :blk ui.say(startWord(v));
            const d = try describe(ui, v.history.items[n - 1].op);
            const title = try ui.resolve(d.title);
            const detail = try ui.resolve(d.detail orelse break :blk title);
            break :blk try ui.print("{s} {s}", .{ title, detail });
        },
        .snapshot => |k| if (k < v.snapshots.items.len) snapshotName(ui, v, k) else "",
        .variant => |*n| ui.arena().dupe(u8, n.slice()),
    };
}

/// The tab's content, in the panel under the sidebar's tabs, `clip` what is copied. What a
/// click asks is put in `action`.
pub fn tab(ui: *Ui, id: Id, st: *State, action: *?Action, doc: *const Document, clip: *const Clipboard) Ui.Error!void {
    const t = &ui.theme;
    const scroll_id = Id.from(id, @src(), 0);
    const sc = try w.scroll(ui, scroll_id, .{ .padding = .{ .bottom = 12 } });
    if (doc.locked) |why| try note(ui, try ui.format(.sidebar_read_only, &.{why}), t.text);
    if (doc.unsaved) |why| try note(ui, try ui.format(.sidebar_save_failed, &.{why}), t.text);
    try copyPaste(ui, id, action, doc, clip);
    var over: ?Document.Peek = null;
    try variants(ui, id, st, action, doc, &over);
    if (st.note) |n| try note(ui, try ui.format(n, &.{st.note_name.slice()}), t.text_dim);
    try before(ui, id, action, doc);
    try snapshots(ui, id, st, action, doc, &over);
    try changes(ui, id, scroll_id, action, doc, &over);
    try sc.end();
    st.look(ui, over);
    // What it asks changes what is shown.
    if (action.* != null or st.focus_name) ui.requestFrame();
}

/// Copy and paste of the whole edit, and what is copied.
fn copyPaste(ui: *Ui, id: Id, action: *?Action, doc: *const Document, clip: *const Clipboard) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 10 }, .gap = 8 });
    const copy_id = Id.from(id, @src(), 0);
    if (try w.button(ui, copy_id, .{ .str = .history_copy }, .{})) action.* = .copy;
    try w.tooltip(ui, copy_id, try w.withKey(ui, .{ .str = .tip_copy_edit }, try ui.format(.shortcut_ctrl_shift, &.{"C"})));
    const paste_id = Id.from(id, @src(), 0);
    const can = clip.* != null and doc.locked == null;
    if (try w.button(ui, paste_id, .{ .str = .history_paste }, .{ .enabled = can })) action.* = .paste;
    try w.tooltip(ui, paste_id, try w.withKey(ui, .{ .str = .tip_paste_edit }, try ui.format(.shortcut_ctrl_shift, &.{"V"})));
    ui.close();
    const line: Ui.Label = if (clip.*) |*c| try ui.format(.history_copied, &.{c.from()}) else .{ .str = .history_nothing_copied };
    try note(ui, line, t.text_dim);
}

fn note(ui: *Ui, line: Ui.Label, color: u32) Ui.Error!void {
    try ui.open(.none, .{ .width = .fill, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 8 } });
    try ui.textIn(.none, line, .{ .size = ui.theme.small_size, .color = color }, .{ .width = .fill, .clip = true });
    ui.close();
}

/// A section's heading, with an icon button at its right when given: true when clicked.
fn heading(ui: *Ui, label: Str, button: ?struct { id: Id, paint: w.IconPaintFn, tip: Str }) Ui.Error!bool {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .height = .px(row_height + 8), .padding = .{ .left = w.module_pad, .right = 6, .top = 8 }, .align_y = .center });
    try ui.textIn(.none, .{ .str = label }, .{ .size = t.small_size, .weight = .semibold, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    const clicked = if (button) |b| try w.iconButton(ui, b.id, b.paint, .{ .tip = .{ .str = b.tip } }) else false;
    ui.close();
    return clicked;
}

fn variants(ui: *Ui, id: Id, st: *State, action: *?Action, doc: *const Document, over: *?Document.Peek) Ui.Error!void {
    const t = &ui.theme;
    const s = &doc.sidecar;
    const editable = doc.locked == null;
    if (try heading(ui, .history_variants, if (editable) .{ .id = Id.from(id, @src(), 0), .paint = w.paintPlus, .tip = .tip_new_variant } else null)) action.* = .new_variant;
    const many = s.variants.items.len > 1;
    for (s.variants.items, 0..) |v, i| {
        const rid = Id.from(id, @src(), std.hash.Wyhash.hash(0, v.name));
        const current = i == s.current;
        const r = try w.listRow(ui, rid, .{ .selected = current });
        if (!current) looked(ui, rid, .{ .variant = .of(v.name) }, over);
        const renaming = if (st.renaming) |n| n == .variant and std.mem.eql(u8, n.variant.slice(), v.name) else false;
        if (renaming) {
            const fid = Id.from(rid, @src(), 0);
            if (st.focus_name) {
                ui.setFocus(fid);
                st.focus_name = false;
            }
            if (try w.textField(ui, fid, &st.typed, .{ .height = row_height - 4 })) |done| {
                st.renaming = null;
                if (done and st.typed.len > 0 and !std.mem.eql(u8, st.typed.slice(), v.name)) {
                    action.* = .{ .rename = .{ .from = .of(v.name), .to = .of(st.typed.slice()) } };
                }
            }
        } else {
            try ui.textIn(.none, .{ .data = v.name }, .{ .size = t.text_size, .weight = if (current) .semibold else .regular, .color = t.text }, .{ .width = .fill, .clip = true });
        }
        const compared = switch (doc.compare) {
            .variant => |n| std.mem.eql(u8, n.slice(), v.name),
            else => false,
        };
        if (compared) try w.iconMark(ui, w.paintBefore, t.text_dim, .{});
        if (editable and many and r.live and !renaming) {
            if (try w.iconButton(ui, Id.from(rid, @src(), 0), w.paintDelete, .{ .tip = .{ .str = .tip_delete_variant } })) action.* = .{ .delete = .of(v.name) };
        }
        r.end();
        if (renaming) continue;
        if (r.double and editable) {
            st.rename(v.name);
        } else if (r.clicked and !current) action.* = .{ .select = .of(v.name) };
        if (try w.contextMenu(ui, rid)) |m_| {
            var m = m_;
            if (compared) {
                if (try m.item(.{ .str = .menu_compare_unedited }, .{})) action.* = .{ .compare = .original };
            } else if (try m.item(.{ .str = .menu_compare }, .{ .enabled = !current })) action.* = .{ .compare = .{ .variant = .of(v.name) } };
            try m.separator();
            if (try m.item(.{ .str = .menu_rename }, .{ .enabled = editable })) st.rename(v.name);
            if (try m.item(.{ .str = .menu_delete }, .{ .enabled = editable and many })) action.* = .{ .delete = .of(v.name) };
            m.end();
        }
    }
}

/// What "before" shows, chosen in a list: the photo unedited, a snapshot, another variant.
fn before(ui: *Ui, id: Id, action: *?Action, doc: *const Document) Ui.Error!void {
    const t = &ui.theme;
    const s = &doc.sidecar;
    const snaps = s.active().snapshots.items.len;
    const labels = try ui.arena().alloc(Ui.Label, 1 + snaps + s.variants.items.len);
    var choices = try ui.arena().alloc(Document.Compare, labels.len);
    labels[0] = .{ .str = .history_unedited };
    choices[0] = .original;
    var n: usize = 1;
    var selected: usize = 0;
    for (0..snaps) |k| {
        labels[n] = .{ .data = try snapshotName(ui, s.active(), k) };
        choices[n] = .{ .snapshot = k };
        if (doc.compare == .snapshot and doc.compare.snapshot == k) selected = n;
        n += 1;
    }
    for (s.variants.items, 0..) |v, i| {
        if (i == s.current) continue;
        labels[n] = try ui.format(.history_variant_before, &.{v.name});
        choices[n] = .{ .variant = .of(v.name) };
        if (doc.compare == .variant and std.mem.eql(u8, doc.compare.variant.slice(), v.name)) selected = n;
        n += 1;
    }
    try ui.open(.none, .{ .width = .fill, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 10 }, .align_y = .center, .gap = 8 });
    try ui.textIn(.none, .{ .str = .history_before }, .{ .size = t.text_size, .color = t.text }, .{ .width = .px(64) });
    if (try w.dropdown(ui, Id.from(id, @src(), 0), labels[0..n], &selected, .{})) action.* = .{ .compare = choices[selected] };
    ui.close();
}

/// What snapshot `k` of `v` is called: its name, or its number.
pub fn snapshotName(ui: *Ui, v: *const Variant, k: usize) Ui.Error![]const u8 {
    const name = v.snapshots.items[k].name;
    if (name.len != 0) return name;
    return ui.resolve(try ui.format(.history_snapshot, &.{try ui.print("{d}", .{k + 1})}));
}

fn snapshots(ui: *Ui, id: Id, st: *State, action: *?Action, doc: *const Document, over: *?Document.Peek) Ui.Error!void {
    const t = &ui.theme;
    const v = doc.sidecar.active();
    if (v.snapshots.items.len == 0) return;
    const editable = doc.locked == null;
    _ = try heading(ui, .history_snapshots, null);
    for (v.snapshots.items, 0..) |sn, k| {
        const rid = Id.from(id, @src(), k);
        const compared = doc.compare == .snapshot and doc.compare.snapshot == k;
        const r = try w.listRow(ui, rid, .{});
        looked(ui, rid, .{ .snapshot = k }, over);
        const renaming = if (st.renaming) |n| n == .snapshot and n.snapshot == k else false;
        if (renaming) {
            const fid = Id.from(rid, @src(), 0);
            if (st.focus_name) {
                ui.setFocus(fid);
                st.focus_name = false;
            }
            if (try w.textField(ui, fid, &st.typed, .{ .accept = w.labelChar, .height = row_height - 4 })) |done| {
                st.renaming = null;
                const typed = std.mem.trim(u8, st.typed.slice(), " ");
                if (done and !std.mem.eql(u8, typed, sn.name)) action.* = .{ .name_snapshot = .{ .index = k, .to = .of(typed) } };
            }
        } else {
            const where: ?Ui.Label = if (sn.step) |step| (if (step == 0) .{ .str = startWord(v) } else (try describe(ui, v.history.items[step - 1].op)).title) else null;
            try ui.textIn(.none, .{ .data = try snapshotName(ui, v, k) }, .{ .size = t.text_size, .color = t.text }, .{ .clip = true });
            if (where) |l| {
                try ui.leaf(.none, .{ .width = .px(4) });
                try ui.textIn(.none, l, .{ .size = t.text_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
            } else try ui.leaf(.none, .{ .width = .fill });
        }
        if (compared) try w.iconMark(ui, w.paintBefore, t.text_dim, .{});
        if (r.live and editable and !renaming) {
            if (try w.iconButton(ui, Id.from(rid, @src(), 0), w.paintPlus, .{ .tip = .{ .str = .tip_promote } })) action.* = .{ .promote = k };
            if (try w.iconButton(ui, Id.from(rid, @src(), 0), w.paintDelete, .{ .tip = .{ .str = .tip_unpin } })) action.* = .{ .unpin = k };
        }
        r.end();
        if (renaming) continue;
        if (r.double and editable) {
            st.nameSnapshot(k, sn.name);
            // Its first click changed "before": back as it was.
            action.* = .{ .compare = if (compared) .original else .{ .snapshot = k } };
        } else if (r.clicked) action.* = .{ .compare = if (compared) .original else .{ .snapshot = k } };
        if (try w.contextMenu(ui, rid)) |m_| {
            var m = m_;
            if (compared) {
                if (try m.item(.{ .str = .menu_compare_unedited }, .{})) action.* = .{ .compare = .original };
            } else if (try m.item(.{ .str = .menu_compare }, .{})) action.* = .{ .compare = .{ .snapshot = k } };
            if (try m.item(.{ .str = .menu_promote }, .{ .enabled = editable })) action.* = .{ .promote = k };
            if (try m.item(.{ .str = .menu_rename }, .{ .enabled = editable })) st.nameSnapshot(k, sn.name);
            try m.separator();
            if (try m.item(.{ .str = .menu_unpin }, .{ .enabled = editable })) action.* = .{ .unpin = k };
            m.end();
        }
    }
}

/// The word of the history's first point: the photo unedited, or the changes merged into the
/// base.
fn startWord(v: *const Variant) Str {
    return if (v.base.instances.items.len == 0 and v.base.masks.items.len == 0) .history_start else .history_start_folded;
}

/// The changes, the latest on top, down to the start; only the rows in view (and a few more)
/// are written.
fn changes(ui: *Ui, id: Id, scroll_id: Id, action: *?Action, doc: *const Document, over: *?Document.Peek) Ui.Error!void {
    const t = &ui.theme;
    const v = doc.sidecar.active();
    const editable = doc.locked == null;
    const at = v.inEffect();
    if (try heading(ui, .history_changes, if (editable) .{ .id = Id.from(id, @src(), 0), .paint = w.paintPin, .tip = .tip_pin_now } else null)) action.* = .{ .pin = null };
    if (doc.outside) {
        const r = try w.listRow(ui, Id.from(id, @src(), 0), .{ .selected = true });
        try ui.textIn(.none, .{ .str = .history_outside }, .{ .size = t.text_size, .color = t.text }, .{ .width = .fill, .clip = true });
        r.end();
    }
    const count = v.history.items.len + 1;
    const list_id = Id.from(id, @src(), 0);
    var first: usize = 0;
    var last: usize = @min(count, 64);
    if (ui.interaction(scroll_id).rect) |view| if (ui.interaction(list_id).rect) |list| {
        const margin = 8;
        const top = @max(view.y - list.y, 0) / row_height;
        const bottom = @max(view.y + view.h - list.y, 0) / row_height;
        first = @min(@as(usize, @intFromFloat(top)) -| margin, count);
        last = @min(@as(usize, @intFromFloat(@ceil(bottom))) + margin, count);
        if (last < first) last = first;
    };
    try ui.open(list_id, .{ .width = .fill, .direction = .column });
    if (first > 0) try ui.leaf(.none, .{ .width = .fill, .height = .px(@as(f32, @floatFromInt(first)) * row_height) });
    for (first..last) |j| {
        // Row j shows the point after `step` entries: the latest first, the start last.
        const step = count - 1 - j;
        const rid = Id.from(list_id, @src(), step);
        const undone = step > at;
        const pinned = v.pinnedAt(step);
        const r = try w.listRow(ui, rid, .{ .selected = step == at and !doc.outside });
        looked(ui, rid, .{ .step = step }, over);
        const color = if (undone) t.text_off else t.text;
        if (step == 0) {
            try ui.textIn(.none, .{ .str = startWord(v) }, .{ .size = t.text_size, .color = color }, .{ .width = .fill, .clip = true });
        } else {
            const d = try describe(ui, v.history.items[step - 1].op);
            try ui.textIn(.none, d.title, .{ .size = t.text_size, .color = color }, .{ .clip = true });
            if (d.detail) |detail| {
                try ui.leaf(.none, .{ .width = .px(4) });
                try ui.textIn(.none, detail, .{ .size = t.text_size, .color = if (undone) t.text_off else t.text_dim }, .{ .width = .fill, .clip = true });
            } else try ui.leaf(.none, .{ .width = .fill });
        }
        if (pinned) |k| {
            if (editable and try w.iconButton(ui, Id.from(rid, @src(), 0), w.paintPin, .{ .tip = .{ .str = .tip_unpin }, .accent = true })) action.* = .{ .unpin = k };
            if (!editable) try w.iconMark(ui, w.paintPin, t.accent, .{});
        } else if (r.live and editable) {
            if (try w.iconButton(ui, Id.from(rid, @src(), 0), w.paintPin, .{ .tip = .{ .str = .tip_pin } })) action.* = .{ .pin = step };
        }
        r.end();
        if (r.clicked and editable) action.* = .{ .go_to = step };
        if (try w.contextMenu(ui, rid)) |m_| {
            var m = m_;
            if (try m.item(.{ .str = .menu_go_here }, .{ .enabled = editable and (step != at or doc.outside) })) action.* = .{ .go_to = step };
            if (pinned) |k| {
                if (try m.item(.{ .str = .menu_unpin }, .{ .enabled = editable })) action.* = .{ .unpin = k };
            } else if (try m.item(.{ .str = .menu_pin }, .{ .enabled = editable })) action.* = .{ .pin = step };
            m.end();
        }
    }
    if (last < count) try ui.leaf(.none, .{ .width = .fill, .height = .px(@as(f32, @floatFromInt(count - last)) * row_height) });
    ui.close();
}

/// A change in words: what it changed (a module, a mask, a preset) and how.
pub const Description = struct { title: Ui.Label, detail: ?Ui.Label = null };

pub fn describe(ui: *Ui, op: Variant.Op) Ui.Error!Description {
    switch (op) {
        .set => |text| {
            const eq = std.mem.indexOfScalar(u8, text, '=') orelse return .{ .title = .{ .data = text } };
            const value = text[eq + 1 ..];
            const on: Str = if (std.mem.eql(u8, value, "true")) .change_on else .change_off;
            if (modules.Edit.parseEvery(text[0..eq])) |id| return .{ .title = try ui.format(.instance_every, &.{ui.say(words.module(id))}), .detail = .{ .str = on } };
            const key = modules.Edit.parseKey(text[0..eq], null) catch return .{ .title = .{ .data = text } };
            const title = try instanceTitle(ui, key);
            if (std.mem.eql(u8, key.field, pipe.label_field)) {
                if (value.len == 0) return .{ .title = title, .detail = .{ .str = .change_label_removed } };
                return .{ .title = title, .detail = try ui.format(.change_label, &.{value}) };
            }
            if (std.mem.eql(u8, key.field, pipe.enabled_field)) {
                return .{ .title = title, .detail = .{ .str = if (std.mem.eql(u8, value, "true")) .change_on else .change_off } };
            }
            const info = modules.info(key.module);
            for (info.fields, 0..) |f, k| if (std.mem.eql(u8, f.name, key.field)) {
                const shown: []const u8 = switch (f.kind) {
                    .float => |r| blk: {
                        const v = std.fmt.parseFloat(f32, value) catch break :blk value;
                        const digits = sidebar.precisionOf(r.min, r.max);
                        const sign: []const u8 = if (r.min < 0 and r.max > 0 and sidebar.rounded(v, digits) > 0) "+" else "";
                        const unit = if (words.unit(f.unit)) |u| ui.say(u) else "";
                        const number = switch (digits) {
                            inline 0...2 => |d| try ui.number("{d:." ++ std.fmt.comptimePrint("{d}", .{d}) ++ "}", .{sidebar.rounded(v, d)}),
                            else => value,
                        };
                        break :blk try ui.print("{s}{s}{s}{s}", .{ sign, number, if (unit.len > 0) " " else "", unit });
                    },
                    .boolean => ui.say(if (std.mem.eql(u8, value, "true")) .change_yes else .change_no),
                    .choice => |c| blk: {
                        for (c.names, 0..) |n, j| if (std.mem.eql(u8, n, value)) break :blk ui.say(words.choices(key.module, k)[j]);
                        break :blk value;
                    },
                };
                const param = ui.say(words.param(key.module, k));
                // "Exposure +0.50 EV", not "Exposure Exposure +0.50 EV".
                if (key.instance.len == 0 and std.mem.eql(u8, param, ui.say(words.module(key.module)))) return .{ .title = title, .detail = .{ .data = shown } };
                return .{ .title = title, .detail = try ui.format(.change_value, &.{ param, shown }) };
            };
            return .{ .title = title, .detail = .{ .data = value } };
        },
        .reset => |k| return .{ .title = try keyTitle(ui, k), .detail = .{ .str = .change_reset } },
        .remove => |k| return .{ .title = try keyTitle(ui, k), .detail = .{ .str = .change_removed } },
        .mask => |m| return .{ .title = try keyTitle(ui, m.instance), .detail = .{ .str = .change_mask } },
        .named_mask => |m| return .{ .title = try ui.format(.change_named_mask, &.{m.name}) },
        .rename_mask => |m| return .{ .title = try ui.format(.change_mask_renamed, &.{ m.name, m.to }) },
        .delete_mask => |name| return .{ .title = try ui.format(.change_mask_deleted, &.{name}) },
        .detach_mask => |m| return .{ .title = try keyTitle(ui, m.instance), .detail = try ui.format(.change_mask_detached, &.{m.name}) },
        .spot => |m| return .{ .title = .{ .str = .module_retouch }, .detail = try ui.format(if (m.spot == null) .change_spot_removed else .change_spot, &.{try ui.print("{d}", .{m.index + 1})}) },
        .preset => |p| {
            // A module's own preset: the instance, and the level.
            if (p.edit.instances.items.len == 1 and p.edit.masks.items.len == 0) if (std.meta.stringToEnum(modules.Level, p.name)) |level| {
                const i = p.edit.instances.items[0];
                return .{ .title = try instanceTitle(ui, .{ .module = i.id(), .instance = i.name, .field = "" }), .detail = try ui.format(.change_preset_level, &.{ui.say(words.preset(level))}) };
            };
            // One of the person's own presets.
            if (p.edit.instances.items.len == 1) if (try own_presets.entryWords(ui, p.name)) |how| {
                const i = p.edit.instances.items[0];
                return .{ .title = try instanceTitle(ui, .{ .module = i.id(), .instance = i.name, .field = "" }), .detail = how };
            };
            // An equalizer's nodes or look: the instance, and which.
            if (p.edit.instances.items.len == 1 and p.edit.masks.items.len == 0 and p.edit.instances.items[0].id() == .colour_equalizer) {
                const i = p.edit.instances.items[0];
                const title = try instanceTitle(ui, .{ .module = i.id(), .instance = i.name, .field = "" });
                if (std.mem.eql(u8, p.name, sidebar.curves_entry)) return .{ .title = title, .detail = .{ .str = .change_curves } };
                const look: []const u8 = if (modules.colour_equalizer.lookNamed(p.name) != null) ui.say(sidebar.lookWord(p.name)) else ui.say(.ceq_look_none);
                return .{ .title = title, .detail = try ui.format(.change_look, &.{look}) };
            }
            // A grading's wheels, zones, photo drag or look.
            if (p.edit.instances.items.len == 1 and p.edit.masks.items.len == 0 and p.edit.instances.items[0].id() == .colour_grading) {
                const i = p.edit.instances.items[0];
                const title = try instanceTitle(ui, .{ .module = i.id(), .instance = i.name, .field = "" });
                if (std.mem.eql(u8, p.name, sidebar.tint_entry)) return .{ .title = title, .detail = .{ .str = .change_tint } };
                if (std.mem.eql(u8, p.name, sidebar.grade_entry)) return .{ .title = title, .detail = .{ .str = .change_grade } };
                if (std.mem.eql(u8, p.name, sidebar.zones_entry)) return .{ .title = title, .detail = .{ .str = .cg_zones } };
                if (std.mem.eql(u8, p.name, "match_camera")) return .{ .title = title, .detail = .{ .str = .change_match_camera } };
                if (std.mem.eql(u8, p.name, "match_photo")) return .{ .title = title, .detail = .{ .str = .change_match_photo } };
                const look: []const u8 = if (modules.colour_grading.lookNamed(p.name) != null) ui.say(sidebar.gradingLookWord(p.name)) else ui.say(.ceq_look_none);
                return .{ .title = title, .detail = try ui.format(.change_look, &.{look}) };
            }
            // A black and white's colours or look.
            if (p.edit.instances.items.len == 1 and p.edit.masks.items.len == 0 and p.edit.instances.items[0].id() == .black_white) {
                const i = p.edit.instances.items[0];
                const title = try instanceTitle(ui, .{ .module = i.id(), .instance = i.name, .field = "" });
                if (std.mem.eql(u8, p.name, sidebar.bw_colours_entry)) return .{ .title = title, .detail = .{ .str = .change_bw_colours } };
                if (std.mem.eql(u8, p.name, sidebar.bw_adjust_entry)) return .{ .title = title, .detail = .{ .str = .change_bw_adjust } };
                if (modules.black_white.lookNamed(p.name) != null) return .{ .title = title, .detail = try ui.format(.change_look, &.{ui.say(sidebar.bwLookWord(p.name))}) };
            }
            // A graduated density's line, a vignette's oval moved on the photo; a crop drawn.
            if (p.edit.instances.items.len == 1 and p.edit.masks.items.len == 0) {
                const i = p.edit.instances.items[0];
                const what: ?Str = if (i.id() == .graduated_density and std.mem.eql(u8, p.name, sidebar.line_entry))
                    .change_line
                else if (i.id() == .vignette and std.mem.eql(u8, p.name, sidebar.oval_entry))
                    .change_oval
                else if (i.id() == .crop and std.mem.eql(u8, p.name, sidebar.crop_entry))
                    .change_crop
                else if (i.id() == .crop and std.mem.eql(u8, p.name, sidebar.level_entry))
                    .change_straighten
                else
                    null;
                if (what) |str| return .{ .title = try instanceTitle(ui, .{ .module = i.id(), .instance = i.name, .field = "" }), .detail = .{ .str = str } };
            }
            // A local contrast's look.
            if (p.edit.instances.items.len == 1 and p.edit.masks.items.len == 0 and p.edit.instances.items[0].id() == .local_contrast) if (modules.local_contrast.lookNamed(p.name) != null) {
                const i = p.edit.instances.items[0];
                const title = try instanceTitle(ui, .{ .module = i.id(), .instance = i.name, .field = "" });
                return .{ .title = title, .detail = try ui.format(.change_look, &.{ui.say(sidebar.contrastLookWord(p.name))}) };
            };
            return .{ .title = try ui.format(.change_preset, &.{p.name}) };
        },
        .paste => |p| return .{ .title = try ui.format(.change_pasted, &.{p.from}) },
        .replace => return .{ .title = .{ .str = .history_outside } },
    }
}

fn keyTitle(ui: *Ui, text: []const u8) Ui.Error!Ui.Label {
    const key = modules.Edit.parseKey(text, null) catch return .{ .data = text };
    return instanceTitle(ui, key);
}

fn instanceTitle(ui: *Ui, key: modules.Edit.Key) Ui.Error!Ui.Label {
    if (key.instance.len == 0) return .{ .str = words.module(key.module) };
    return ui.format(.instance_named, &.{ ui.say(words.module(key.module)), key.instance });
}
