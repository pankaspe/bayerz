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
const core = @import("bz_core");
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
const ranges = bz_ui.ranges;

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
    /// The modules' tab shown.
    task: Task = .base,
    /// An instance whose mask its header's icon asked for: its Mask part opened and brought into
    /// view.
    open_mask: ?Key = null,
    /// "+ Add a masked adjustment": the module chosen, its starts offered next.
    adding: ?modules.Id = null,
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
    /// How much of the photo each masked denoise takes (read on the developing lane).
    shares: Shares = .{},
    /// A module to bring into view: its section and itself opened, the list scrolled to it.
    goto: ?modules.Id = null,
    /// One module open at a time (Settings; the program sets it each frame): opening one
    /// closes the one open, which is in focus while the others step back.
    accordion: bool = true,
    /// The open module, and one opened beside it with Shift.
    focus: ?Key = null,
    beside: ?Key = null,
    /// The open module was listed in the last frame (the others step back only then).
    focus_seen: bool = false,
    /// A module just put in focus, brought to the top of the list over the next frames
    /// (laid out anew, its place moves once the one closed above it is gone).
    bring: ?Key = null,
    bring_frames: u8 = 0,
    /// The photo's presets' lights (`lightsOf`).
    lights: Lights = .initFill(null),
    /// The photo's own exposure as its camera gives it (`cameraEv`).
    camera_ev: f32 = 0,
    /// The changes made by this frame's controls, for `apply` once the sidebar is drawn: the
    /// document is only read while it is (a change replaces the edit being listed).
    changes: [max_changes]Queued = undefined,
    count: u8 = 0,
    /// A mask changed by this frame's controls (`apply` makes it after the other changes).
    mask: ?QueuedMask = null,
    /// The instance whose mask the header's icon or M last named: shown over the photo while
    /// `show_mask`, and while one of its ranges is dragged (`peek_mask`, set each frame).
    mask_key: ?Key = null,
    show_mask: bool = false,
    peek_mask: bool = false,
    /// The instance whose mask picker last marked the photo, and what it said.
    mask_picker: ?Key = null,
    mask_note: ?Str = null,
    /// The instance whose mask is being saved under a name, and the name typed.
    naming: ?Key = null,
    typed: w.Edit = .{},
    focus_name: bool = false,
    /// A mask to save under a name, then used by its instance (`apply`).
    save_named: ?SaveNamed = null,
    /// A module's preset chosen this frame (`apply` sets its values, as one change).
    preset: ?QueuedPreset = null,
    /// What the History tab, or a key of the edit, asked this frame.
    action: ?history.Action = null,
    history: history.State = .{},

    pub const max_changes = 8;

    /// A module's header asked to open or close (`accordion`); `open` as it was.
    pub fn fold(s: *Sidebar, key: Key, ask: w.Fold, open: bool) void {
        if (open) {
            if (s.beside != null and s.beside.?.eql(key)) {
                s.beside = null;
            } else {
                s.focus = s.beside;
                s.beside = null;
            }
            return;
        }
        if (ask == .beside and s.focus != null) {
            s.beside = key;
            return;
        }
        s.focus = key;
        s.beside = null;
        s.bring = key;
        s.bring_frames = 3;
    }

    /// `key` is open (`accordion`).
    pub fn opened(s: *const Sidebar, key: Key) bool {
        if (s.focus) |f| if (f.eql(key)) return true;
        if (s.beside) |b| if (b.eql(key)) return true;
        return false;
    }

    pub const Queued = struct {
        change: Document.Change,
        /// Recorded at once; else only shown, a control still held.
        record: bool,
        /// The instance named by the change's key back to its defaults (`Document.reset`).
        reset: bool = false,
        /// The instance named by the change's key taken out (`Document.remove`).
        remove: bool = false,
    };

    pub const SaveNamed = struct {
        key: Key,
        name: Document.Name,
        mask: Parametric,
    };

    pub const QueuedPreset = struct {
        key: Key,
        level: modules.Level,
    };

    pub const QueuedMask = struct {
        key: Key,
        mask: Parametric,
        record: bool,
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

    /// Instance `key` taken out, queued.
    fn queueRemove(s: *Sidebar, key: []const u8) void {
        if (s.count == max_changes) return;
        const change = Document.Change.init(key, "") catch return;
        s.changes[s.count] = .{ .change = change, .record = true, .remove = true };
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
            const r = if (q.remove) doc.remove(q.change.key()) else if (q.reset) doc.reset(q.change.key()) else if (q.record) doc.change(q.change.key(), q.change.value()) else doc.set(q.change.key(), q.change.value());
            r catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {},
            };
        }
        const shown: ?[]const u8 = if (s.mask_key) |*k| (if (s.show_mask or s.peek_mask) k.slice() else null) else null;
        doc.showMask(shown) catch {};
        if (s.save_named) |q| {
            s.save_named = null;
            var parts: [Parametric.max_parts]pipe.mask.Component = undefined;
            var own = q.mask;
            own.named = null;
            const ok = if (doc.changeNamedMask(q.name.slice(), own.components(&parts), own.refine)) true else |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => false,
            };
            if (ok) {
                var uses: Parametric = .{ .named = q.name, .opacity = q.mask.opacity };
                doc.changeMask(q.key.slice(), uses.components(&parts), uses.refine, uses.opacity) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => {},
                };
            }
        }
        if (s.preset) |q| {
            s.preset = null;
            doc.applyPreset(q.key.slice(), q.level) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {},
            };
        }
        if (s.mask) |q| {
            s.mask = null;
            var parts: [Parametric.max_parts]pipe.mask.Component = undefined;
            const comps = q.mask.components(&parts);
            const r = if (q.record) doc.changeMask(q.key.slice(), comps, q.mask.refine, q.mask.opacity) else doc.setMask(q.key.slice(), comps, q.mask.refine, q.mask.opacity);
            r catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {},
            };
        }
        const a = s.action orelse return;
        s.action = null;
        try history.apply(&s.history, doc, clip, a);
    }

    /// The keys of the edit (Ctrl+Z, Ctrl+Shift+Z, Ctrl+Y, Ctrl+Shift+C, Ctrl+Shift+V) and M (the
    /// mask last named shown over the photo, or not), whether
    /// the sidebar is shown or not;
    /// `apply` does what they ask.
    pub fn keys(s: *Sidebar, ui: *Ui) void {
        history.keys(ui, &s.action);
        maskKey(ui, s);
        taskKey(ui, s);
    }
};

