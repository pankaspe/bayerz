//! A photo's edit as the darkroom changes it, kept in its sidecar (`FILE.bz`) as the command
//! line keeps it: every change is an entry of the current variant's history, written at once,
//! the file replaced whole or not at all. A change being made (a slider held) is shown first
//! and recorded once it ends, so a drag is one entry. Before each change the file is read again:
//! a change made meanwhile by another program is kept, and this one goes on top. A sidecar that
//! cannot be read is never written over: the edit is shown as it can be and nothing changes.
//! The history is walked the same way (undo, redo, a point chosen), snapshots pinned and
//! variants made, switched and deleted; what "before" shows is chosen here too: the photo
//! unedited, a snapshot or a variant. An edit copied from one photo is pasted on another as one
//! entry, the whole edit becoming the copy.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const modules = @import("bz_modules");
const bz_edit = @import("bz_edit");
const Sidecar = bz_edit.Sidecar;
const Variant = bz_edit.Variant;
const pipe = @import("bz_pipe");
const detail = @import("logging.zig").detail;
const Edit = modules.Edit;
const Document = @This();

gpa: Allocator,
io: std.Io,
dir: std.Io.Dir,
/// The sidecar's path in `dir`: the photo's with `.bz` added.
path: []u8,
sidecar: Sidecar,
/// What the photo is developed with: the current variant's edit, with the change being made on
/// top.
edit: Edit,
/// Changes with `edit`: a develop of another generation shows an older edit.
generation: u64 = 1,
/// The edit was changed outside Bayerz since its history was last written: the history
/// does not give it (the next change records it first).
outside: bool = false,
/// The sidecar's bytes as last read or written; null while there is no file.
known: ?[]u8 = null,
/// Why the edit cannot be changed: its sidecar could not be read.
locked: ?[]const u8 = null,
/// Why the last change could not be saved, until one is.
unsaved: ?[]const u8 = null,
/// The change being made: shown, not yet recorded.
pending: ?Change = null,
/// The instance whose mask is shown over the photo (`showMask`), by key.
shown_mask: ?Change = null,
/// With `shown_mask`, a colour grading's zone shown (its part of the mask).
shown_zone: ?modules.colour_grading.Zone = null,
/// The mask being changed: shown, not yet recorded (its components owned).
pending_mask: ?PendingMask = null,
/// An instance's parameters being changed together: shown, not yet recorded.
pending_params: ?PendingParams = null,
/// What "before" shows.
compare: Compare = .original,
/// Changes with what "before" shows: 0 for the photo unedited, else a hash of the edit.
before_key: u64 = 0,
/// The point looked at (`setPeek`), and its edit (owned; null where it is the edit shown).
peek: ?Peek = null,
peek_edit: ?Edit = null,

/// A point of the edit looked at in passing: after this many entries of the history, a
/// snapshot, a variant.
pub const Peek = union(enum) {
    step: usize,
    snapshot: usize,
    variant: Name,

    pub fn eql(a: ?Peek, b: ?Peek) bool {
        const x = a orelse return b == null;
        const y = b orelse return false;
        return switch (x) {
            .step => |n| y == .step and y.step == n,
            .snapshot => |n| y == .snapshot and y.snapshot == n,
            .variant => |*n| y == .variant and std.mem.eql(u8, n.slice(), y.variant.slice()),
        };
    }
};

/// What the edit is compared with.
pub const Compare = union(enum) {
    /// The photo unedited.
    original,
    /// A snapshot of the current variant, by index.
    snapshot: usize,
    /// A variant, by name.
    variant: Name,
};

/// A variant's name, kept by value.
pub const Name = struct {
    buf: [pipe.max_name]u8 = undefined,
    len: u8 = 0,

    pub fn of(s: []const u8) Name {
        var n: Name = .{};
        const k: u8 = @intCast(@min(s.len, n.buf.len));
        @memcpy(n.buf[0..k], s[0..k]);
        n.len = k;
        return n;
    }

    pub fn slice(n: *const Name) []const u8 {
        return n.buf[0..n.len];
    }
};

/// One `key=value`, as `Edit.set` takes them.
pub const Change = struct {
    buf: [max_text]u8 = undefined,
    len: u16 = 0,
    eq: u16 = 0,

    pub const max_text = 192;

    pub fn init(k: []const u8, v: []const u8) error{TooLong}!Change {
        var c: Change = .{};
        if (k.len + 1 + v.len > max_text) return error.TooLong;
        @memcpy(c.buf[0..k.len], k);
        c.buf[k.len] = '=';
        @memcpy(c.buf[k.len + 1 ..][0..v.len], v);
        c.len = @intCast(k.len + 1 + v.len);
        c.eq = @intCast(k.len);
        return c;
    }

    pub fn key(c: *const Change) []const u8 {
        return c.buf[0..c.eq];
    }

    pub fn value(c: *const Change) []const u8 {
        return c.buf[c.eq + 1 .. c.len];
    }

    pub fn text(c: *const Change) []const u8 {
        return c.buf[0..c.len];
    }
};

