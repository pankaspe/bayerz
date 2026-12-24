//! A person's own presets of the modules, in the sidebar: the menu of an open module's row (one
//! of them applied, the values saved under a name) and the sheets that name, rename and delete
//! them. The list is `bz_edit.ModulePresets`; the changes asked are the program's to write.

const std = @import("std");
const Allocator = std.mem.Allocator;
const bz_ui = @import("bz_ui");
const modules = @import("bz_modules");
const pipe = @import("bz_pipe");
const core = @import("bz_core");
const words = @import("words.zig");
const ModulePresets = @import("bz_edit").ModulePresets;
const Title = ModulePresets.Title;
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const Str = bz_ui.Str;
const w = bz_ui.widgets;

/// What the program keeps of them, for every photo.
pub const State = struct {
    list: ModulePresets = .{},
    naming: ?Naming = null,
    managing: ?Managing = null,
    /// A change asked by a sheet: the program writes it, then calls `done`.
    ask: ?ModulePresets.Change = null,

    pub const Naming = struct {
        params: modules.Params,
        edit: w.Edit = .{},
        focus: bool = true,
        problem: ?Str = null,
    };

    pub const Managing = struct {
        module: modules.Id,
        /// The one whose name is typed, or asked about before it is deleted.
        at: ?Title = null,
        doing: enum { renaming, deleting } = .renaming,
        edit: w.Edit = .{},
        focus: bool = false,
        problem: ?Str = null,
    };

    /// One of its sheets is open.
    pub fn open(s: *const State) bool {
        return s.naming != null or s.managing != null;
    }

    pub fn deinit(s: *State, gpa: Allocator) void {
        s.list.deinit(gpa);
    }

    /// Writes the change asked to the file at `path`; the list is what the file holds then, also
    /// when another window's changes kept this one out.
    pub fn save(s: *State, gpa: Allocator, io: std.Io, dir: std.Io.Dir, path: []const u8) Allocator.Error!void {
        const change = s.ask orelse return;
        var diag: core.Diagnostic = .{ .reason = "" };
        const now = ModulePresets.update(gpa, io, dir, path, change, &diag) catch |err| {
            const why: ?Str = switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                error.NameTaken => .own_presets_taken,
                error.TooMany => .own_presets_full,
                // Gone already is deleted.
                error.NoSuchPreset => if (change == .delete) null else .own_presets_gone,
                else => {
                    if (!@import("builtin").is_test) std.log.warn("{s}: the modules' presets cannot be saved: {s} ({t})", .{ path, diag.reason, err });
                    return s.done(.own_presets_failed);
                },
            };
            const held = ModulePresets.load(gpa, io, dir, path, null) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return s.done(why),
            };
            s.list.deinit(gpa);
            s.list = held;
            s.done(why);
            // Its row went with it: the sheet stays, with why.
            if (err == error.NoSuchPreset) if (s.managing) |*m| {
                m.at = null;
                m.focus = false;
            };
            return;
        };
        s.list.deinit(gpa);
        s.list = now;
        s.done(null);
    }

    /// The change asked was made (`why` null), or was not.
    pub fn done(s: *State, why: ?Str) void {
        s.ask = null;
        if (s.naming) |*n| {
            if (why == null) {
                s.naming = null;
            } else {
                n.problem = why;
                n.focus = true;
                n.edit.all = true;
            }
        }
        if (s.managing) |*m| {
            m.problem = why;
            // Refused: the name selected, to type another over it.
            if (why == null) m.at = null else {
                m.focus = m.doing == .renaming;
                m.edit.all = true;
            }
        }
    }
};

/// What the menu asked of the module.
pub const Picked = union(enum) { defaults, preset: ModulePresets.Preset };