/// An instance's key: `module` or `module:name`.
/// How much of the photo each masked denoise takes, by instance name
/// (`kernels.develop.maskedShares`): a mask that selects nothing says so in its Mask part.
pub const Shares = struct {
    pub const max = 8;
    /// The edit's generation they were brought up to date for (0: never).
    generation: u64 = 0,
    /// The making they were read for; null: none read.
    key: ?kernels.develop.Making.Key = null,
    names: [max]Document.Name = undefined,
    values: [max]f32 = undefined,
    len: usize = 0,

    /// Below this share, a mask selects nothing (a thousandth of the photo).
    pub const nothing = 0.001;

    /// The share of instance `name`; null when not read.
    pub fn of(s: *const Shares, name: []const u8) ?f32 {
        for (s.names[0..s.len], s.values[0..s.len]) |*n, v| if (std.mem.eql(u8, n.slice(), name)) return v;
        return null;
    }

    /// The names of `plan`'s masked denoises, at most `max`, the values left as they are.
    pub fn rename(s: *Shares, names: []const []const u8) void {
        s.len = @min(names.len, max);
        for (names[0..s.len], s.names[0..s.len]) |n, *to| to.* = .of(n);
    }
};

pub const Key = struct {
    buf: [max]u8 = undefined,
    len: u8 = 0,

    pub const max = 2 * pipe.max_name + 1;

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

/// The modules' tabs, by task: the masked adjustments, then the photo's base, its detail, its
/// colour, its effects. A tab no module is in is not shown.
pub const Task = enum {
    masks,
    base,
    detail,
    colour,
    effects,

    /// The tabs shown, in order (Alt+1 is the first).
    pub const shown: []const Task = blk: {
        var out: []const Task = &.{.masks};
        for (std.enums.values(Task)[1..]) |t| {
            for (std.enums.values(modules.Id)) |id| if (taskOf(id) == t) {
                out = out ++ .{t};
                break;
            };
        }
        break :blk out;
    };

    fn label(t: Task) Str {
        return switch (t) {
            .masks => .task_masks,
            .base => .task_base,
            .detail => .task_detail,
            .colour => .task_colour,
            .effects => .task_effects,
        };
    }

    fn tip(t: Task) Str {
        return switch (t) {
            .masks => .tip_task_masks,
            .base => .tip_task_base,
            .detail => .tip_task_detail,
            .colour => .tip_task_colour,
            .effects => .tip_task_effects,
        };
    }
};

/// The tab module `id` is listed in; null for one with nothing to show (the demosaic).
pub fn taskOf(id: modules.Id) ?Task {
    return switch (id) {
        .white_balance, .exposure, .highlights, .agx => .base,
        .hot_pixels, .denoise, .capture_sharpening, .sharpen => .detail,
        .demosaic => null,
    };
}

/// Module `id` works on the raw, before the demosaic.
pub fn onRaw(id: modules.Id) bool {
    return @backingInt(id) < @backingInt(modules.Id.demosaic);
}

/// Instance `inst` of the edit is on where the module is off without it, off where it is on,
/// masked, named, or set otherwise than its defaults `defaults`: its tab carries a dot.
pub fn differs(inst: modules.Edit.Instance, defaults: modules.Params) bool {
    const info = modules.info(inst.id());
    return inst.name.len != 0 or inst.mask.len != 0 or inst.enabled != info.implied() or !std.meta.eql(inst.params, defaults);
}

/// The sidebar's content, filling the panel the caller opened (no padding across: modules span
/// it). The changes its controls make are queued: `Sidebar.apply` makes them once it is drawn.
pub fn sidebar(ui: *Ui, id: Id, s: *Sidebar, doc: *const Document, clip: *const history.Clipboard, c: *cv.Canvas, scope: Scope, file: Info) Ui.Error!void {
    const t = &ui.theme;
    s.peek_mask = false;
    try ui.open(.none, .{ .width = .fill, .height = .fill, .direction = .column });
    defer ui.close();
    try ui.open(.none, .{ .width = .fill, .direction = .column, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 10, .bottom = if (s.tab == 0) 0 else 8 }, .gap = 8 });
    _ = try bz_ui.scopes.scope(ui, Id.from(id, @src(), 0), scope.kind, scope.data, .{ .height = scope_height });
    const labels = [_]Ui.Label{ .{ .str = .sidebar_modules }, .{ .str = .sidebar_history }, .{ .str = .sidebar_info } };
    _ = try w.segmented(ui, Id.from(id, @src(), 0), &labels, &s.tab, .{});
    if (s.tab == 0) try taskTabs(ui, Id.from(id, @src(), 0), s, doc);
    ui.close();
    try ui.leaf(.none, .{ .width = .fill, .height = .px(1), .fill = t.divider });

    if (s.tab == 1) return history.tab(ui, Id.from(id, @src(), 0), &s.history, &s.action, doc, clip);
    if (s.tab == 2) return info_tab.tab(ui, Id.from(id, @src(), 0), file);
    const scroll_id = Id.from(id, @src(), 0);
    if (s.goto) |g| {
        // Its tab shown.
        const key = Key.of(.{ .name = "", .params = modules.defaults(g), .enabled = true });
        s.task = taskOf(g) orelse s.task;
        if (s.accordion and !s.opened(key)) s.fold(key, .toggle, false);
        if (try w.scrollTo(ui, scroll_id, moduleId(id, key), 8)) s.goto = null;
    }
    if (s.bring) |key| {
        _ = try w.scrollTo(ui, scroll_id, moduleId(id, key), 8);
        s.bring_frames -|= 1;
        if (s.bring_frames == 0) s.bring = null else ui.requestFrame();
    }
    const seen_before = s.focus_seen;
    s.focus_seen = false;
    const sc = try w.scroll(ui, scroll_id, .{ .padding = .{ .top = 6, .bottom = 12 } });
    if (doc.locked) |why| try note(ui, try ui.format(.sidebar_read_only, &.{why}), .{ .str = .sidebar_read_only_hint });
    if (doc.unsaved) |why| try note(ui, try ui.format(.sidebar_save_failed, &.{why}), null);
    var highlights: modules.highlights.Params = .{};
    var highlights_on = true;
    for (doc.edit.instances.items) |inst| switch (inst.params) {
        .highlights => |p| {
            highlights = p;
            highlights_on = inst.enabled;
        },
        else => {},
    };
    const extras: Extras = .{
        .highlights = if (highlights_on) words.choices(.highlights, 0)[@backingInt(highlights.method)] else .highlights_off,
        .focus_shown = seen_before,
    };
    var first = true;
    var after_open = false;
    var any = false;
    var maskable = false;
    if (s.task == .masks) {
        // Every sub-module, under the name of its tab, in the order they apply.
        for (Task.shown[1..]) |group| {
            var heading = true;
            inline for (modules.list, 0..) |M, mi| {
                const info = modules.infos[mi];
                const id_ = @field(modules.Id, M.name);
                if (info.masks and info.repeatable) maskable = true;
                if (taskOf(id_)) |task| if (task == group) {
                    for (doc.edit.instances.items) |inst| if (inst.id() == id_ and inst.name.len != 0) {
                        if (heading) {
                            try ui.open(.none, .{ .width = .fill, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = if (first) 2 else 12, .bottom = 2 } });
                            try groupCaption(ui, task.label(), true);
                            ui.close();
                            heading = false;
                        }
                        after_open = try instance(ui, id, s, c, doc, inst, true, first, after_open, extras);
                        first = false;
                        any = true;
                    };
                };
            }
        }
        if (!any) try w.paragraphAligned(ui, Id.from(id, @src(), 0), .{ .str = .task_masks_empty }, .{ .size = t.small_size, .color = t.text_dim }, .{ .left = w.module_pad + 6, .right = w.module_pad + 6, .top = 16, .bottom = 6 }, .center);
    } else inline for (modules.list, 0..) |M, mi| {
        const info = modules.infos[mi];
        const id_ = @field(modules.Id, M.name);
        if (taskOf(id_) == s.task) {
            if (info.masks and info.repeatable) maskable = true;
            // The module's own (unnamed) instance first, above its sub-modules; while the
            // edit lacks it, with its defaults: running when the module runs without being
            // named (the picture's own), else off.
            if (doc.edit.find(id_, "")) |own| {
                after_open = try instance(ui, id, s, c, doc, own.*, true, first, after_open, extras);
            } else {
                const absent: modules.Edit.Instance = .{ .name = "", .params = s.defaultsOf(id_, ""), .enabled = info.implied() };
                after_open = try instance(ui, id, s, c, doc, absent, false, first, after_open, extras);
            }
            first = false;
            for (doc.edit.instances.items) |inst| if (inst.id() == id_ and inst.name.len != 0) {
                after_open = try instance(ui, id, s, c, doc, inst, true, first, after_open, extras);
            };
        }
    }
    if (maskable) try addMasked(ui, Id.from(id, @src(), 0), s, doc);
    try w.paragraphAligned(ui, Id.from(id, @src(), 0), .{ .str = .sidebar_order }, .{ .size = t.small_size, .color = t.text_dim }, .{ .left = w.module_pad + 6, .right = w.module_pad + 6, .top = 16, .bottom = 6 }, .center);
    try sc.end();
}