/// An instance's mask as `Edit.setInstanceMask` takes it, or a named mask as `Edit.setMask`
/// does.
pub const PendingMask = struct {
    /// The instance's key (the named mask's name), in `key` of a change with no value.
    key: Change,
    /// A named mask's (no opacity).
    named: bool = false,
    components: []const pipe.mask.Component,
    refine: pipe.mask.Refine,
    opacity: f32,
};

pub const PendingParams = struct {
    /// The instance's key and the entry's name, each in `key` of a change with no value.
    key: Change,
    name: Change,
    /// The instance as it is to be recorded (owned).
    edit: Edit,
};

pub const Error = Allocator.Error || Edit.Error || error{ Locked, TooLong };

pub const HistoryError = Allocator.Error || error{ Locked, NothingToUndo, NothingToRedo };

pub const SnapshotError = Allocator.Error || error{ Locked, TooMany, NoSuchStep, NotFound, InvalidName };

pub const VariantError = Allocator.Error || Sidecar.ChangeError || error{Locked};

/// The edit of photo `photo` (a path in `dir`, which must outlive the document): its sidecar's
/// current variant, or none when there is no sidecar. One that cannot be read leaves the edit
/// empty and locked.
pub fn open(gpa: Allocator, io: std.Io, dir: std.Io.Dir, photo: []const u8) Allocator.Error!Document {
    const path = try std.mem.concat(gpa, u8, &.{ photo, bz_edit.extension });
    errdefer gpa.free(path);
    var d: Document = .{ .gpa = gpa, .io = io, .dir = dir, .path = path, .sidecar = try Sidecar.init(gpa), .edit = .{} };
    errdefer d.sidecar.deinit(gpa);
    switch (try d.read()) {
        .none => {},
        .bytes => |bytes| {
            errdefer gpa.free(bytes);
            var why: core.Diagnostic = .{ .reason = "not a sidecar" };
            if (Sidecar.parse(gpa, bytes, &why)) |s| {
                d.sidecar.deinit(gpa);
                d.sidecar = s;
                d.known = bytes;
            } else |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                error.NewerSchema => {
                    d.locked = "written by a newer Bayerz";
                    gpa.free(bytes);
                },
                else => {
                    d.locked = why.reason;
                    gpa.free(bytes);
                },
            }
        },
        .failed => |reason| d.locked = reason,
    }
    errdefer if (d.known) |k| gpa.free(k);
    d.edit = try d.sidecar.active().edit.clone(gpa);
    errdefer d.edit.deinit(gpa);
    d.outside = !try d.sidecar.active().recorded(gpa);
    return d;
}

pub fn deinit(d: *Document) void {
    d.gpa.free(d.path);
    if (d.pending_mask) |m| Edit.freeComponents(d.gpa, m.components);
    if (d.pending_params) |*pp| pp.edit.deinit(d.gpa);
    if (d.peek_edit) |*e| e.deinit(d.gpa);
    d.sidecar.deinit(d.gpa);
    d.edit.deinit(d.gpa);
    if (d.known) |k| d.gpa.free(k);
    d.* = undefined;
}

const Read = union(enum) { none, bytes: []u8, failed: []const u8 };

fn read(d: *const Document) Allocator.Error!Read {
    const bytes = d.dir.readFileAlloc(d.io, d.path, d.gpa, .limited(Sidecar.max_bytes + 1)) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.FileNotFound => return .none,
        error.StreamTooLong => return .{ .failed = "over 16 MB" },
        else => return .{ .failed = @errorName(err) },
    };
    return .{ .bytes = bytes };
}

/// Shows `key` set to `value` (`Edit.set`'s words) without recording it; `commit` records it.
/// Another key's change still pending is recorded first.
pub fn set(d: *Document, key: []const u8, value: []const u8) Error!void {
    if (d.locked != null) return error.Locked;
    const made = try Change.init(key, value);
    if (d.pending_mask != null or d.pending_params != null) try d.commit();
    if (d.pending) |p| if (!std.mem.eql(u8, p.key(), key)) try d.commit();
    var next = try d.sidecar.active().edit.clone(d.gpa);
    errdefer next.deinit(d.gpa);
    try next.set(d.gpa, key, value, null);
    d.edit.deinit(d.gpa);
    d.edit = next;
    d.pending = made;
    d.generation += 1;
}

/// `set`, recorded at once: a switch, a choice.
pub fn change(d: *Document, key: []const u8, value: []const u8) Error!void {
    try d.set(key, value);
    try d.commit();
}

