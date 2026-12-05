//! The darkroom's one sidebar: the histogram on top, then the modules and the history (its own
//! file) as two tabs. The modules are listed in the order the picture goes through them, under the
//! heading of their section, each made from what
//! it declares: its switch in the header (none for one always on), a slider for a number, a
//! switch for a yes or no, side by side choices for an enum of two or three, a dropdown for
//! more; "advanced" parameters folded under their own header. Each instance of a repeatable
//! module is listed on its own; one the edit lacks shows its defaults, switched off, and is
//! added by the first change. The ↺ in a header puts the instance's values back to their
//! defaults (its switch and mask kept), a double click on a slider that value alone; each is one
//! change of the history, as is a turn of the wheel over a slider. The white balance has a picker: a click or a dragged area of the
//! photo taken as neutral; while it follows a preset, its temperature and tint show that
//! preset's light, and moving one starts from there. A module whose parameters are grouped
//! (AgX: input range, curve, look) shows each group under its name, with its own "advanced";
//! AgX's input range reads its white and black from the photo ("Auto range") and says how the
//! highlights are rebuilt, a row that leads to their module.

const std = @import("std");
const Allocator = std.mem.Allocator;
const bz_ui = @import("bz_ui");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");
const Document = @import("Document.zig");
const words = @import("words.zig");
const history = @import("history.zig");
const info_tab = @import("info.zig");
pub const Info = info_tab.Info;
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Str = bz_ui.Str;
const w = bz_ui.widgets;
const cv = bz_ui.canvas;

/// The scope atop the sidebar: which one, and the counts of the edit's preview once developed.
pub const Scope = struct {
    kind: *bz_ui.scopes.Kind,
    data: ?*const bz_ui.scopes.Data,
};

/// The edit copied, kept by the program for every photo.
pub const Clipboard = history.Clipboard;

pub const scope_height = 120;

const Preset = modules.white_balance.Preset;
const Picked = modules.white_balance.Picked;

/// The light of each white balance preset in one photo, as the sliders take it: what the
/// temperature and tint show while an instance follows that preset. Null where the photo
/// cannot say (no colour matrix); `custom` is the instance's own.
pub const Lights = std.EnumArray(Preset, ?Picked);

/// The camera's own exposure in `image`: the picture's own while the edit lacks it, where its
/// slider starts and returns.
pub fn cameraEv(image: raw.SensorImage) f32 {
    return std.math.clamp(@as(f32, @floatCast(image.color.baseline_exposure)), -10, 10);
}

/// The lights of `image`'s presets: once per photo (auto reads its samples).
pub fn lightsOf(gpa: Allocator, image: raw.SensorImage) Allocator.Error!Lights {
    var out: Lights = .initFill(null);
    for (std.enums.values(Preset)) |p| {
        if (p == .custom) continue;
        const tt = try kernels.white_point.temperatureTintOf(gpa, image, modules.plan.whiteOf(.{ .preset = p })) orelse continue;
        out.set(p, modules.white_balance.pickedOf(tt.kelvin, tt.tint));
    }
    return out;
}