/// Whether tab `task` holds something changed: a module of its own set otherwise than its
/// defaults, or a sub-module (the Masks tab: any sub-module).
pub fn changedIn(s: *const Sidebar, doc: *const Document, task: Task) bool {
    for (doc.edit.instances.items) |inst| {
        const of = taskOf(inst.id()) orelse continue;
        if (task == .masks) {
            if (inst.name.len != 0 and modules.info(inst.id()).masks) return true;
        } else if (of == task and differs(inst, s.defaultsOf(inst.id(), inst.name))) return true;
    }
    return false;
}

/// The tabs by task, under the panel's own: words, the chosen one underlined in the accent, a
/// dot after those holding a change (said in their tooltip too); Alt+1… choose them.
fn taskTabs(ui: *Ui, id: Id, s: *Sidebar, doc: *const Document) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .height = .px(30), .gap = 2, .align_y = .center });
    for (Task.shown, 0..) |task, i| {
        const tid = Id.from(id, @src(), i);
        const in = ui.interaction(tid);
        if (in.clicks > 0 or w.activates(ui, tid)) {
            s.task = task;
            ui.requestFrame();
        }
        const chosen = s.task == task;
        const changed = changedIn(s, doc, task);
        const color = if (chosen or in.hovered) t.text else t.text_dim;
        const style: Ui.TextStyle = .{ .size = t.text_size, .weight = if (chosen) .semibold else .regular, .color = color };
        try ui.open(tid, .{
            .height = .fill,
            .width = .fill,
            .gap = 4,
            .align_x = .center,
            .align_y = .center,
            .hit = true,
            .focusable = true,
            .border = w.ring(in),
            .border_color = t.focus,
            .radius = t.radius_sm,
            .paint = if (chosen) try ui.paintWith(u32, t.accent, paintUnderline) else null,
        });
        try ui.textIn(.none, .{ .str = task.label() }, style, .{ .width = .fit_content, .clip = true });
        if (changed) try ui.leaf(.none, .{ .width = .px(5), .height = .px(5), .radius = 2.5, .fill = t.accent });
        ui.close();
        var buf: [8]u8 = undefined;
        const digit = std.fmt.bufPrint(&buf, "Alt+{d}", .{i + 1}) catch unreachable; // a few tabs
        const tip: Ui.Label = if (changed) try ui.format(.tip_task_changed, &.{ui.say(task.tip())}) else .{ .str = task.tip() };
        try w.tooltip(ui, tid, try w.withKey(ui, tip, .{ .data = try ui.arena().dupe(u8, digit) }));
    }
    ui.close();
}