/// Shows instance `key`'s mask as `components`, `refine` and `opacity` without recording it;
/// `commit` records it. A change of something else still pending is recorded first.
pub fn setMask(d: *Document, key: []const u8, components: []const pipe.mask.Component, refine: pipe.mask.Refine, opacity: f32) Error!void {
    if (d.locked != null) return error.Locked;
    const made = try Change.init(key, "");
    if (d.pending != null or d.pending_params != null) try d.commit();
    if (d.pending_mask) |m| if (m.named or !std.mem.eql(u8, m.key.key(), key)) try d.commit();
    var next = try d.sidecar.active().edit.clone(d.gpa);
    errdefer next.deinit(d.gpa);
    try next.setInstanceMask(d.gpa, key, components, refine, opacity, null);
    const owned = try Edit.dupeComponents(d.gpa, components);
    d.edit.deinit(d.gpa);
    d.edit = next;
    if (d.pending_mask) |m| Edit.freeComponents(d.gpa, m.components);
    d.pending_mask = .{ .key = made, .components = owned, .refine = refine, .opacity = opacity };
    d.generation += 1;
}

/// Shows the named mask `name` as `components` and `refine` (added when the edit lacks it)
/// without recording it; `commit` records it. A change of something else pending is recorded
/// first.
pub fn setNamedMask(d: *Document, name: []const u8, components: []const pipe.mask.Component, refine: pipe.mask.Refine) Error!void {
    if (d.locked != null) return error.Locked;
    const made = try Change.init(name, "");
    if (d.pending != null or d.pending_params != null) try d.commit();
    if (d.pending_mask) |m| if (!m.named or !std.mem.eql(u8, m.key.key(), name)) try d.commit();
    var next = try d.sidecar.active().edit.clone(d.gpa);
    errdefer next.deinit(d.gpa);
    try next.setMask(d.gpa, name, components, refine, null);
    const owned = try Edit.dupeComponents(d.gpa, components);
    d.edit.deinit(d.gpa);
    d.edit = next;
    if (d.pending_mask) |m| Edit.freeComponents(d.gpa, m.components);
    d.pending_mask = .{ .key = made, .named = true, .components = owned, .refine = refine, .opacity = 1 };
    d.generation += 1;
}

/// `setMask`, recorded at once.
pub fn changeMask(d: *Document, key: []const u8, components: []const pipe.mask.Component, refine: pipe.mask.Refine, opacity: f32) Error!void {
    try d.setMask(key, components, refine, opacity);
    try d.commit();
}

/// Records the change pending, if any, in the history of the current variant (on top of what
/// the sidecar holds now) and saves the sidecar. A failed save is kept in `unsaved`.
pub fn commit(d: *Document) Allocator.Error!void {
    if (d.pending_params) |pp| {
        d.pending_params = null;
        var edit = pp.edit;
        defer edit.deinit(d.gpa);
        try d.refresh();
        try edit.carryMasks(d.gpa, &d.sidecar.active().edit);
        if (d.locked == null) try d.record(.{ .preset = .{ .name = pp.name.key(), .edit = edit } });
        try d.reload();
        return;
    }
    if (d.pending_mask) |m| {
        d.pending_mask = null;
        defer Edit.freeComponents(d.gpa, m.components);
        try d.refresh();
        if (d.locked == null) try d.record(if (m.named)
            .{ .named_mask = .{ .name = m.key.key(), .components = m.components, .refine = m.refine } }
        else
            .{ .mask = .{ .instance = m.key.key(), .components = m.components, .refine = m.refine, .opacity = m.opacity } });
        try d.reload();
        return;
    }
    const p = d.pending orelse return;
    d.pending = null;
    try d.refresh();
    if (d.locked == null) {
        if (Edit.normalize(d.gpa, p.key(), p.value(), null)) |text| {
            defer d.gpa.free(text);
            try d.record(.{ .set = text });
        } else |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {},
        }
    }
    try d.reload();
}