/// What the sidebar keeps from frame to frame.
pub const Sidebar = struct {
    /// 0: the modules; 1: the history; 2: the file's info.
    tab: usize = 0,
    /// A control of the sidebar is held (a slider dragged): the photo follows it as it moves,
    /// and the change is recorded once it is let go. The program clears it before each frame.
    held: bool = false,
    /// The white balance instance whose picker last marked the photo.
    picker: ?Key = null,
    /// What its last pick said, shown under its button.
    note: ?Str = null,
    /// AgX's "Auto range" was pressed: the program reads the photo (`auto_range` holds the
    /// instance) and clears it.
    auto_range: ?Key = null,
    /// What the last auto range said, shown under its button.
    range_note: ?Str = null,
    /// A module to bring into view: its section and itself opened, the list scrolled to it.
    goto: ?modules.Id = null,
    /// The photo's presets' lights (`lightsOf`).
    lights: Lights = .initFill(null),
    /// The photo's own exposure as its camera gives it (`cameraEv`).
    camera_ev: f32 = 0,
    /// The changes made by this frame's controls, for `apply` once the sidebar is drawn: the
    /// document is only read while it is (a change replaces the edit being listed).
    changes: [max_changes]Queued = undefined,
    count: u8 = 0,
    /// What the History tab, or a key of the edit, asked this frame.
    action: ?history.Action = null,
    history: history.State = .{},

    pub const max_changes = 8;

    pub const Queued = struct {
        change: Document.Change,
        /// Recorded at once; else only shown, a control still held.
        record: bool,
        /// The instance named by the change's key back to its defaults (`Document.reset`).
        reset: bool = false,
    };

    /// The defaults of module `id`'s instance called `name` in this photo: the picture's own
    /// exposure starts from the camera's.
    pub fn defaultsOf(s: *const Sidebar, id: modules.Id, name: []const u8) modules.Params {
        var p = modules.defaults(id);
        if (id == .exposure and name.len == 0) p.exposure.ev = s.camera_ev;
        return p;
    }

    /// Instance `key` back to its defaults, queued.
    fn queueReset(s: *Sidebar, key: []const u8) void {
        if (s.count == max_changes) return;
        const change = Document.Change.init(key, "") catch return;
        s.changes[s.count] = .{ .change = change, .record = true, .reset = true };
        s.count += 1;
    }

    /// `KEY.field=value`, queued.
    fn queue(s: *Sidebar, key: []const u8, field_name: []const u8, value: []const u8, record: bool) void {
        if (s.count == max_changes) return;
        var buf: [Document.Change.max_text]u8 = undefined;
        const full = std.fmt.bufPrint(&buf, "{s}.{s}", .{ key, field_name }) catch return;
        const change = Document.Change.init(full, value) catch return;
        s.changes[s.count] = .{ .change = change, .record = record };
        s.count += 1;
    }

    /// Makes the queued changes to `doc`, in order: shown, and recorded unless a control is
    /// still held. A change the edit refuses (locked, a value out of range) is dropped and the
    /// control goes back to the edit's value.
    /// `clip` holds the edit copied, for every photo.
    pub fn apply(s: *Sidebar, doc: *Document, clip: *history.Clipboard) Allocator.Error!void {
        defer s.count = 0;
        for (s.changes[0..s.count]) |*q| {
            const r = if (q.reset) doc.reset(q.change.key()) else if (q.record) doc.change(q.change.key(), q.change.value()) else doc.set(q.change.key(), q.change.value());
            r catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {},
            };
        }
        const a = s.action orelse return;
        s.action = null;
        try history.apply(&s.history, doc, clip, a);
    }

    /// The keys of the edit (Ctrl+Z, Ctrl+Shift+Z, Ctrl+Y, Ctrl+Shift+C, Ctrl+Shift+V), whether
    /// the sidebar is shown or not;
    /// `apply` does what they ask.
    pub fn keys(s: *Sidebar, ui: *Ui) void {
        history.keys(ui, &s.action);
    }
};

/// An instance's key: `module` or `module:name`.
pub const Key = struct {
    buf: [2 * pipe.max_name + 1]u8 = undefined,
    len: u8 = 0,

    pub fn of(i: modules.Edit.Instance) Key {
        var k: Key = .{};
        var wr: std.Io.Writer = .fixed(&k.buf);
        modules.Edit.writeKey(i, &wr) catch unreachable; // a module's name and an instance's: 65 bytes at most
        k.len = @intCast(wr.end);
        return k;
    }

    pub fn slice(k: *const Key) []const u8 {
        return k.buf[0..k.len];
    }

    pub fn eql(a: Key, b: Key) bool {
        return std.mem.eql(u8, a.slice(), b.slice());
    }
};