fn paintUnderline(color: *const u32, p: *Ui.Painter, a: Ui.Rect) Allocator.Error!void {
    try p.rect(.{ .x = a.x + 6, .y = a.y + a.h - 2, .w = a.w - 12, .h = 2 }, color.*, 0, 0);
}

/// Alt+1… : the task tabs, in the order shown (the Modules tab with them).
fn taskKey(ui: *Ui, s: *Sidebar) void {
    if (ui.typing()) return;
    const k = ui.peekKey() orelse return;
    if (k.action != .press or !k.mods.alt or k.mods.ctrl or k.mods.shift) return;
    const n: usize = switch (k.key) {
        .@"1" => 0,
        .@"2" => 1,
        .@"3" => 2,
        .@"4" => 3,
        .@"5" => 4,
        else => return,
    };
    if (n >= Task.shown.len) return;
    s.task = Task.shown[n];
    s.tab = 0;
    ui.consumeKey();
    ui.requestFrame();
}

/// A line or two of words on the panel.
fn note(ui: *Ui, line: Ui.Label, hint: ?Ui.Label) Ui.Error!void {
    const t = &ui.theme;
    try ui.open(.none, .{ .width = .fill, .direction = .column, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 10 }, .gap = 2 });
    try ui.textIn(.none, line, .{ .size = t.small_size, .color = t.text }, .{ .width = .fill, .clip = true });
    if (hint) |h| try ui.textIn(.none, h, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    ui.close();
}

/// The module's presets side by side, low, medium and high; none chosen once its values are
/// another's.
fn presetRow(ui: *Ui, rid: Id, s: *Sidebar, key: Key, inst: modules.Edit.Instance) Ui.Error!void {
    const levels = std.enums.values(modules.Level);
    const now = modules.presetOf(inst.params);
    var labels: [levels.len]Ui.Label = undefined;
    for (levels, &labels) |l, *d| d.* = .{ .str = words.preset(l) };
    // None chosen while the values are another's (Custom).
    var sel: usize = if (now) |l| @backingInt(l) else levels.len;
    const did = try w.segmented(ui, rid, &labels, &sel, .{});
    try w.tooltip(ui, rid, .{ .str = .tip_preset });
    if (!did or sel >= levels.len) return;
    s.preset = .{ .key = key, .level = levels[sel] };
    ui.requestFrame();
}

/// What a module shows of the rest of the edit.
const Extras = struct {
    /// The highlights' method, in words (AgX's input range names it).
    highlights: Str,
    /// The module in focus was listed in the last frame: the others step back.
    focus_shown: bool = false,
};

/// The id of an instance's header in the list `list`.
fn moduleId(list: Id, key: Key) Id {
    return Id.from(list, @src(), std.hash.Wyhash.hash(0, key.slice()));
}

/// One instance: the module's header with its switch, and while open its parameters.
fn instance(ui: *Ui, list: Id, s: *Sidebar, c: *cv.Canvas, doc: *const Document, inst: modules.Edit.Instance, exists: bool, first: bool, after_open: bool, extras: Extras) Ui.Error!bool {
    const id = inst.id();
    const info = modules.info(id);
    const key = Key.of(inst);
    const mod_id = moduleId(list, key);
    // A module asked for opens.
    if (!s.accordion) if (s.goto) |g| if (g == id and inst.name.len == 0) {
        (try ui.state(bool, mod_id, exists)).* = true;
    };
    const held = s.accordion and s.opened(key);
    if (held and s.focus.?.eql(key)) s.focus_seen = true;
    var asked: w.Fold = .none;
    const title: Ui.Label = if (inst.name.len == 0)
        .{ .str = words.module(id) }
    else
        try ui.format(.instance_named, &.{ ui.say(words.module(id)), inst.name });
    var reset = false;
    var on = inst.enabled;
    const was = on;
    const defaults = s.defaultsOf(id, inst.name);
    // Masks live in sub-modules (named instances), never in a module's own.
    const sub = exists and inst.name.len != 0 and info.masks;
    const fixed = info.fixed(inst.name);
    var removed = false;
    // On the Masks tab, a header opened opens its Mask part too.
    const was_open = if (s.accordion) held else (try ui.state(bool, mod_id, exists)).*;
    var mask_clicked = ui.interaction(mod_id).clicks > 0 and s.task == .masks and sub and !was_open;
    const m = try w.module(ui, mod_id, title, .{
        .remove = if (exists and inst.name.len != 0) &removed else null,
        .remove_tip = .{ .str = .tip_remove_instance },
        .mask = sub,
        .mask_clicked = &mask_clicked,
        .mask_tip = .{ .str = .tip_mask_has },
        .raw_tip = if (onRaw(id)) .{ .str = .tip_raw } else null,
        .indent = if (inst.name.len != 0 and s.task != .masks) 14 else 0,
        .open = exists,
        .first = first,
        .after_open = after_open,
        .locked = fixed,
        .locked_tip = .{ .str = .tip_switch_locked },
        .enabled = if (fixed) null else &on,
        .reset = &reset,
        .can_reset = exists and !std.meta.eql(inst.params, defaults),
        .reset_tip = .{ .str = .tip_reset_module },
        .shown = if (s.accordion) held else null,
        .asked = if (s.accordion) &asked else null,
        .look = if (!s.accordion or !extras.focus_shown) .plain else if (held) .focused else .quiet,
    });
    if (asked != .none) s.fold(key, asked, held);
    if (on != was) s.queue(key.slice(), pipe.enabled_field, if (on) "true" else "false", true);
    if (reset) s.queueReset(key.slice());
    if (removed) s.queueRemove(key.slice());
    if (mask_clicked) {
        s.open_mask = key;
        if (s.task == .masks) {
            s.mask_key = key;
            s.show_mask = false;
        }
        if (s.accordion) {
            if (!held) s.fold(key, .toggle, false);
        } else (try ui.state(bool, mod_id, exists)).* = true;
        ui.requestFrame();
    }
    const body = m orelse return false;
    defer body.end();
    try w.paragraph(ui, Id.from(mod_id, @src(), 0), .{ .str = words.about(id) }, .{ .size = ui.theme.small_size, .color = ui.theme.text_dim }, .{ .bottom = 4 });
    if (modules.presets(id).len != 0) try presetRow(ui, Id.from(mod_id, @src(), 0), s, key, inst);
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
    if (sub) {
        try maskSection(ui, mod_id, s, c, doc, key, inst);
    } else if (exists and inst.mask.len != 0) try oldMask(ui, mod_id, s, key);
    return true;
}