/// Shows instance `key`'s parameters as `params` (its switch, mask, opacity and label kept;
/// a module's own instance added when the edit lacks it) without recording them; `commit` records them as one entry, under `name` (a look's, or a
/// word for what changed). Something else pending is recorded first.
pub fn setParams(d: *Document, key: []const u8, name: []const u8, params: modules.Params) Error!void {
    if (d.locked != null) return error.Locked;
    const made = try Change.init(key, "");
    const named = try Change.init(name, "");
    const k = try Edit.parseKey(key, null);
    if (std.meta.activeTag(params) != k.module) return error.InvalidValue;
    switch (params) {
        inline else => |p| try pipe.param.check(@TypeOf(p), p),
    }
    if (d.pending != null or d.pending_mask != null) try d.commit();
    if (d.pending_params) |pp| if (!std.mem.eql(u8, pp.key.key(), key) or !std.mem.eql(u8, pp.name.key(), name)) try d.commit();
    // A module's own instance the edit lacks is added (as the crop drawn on the photo is).
    const own: Edit.Instance = .{ .name = "", .params = params };
    const was = d.sidecar.active().edit.find(k.module, k.instance) orelse if (k.instance.len == 0) &own else return error.NoSuchInstance;
    var one: Edit = .{};
    errdefer one.deinit(d.gpa);
    {
        const inst_name = try d.gpa.dupe(u8, k.instance);
        errdefer d.gpa.free(inst_name);
        const mask = try Edit.dupeComponents(d.gpa, was.mask);
        errdefer Edit.freeComponents(d.gpa, mask);
        try one.instances.append(d.gpa, .{ .name = inst_name, .params = params, .mask = mask, .opacity = was.opacity, .refine = was.refine, .enabled = was.enabled });
    }
    var next = try d.sidecar.active().edit.clone(d.gpa);
    errdefer next.deinit(d.gpa);
    try next.merge(d.gpa, &one, null);
    d.edit.deinit(d.gpa);
    d.edit = next;
    if (d.pending_params) |*pp| pp.edit.deinit(d.gpa);
    d.pending_params = .{ .key = made, .name = named, .edit = one };
    d.generation += 1;
}

/// `setParams`, recorded at once.
pub fn changeParams(d: *Document, key: []const u8, name: []const u8, params: modules.Params) Error!void {
    try d.setParams(key, name, params);
    try d.commit();
}

/// Puts instance `key`'s values back to its module's defaults (its switch and mask kept): one
/// entry, recorded at once. A change pending is recorded first.
pub fn reset(d: *Document, key: []const u8) Error!void {
    if (d.locked != null) return error.Locked;
    try d.commit();
    try d.refresh();
    if (d.locked == null) try d.record(.{ .reset = key });
    try d.reload();
}

/// Sets instance `key`'s values to its module's preset `level` and switches it on (its mask
/// kept; the instance added when the edit lacks it): one entry, recorded at once. A change
/// pending is recorded first.
pub fn applyPreset(d: *Document, key: []const u8, level: modules.Level) Error!void {
    if (d.locked != null) return error.Locked;
    const all = modules.presets((try Edit.parseKey(key, null)).module);
    if (all.len == 0) return error.InvalidValue;
    try d.applyValues(key, @tagName(level), all[@backingInt(level)]);
}

/// Sets instance `key`'s values to `params` and switches it on, as `applyPreset`; `name` is the
/// entry's.
pub fn applyValues(d: *Document, key: []const u8, name: []const u8, params: modules.Params) Error!void {
    if (d.locked != null) return error.Locked;
    const k = try Edit.parseKey(key, null);
    if (std.meta.activeTag(params) != k.module or !pipe.validName(name)) return error.InvalidValue;
    switch (params) {
        inline else => |p| try pipe.param.check(@TypeOf(p), p),
    }
    try d.commit();
    var preset: Edit = .{};
    defer preset.deinit(d.gpa);
    const was: Edit.Instance = if (d.sidecar.active().edit.find(k.module, k.instance)) |i| i.* else .{ .name = k.instance, .params = params };
    {
        const own = try d.gpa.dupe(u8, k.instance);
        errdefer d.gpa.free(own);
        const mask = try Edit.dupeComponents(d.gpa, was.mask);
        errdefer Edit.freeComponents(d.gpa, mask);
        try preset.instances.append(d.gpa, .{ .name = own, .params = params, .mask = mask, .opacity = was.opacity, .refine = was.refine, .enabled = true });
    }
    try d.refresh();
    try preset.carryMasks(d.gpa, &d.sidecar.active().edit);
    if (d.locked == null) try d.record(.{ .preset = .{ .name = name, .edit = preset } });
    try d.reload();
}

/// Takes instance `key` out of the edit (a named mask, `named-mask:NAME`): one entry, recorded
/// at once. A change pending is recorded first; the mask shown goes with it.
pub fn remove(d: *Document, key: []const u8) Error!void {
    if (d.locked != null) return error.Locked;
    try d.commit();
    var next = try d.sidecar.active().edit.clone(d.gpa);
    defer next.deinit(d.gpa);
    try next.remove(d.gpa, key, null);
    try d.refresh();
    if (d.locked == null) try d.record(.{ .remove = key });
    if (d.maskShown()) |k| if (std.mem.eql(u8, k, key)) {
        d.shown_mask = null;
    };
    try d.reload();
}

/// Adds or replaces the named mask `name` (a mask any instance can use): one entry, recorded at
/// once, after a change pending.
pub fn changeNamedMask(d: *Document, name: []const u8, components: []const pipe.mask.Component, refine: pipe.mask.Refine) Error!void {
    try d.setNamedMask(name, components, refine);
    try d.commit();
}