/// The sidebar's content, filling the panel the caller opened (no padding across: modules span
/// it). The changes its controls make are queued: `Sidebar.apply` makes them once it is drawn.
pub fn sidebar(ui: *Ui, id: Id, s: *Sidebar, doc: *const Document, clip: *const history.Clipboard, c: *cv.Canvas, scope: Scope, file: Info) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
    defer ui.close();
    try ui.open(.none, .{ .width = .fill, .direction = .column, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 10, .bottom = 8 }, .gap = 8 });
    _ = try bz_ui.scopes.scope(ui, Id.from(id, @src(), 0), scope.kind, scope.data, .{ .height = scope_height });
    const labels = [_]Ui.Label{ .{ .str = .sidebar_modules }, .{ .str = .sidebar_history }, .{ .str = .sidebar_info } };
    _ = try w.segmented(ui, Id.from(id, @src(), 0), &labels, &s.tab, .{});
    ui.close();
    try ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = t.divider });

    if (s.tab == 1) return history.tab(ui, Id.from(id, @src(), 0), &s.history, &s.action, doc, clip);
    if (s.tab == 2) return info_tab.tab(ui, Id.from(id, @src(), 0), file);
    const scroll_id = Id.from(id, @src(), 0);
    if (s.goto) |g| {
        const target = moduleId(id, Key.of(.{ .name = "", .params = modules.defaults(g), .enabled = true }));
        if (try w.scrollTo(ui, scroll_id, target, 8)) s.goto = null;
    }
    const sc = try w.scroll(ui, scroll_id, .{ .padding = .{ .bottom = 12 } });
    if (doc.locked) |why| try note(ui, try ui.format(.sidebar_read_only, &.{why}), .{ .str = .sidebar_read_only_hint });
    if (doc.unsaved) |why| try note(ui, try ui.format(.sidebar_save_failed, &.{why}), null);
    try w.paragraphAligned(ui, Id.from(id, @src(), 0), .{ .str = .sidebar_order }, .{ .size = t.small_size, .color = t.text }, .{ .left = w.module_pad + 6, .right = w.module_pad + 6, .top = 12, .bottom = 6 }, .center);
    // How many of each section's modules are on, for its heading.
    const n_sections = std.enums.values(pipe.Section).len;
    var shown_in: [n_sections]u8 = @splat(0);
    var on_in: [n_sections]u8 = @splat(0);
    inline for (modules.list, 0..) |M, mi| {
        const info = modules.infos[mi];
        if (!(info.presence == .always and info.fields.len == 0)) {
            const k = @backingInt(info.section);
            shown_in[k] += 1;
            const id_ = @field(modules.Id, M.name);
            // What runs without the edit naming it counts while the edit lacks it.
            var on = info.implied() and doc.edit.find(id_, "") == null;
            for (doc.edit.instances.items) |inst| if (inst.id() == id_ and inst.enabled) {
                on = true;
            };
            if (on) on_in[k] += 1;
        }
    }
    var highlights: modules.highlights.Params = .{};
    for (doc.edit.instances.items) |inst| switch (inst.params) {
        .highlights => |p| highlights = p,
        else => {},
    };
    const extras: Extras = .{ .highlights = words.choices(.highlights, 0)[@backingInt(highlights.method)] };
    var first = true;
    var after_open = false;
    var last: ?pipe.Section = null;
    var folded = false;
    inline for (modules.list, 0..) |M, mi| {
        const info = modules.infos[mi];
        // A module always on with nothing to set (the demosaic) has nothing to show.
        if (!(info.presence == .always and info.fields.len == 0)) {
            if (last != info.section) {
                // Each section leads to the next.
                if (last != null) try divider(ui);
                last = info.section;
                const k = @backingInt(info.section);
                const count = try ui.print("{d}/{d}", .{ on_in[k], shown_in[k] });
                const hid = Id.from(id, @src(), k);
                // A module asked for opens its section.
                if (s.goto) |g| if (modules.info(g).section == info.section) {
                    (try ui.state(bool, hid, true)).* = true;
                };
                folded = !try w.heading(ui, hid, .{ .str = words.section(info.section) }, .{ .count = .{ .data = count }, .first = true });
                if (!folded) try w.paragraph(ui, Id.from(hid, @src(), 0), .{ .str = words.sectionAbout(info.section) }, .{ .size = ui.theme.small_size, .color = ui.theme.text_dim }, .{ .left = w.module_pad, .right = w.module_pad, .top = 6, .bottom = 2 });
                first = true;
                after_open = false;
            }
            if (!folded) {
                const id_ = @field(modules.Id, M.name);
                // The unnamed instance while the edit lacks it: running with its defaults when
                // the module runs without being named (the picture's own first), else off.
                const absent: modules.Edit.Instance = .{ .name = "", .params = s.defaultsOf(id_, ""), .enabled = info.implied() };
                var shown = false;
                if (info.implied() and doc.edit.find(id_, "") == null) {
                    shown = true;
                    after_open = try instance(ui, id, s, c, absent, false, first, after_open, extras);
                    first = false;
                }
                for (doc.edit.instances.items) |inst| if (inst.id() == id_) {
                    shown = true;
                    after_open = try instance(ui, id, s, c, inst, true, first, after_open, extras);
                    first = false;
                };
                if (!shown) {
                    after_open = try instance(ui, id, s, c, absent, false, first, after_open, extras);
                    first = false;
                }
            }
        }
    }
    try sc.end();
}

/// What parts one section from the next: an arrow down, the way the photo goes.
fn divider(ui: *Ui) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .padding = .{ .top = 12, .bottom = 6 }, .align_x = .center });
    try ui.text(.none, .{ .data = "\u{2193}" }, .{ .size = t.text_size + 2, .weight = .semibold, .color = t.text_dim });
    ui.close();
}