/// What the panel shows of a mask: a range on each of lightness, hue and chroma (the whole
/// scale: left out), all three to be met, then refined and mixed by the opacity.
pub const Parametric = struct {
    points: [n][4]f32 = .{ ranges.Scale.lightness.whole(), ranges.Scale.hue.whole(), ranges.Scale.chroma.whole() },
    invert: [n]bool = @splat(false),
    refine: pipe.mask.Refine = .{},
    opacity: f32 = 1,
    /// A named mask of the edit the ranges are met with.
    named: ?Document.Name = null,

    pub const n = 3;
    /// The most parts the panel's mask has: a named mask and the three ranges.
    pub const max_parts = n + 1;
    pub const scales = [n]ranges.Scale{ .lightness, .hue, .chroma };
    const channels = [n]pipe.mask.Channel{ .luminance, .hue, .chroma };

    /// `inst`'s mask as the panel shows it; null when it has parts the panel cannot show
    /// (shapes, named masks, other channels, two ranges on one, another way of combining).
    pub fn of(inst: modules.Edit.Instance) ?Parametric {
        var out: Parametric = .{ .refine = inst.refine, .opacity = inst.opacity };
        var seen: [n]bool = @splat(false);
        for (inst.mask, 0..) |c, k| {
            // The first part met with the whole picture is the part itself.
            if (c.op != .intersect and !(k == 0 and c.op == .add)) return null;
            const r = switch (c.source) {
                .range => |r| r,
                .named => |name| {
                    if (k != 0 or name.len > pipe.max_name) return null;
                    out.named = .of(name);
                    continue;
                },
                else => return null,
            };
            const j = std.mem.findScalar(pipe.mask.Channel, &channels, r.channel) orelse return null;
            if (seen[j]) return null;
            seen[j] = true;
            out.points[j] = r.points;
            out.invert[j] = r.invert;
        }
        return out;
    }

    /// Feathering added around a sample's span, per scale: where the mask fades out.
    pub const sample_feather = [n]f32{ 10, 15, 8 };

    /// `m` with its ranges taken from a sample of the photo: each scale full over the sample's
    /// span and fading out beyond it; a hue only when the sample has one (else all hues).
    /// Its inversions are cleared; refinements and opacity kept.
    pub fn fromSample(m: Parametric, sample: kernels.mask.Sampled) Parametric {
        var out = m;
        out.invert = @splat(false);
        out.points[0] = linear(sample.lightness, sample_feather[0], 100);
        out.points[2] = linear(sample.chroma, sample_feather[2], 100);
        out.points[1] = ranges.Scale.hue.whole();
        if (sample.hue) |h| if (h[1] - h[0] + 2 * sample_feather[1] < 360) {
            var p: [4]f32 = .{ h[0] - sample_feather[1], h[0], h[1], h[1] + sample_feather[1] };
            if (p[0] < 0) for (&p) |*v| {
                v.* += 360;
            };
            out.points[1] = tenths(p);
        };
        return out;
    }

    fn linear(span: [2]f32, feather: f32, top: f32) [4]f32 {
        const lo = std.math.clamp(span[0], 0, top);
        const hi = std.math.clamp(span[1], lo, top);
        return tenths(.{ @max(lo - feather, 0), lo, hi, @min(hi + feather, top) });
    }

    fn tenths(p: [4]f32) [4]f32 {
        var out = p;
        for (&out) |*v| v.* = @round(v.* * 10) / 10 + 0.0;
        return out;
    }

    /// The mask's parts, in `buf`: a range that takes the whole scale is left out.
    pub fn components(m: *const Parametric, buf: *[max_parts]pipe.mask.Component) []const pipe.mask.Component {
        var len: usize = 0;
        if (m.named) |*name| {
            buf[0] = .{ .op = .add, .source = .{ .named = name.slice() } };
            len = 1;
        }
        for (0..n) |j| {
            if (!m.invert[j] and std.meta.eql(m.points[j], scales[j].whole())) continue;
            buf[len] = .{ .op = if (len == 0) .add else .intersect, .source = .{ .range = .{ .channel = channels[j], .points = m.points[j], .invert = m.invert[j] } } };
            len += 1;
        }
        return buf[0..len];
    }
};