/// Renames the named mask `name` to `to` (its users follow): one entry, recorded at once.
pub fn renameMask(d: *Document, name: []const u8, to: []const u8) Error!void {
    if (d.locked != null) return error.Locked;
    try d.commit();
    var next = try d.sidecar.active().edit.clone(d.gpa);
    defer next.deinit(d.gpa);
    try next.renameMask(d.gpa, name, to, null);
    try d.refresh();
    if (d.locked == null) try d.record(.{ .rename_mask = .{ .name = name, .to = to } });
    try d.reload();
}

/// Takes the named mask `name` out, each layer using it keeping a copy (`Edit.deleteMask`):
/// one entry, recorded at once.
pub fn deleteMask(d: *Document, name: []const u8) Error!void {
    if (d.locked != null) return error.Locked;
    try d.commit();
    var next = try d.sidecar.active().edit.clone(d.gpa);
    defer next.deinit(d.gpa);
    try next.deleteMask(d.gpa, name, null);
    try d.refresh();
    if (d.locked == null) try d.record(.{ .delete_mask = name });
    try d.reload();
}

/// Gives instance `key` a copy of the named mask `name` of its own (`Edit.detachMask`): one
/// entry, recorded at once.
pub fn detachMask(d: *Document, key: []const u8, name: []const u8) Error!void {
    if (d.locked != null) return error.Locked;
    try d.commit();
    var next = try d.sidecar.active().edit.clone(d.gpa);
    defer next.deinit(d.gpa);
    try next.detachMask(d.gpa, key, name, null);
    try d.refresh();
    if (d.locked == null) try d.record(.{ .detach_mask = .{ .instance = key, .name = name } });
    try d.reload();
}

/// Adds, replaces or takes away one of retouching's spots (`Edit.setSpot`): one entry,
/// recorded at once.
pub fn setSpot(d: *Document, index: usize, spot: ?pipe.retouch.Spot) Error!void {
    if (d.locked != null) return error.Locked;
    try d.commit();
    var next = try d.sidecar.active().edit.clone(d.gpa);
    defer next.deinit(d.gpa);
    try next.setSpot(d.gpa, index, spot, null);
    try d.refresh();
    if (d.locked == null) try d.record(.{ .spot = .{ .index = @intCast(index), .spot = spot } });
    try d.reload();
}

/// Shows the layers of module `id` gathered in one group (`on`) or each on its own: kept with
/// the variant, not a change of the edit (no entry). A change pending is recorded first.
pub fn group(d: *Document, id: modules.Id, on: bool) (Allocator.Error || error{ Locked, NotRepeatable })!void {
    if (!modules.info(id).repeatable) return error.NotRepeatable;
    try d.begin();
    const v = d.sidecar.active();
    if (v.groups.contains(id) == on) return;
    v.groups.setPresent(id, on);
    try d.save();
}

/// The modules whose layers are shown gathered (`group`).
pub fn groups(d: *const Document) Variant.Groups {
    return d.sidecar.active().groups;
}

/// Takes back the last change (one pending is recorded first).
pub fn undo(d: *Document) HistoryError!void {
    try d.begin();
    return d.finish(d.undoIn());
}

fn undoIn(d: *Document) HistoryError!void {
    const v = d.sidecar.active();
    if (try v.undoable(d.gpa) == 0) return error.NothingToUndo;
    try v.undo(d.gpa, 1, d.now());
    try d.save();
}

/// Brings back the last change undone.
pub fn redo(d: *Document) HistoryError!void {
    try d.begin();
    return d.finish(d.redoIn());
}

fn redoIn(d: *Document) HistoryError!void {
    const v = d.sidecar.active();
    if (try v.redoable(d.gpa) == 0) return error.NothingToRedo;
    try v.redo(d.gpa, 1);
    try d.save();
}

/// Goes back (or forward again) to the point after the first `steps` entries of the history.
pub fn goTo(d: *Document, steps: usize) HistoryError!void {
    try d.begin();
    return d.finish(d.goToIn(steps));
}

fn goToIn(d: *Document, steps: usize) HistoryError!void {
    const v = d.sidecar.active();
    if (steps == v.inEffect() and try v.recorded(d.gpa)) return;
    try v.seek(d.gpa, steps, d.now());
    try d.save();
}

/// Pins the point after the first `steps` entries of the history (null: the edit as it is now)
/// as a snapshot, and makes it what "before" shows.
pub fn pin(d: *Document, steps: ?usize) SnapshotError!void {
    try d.begin();
    return d.finish(d.pinIn(steps));
}

fn pinIn(d: *Document, steps: ?usize) SnapshotError!void {
    const v = d.sidecar.active();
    if (steps == null) try v.track(d.gpa, d.now());
    const i = try v.pin(d.gpa, steps orelse v.inEffect(), d.now());
    try d.save();
    d.compare = .{ .snapshot = i };
}

/// Lets snapshot `index` go.
pub fn unpin(d: *Document, index: usize) SnapshotError!void {
    try d.begin();
    return d.finish(d.unpinIn(index));
}