/// A line or two of words on the panel.
fn note(ui: *Ui, line: Ui.Label, hint: ?Ui.Label) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .direction = .column, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 10 }, .gap = 2 });
    try ui.textIn(.none, line, .{ .size = t.small_size, .color = t.text }, .{ .width = .fill, .clip = true });
    if (hint) |h| try ui.textIn(.none, h, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    ui.close();
}

/// What a module shows of the rest of the edit.
const Extras = struct {
    /// The highlights' method, in words (AgX's input range names it).
    highlights: Str,
};

/// The id of an instance's header in the list `list`.
fn moduleId(list: Id, key: Key) Id {
    return Id.from(list, @src(), std.hash.Wyhash.hash(0, key.slice()));
}

/// One instance: the module's header with its switch, and while open its parameters.
fn instance(ui: *Ui, list: Id, s: *Sidebar, c: *cv.Canvas, inst: modules.Edit.Instance, exists: bool, first: bool, after_open: bool, extras: Extras) Ui.Error!bool {
    const id = inst.id();
    const info = modules.info(id);
    const key = Key.of(inst);
    const mod_id = moduleId(list, key);
    // A module asked for opens.
    if (s.goto) |g| if (g == id and inst.name.len == 0) {
        (try ui.state(bool, mod_id, exists)).* = true;
    };
    const title: Ui.Label = if (inst.name.len == 0)
        .{ .str = words.module(id) }
    else
        try ui.format(.instance_named, &.{ ui.say(words.module(id)), inst.name });
    var reset = false;
    var on = inst.enabled;
    const was = on;
    const defaults = s.defaultsOf(id, inst.name);
    const m = try w.module(ui, mod_id, title, .{
        .open = exists,
        .first = first,
        .after_open = after_open,
        .enabled = if (info.fixed(inst.name)) null else &on,
        .reset = &reset,
        .can_reset = exists and !std.meta.eql(inst.params, defaults),
        .reset_tip = .{ .str = .tip_reset_module },
    });
    if (on != was) s.queue(key.slice(), pipe.enabled_field, if (on) "true" else "false", true);
    if (reset) s.queueReset(key.slice());
    const body = m orelse return false;
    defer body.end();
    try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = words.about(id) }, .{ .size = ui.theme.small_size, .color = ui.theme.text_dim }, .{ .bottom = 4 });
    const fields = info.fields;
    var k: usize = 0;
    while (k < fields.len) {
        // The fields of one group (all of them, for a module without groups).
        const g = fields[k].group;
        var end = k + 1;
        while (end < fields.len and sameGroup(fields[end].group, g)) end += 1;
        if (words.group(id, k)) |name| try groupCaption(ui, name, k == 0);
        if (id == .agx and k == range_group) try highlightsRow(ui, Id.from(mod_id, @src(), 0), s, extras.highlights);
        var advanced = false;
        for (k..end) |j| {
            if (fields[j].advanced) {
                advanced = true;
                continue;
            }
            try field(ui, mod_id, s, key, inst.params, defaults, j);
        }
        if (id == .agx and k == range_group) try autoRange(ui, Id.from(mod_id, @src(), 0), s, key);
        if (advanced) {
            if (try w.section(ui, Id.from(mod_id, @src(), k), .{ .str = .sidebar_advanced }, .{ .open = false })) {
                const nest = try w.nested(ui);
                defer nest.end();
                for (k..end) |j| if (fields[j].advanced) try field(ui, mod_id, s, key, inst.params, defaults, j);
            }
        }
        k = end;
    }
    if (id == .white_balance) try picker(ui, mod_id, s, c, key);
    return true;
}

fn sameGroup(a: ?[]const u8, b: ?[]const u8) bool {
    if (a == null or b == null) return a == null and b == null;
    return std.mem.eql(u8, a.?, b.?);
}

/// AgX's input range: its first field's place.
const range_group = fieldIndex(.agx, "white");