/// The menu under the presets' button of the row `layer_id`, whose values are `params`. Call it
/// every frame the row is written; `pressed`: the button was.
pub fn menu(ui: *Ui, s: *State, layer_id: Id, pressed: bool, params: modules.Params, defaults: modules.Params) Ui.Error!?Picked {
    const button = w.presetsId(layer_id);
    const id = Id.from(button, @src(), 0);
    if (pressed) try w.openMenu(ui, id);
    const at = ui.interaction(button).rect orelse return null;
    var m = try w.menu(ui, id, .{ .anchor = .{ .rect = at }, .at = .{ .end, .end }, .pivot = .{ .end, .start } }) orelse return null;
    defer m.end();
    const module = std.meta.activeTag(params);
    var picked: ?Picked = null;
    if (try m.item(.{ .str = .own_presets_defaults }, .{ .checked = std.meta.eql(params, defaults) })) picked = .defaults;
    try m.separator();
    var any = false;
    for (s.list.items.items) |*p| if (p.module() == module) {
        any = true;
        if (try m.item(.{ .data = p.title.slice() }, .{ .checked = std.meta.eql(p.params, params) })) picked = .{ .preset = p.* };
    };
    if (any) try m.separator();
    if (try m.item(.{ .str = .own_presets_save }, .{ .checked = false })) {
        s.managing = null;
        s.naming = .{ .params = params };
        // Values that have a name start from it.
        if (s.list.matching(params)) |p| s.naming.?.edit.set(p.title.slice());
    }
    if (try m.item(.{ .str = .own_presets_manage }, .{ .checked = false, .enabled = any })) {
        s.naming = null;
        s.managing = .{ .module = module };
    }
    return picked;
}

/// The sheets, over `area`, while one is open.
pub fn sheets(ui: *Ui, s: *State, area: Ui.Rect) Ui.Error!void {
    if (s.naming != null) try nameSheet(ui, s, area);
    if (s.managing != null) try manageSheet(ui, s, area);
}

fn typed(e: *const w.Edit) ?Title {
    return .of(std.mem.trim(u8, e.slice(), " "));
}

fn escaped(ui: *Ui) bool {
    return if (ui.peekKey()) |k| k.key == .escape and k.action == .press else false;
}

fn nameSheet(ui: *Ui, s: *State, area: Ui.Rect) Ui.Error!void {
    const n = &s.naming.?;
    const t = &ui.theme;
    const id = ui.id(@src());
    const module = std.meta.activeTag(n.params);
    var shown = true;
    if (try w.sheet(ui, id, &shown, try ui.format(.own_presets_save_title, &.{ui.say(words.module(module))}), .{ .area = area, .width = 440 })) |sh| {
        // The field takes Escape: read before it.
        const escape = escaped(ui);
        const field = Id.from(id, @src(), 0);
        if (n.focus) {
            ui.setFocus(field);
            n.focus = false;
        }
        const done = try w.textField(ui, field, &n.edit, .{ .accept = w.labelChar, .quiet = true });
        const title = typed(&n.edit);
        const replaces = if (title) |x| s.list.find(module, x.slice()) != null else false;
        const line: Str = n.problem orelse if (replaces) .own_presets_replaces else .own_presets_save_hint;
        try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = line }, .{ .size = t.small_size, .color = if (n.problem != null or replaces) t.text else t.text_dim }, .{});
        try ui.open(.none, .{ .width = .fill, .gap = 8, .align_y = .center });
        try ui.leaf(.none, .{ .width = .fill });
        const cancel = try w.button(ui, Id.from(id, @src(), 0), .{ .str = .filters_save_cancel }, .{});
        const go = try w.button(ui, Id.from(id, @src(), 0), .{ .str = if (replaces) .own_presets_replace else .filters_save_do }, .{ .kind = .primary });
        ui.close();
        sh.end();
        if (go or (done orelse false)) {
            if (title) |x| {
                const p: ModulePresets.Preset = .{ .title = x, .params = n.params };
                s.ask = if (replaces) .{ .replace = p } else .{ .put = p };
            } else {
                n.problem = .own_presets_invalid;
                n.focus = true;
            }
            ui.requestFrame();
        } else if (cancel or escape) {
            shown = false;
            ui.requestFrame();
        }
    }
    if (!shown) s.naming = null;
}