fn unpinIn(d: *Document, index: usize) SnapshotError!void {
    const v = d.sidecar.active();
    if (index >= v.snapshots.items.len) return error.NotFound;
    v.unpin(d.gpa, index);
    switch (d.compare) {
        .snapshot => |*c| if (c.* == index) {
            d.compare = .original;
        } else if (c.* > index) {
            c.* -= 1;
        },
        else => {},
    }
    try d.save();
}

/// Names snapshot `index` (an empty name: back to its number).
pub fn nameSnapshot(d: *Document, index: usize, name: []const u8) SnapshotError!void {
    try d.begin();
    return d.finish(d.nameSnapshotIn(index, name));
}

fn nameSnapshotIn(d: *Document, index: usize, name: []const u8) SnapshotError!void {
    const v = d.sidecar.active();
    if (index >= v.snapshots.items.len) return error.NotFound;
    try v.nameSnapshot(d.gpa, index, name);
    try d.save();
}

/// A new variant from snapshot `index` of the current one (the history up to its point), made
/// current; its name is free and can be changed (`renameVariant`). Gives the name.
pub fn promote(d: *Document, index: usize, name_buf: []u8) VariantError![]const u8 {
    try d.begin();
    return d.finish(d.promoteIn(index, name_buf));
}

fn promoteIn(d: *Document, index: usize, name_buf: []u8) VariantError![]const u8 {
    const v = d.sidecar.active();
    if (index >= v.snapshots.items.len) return error.NotFound;
    const name = d.sidecar.freeName(name_buf, variant_stem) orelse return error.TooMany;
    try d.sidecar.adopt(d.gpa, name, try v.branch(d.gpa, index));
    d.compare = .original;
    try d.save();
    return name;
}

/// A new variant, a copy of the current one, made current; gives its name.
pub fn newVariant(d: *Document, name_buf: []u8) VariantError![]const u8 {
    try d.begin();
    return d.finish(d.newVariantIn(name_buf));
}

fn newVariantIn(d: *Document, name_buf: []u8) VariantError![]const u8 {
    const name = d.sidecar.freeName(name_buf, variant_stem) orelse return error.TooMany;
    try d.sidecar.create(d.gpa, name, d.sidecar.currentName());
    if (d.compare == .snapshot) d.compare = .original;
    try d.save();
    return name;
}

/// The name a new variant is given, numbered when taken.
pub const variant_stem = "variant";

/// Makes variant `name` current.
pub fn selectVariant(d: *Document, name: []const u8) VariantError!void {
    try d.begin();
    return d.finish(d.selectVariantIn(name));
}

fn selectVariantIn(d: *Document, name: []const u8) VariantError!void {
    const was = d.sidecar.current;
    try d.sidecar.select(name);
    if (d.sidecar.current == was) return;
    if (d.compare == .snapshot) d.compare = .original;
    try d.save();
}

/// Deletes variant `name` (not the only one).
pub fn deleteVariant(d: *Document, name: []const u8) VariantError!void {
    try d.begin();
    return d.finish(d.deleteVariantIn(name));
}

fn deleteVariantIn(d: *Document, name: []const u8) VariantError!void {
    const was = d.sidecar.current;
    const current = std.mem.eql(u8, name, d.sidecar.currentName());
    try d.sidecar.delete(d.gpa, name);
    if (current or d.sidecar.current != was) if (d.compare == .snapshot) {
        d.compare = .original;
    };
    try d.save();
}

/// Gives variant `name` the name `to`.
pub fn renameVariant(d: *Document, name: []const u8, to: []const u8) VariantError!void {
    try d.begin();
    return d.finish(d.renameVariantIn(name, to));
}

fn renameVariantIn(d: *Document, name: []const u8, to: []const u8) VariantError!void {
    try d.sidecar.rename(d.gpa, name, to);
    switch (d.compare) {
        .variant => |*n| if (std.mem.eql(u8, n.slice(), name)) {
            n.* = .of(to);
        },
        else => {},
    }
    try d.save();
}

/// An edit copied from a photo, to paste on others.
pub const Copied = struct {
    edit: Edit,
    /// The photo's file name, as the history keeps it (`Variant.fromLabel`).
    from_buf: [Variant.max_from]u8 = undefined,
    from_len: u8 = 0,

    pub fn from(c: *const Copied) []const u8 {
        return c.from_buf[0..c.from_len];
    }

    pub fn deinit(c: *Copied, gpa: Allocator) void {
        c.edit.deinit(gpa);
        c.* = undefined;
    }
};

/// A copy of the edit shown, a change pending recorded first. The caller owns it.
pub fn copy(d: *Document) Allocator.Error!Copied {
    try d.commit();
    var c: Copied = .{ .edit = try d.edit.clone(d.gpa) };
    const photo = d.path[0 .. d.path.len - bz_edit.extension.len];
    c.from_len = @intCast(Variant.fromLabel(&c.from_buf, photo).len);
    return c;
}