/// The mask of instance `key`: its ranges, opacity and refinements.
fn maskSection(ui: *Ui, mod_id: Id, s: *Sidebar, c: *cv.Canvas, doc: *const Document, key: Key, inst: modules.Edit.Instance) Ui.Error!void {
    const t = &ui.theme;
    const sid = Id.from(mod_id, @src(), 0);
    // Asked for by the header's icon: opened, and its module brought to the top.
    if (s.open_mask) |k| if (k.eql(key)) {
        s.open_mask = null;
        (try ui.state(bool, sid, true)).* = true;
        s.bring = key;
        s.bring_frames = 3;
    };
    // The ↺ puts back the start the instance was born with (read from its name).
    const start = Start.of(inst.name);
    const now = Parametric.of(inst);
    var back = false;
    const open = try w.section(ui, sid, .{ .str = .mask }, .{
        .reset = if (start != null) &back else null,
        .can_reset = if (start) |st| (if (now) |n| !std.meta.eql(n, st.mask()) else true) else false,
        .reset_tip = .{ .str = .tip_mask_reset },
    });
    if (back) {
        s.mask = .{ .key = key, .mask = start.?.mask(), .record = true };
        ui.requestFrame();
    }
    if (!open) return;
    const nest = try w.nested(ui);
    defer nest.end();
    // Each one more denoise when the photo is developed in full.
    if (inst.id() == .denoise) try w.paragraph(ui, Id.from(sid, @src(), 0), .{ .str = .mask_denoise_cost }, .{ .size = t.small_size, .color = t.text_dim }, .{ .left = 6, .bottom = 4 });
    // A denoise whose mask takes nothing of the photo does nothing: said, not left to guess.
    if (inst.id() == .denoise and inst.enabled) if (s.shares.of(inst.name)) |share| if (share < Shares.nothing) {
        try w.paragraph(ui, Id.from(sid, @src(), 0), .{ .str = .mask_selects_nothing }, .{ .size = t.small_size, .color = t.text }, .{ .left = 6, .bottom = 4 });
    };
    // The mask over the photo, in yellow (M).
    if (inst.mask.len != 0) {
        const named_here = if (s.mask_key) |k| k.eql(key) else false;
        var shown = named_here and s.show_mask;
        const tid = Id.from(sid, @src(), 0);
        if (try w.toggle(ui, tid, &shown, .{ .str = .mask_show })) {
            s.mask_key = key;
            s.show_mask = shown;
        }
        try w.tooltip(ui, tid, .{ .str = .tip_mask_show });
    }
    var m = now orelse {
        try w.paragraph(ui, Id.from(sid, @src(), 0), .{ .str = .mask_elsewhere }, .{ .size = t.small_size, .color = t.text_dim }, .{});
        return;
    };
    var changed = false;
    var held = false;
    var peek = false;
    const labels = [Parametric.n]Str{ .mask_lightness, .mask_hue, .mask_chroma };
    for (0..Parametric.n) |j| {
        const bid = Id.from(sid, @src(), j);
        if (try ranges.rangeBar(ui, bid, &m.points[j], .{ .scale = Parametric.scales[j], .label = .{ .str = labels[j] }, .invert = &m.invert[j] })) changed = true;
        if (ranges.rangeHeld(ui, bid)) {
            held = true;
            peek = true;
        }
        try w.tooltip(ui, bid, .{ .str = .tip_mask_range });
    }
    try maskPicker(ui, Id.from(sid, @src(), 0), s, c, key);
    if (try namedMasks(ui, Id.from(sid, @src(), 0), s, doc, key, &m)) changed = true;
    const Slider = struct { label: Str, max: f32, min: f32 = 0, precision: u8 };
    const opacity_id = Id.from(sid, @src(), 0);
    var pct = m.opacity * 100;
    if (try w.slider(ui, opacity_id, &pct, .{ .min = 0, .max = 100, .default = 100, .precision = 0, .unit = "%", .label = .{ .str = .mask_opacity } })) {
        m.opacity = rounded(pct, 0) / 100;
        changed = true;
    }
    if (try w.sliderHeld(ui, opacity_id)) held = true;
    if (try w.section(ui, Id.from(sid, @src(), 0), .{ .str = .mask_refine }, .{ .open = !m.refine.isNone() })) {
        const refines = [_]Slider{
            .{ .label = .mask_feather, .max = 100, .precision = 1 },
            .{ .label = .mask_blur, .max = 100, .precision = 1 },
            .{ .label = .mask_contrast, .min = -1, .max = 1, .precision = 2 },
        };
        const values = [_]*f32{ &m.refine.feather, &m.refine.blur, &m.refine.contrast };
        for (refines, values, 0..) |r, v, j| {
            const rid = Id.from(sid, @src(), j);
            if (try w.slider(ui, rid, v, .{ .min = r.min, .max = r.max, .default = 0, .origin = if (r.min < 0) 0 else null, .precision = r.precision, .label = .{ .str = r.label } })) {
                v.* = rounded(v.*, r.precision);
                changed = true;
            }
            if (try w.sliderHeld(ui, rid)) held = true;
        }
    }
    if (held) s.held = true;
    if (changed) s.mask = .{ .key = key, .mask = m, .record = !held };
    if (changed or held) if (s.mask_key == null or !s.mask_key.?.eql(key)) {
        s.mask_key = key;
        s.show_mask = false;
    };
    if (peek) s.peek_mask = true;
}

/// A module's own instance with a mask from an older edit: said so, and × takes it off (masks
/// live in sub-modules now).
fn oldMask(ui: *Ui, mod_id: Id, s: *Sidebar, key: Key) Ui.Error!void {
    const t = &ui.theme;
    const sid = Id.from(mod_id, @src(), 0);
    var gone = false;
    const open = try w.section(ui, sid, .{ .str = .mask }, .{ .remove = &gone, .remove_tip = .{ .str = .tip_mask_old_remove } });
    if (gone) {
        s.mask = .{ .key = key, .mask = .{}, .record = true };
        ui.requestFrame();
    }
    if (!open) return;
    try w.paragraph(ui, Id.from(sid, @src(), 0), .{ .str = .mask_old }, .{ .size = t.small_size, .color = t.text_dim }, .{ .left = 6, .bottom = 4 });
}