fn manageSheet(ui: *Ui, s: *State, area: Ui.Rect) Ui.Error!void {
    const m = &s.managing.?;
    const t = &ui.theme;
    const id = ui.id(@src());
    var shown = true;
    if (try w.sheet(ui, id, &shown, try ui.format(.own_presets_manage_title, &.{ui.say(words.module(m.module))}), .{ .area = area, .width = 440 })) |sh| {
        try ui.open(.none, .{ .width = .fill, .direction = .column, .gap = 2 });
        if (s.list.count(m.module) == 0) try ui.text(.none, .{ .str = .own_presets_none }, .{ .size = t.text_size, .color = t.text_dim });
        for (s.list.items.items, 0..) |*p, i| if (p.module() == m.module) {
            const rid = Id.from(id, @src(), i);
            const this = if (m.at) |*a| std.mem.eql(u8, a.slice(), p.title.slice()) else false;
            try ui.open(.none, .{ .width = .fill, .height = .px(t.control_height + 4), .align_y = .center, .gap = 6 });
            defer ui.close();
            if (this and m.doing == .renaming) {
                const field = Id.from(rid, @src(), 0);
                const focusing = m.focus;
                if (focusing) {
                    ui.setFocus(field);
                    m.focus = false;
                }
                if (try w.textField(ui, field, &m.edit, .{ .accept = w.labelChar })) |done| if (!focusing) {
                    if (!done) {
                        m.at = null;
                        m.problem = null;
                    } else if (typed(&m.edit)) |to| {
                        s.ask = .{ .rename = .{ .module = m.module, .title = p.title, .to = to } };
                    } else {
                        m.problem = .own_presets_invalid;
                        m.focus = true;
                    }
                    ui.requestFrame();
                };
                continue;
            }
            if (this) {
                try ui.textIn(.none, try ui.format(.own_presets_delete_ask, &.{p.title.slice()}), .{ .size = t.text_size, .color = t.text }, .{ .width = .fill, .clip = true });
                if (try w.button(ui, Id.from(rid, @src(), 0), .{ .str = .filters_save_cancel }, .{})) {
                    m.at = null;
                    ui.requestFrame();
                }
                if (try w.button(ui, Id.from(rid, @src(), 0), .{ .str = .own_presets_delete }, .{ .kind = .primary })) {
                    s.ask = .{ .delete = .{ .module = m.module, .title = p.title } };
                    ui.requestFrame();
                }
                continue;
            }
            try ui.textIn(.none, .{ .data = p.title.slice() }, .{ .size = t.text_size, .color = t.text }, .{ .width = .fill, .clip = true });
            const rename = try w.button(ui, Id.from(rid, @src(), 0), .{ .str = .own_presets_rename_tip }, .{});
            const delete = try w.iconButton(ui, Id.from(rid, @src(), 0), w.paintDelete, .{ .tip = .{ .str = .own_presets_delete_tip } });
            if (rename or delete) {
                m.at = p.title;
                m.problem = null;
                m.doing = if (rename) .renaming else .deleting;
                m.edit = .{};
                m.edit.set(p.title.slice());
                m.focus = rename;
                ui.requestFrame();
            }
        };
        ui.close();
        if (m.problem) |why| try w.paragraph(ui, Id.from(id, @src(), 0), .{ .str = why }, .{ .size = t.small_size, .color = t.text }, .{});
        sh.end();
    }
    if (!shown) s.managing = null;
}

/// The history's name of a preset applied: `own-` and what of `title` a name takes (accents
/// taken off, other scripts left out).
pub fn entryName(title: []const u8, buf: *[pipe.max_name]u8) []const u8 {
    const prefix = entry_prefix;
    @memcpy(buf[0..prefix.len], prefix);
    var n: usize = prefix.len;
    var it: std.unicode.Utf8Iterator = .{ .bytes = title, .i = 0 };
    while (it.nextCodepoint()) |c| {
        if (n == buf.len) break;
        const plain: u8 = switch (c) {
            'a'...'z', '0'...'9' => @intCast(c),
            'A'...'Z' => @intCast(c + ('a' - 'A')),
            'à'...'å', 'À'...'Å' => 'a',
            'è'...'ë', 'È'...'Ë' => 'e',
            'ì'...'ï', 'Ì'...'Ï' => 'i',
            'ò'...'ö', 'Ò'...'Ö' => 'o',
            'ù'...'ü', 'Ù'...'Ü' => 'u',
            'ç', 'Ç' => 'c',
            'ñ', 'Ñ' => 'n',
            ' ', '-', '_' => '-',
            else => continue,
        };
        if (plain == '-' and buf[n - 1] == '-') continue;
        buf[n] = plain;
        n += 1;
    }
    return std.mem.trimEnd(u8, buf[0..n], "-");
}

const entry_prefix = "own-";

/// The words of a history entry named by `entryName`; null for another's name.
pub fn entryWords(ui: *Ui, name: []const u8) Ui.Error!?Ui.Label {
    if (std.mem.eql(u8, name, "own")) return .{ .str = .own_presets_entry };
    if (!std.mem.startsWith(u8, name, entry_prefix)) return null;
    const out = try ui.arena().dupe(u8, name[entry_prefix.len..]);
    std.mem.replaceScalar(u8, out, '-', ' ');
    if (out.len > 0) out[0] = std.ascii.toUpper(out[0]);
    return try ui.format(.change_preset_level, &.{out});
}

test {
    _ = @import("tests/own_presets_test.zig");
}