/// The edit becomes `c`'s: one entry, recorded at once (a change pending first). False when
/// it was already the same, and nothing is recorded.
pub fn paste(d: *Document, c: *const Copied) (Allocator.Error || error{Locked})!bool {
    try d.begin();
    return d.finish(d.pasteIn(c));
}

fn pasteIn(d: *Document, c: *const Copied) Allocator.Error!bool {
    if (try Variant.same(d.gpa, &d.sidecar.active().edit, &c.edit)) return false;
    try d.record(.{ .paste = .{ .from = c.from(), .edit = c.edit } });
    return Variant.same(d.gpa, &d.sidecar.active().edit, &c.edit);
}

/// Makes `c` what "before" shows; one no longer there shows the photo unedited.
pub fn compareWith(d: *Document, c: Compare) void {
    d.compare = c;
    d.updateBefore();
}

/// Looks at `p` in place of "before" (null: no longer), nothing changed nor saved. A point
/// that is not there, or that is the edit shown, leaves "before" as it is.
pub fn setPeek(d: *Document, p: ?Peek) Allocator.Error!void {
    if (Peek.eql(d.peek, p)) return;
    d.dropPeek();
    defer d.updateBefore();
    const at = p orelse return;
    const v = d.sidecar.active();
    var e: Edit = switch (at) {
        .step => |n| if (n <= v.history.items.len) try v.replay(d.gpa, n) else return,
        .snapshot => |i| if (i < v.snapshots.items.len) try v.snapshots.items[i].edit.clone(d.gpa) else return,
        .variant => |*n| if (d.sidecar.find(n.slice())) |i| try d.sidecar.variants.items[i].variant.edit.clone(d.gpa) else return,
    };
    d.peek = at;
    if (e.hash() == d.edit.hash()) e.deinit(d.gpa) else d.peek_edit = e;
}

fn dropPeek(d: *Document) void {
    if (d.peek_edit) |*e| e.deinit(d.gpa);
    d.peek_edit = null;
    d.peek = null;
}

/// The edit "before" is developed with, a point looked at first; null for the photo unedited.
pub fn beforeEdit(d: *const Document) ?*const Edit {
    if (d.peek_edit) |*e| return e;
    switch (d.compare) {
        .original => return null,
        .snapshot => |i| {
            const v = d.sidecar.active();
            return if (i < v.snapshots.items.len) &v.snapshots.items[i].edit else null;
        },
        .variant => |n| {
            const i = d.sidecar.find(n.slice()) orelse return null;
            return &d.sidecar.variants.items[i].variant.edit;
        },
    }
}

/// The plan of what "before" shows; null for the photo unedited.
pub fn beforePlan(d: *const Document) modules.plan.Error!?modules.plan.Plan {
    const e = d.beforeEdit() orelse return null;
    return try modules.plan.make(d.gpa, e);
}

/// Checks `compare` against the sidecar (one gone: the original) and sets `before_key`.
fn updateBefore(d: *Document) void {
    const e = d.beforeEdit() orelse {
        d.compare = .original;
        d.before_key = 0;
        return;
    };
    d.before_key = e.hash() | 1;
}

/// Before a change of the history or of the variants: the change pending recorded, the file
/// read again; refused while locked.
fn begin(d: *Document) (Allocator.Error || error{Locked})!void {
    if (d.locked != null) return error.Locked;
    try d.commit();
    try d.refresh();
    if (d.locked != null) return error.Locked;
}

/// After one, whatever it gave: the edit shown is the sidecar's.
fn finish(d: *Document, result: anytype) @TypeOf(result) {
    try d.reload();
    return result;
}

fn now(d: *const Document) i64 {
    return std.Io.Clock.real.now(d.io).toSeconds();
}

/// `op` on top of the sidecar's current variant, saved. One the sidecar refuses as it is now
/// is dropped.
fn record(d: *Document, op: bz_edit.Variant.Op) Allocator.Error!void {
    note(op);
    if (d.sidecar.active().apply(d.gpa, op, d.now(), null)) {
        try d.save();
    } else |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => {},
    }
}

/// The step for the detailed log: the names the person gave to layers and masks left out.
fn note(op: bz_edit.Variant.Op) void {
    const what: []const u8 = switch (op) {
        .set => |text| blk: {
            const eq = std.mem.indexOfScalar(u8, text, '=') orelse text.len;
            break :blk if (std.mem.endsWith(u8, text[0..eq], ".label")) "(a layer's name)" else text;
        },
        .mask => |m| m.instance,
        .detach_mask => |m| m.instance,
        .remove, .reset => |k| k,
        .named_mask, .rename_mask, .delete_mask, .spot, .replace, .preset, .paste => "",
    };
    detail.info("edit: {t} {s}", .{ op, what });
}