/// A way to start a masked instance: what it takes, as a mask the panel shows.
pub const Start = enum {
    shadows,
    midtones,
    highlights,
    sky,
    empty,

    pub fn mask(st: Start) Parametric {
        var m: Parametric = .{};
        switch (st) {
            .shadows => m.points[0] = .{ 0, 0, 25, 45 },
            .midtones => m.points[0] = .{ 25, 40, 65, 80 },
            .highlights => m.points[0] = .{ 55, 75, 100, 100 },
            .sky => {
                // Any light but the darkest, blue, with some colour (not the bluish snow).
                m.points[0] = .{ 15, 30, 100, 100 };
                m.points[1] = .{ 200, 215, 265, 285 };
                m.points[2] = .{ 6, 12, 100, 100 };
            },
            .empty => {},
        }
        return m;
    }

    /// The start an instance named `name` was born with: its name, a number after it or not.
    pub fn of(instance_name: []const u8) ?Start {
        var base = instance_name;
        if (std.mem.findScalarLast(u8, base, '-')) |dash| {
            const n = base[dash + 1 ..];
            if (n.len != 0 and for (n) |ch| {
                if (!std.ascii.isDigit(ch)) break false;
            } else true) base = base[0..dash];
        }
        for (std.enums.values(Start)) |st| if (std.mem.eql(u8, st.name(), base)) return st;
        return null;
    }

    /// The new instance's name before a number makes it unique.
    pub fn name(st: Start) []const u8 {
        return switch (st) {
            .empty => "mask",
            else => @tagName(st),
        };
    }

    fn label(st: Start) Str {
        return switch (st) {
            .shadows => .mask_start_shadows,
            .midtones => .mask_start_midtones,
            .highlights => .mask_start_highlights,
            .sky => .mask_start_sky,
            .empty => .mask_start_empty,
        };
    }
};

/// The key of a new instance of `id` named after `base`, unique in `e` (`base`, then
/// `base-2`, `base-3`…).
pub fn newKey(e: *const modules.Edit, id: modules.Id, base: []const u8) Key {
    var k: Key = .{};
    var n: usize = 1;
    while (true) : (n += 1) {
        var name_buf: [pipe.max_name]u8 = undefined;
        const name = if (n == 1) base else std.fmt.bufPrint(&name_buf, "{s}-{d}", .{ base, n }) catch unreachable; // short bases
        if (e.find(id, name) != null) continue;
        var wr: std.Io.Writer = .fixed(&k.buf);
        wr.print("{s}:{s}", .{ @tagName(id), name }) catch unreachable;
        k.len = @intCast(wr.end);
        return k;
    }
}

/// The most denoise instances with a mask an edit is given here: each is one more denoise.
pub const max_denoise_masks = 3;

/// Whether module `id` has as many instances with a name as it may be given.
pub fn noRoom(e: *const modules.Edit, id: modules.Id) bool {
    if (id != .denoise) return false;
    var n: usize = 0;
    for (e.instances.items) |i| n += @intFromBool(i.id() == id and i.name.len != 0);
    return n >= max_denoise_masks;
}

/// "+ Add a masked adjustment": a menu of the tab's modules that take masks and repeat, then
/// one of starts (straight to it when there is one module); the start chosen adds an instance
/// of the module with its mask.
fn addMasked(ui: *Ui, bid: Id, s: *Sidebar, doc: *const Document) Ui.Error!void {
    var ids: [modules.list.len]modules.Id = undefined;
    var n: usize = 0;
    for (std.enums.values(modules.Id)) |id| {
        const info = modules.info(id);
        const task = taskOf(id) orelse continue;
        if (info.masks and info.repeatable and (s.task == .masks or task == s.task)) {
            ids[n] = id;
            n += 1;
        }
    }
    if (n == 0) return;
    const pick_id = Id.from(bid, @src(), 0);
    const start_id = Id.from(bid, @src(), 0);
    try ui.open(.none, .{ .width = .fill, .padding = .{ .left = w.module_pad, .right = w.module_pad, .top = 14, .bottom = 4 } });
    if (try w.button(ui, bid, .{ .str = .mask_add }, .{ .width = .fill })) {
        if (n == 1) {
            s.adding = ids[0];
            try w.openMenu(ui, start_id);
        } else try w.openMenu(ui, pick_id);
    }
    try w.tooltip(ui, bid, .{ .str = .tip_mask_add });
    ui.close();
    const r = ui.interaction(bid).rect orelse return;
    if (try w.menu(ui, pick_id, .{ .anchor = .{ .rect = r } })) |menu_| {
        var menu = menu_;
        defer menu.end();
        for (ids[0..n]) |id| if (try menu.item(.{ .str = words.module(id) }, .{ .enabled = !noRoom(&doc.edit, id) })) {
            s.adding = id;
            try w.openMenu(ui, start_id);
        };
    }
    var menu = try w.menu(ui, start_id, .{ .anchor = .{ .rect = r } }) orelse return;
    defer menu.end();
    const id = s.adding orelse return;
    for (std.enums.values(Start)) |st| {
        if (st == .empty) try menu.separator();
        if (try menu.item(try ui.format(.mask_add_start, &.{ ui.say(words.module(id)), ui.say(st.label()) }), .{ .enabled = !noRoom(&doc.edit, id) })) {
            const key = newKey(&doc.edit, id, st.name());
            s.mask = .{ .key = key, .mask = st.mask(), .record = true };
            s.mask_key = key;
            s.show_mask = false;
            s.adding = null;
            if (s.accordion) s.fold(key, .toggle, false);
        }
    }
}

/// The mask's picker: a button that lets the photo be marked; the program reads the mark for
/// the instance in `Sidebar.mask_picker` and sets the ranges from it.
fn maskPicker(ui: *Ui, bid: Id, s: *Sidebar, c: *cv.Canvas, key: Key) Ui.Error!void {
    const t = &ui.theme;
    const mine = if (s.mask_picker) |p| p.eql(key) else false;
    const active = mine and c.picking;
    try ui.leaf(.none, .{ .height = .px(2) });
    if (try w.button(ui, bid, .{ .str = .mask_pick }, .{ .kind = if (active) .primary else .normal, .width = .fill })) {
        if (active) {
            c.picking = false;
            c.pick_from = null;
        } else {
            c.picking = true;
            c.picked = null;
            s.mask_picker = key;
            s.mask_note = null;
            s.picker = null;
        }
    }
    try w.tooltip(ui, bid, .{ .str = .tip_mask_pick });
    if (mine) if (s.mask_note) |n| try ui.textIn(.none, .{ .str = n }, .{ .size = t.small_size, .color = t.text_dim }, .{ .width = .fill, .clip = true });
    try ui.leaf(.none, .{ .height = .px(2) });
}