/// A group's name over its fields, in small capitals of the dim text.
fn groupCaption(ui: *Ui, name: Str, first: bool) Ui.Error!void {
    const t = &ui.theme;
    const text = ui.say(name);
    const caps = try ui.arena().alloc(u8, text.len);
    for (text, caps) |ch, *d| d.* = std.ascii.toUpper(ch);
    try ui.open(.none, .{ .width = .fill, .padding = .{ .top = if (first) 0 else 10, .bottom = 2 } });
    try ui.textIn(.none, .{ .data = caps }, .{ .size = t.small_size, .weight = .semibold, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    ui.close();
}

/// "Highlight reconstruction: METHOD": a row that leads to the highlights' module.
fn highlightsRow(ui: *Ui, rid: Id, s: *Sidebar, method: Str) Ui.Error!void {
    const t = &ui.theme;
    const row = try w.listRow(ui, rid, .{ .height = 24, .padding = .{ .left = 0, .right = 4 } });
    try ui.textIn(.none, try ui.format(.agx_highlights, &.{ui.say(method)}), .{ .size = t.small_size, .color = t.text }, .{ .width = .fill, .clip = true });
    try ui.text(.none, .{ .data = "\u{2192}" }, .{ .size = t.small_size, .weight = .semibold, .color = t.accent });
    row.end();
    if (row.clicked) s.goto = .highlights;
    try w.tooltip(ui, rid, .{ .str = .tip_agx_highlights });
}

/// AgX's "Auto range": the program reads the photo for instance `key`.
fn autoRange(ui: *Ui, bid: Id, s: *Sidebar, key: Key) Ui.Error!void {
    const t = &ui.theme;
    try ui.leaf(.none, .{ .height = .px(2) });
    if (try w.button(ui, bid, .{ .str = .agx_auto_range }, .{ .width = .fill })) {
        s.auto_range = key;
        s.range_note = null;
    }
    try w.tooltip(ui, bid, .{ .str = .tip_agx_auto_range });
    if (s.range_note) |n| try ui.textIn(.none, .{ .str = n }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
}

/// The control of parameter `k` of an instance whose defaults are `defaults`.
fn field(ui: *Ui, mod_id: Id, s: *Sidebar, key: Key, params: modules.Params, defaults: modules.Params, k: usize) Ui.Error!void {
    const id = std.meta.activeTag(params);
    const f = modules.info(id).fields[k];
    const fid = Id.from(mod_id, @src(), k);
    const label: Ui.Label = .{ .str = words.param(id, k) };
    switch (f.kind) {
        .float => |r| {
            // A white balance following a preset shows its light; moving temperature or tint
            // makes it custom from there, the other one first set to the preset's.
            const preset_light: ?Picked = switch (params) {
                .white_balance => |p| if (p.preset != .custom and (k == temperature or k == tint)) s.lights.get(p.preset) else null,
                else => null,
            };
            var v = if (preset_light) |l| (if (k == temperature) l.temperature else l.tint) else valueOf(params, k).float;
            const precision = precisionOf(r.min, r.max);
            const unit = if (words.unit(f.unit)) |u| ui.say(u) else "";
            const changed = try w.slider(ui, fid, &v, .{
                .min = r.min,
                .max = r.max,
                .default = valueOf(defaults, k).float,
                .origin = if (r.min < 0 and r.max > 0) 0 else null,
                .from = valueOf(defaults, k).float,
                .precision = precision,
                .unit = unit,
                .label = label,
                .gradient = gradient(f.track),
            });
            const held = try w.sliderHeld(ui, fid);
            if (held) s.held = true;
            if (changed) {
                if (preset_light) |l| {
                    const other = if (k == temperature) tint else temperature;
                    const ov = if (k == temperature) l.tint else l.temperature;
                    var ob: [64]u8 = undefined;
                    var ow: std.Io.Writer = .fixed(&ob);
                    pipe.param.writeFloat(&ow, ov) catch unreachable; // 64 bytes hold any f32
                    s.queue(key.slice(), modules.info(id).fields[other].name, ow.buffered(), true);
                }
                var buf: [64]u8 = undefined;
                var wr: std.Io.Writer = .fixed(&buf);
                pipe.param.writeFloat(&wr, rounded(v, precision)) catch unreachable; // 64 bytes hold any f32
                s.queue(key.slice(), f.name, wr.buffered(), !held);
            }
        },
        .boolean => {
            var on = valueOf(params, k).boolean;
            if (try w.toggle(ui, fid, &on, label)) s.queue(key.slice(), f.name, if (on) "true" else "false", true);
        },
        .choice => |ch| {
            const names = words.choices(id, k);
            const labels = try ui.arena().alloc(Ui.Label, names.len);
            for (names, labels) |n, *l| l.* = .{ .str = n };
            var sel = valueOf(params, k).choice;
            const changed = if (names.len <= 3) blk: {
                try ui.text(.none, label, .{ .size = ui.theme.small_size, .color = ui.theme.text_dim });
                break :blk try w.segmented(ui, fid, labels[0..names.len], &sel, .{});
            } else blk: {
                try ui.open(.none, .{ .width = .fill, .align_y = .center, .gap = 8 });
                try ui.textIn(.none, label, .{ .size = ui.theme.text_size, .color = ui.theme.text }, .{ .width = .px(96) });
                const ch_ = try w.dropdown(ui, fid, labels[0..names.len], &sel, .{});
                ui.close();
                break :blk ch_;
            };
            if (changed) s.queue(key.slice(), f.name, ch.names[sel], true);
        },
    }
}

/// The white balance's temperature and tint: their fields' places.
const temperature = fieldIndex(.white_balance, "temperature");
const tint = fieldIndex(.white_balance, "tint");

fn fieldIndex(comptime id: modules.Id, comptime name: []const u8) usize {
    for (modules.info(id).fields, 0..) |f, k| if (std.mem.eql(u8, f.name, name)) return k;
    @compileError("no field " ++ name);
}

/// The white balance's picker: a button that lets the photo be marked; the program reads the
/// mark (`Canvas.picked`) for the instance in `Sidebar.picker`.
fn picker(ui: *Ui, mod_id: Id, s: *Sidebar, c: *cv.Canvas, key: Key) Ui.Error!void {
    const t = &ui.theme;
    const bid = Id.from(mod_id, @src(), 0);
    const mine = if (s.picker) |p| p.eql(key) else false;
    const active = mine and c.picking;
    try ui.leaf(.none, .{ .height = .px(2) });
    if (try w.button(ui, bid, .{ .str = .pick_white }, .{ .kind = if (active) .primary else .normal, .width = .fill })) {
        if (active) {
            c.picking = false;
            c.pick_from = null;
        } else {
            c.picking = true;
            c.picked = null;
            s.picker = key;
            s.note = null;
        }
    }
    try w.tooltip(ui, bid, .{ .str = .tip_pick_white });
    if (mine) if (s.note) |n| try ui.textIn(.none, .{ .str = n }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
}

/// What a track shows, left to right, in the picture's terms: a lower temperature turns the
/// picture cooler, a higher tint more magenta.
fn gradient(t: pipe.param.Track) []const u32 {
    return switch (t) {
        .plain => &.{},
        .temperature => &.{ 0xff3f74d6, 0xffb8b8b8, 0xffe3a23a },
        .tint => &.{ 0xff3fa850, 0xffb8b8b8, 0xffc44cb4 },
        .saturation => &.{ 0xff8a8a8a, 0xffa87868, 0xffe0442e },
        .exposure => &.{ 0xff0c0c0c, 0xff7a7a7a, 0xfff2f2f2 },
    };
}

const Value = union(enum) { float: f32, boolean: bool, choice: usize };

/// The value of parameter `k` of `params`.
fn valueOf(params: modules.Params, k: usize) Value {
    switch (params) {
        inline else => |p| {
            const P = @TypeOf(p);
            const st = @typeInfo(P).@"struct";
            inline for (st.field_names, st.field_types, 0..) |n, F, i| if (i == k) {
                const v = @field(p, n);
                return switch (@typeInfo(F)) {
                    .float => .{ .float = v },
                    .bool => .{ .boolean = v },
                    .@"enum" => |e| blk: {
                        inline for (e.field_names, 0..) |tag, j| if (std.mem.eql(u8, tag, @tagName(v))) break :blk .{ .choice = j };
                        unreachable;
                    },
                    else => comptime unreachable,
                };
            };
            unreachable;
        },
    }
}

/// Digits after the point for a range: none for a wide one (kelvin), one for ±100, two below.
pub fn precisionOf(min: f32, max: f32) u8 {
    const span = max - min;
    return if (span > 400) 0 else if (span > 20) 1 else 2;
}

/// `v` to `digits` after the point, as the slider shows it (-0 as 0).
pub fn rounded(v: f32, digits: u8) f32 {
    const scale = std.math.pow(f32, 10, @floatFromInt(digits));
    return @round(v * scale) / scale + 0.0;
}

test precisionOf {
    try std.testing.expectEqual(0, precisionOf(2000, 12000));
    try std.testing.expectEqual(1, precisionOf(-100, 100));
    try std.testing.expectEqual(2, precisionOf(-10, 10));
    try std.testing.expectEqual(@as(f32, 0.37), rounded(0.3712, 2));
    try std.testing.expectEqual(@as(u32, 0), @as(u32, @bitCast(rounded(-0.001, 2))));
}