/// The edit shown becomes the sidecar's.
fn reload(d: *Document) Allocator.Error!void {
    const v = d.sidecar.active();
    const next = try v.edit.clone(d.gpa);
    // A change of the history alone (a snapshot pinned) develops nothing again.
    if (d.pending != null or next.hash() != d.edit.hash()) d.generation += 1;
    d.edit.deinit(d.gpa);
    d.edit = next;
    d.outside = !try v.recorded(d.gpa);
    // The points may have moved: asked again if still looked at.
    d.dropPeek();
    d.updateBefore();
}

/// Takes what another program wrote to the sidecar since it was last read or written.
fn refresh(d: *Document) Allocator.Error!void {
    switch (try d.read()) {
        // Gone: what is here is saved again, but for the rating and tags of one that held only
        // them: they were taken away (`bz_edit.rating`).
        .none => if (d.known != null) {
            const s = &d.sidecar;
            const rating, const tags = .{ s.rating, s.tags };
            s.rating = .none;
            s.tags = &.{};
            const nothing_else = s.bare(d.gpa) catch |err| {
                s.rating, s.tags = .{ rating, tags };
                return err;
            };
            if (nothing_else) d.gpa.free(tags) else s.rating, s.tags = .{ rating, tags };
        },
        // Unreadable (too large, no permission): never written over.
        .failed => |reason| d.locked = reason,
        .bytes => |bytes| {
            if (d.known) |k| if (std.mem.eql(u8, k, bytes)) {
                d.gpa.free(bytes);
                return;
            };
            var why: core.Diagnostic = .{ .reason = "not a sidecar" };
            const s = Sidecar.parse(d.gpa, bytes, &why) catch |err| {
                d.gpa.free(bytes);
                switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    error.NewerSchema => d.locked = "written by a newer Bayerz",
                    else => d.locked = why.reason,
                }
                return;
            };
            d.sidecar.deinit(d.gpa);
            d.sidecar = s;
            if (d.known) |k| d.gpa.free(k);
            d.known = bytes;
        },
    }
}

fn save(d: *Document) Allocator.Error!void {
    const bytes = d.sidecar.serialize(d.gpa) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.TooLarge => {
            d.unsaved = "over 16 MB";
            return;
        },
    };
    errdefer d.gpa.free(bytes);
    if (d.write(bytes)) {
        if (d.known) |k| d.gpa.free(k);
        d.known = bytes;
        d.unsaved = null;
    } else |err| {
        d.gpa.free(bytes);
        d.unsaved = @errorName(err);
    }
}

fn write(d: *const Document, bytes: []const u8) !void {
    var atomic = try d.dir.createFileAtomic(d.io, d.path, .{ .replace = true });
    defer atomic.deinit(d.io);
    var fw = atomic.file.writer(d.io, &.{});
    fw.interface.writeAll(bytes) catch return fw.err orelse error.WriteFailed;
    try atomic.replace(d.io);
}

/// The plan of the edit shown, with the mask asked for (`showMask`) over it.
pub fn plan(d: *const Document) modules.plan.Error!modules.plan.Plan {
    const shown: ?modules.plan.Shown = if (d.shown_mask) |*c| blk: {
        const k = Edit.parseKey(c.key(), null) catch break :blk null;
        break :blk .{ .module = k.module, .name = k.instance, .zone = d.shown_zone };
    } else null;
    return modules.plan.makeShowing(d.gpa, &d.edit, shown);
}

/// What instance `key`'s mask reads: the plan of the edit shown up to it, without it.
pub fn planBefore(d: *const Document, key: []const u8) (modules.plan.Error || Edit.Error)!modules.plan.Plan {
    const k = try Edit.parseKey(key, null);
    return modules.plan.makeBefore(d.gpa, &d.edit, .{ .module = k.module, .name = k.instance });
}

/// Shows the mask of instance `key` over the photo (null: none); not part of the edit.
pub fn showMask(d: *Document, key: ?[]const u8) error{TooLong}!void {
    return d.showZone(key, null);
}

/// Shows zone `zone` of colour grading `key` over the photo, within its mask (a null zone:
/// `showMask`).
pub fn showZone(d: *Document, key: ?[]const u8, zone: ?modules.colour_grading.Zone) error{TooLong}!void {
    const next: ?Change = if (key) |k| try Change.init(k, "") else null;
    const same = if (next) |n| (if (d.shown_mask) |c| std.mem.eql(u8, c.key(), n.key()) else false) else d.shown_mask == null;
    if (same and d.shown_zone == zone) return;
    d.shown_mask = next;
    d.shown_zone = if (next != null) zone else null;
    d.generation += 1;
}

/// The instance whose mask is shown, by key.
pub fn maskShown(d: *const Document) ?[]const u8 {
    return if (d.shown_mask) |*c| c.key() else null;
}