/// What instance `key`'s mask would read of `area` (fractions of the upright photo): the area
/// developed small up to that instance, in the scene's light; null when nothing can be read.
pub fn sampleArea(gpa: Allocator, io: std.Io, image: raw.SensorImage, doc: *const Document, key: []const u8, area: [4]f64) !?kernels.mask.Sampled {
    const up = image.orientation.size(image.crop.width, image.crop.height);
    const fw: f64 = @floatFromInt(up[0]);
    const fh: f64 = @floatFromInt(up[1]);
    const x0: u32 = @intFromFloat(std.math.clamp(@floor(area[0] * fw), 0, fw - 1));
    const y0: u32 = @intFromFloat(std.math.clamp(@floor(area[1] * fh), 0, fh - 1));
    const x1: u32 = @intFromFloat(std.math.clamp(@ceil((area[0] + area[2]) * fw), @as(f64, @floatFromInt(x0 + 1)), fw));
    const y1: u32 = @intFromFloat(std.math.clamp(@ceil((area[1] + area[3]) * fh), @as(f64, @floatFromInt(y0 + 1)), fh));
    const region: core.Rect = .{ .x = x0, .y = y0, .width = x1 - x0, .height = y1 - y0 };
    // Small: a sample, not the picture.
    const long = @max(region.width, region.height);
    const div = @max(1, (long + max_sample - 1) / max_sample);
    const view = try kernels.develop.uprightView(image, region, @max(region.width / div, 1), @max(region.height / div, 1));
    var plan = try doc.planBefore(key);
    defer plan.deinit();
    var rgb = try kernels.develop.sceneView(gpa, io, image, view, plan.options);
    defer rgb.deinit(gpa);
    const work = try gpa.alloc(f32, rgb.pixels.len);
    defer gpa.free(work);
    // An exposure's or a sharpening's mask reads the light with the edit's exposures in, a
    // denoise's with the picture's own; the others without.
    const k = try modules.Edit.parseKey(key, null);
    const prescale: f32 = if (k.module == .exposure or k.module == .sharpen or k.module == .denoise) 1 else 1 / kernels.exposure.gain(plan.options.change(image));
    return kernels.mask.sampled(rgb.pixels, prescale, work);
}

/// The longest side of a picker's sample, in pixels.
const max_sample = 96;

/// The edit's named masks: which one the ranges are met with (none, or one of them), and the
/// mask saved under a name to use in other modules. True when `m` changed.
fn namedMasks(ui: *Ui, rid: Id, s: *Sidebar, doc: *const Document, key: Key, m: *Parametric) Ui.Error!bool {
    const t = &ui.theme;
    var changed = false;
    const masks = doc.edit.masks.items;
    if (masks.len != 0) {
        const labels = try ui.arena().alloc(Ui.Label, masks.len + 1);
        labels[0] = .{ .str = .mask_named_none };
        var sel: usize = 0;
        for (masks, labels[1..], 1..) |nm, *l, k| {
            l.* = .{ .data = nm.name };
            if (m.named) |*cur| if (std.mem.eql(u8, cur.slice(), nm.name)) {
                sel = k;
            };
        }
        try ui.open(.none, .{ .width = .fill, .align_y = .center, .gap = 8 });
        try ui.textIn(.none, .{ .str = .mask_named }, .{ .size = t.text_size, .color = t.text }, .{ .width = .px(96) });
        if (try w.dropdown(ui, Id.from(rid, @src(), 0), labels, &sel, .{})) {
            if (sel == 0) m.named = null else {
                // Starting from a named mask: its own ranges take the whole scales again.
                m.* = .{ .refine = m.refine, .opacity = m.opacity, .named = .of(masks[sel - 1].name) };
            }
            changed = true;
        }
        ui.close();
    }
    // Saving needs ranges of its own (a named mask uses no other).
    if (m.named != null) return changed;
    const mine = if (s.naming) |k| k.eql(key) else false;
    if (mine) {
        const fid = Id.from(rid, @src(), 0);
        if (s.focus_name) {
            ui.setFocus(fid);
            s.focus_name = false;
        }
        try ui.text(.none, .{ .str = .mask_name_hint }, .{ .size = t.small_size, .color = t.text_dim });
        if (try w.textField(ui, fid, &s.typed, .{})) |done| {
            s.naming = null;
            ui.requestFrame();
            if (done and pipe.validName(s.typed.slice())) s.save_named = .{ .key = key, .name = .of(s.typed.slice()), .mask = m.* };
        }
    } else {
        const bid = Id.from(rid, @src(), 0);
        if (try w.button(ui, bid, .{ .str = .mask_save_named }, .{ .width = .fill })) {
            s.naming = key;
            s.typed = .{};
            s.typed.set("mask");
            s.focus_name = true;
        }
        try w.tooltip(ui, bid, .{ .str = .tip_mask_save_named });
    }
    return changed;
}

/// M: the mask last named shown over the photo, or not.
fn maskKey(ui: *Ui, s: *Sidebar) void {
    if (ui.typing()) return;
    const k = ui.peekKey() orelse return;
    if (k.key != .m or k.action != .press or k.mods.ctrl or k.mods.alt or k.mods.shift) return;
    if (s.mask_key == null) return;
    s.show_mask = !s.show_mask;
    ui.consumeKey();
    ui.requestFrame();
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
        s.range_note = .agx_auto_range_reading;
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
            const precision = if (f.whole) 0 else precisionOf(r.min, r.max);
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
            s.mask_picker = null;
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
