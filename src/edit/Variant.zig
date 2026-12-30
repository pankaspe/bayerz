//! One variant of the edit of a picture: the edit, the history of changes (each with the time it
//! was made) and the base that history starts from; replaying the history on the base gives the
//! edit, less the changes undone at its end (redone, they come back; a new change drops them).
//! Points of the history can be pinned as snapshots, to compare against or to start another
//! variant from. A sidecar holds one or more. Also here: the canonical writing of edits and the
//! reading of them from the tree of a sidecar, shared with `Sidecar`.

const std = @import("std");
const core = @import("bz_core");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const zon = @import("zon.zig");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const Diagnostic = core.Diagnostic;
const Edit = modules.Edit;
const Component = pipe.mask.Component;
const Refine = pipe.mask.Refine;
const Spot = pipe.retouch.Spot;
const Variant = @This();

/// What the history starts from: empty unless old entries were folded into it.
base: Edit = .{},
edit: Edit = .{},
/// Oldest first.
history: std.ArrayList(Entry) = .empty,
/// How many entries at the end of the history are undone: the edit is what the others give.
undone: usize = 0,
/// Points of the edit pinned, oldest first.
snapshots: std.ArrayList(Snapshot) = .empty,
/// The modules whose layers the darkroom shows gathered in one group: how the stack is shown,
/// not part of the edit nor of its history.
groups: Groups = .empty,

/// A set of modules, each repeatable.
pub const Groups = std.EnumSet(modules.Id);

/// The most entries kept; older ones are folded into the base.
pub const max_history = 1000;
/// The most entries holding a whole edit (`replace`, `preset`, `paste`) kept; older ones are folded
/// likewise, so a sidecar never grows past what can be written.
pub const max_replaces = 16;

/// Whether `op` holds a whole edit, counted against `max_replaces`.
fn holdsEdit(op: Op) bool {
    return op == .replace or op == .preset or op == .paste;
}
/// The latest time an entry may carry: 9999-12-31T23:59:59Z.
pub const max_time: i64 = 253402300799;

/// The most snapshots a variant keeps.
pub const max_snapshots = 16;

/// The longest name of a snapshot, in bytes.
pub const max_label = pipe.max_label;

/// Whether `s` can name a snapshot: as a layer's label.
pub const validLabel = pipe.validLabel;

/// The longest name of the photo an edit was pasted from, in bytes.
pub const max_from = 64;

/// Whether `s` can name the photo an edit was pasted from: 1 to 64 printable ASCII characters
/// but `"` and `\`, not starting or ending with a space (`fromLabel` makes one).
pub fn validFrom(s: []const u8) bool {
    if (s.len == 0 or s.len > max_from or s[0] == ' ' or s[s.len - 1] == ' ') return false;
    for (s) |c| if (c < 0x20 or c > 0x7e or c == '"' or c == '\\') return false;
    return true;
}

/// The file name of `path` (either slash) as `validFrom` takes it, in `buf`: each character it
/// cannot hold (beyond ASCII, a quote, a backslash, a control) becomes one `_`, spaces at the
/// ends go, and a long name keeps its start and its extension. A name with nothing left is
/// "photo".
pub fn fromLabel(buf: *[max_from]u8, path: []const u8) []const u8 {
    const name = path[if (std.mem.lastIndexOfAny(u8, path, "/\\")) |i| i + 1 else 0..];
    // The name in printable ASCII, a UTF-8 sequence one `_`.
    var full: [4 * max_from]u8 = undefined;
    var n: usize = 0;
    for (name) |c| {
        if (c >= 0x80 and c < 0xc0) continue;
        if (n == full.len) break;
        full[n] = if (c < 0x20 or c > 0x7e or c == '"' or c == '\\') '_' else c;
        n += 1;
    }
    const text = std.mem.trim(u8, full[0..n], " ");
    if (text.len == 0) {
        @memcpy(buf[0..5], "photo");
        return buf[0..5];
    }
    if (text.len <= max_from) {
        @memcpy(buf[0..text.len], text);
        return buf[0..text.len];
    }
    // Its start, `~`, its extension when short.
    const ext = if (std.mem.lastIndexOfScalar(u8, text, '.')) |d| (if (text.len - d <= 8) text[d..] else "") else "";
    const head = std.mem.trimEnd(u8, text[0 .. max_from - 1 - ext.len], " ");
    @memcpy(buf[0..head.len], head);
    buf[head.len] = '~';
    @memcpy(buf[head.len + 1 ..][0..ext.len], ext);
    return buf[0 .. head.len + 1 + ext.len];
}

/// The edit as it was at a point of the history, kept whatever the history becomes.
pub const Snapshot = struct {
    /// When it was pinned, in seconds since 1970.
    at: i64,
    /// Given by the user (`validLabel`); empty: none, it goes by its number.
    name: []const u8 = "",
    /// The point of the history it was pinned at: the edit after this many entries (0: the
    /// base). Null once that point is gone (dropped by a new change after an undo, or folded
    /// into the base); the edit stays.
    step: ?usize,
    edit: Edit,
};

pub const Entry = struct {
    /// Seconds since 1970-01-01T00:00:00Z.
    at: i64,
    op: Op,
};

/// A change to an edit.
pub const Op = union(enum) {
    /// `key=value`, as `Edit.set` takes them.
    set: []const u8,
    /// `Edit.setInstanceMask`.
    mask: struct { instance: []const u8, components: []const Component, refine: Refine = .{}, opacity: f32 = 1 },
    /// `Edit.setMask`.
    named_mask: struct { name: []const u8, components: []const Component, refine: Refine = .{} },
    /// `Edit.renameMask`.
    rename_mask: struct { name: []const u8, to: []const u8 },
    /// `Edit.deleteMask`: the name of a named mask (its users each keep a copy).
    delete_mask: []const u8,
    /// `Edit.detachMask`: an instance's key, the named mask it gets a copy of.
    detach_mask: struct { instance: []const u8, name: []const u8 },
    /// `Edit.setSpot`: a retouching spot added (at the count of spots), replaced, or taken
    /// away (null).
    spot: struct { index: u32, spot: ?Spot },
    /// `Edit.remove`: the key of an instance.
    remove: []const u8,
    /// `Edit.reset`: the key of an instance.
    reset: []const u8,
    /// The edit became this one: how a change made outside Bayerz (by hand, by another program)
    /// enters the history.
    replace: Edit,
    /// A preset applied (`Edit.merge`): its name, and what it held then, so the history replays
    /// the same whatever the preset becomes later.
    preset: struct { name: []const u8, edit: Edit },
    /// Another photo's edit pasted: the edit became it. `from` names that photo (`validFrom`).
    paste: struct { from: []const u8, edit: Edit },
};

pub const Error = error{
    OutOfMemory,
    /// Over `Sidecar.max_bytes`.
    TooLarge,
    /// Not ZON as sidecars use it.
    Syntax,
    /// A field unknown, missing, given twice or of the wrong kind.
    Schema,
    /// Written by a newer Bayerz.
    NewerSchema,
    /// A value out of range, a name or reference that is wrong, a history that does not replay.
    InvalidEdit,
};

pub fn deinit(v: *Variant, gpa: Allocator) void {
    v.base.deinit(gpa);
    v.edit.deinit(gpa);
    for (v.history.items) |*e| freeOp(gpa, &e.op);
    v.history.deinit(gpa);
    for (v.snapshots.items) |*sn| freeSnapshot(gpa, sn);
    v.snapshots.deinit(gpa);
    v.* = undefined;
}

/// A copy of `v` owning its own memory.
pub fn clone(v: *const Variant, gpa: Allocator) Allocator.Error!Variant {
    var out: Variant = .{};
    errdefer out.deinit(gpa);
    out.undone = v.undone;
    out.groups = v.groups;
    out.base = try v.base.clone(gpa);
    out.edit = try v.edit.clone(gpa);
    try out.history.ensureTotalCapacity(gpa, v.history.items.len);
    for (v.history.items) |e| out.history.appendAssumeCapacity(.{ .at = e.at, .op = try dupeOp(gpa, e.op) });
    try out.snapshots.ensureTotalCapacity(gpa, v.snapshots.items.len);
    for (v.snapshots.items) |sn| {
        var e = try sn.edit.clone(gpa);
        errdefer e.deinit(gpa);
        out.snapshots.appendAssumeCapacity(.{ .at = sn.at, .step = sn.step, .edit = e, .name = try gpa.dupe(u8, sn.name) });
    }
    return out;
}

fn freeSnapshot(gpa: Allocator, sn: *Snapshot) void {
    sn.edit.deinit(gpa);
    gpa.free(sn.name);
}

/// Names snapshot `index` (`validLabel`); an empty name takes its name away.
pub fn nameSnapshot(v: *Variant, gpa: Allocator, index: usize, name: []const u8) error{ OutOfMemory, InvalidName }!void {
    if (name.len != 0 and !validLabel(name)) return error.InvalidName;
    const owned = try gpa.dupe(u8, name);
    gpa.free(v.snapshots.items[index].name);
    v.snapshots.items[index].name = owned;
}

/// Applies `op` to the edit and records it, made at `at` (seconds since 1970, clamped to
/// 0...`max_time`); the changes undone are dropped. When the edit is no longer what the history
/// gives (it was changed elsewhere), a `replace` with the edit as it is comes first, so nothing
/// is lost. The oldest entries are folded into the base past `max_history` or `max_replaces`.
/// Nothing changes on error.
pub fn apply(v: *Variant, gpa: Allocator, op: Op, at: i64, diag: ?*Diagnostic) Edit.Error!void {
    return v.commit(gpa, op, at, diag);
}

/// `apply`, or with `op` null only the recording of a change made elsewhere.
fn commit(v: *Variant, gpa: Allocator, op: ?Op, at: i64, diag: ?*Diagnostic) Edit.Error!void {
    const when = std.math.clamp(at, 0, max_time);
    var next = try v.edit.clone(gpa);
    defer next.deinit(gpa);
    if (op) |o| try applyOp(&next, gpa, o, diag);
    var owned: ?Op = if (op) |o| try dupeOp(gpa, o) else null;
    errdefer if (owned) |*o| freeOp(gpa, o);
    var replace: ?Op = if (try v.recorded(gpa)) null else .{ .replace = try v.edit.clone(gpa) };
    errdefer if (replace) |*r| freeOp(gpa, r);
    const added = @as(usize, @intFromBool(replace != null)) + @intFromBool(owned != null);
    const live = v.inEffect();

    // What to fold: enough of the oldest entries to stay within both limits.
    var drop = (live + added) -| max_history;
    var replaces = @as(usize, @intFromBool(replace != null)) + @intFromBool(owned != null and holdsEdit(owned.?));
    for (v.history.items[0..live]) |e| replaces += @intFromBool(holdsEdit(e.op));
    for (v.history.items[0..drop]) |e| replaces -= @intFromBool(holdsEdit(e.op));
    while (replaces > max_replaces) : (drop += 1) {
        replaces -= @intFromBool(holdsEdit(v.history.items[drop].op));
    }
    var base = try v.base.clone(gpa);
    errdefer base.deinit(gpa);
    for (v.history.items[0..drop]) |e| applyOp(&base, gpa, e.op, null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => unreachable, // the history replays from the base
    };
    try v.history.ensureUnusedCapacity(gpa, added);

    // Nothing below fails. Snapshots of points dropped or folded keep only their edit.
    for (v.snapshots.items) |*sn| if (sn.step) |st| {
        sn.step = if (st > live or st < drop) null else st - drop;
    };
    for (v.history.items[live..]) |*e| freeOp(gpa, &e.op);
    v.history.items.len = live;
    v.undone = 0;
    for (v.history.items[0..drop]) |*e| freeOp(gpa, &e.op);
    const kept = live - drop;
    std.mem.copyForwards(Entry, v.history.items[0..kept], v.history.items[drop..]);
    v.history.items.len = kept;
    v.base.deinit(gpa);
    v.base = base;
    if (replace) |r| v.history.appendAssumeCapacity(.{ .at = when, .op = r });
    replace = null;
    if (owned) |o| v.history.appendAssumeCapacity(.{ .at = when, .op = o });
    owned = null;
    std.mem.swap(Edit, &v.edit, &next);
}

/// The entries in effect: the history less those undone.
pub fn inEffect(v: *const Variant) usize {
    return v.history.items.len - v.undone;
}

pub const UndoError = error{ OutOfMemory, NothingToUndo, NothingToRedo };

/// How many changes `undo` can take back: the entries in effect, and a change made elsewhere.
pub fn undoable(v: *const Variant, gpa: Allocator) Allocator.Error!usize {
    return v.inEffect() + @intFromBool(!try v.recorded(gpa));
}

/// How many changes `redo` can bring back: none once the edit was changed elsewhere (that is a
/// new change, which drops them).
pub fn redoable(v: *const Variant, gpa: Allocator) Allocator.Error!usize {
    return if (try v.recorded(gpa)) v.undone else 0;
}

/// Takes back the last `steps` changes. A change made elsewhere is recorded first (as `apply`
/// does) and is the first one taken back; when there are fewer than `steps`, the edit is
/// unchanged and `error.NothingToUndo` returned.
pub fn undo(v: *Variant, gpa: Allocator, steps: usize, at: i64) UndoError!void {
    if (steps == 0) return;
    if (steps > try v.undoable(gpa)) return error.NothingToUndo;
    if (!try v.recorded(gpa)) v.commit(gpa, null, at, null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => unreachable, // recording applies nothing
    };
    // Folding may have left fewer entries than were counted.
    if (steps > v.inEffect()) return error.NothingToUndo;
    var earlier = try v.replay(gpa, v.inEffect() - steps);
    std.mem.swap(Edit, &v.edit, &earlier);
    earlier.deinit(gpa);
    v.undone += steps;
}

/// Brings back the last `steps` changes undone; when there are fewer, the edit is unchanged and
/// `error.NothingToRedo` returned.
pub fn redo(v: *Variant, gpa: Allocator, steps: usize) UndoError!void {
    if (steps == 0) return;
    if (steps > try v.redoable(gpa)) return error.NothingToRedo;
    var later = try v.replay(gpa, v.inEffect() + steps);
    std.mem.swap(Edit, &v.edit, &later);
    later.deinit(gpa);
    v.undone -= steps;
}

/// Undoes or redoes to the point after the first `steps` entries of the history: the edit
/// becomes what they give. A change made elsewhere is recorded first (as `undo` does); a point
/// past the history is `error.NothingToRedo`.
pub fn seek(v: *Variant, gpa: Allocator, steps: usize, at: i64) UndoError!void {
    if (!try v.recorded(gpa)) v.commit(gpa, null, at, null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => unreachable, // recording applies nothing
    };
    const now = v.inEffect();
    if (steps < now) return v.undo(gpa, now - steps, at);
    if (steps > now) return v.redo(gpa, steps - now);
}

/// Records a change made elsewhere, if any (a `replace` entry): the history gives the edit
/// again.
pub fn track(v: *Variant, gpa: Allocator, at: i64) Allocator.Error!void {
    if (try v.recorded(gpa)) return;
    v.commit(gpa, null, at, null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => unreachable, // recording applies nothing
    };
}

pub const PinError = error{ OutOfMemory, TooMany, NoSuchStep };

/// Pins the point after the first `steps` entries as a snapshot, made at `at`, and gives its
/// index; a point already pinned gives the snapshot it has. Nothing changes on error.
pub fn pin(v: *Variant, gpa: Allocator, steps: usize, at: i64) PinError!usize {
    if (steps > v.history.items.len) return error.NoSuchStep;
    if (v.pinnedAt(steps)) |i| return i;
    if (v.snapshots.items.len == max_snapshots) return error.TooMany;
    var e = try v.replay(gpa, steps);
    errdefer e.deinit(gpa);
    try v.snapshots.append(gpa, .{ .at = std.math.clamp(at, 0, max_time), .step = steps, .edit = e });
    return v.snapshots.items.len - 1;
}

/// The snapshot pinned at the point after `steps` entries, if any.
pub fn pinnedAt(v: *const Variant, steps: usize) ?usize {
    for (v.snapshots.items, 0..) |sn, i| if (sn.step == steps) return i;
    return null;
}

/// Lets snapshot `index` go.
pub fn unpin(v: *Variant, gpa: Allocator, index: usize) void {
    var gone = v.snapshots.orderedRemove(index);
    freeSnapshot(gpa, &gone);
}

/// A new variant starting from snapshot `index`: the history up to its point when that point
/// is still there (so it can be undone further), else its edit as the base; no snapshots.
pub fn branch(v: *const Variant, gpa: Allocator, index: usize) Allocator.Error!Variant {
    const sn = v.snapshots.items[index];
    var out: Variant = .{ .groups = v.groups };
    errdefer out.deinit(gpa);
    out.edit = try sn.edit.clone(gpa);
    if (sn.step) |st| {
        out.base = try v.base.clone(gpa);
        try out.history.ensureTotalCapacity(gpa, st);
        for (v.history.items[0..st]) |e| out.history.appendAssumeCapacity(.{ .at = e.at, .op = try dupeOp(gpa, e.op) });
    } else out.base = try sn.edit.clone(gpa);
    return out;
}

/// The edit as it was after the first `steps` entries of the history. The caller owns it.
pub fn replay(v: *const Variant, gpa: Allocator, steps: usize) Allocator.Error!Edit {
    var e = try v.base.clone(gpa);
    errdefer e.deinit(gpa);
    for (v.history.items[0..@min(steps, v.history.items.len)]) |entry| applyOp(&e, gpa, entry.op, null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => unreachable, // `parse` and `apply` keep the history replayable
    };
    return e;
}

/// Whether the entries in effect give the edit: false when it was changed elsewhere.
pub fn recorded(v: *const Variant, gpa: Allocator) Allocator.Error!bool {
    var replayed = try v.replay(gpa, v.inEffect());
    defer replayed.deinit(gpa);
    return same(gpa, &replayed, &v.edit);
}

/// Whether `a` and `b` are written the same: the same instances in the same order, the same
/// named masks in the same order.
pub fn same(gpa: Allocator, a: *const Edit, b: *const Edit) Allocator.Error!bool {
    var wa: Writer.Allocating = .init(gpa);
    defer wa.deinit();
    var wb: Writer.Allocating = .init(gpa);
    defer wb.deinit();
    writeEdit(&wa.writer, a, 0) catch return error.OutOfMemory;
    writeEdit(&wb.writer, b, 0) catch return error.OutOfMemory;
    return std.mem.eql(u8, wa.written(), wb.written());
}

fn applyOp(e: *Edit, gpa: Allocator, op: Op, diag: ?*Diagnostic) Edit.Error!void {
    switch (op) {
        .set => |text| {
            const eq = std.mem.indexOfScalar(u8, text, '=') orelse {
                Diagnostic.set(diag, .{ .reason = "a change that is not KEY=VALUE" });
                return error.InvalidKey;
            };
            try e.set(gpa, text[0..eq], text[eq + 1 ..], diag);
        },
        .mask => |m| try e.setInstanceMask(gpa, m.instance, m.components, m.refine, m.opacity, diag),
        .named_mask => |m| try e.setMask(gpa, m.name, m.components, m.refine, diag),
        .rename_mask => |m| try e.renameMask(gpa, m.name, m.to, diag),
        .delete_mask => |name| try e.deleteMask(gpa, name, diag),
        .detach_mask => |m| try e.detachMask(gpa, m.instance, m.name, diag),
        .spot => |m| try e.setSpot(gpa, m.index, m.spot, diag),
        .remove => |key| try e.remove(gpa, key, diag),
        .reset => |key| try e.reset(gpa, key, diag),
        .replace => |r| try become(gpa, e, &r, diag),
        .preset => |p| try e.merge(gpa, &p.edit, diag),
        .paste => |p| {
            if (!validFrom(p.from)) {
                Diagnostic.set(diag, .{ .reason = "pasted from a name not of 1 to 64 printable characters" });
                return error.InvalidValue;
            }
            try become(gpa, e, &p.edit, diag);
        },
    }
}

/// `e` becomes `to`, checked first.
fn become(gpa: Allocator, e: *Edit, to: *const Edit, diag: ?*Diagnostic) Edit.Error!void {
    try to.check(diag);
    var copy = try to.clone(gpa);
    std.mem.swap(Edit, e, &copy);
    copy.deinit(gpa);
}

fn dupeOp(gpa: Allocator, op: Op) Allocator.Error!Op {
    switch (op) {
        .set => |t| return .{ .set = try gpa.dupe(u8, t) },
        .remove => |t| return .{ .remove = try gpa.dupe(u8, t) },
        .reset => |t| return .{ .reset = try gpa.dupe(u8, t) },
        .delete_mask => |t| return .{ .delete_mask = try gpa.dupe(u8, t) },
        .rename_mask => |m| {
            const name = try gpa.dupe(u8, m.name);
            errdefer gpa.free(name);
            return .{ .rename_mask = .{ .name = name, .to = try gpa.dupe(u8, m.to) } };
        },
        .detach_mask => |m| {
            const instance = try gpa.dupe(u8, m.instance);
            errdefer gpa.free(instance);
            return .{ .detach_mask = .{ .instance = instance, .name = try gpa.dupe(u8, m.name) } };
        },
        .spot => |m| return .{ .spot = .{ .index = m.index, .spot = if (m.spot) |sp| try dupeSpot(gpa, sp) else null } },
        .mask => |m| {
            const instance = try gpa.dupe(u8, m.instance);
            errdefer gpa.free(instance);
            return .{ .mask = .{ .instance = instance, .components = try Edit.dupeComponents(gpa, m.components), .refine = m.refine, .opacity = m.opacity + 0.0 } };
        },
        .named_mask => |m| {
            const name = try gpa.dupe(u8, m.name);
            errdefer gpa.free(name);
            return .{ .named_mask = .{ .name = name, .components = try Edit.dupeComponents(gpa, m.components), .refine = m.refine } };
        },
        .replace => |r| return .{ .replace = try r.clone(gpa) },
        .preset => |p| {
            const name = try gpa.dupe(u8, p.name);
            errdefer gpa.free(name);
            return .{ .preset = .{ .name = name, .edit = try p.edit.clone(gpa) } };
        },
        .paste => |p| {
            const from = try gpa.dupe(u8, p.from);
            errdefer gpa.free(from);
            return .{ .paste = .{ .from = from, .edit = try p.edit.clone(gpa) } };
        },
    }
}

fn freeOp(gpa: Allocator, op: *Op) void {
    switch (op.*) {
        .set, .remove, .reset, .delete_mask => |t| gpa.free(t),
        .rename_mask => |m| {
            gpa.free(m.name);
            gpa.free(m.to);
        },
        .detach_mask => |m| {
            gpa.free(m.instance);
            gpa.free(m.name);
        },
        .mask => |m| {
            gpa.free(m.instance);
            Edit.freeComponents(gpa, m.components);
        },
        .named_mask => |m| {
            gpa.free(m.name);
            Edit.freeComponents(gpa, m.components);
        },
        .spot => |m| if (m.spot) |sp| freeSpot(gpa, sp),
        .replace => |*r| r.deinit(gpa),
        .preset => |*p| {
            gpa.free(p.name);
            p.edit.deinit(gpa);
        },
        .paste => |*p| {
            gpa.free(p.from);
            p.edit.deinit(gpa);
        },
    }
}

fn dupeSpot(gpa: Allocator, s: Spot) Allocator.Error!Spot {
    var out = s;
    if (s.shape == .path) out.shape.path = try gpa.dupe(pipe.mask.Node, s.shape.path);
    return out;
}

fn freeSpot(gpa: Allocator, s: Spot) void {
    if (s.shape == .path) gpa.free(s.shape.path);
}

// --- Writing --------------------------------------------------------------------------------

/// The variant's fields, `.edit`, `.base` (when not empty), `.history`, `.undone` (when not
/// 0) and `.snapshots` (when any), each starting a line at `level`, in canonical form.
pub fn writeFields(v: *const Variant, w: *Writer, level: usize) Writer.Error!void {
    try indent(w, level);
    try w.writeAll(".edit = ");
    try writeEdit(w, &v.edit, level);
    try w.writeAll(",\n");
    if (v.base.instances.items.len != 0 or v.base.masks.items.len != 0) {
        try indent(w, level);
        try w.writeAll(".base = ");
        try writeEdit(w, &v.base, level);
        try w.writeAll(",\n");
    }
    try indent(w, level);
    if (v.history.items.len == 0) try w.writeAll(".history = .{},\n") else try w.writeAll(".history = .{\n");
    for (v.history.items) |e| {
        try indent(w, level + 1);
        try w.writeAll(".{ .at = \"");
        try writeTime(w, e.at);
        try w.writeAll("\", ");
        switch (e.op) {
            .set => |t| try w.print(".set = \"{s}\"", .{t}),
            .remove => |t| try w.print(".remove = \"{s}\"", .{t}),
            .reset => |t| try w.print(".reset = \"{s}\"", .{t}),
            .delete_mask => |t| try w.print(".delete_mask = \"{s}\"", .{t}),
            .rename_mask => |m| try w.print(".rename_mask = .{{ .name = \"{s}\", .to = \"{s}\" }}", .{ m.name, m.to }),
            .detach_mask => |m| try w.print(".detach_mask = .{{ .instance = \"{s}\", .name = \"{s}\" }}", .{ m.instance, m.name }),
            .spot => |m| {
                try w.print(".spot = .{{ .index = {d}", .{m.index});
                if (m.spot) |sp| {
                    try w.writeAll(", .spot = ");
                    try writeSpot(w, sp);
                }
                try w.writeAll(" }");
            },
            .mask => |m| {
                try w.print(".mask = .{{ .instance = \"{s}\", .opacity = ", .{m.instance});
                try writeFloat(w, m.opacity);
                try writeRefine(w, m.refine);
                try w.writeAll(", .components = ");
                try writeComponents(w, m.components, level + 1);
                try w.writeAll(" }");
            },
            .named_mask => |m| {
                try w.print(".named_mask = .{{ .name = \"{s}\"", .{m.name});
                try writeRefine(w, m.refine);
                try w.writeAll(", .components = ");
                try writeComponents(w, m.components, level + 1);
                try w.writeAll(" }");
            },
            .replace => |*r| {
                try w.writeAll(".replace = ");
                try writeEdit(w, r, level + 1);
            },
            .preset => |*p| {
                try w.print(".preset = .{{ .name = \"{s}\", .edit = ", .{p.name});
                try writeEdit(w, &p.edit, level + 1);
                try w.writeAll(" }");
            },
            .paste => |*p| {
                try w.print(".paste = .{{ .from = \"{s}\", .edit = ", .{p.from});
                try writeEdit(w, &p.edit, level + 1);
                try w.writeAll(" }");
            },
        }
        try w.writeAll(" },\n");
    }
    if (v.history.items.len != 0) {
        try indent(w, level);
        try w.writeAll("},\n");
    }
    if (v.undone != 0) {
        try indent(w, level);
        try w.print(".undone = {d},\n", .{v.undone});
    }
    if (v.groups.count() != 0) {
        try indent(w, level);
        try w.writeAll(".groups = .{");
        var it = v.groups.iterator();
        var first = true;
        while (it.next()) |id| {
            try w.print("{s} .{s}", .{ if (first) "" else ",", @tagName(id) });
            first = false;
        }
        try w.writeAll(" },\n");
    }
    if (v.snapshots.items.len == 0) return;
    try indent(w, level);
    try w.writeAll(".snapshots = .{\n");
    for (v.snapshots.items) |sn| {
        try indent(w, level + 1);
        try w.writeAll(".{ .at = \"");
        try writeTime(w, sn.at);
        try w.writeAll("\", ");
        if (sn.name.len != 0) try w.print(".name = \"{s}\", ", .{sn.name});
        if (sn.step) |st| try w.print(".step = {d}, ", .{st});
        try w.writeAll(".edit = ");
        try writeEdit(w, &sn.edit, level + 1);
        try w.writeAll(" },\n");
    }
    try indent(w, level);
    try w.writeAll("},\n");
}

pub fn indent(w: *Writer, level: usize) Writer.Error!void {
    try w.splatByteAll(' ', 4 * level);
}

/// `e` as a ZON value whose closing brace is at `level`.
pub fn writeEdit(w: *Writer, e: *const Edit, level: usize) Writer.Error!void {
    try w.writeAll(".{\n");
    try indent(w, level + 1);
    if (e.instances.items.len == 0) try w.writeAll(".instances = .{},\n") else {
        try w.writeAll(".instances = .{\n");
        for (e.instances.items) |i| {
            try indent(w, level + 2);
            try w.print(".{{ .module = .{s}", .{@tagName(i.id())});
            if (i.name.len != 0) try w.print(", .name = \"{s}\"", .{i.name});
            if (i.label.len != 0) try w.print(", .label = \"{s}\"", .{i.label});
            try w.writeAll(", .params = ");
            switch (i.params) {
                inline else => |p| try writeParams(w, p),
            }
            if (i.opacity != 1) {
                try w.writeAll(", .opacity = ");
                try writeFloat(w, i.opacity);
            }
            if (!i.enabled) try w.writeAll(", .enabled = false");
            try writeRefine(w, i.refine);
            if (i.mask.len != 0) {
                try w.writeAll(", .mask = ");
                try writeComponents(w, i.mask, level + 2);
            }
            if (i.spots.len != 0) {
                try w.writeAll(", .spots = .{\n");
                for (i.spots) |sp| {
                    try indent(w, level + 3);
                    try writeSpot(w, sp);
                    try w.writeAll(",\n");
                }
                try indent(w, level + 2);
                try w.writeByte('}');
            }
            try w.writeAll(" },\n");
        }
        try indent(w, level + 1);
        try w.writeAll("},\n");
    }
    try indent(w, level + 1);
    if (e.masks.items.len == 0) try w.writeAll(".masks = .{},\n") else {
        try w.writeAll(".masks = .{\n");
        for (e.masks.items) |m| {
            try indent(w, level + 2);
            try w.print(".{{ .name = \"{s}\"", .{m.name});
            try writeRefine(w, m.refine);
            try w.writeAll(", .components = ");
            try writeComponents(w, m.components, level + 2);
            try w.writeAll(" },\n");
        }
        try indent(w, level + 1);
        try w.writeAll("},\n");
    }
    try indent(w, level);
    try w.writeByte('}');
}

/// Every field, defaults included: a default that changes later must not change an old edit.
fn writeParams(w: *Writer, p: anytype) Writer.Error!void {
    const s = @typeInfo(@TypeOf(p)).@"struct";
    if (s.field_names.len == 0) return w.writeAll(".{}");
    try w.writeAll(".{");
    inline for (s.field_names, s.field_types, 0..) |f, F, n| {
        try w.writeAll(if (n == 0) " ." else ", .");
        try w.writeAll(f);
        try w.writeAll(" = ");
        const v = @field(p, f);
        switch (@typeInfo(F)) {
            .float => try writeFloat(w, v),
            .bool => try w.writeAll(if (v) "true" else "false"),
            .@"enum" => try w.print(".{s}", .{@tagName(v)}),
            else => comptime unreachable,
        }
    }
    try w.writeAll(" }");
}

/// `, .refine = .{ ... }` with every field, or nothing for none (older sidecars have none).
fn writeRefine(w: *Writer, r: Refine) Writer.Error!void {
    if (r.isNone()) return;
    try w.writeAll(", .refine = .{ .feather = ");
    try writeFloat(w, r.feather);
    try w.writeAll(", .blur = ");
    try writeFloat(w, r.blur);
    try w.writeAll(", .contrast = ");
    try writeFloat(w, r.contrast);
    try w.writeAll(" }");
}

/// A list of components whose closing brace is at `level`.
fn writeComponents(w: *Writer, components: []const Component, level: usize) Writer.Error!void {
    if (components.len == 0) return w.writeAll(".{}");
    try w.writeAll(".{\n");
    for (components) |c| {
        try indent(w, level + 1);
        try w.print(".{{ .op = .{s}, ", .{@tagName(c.op)});
        switch (c.source) {
            .range => |r| {
                try w.print(".range = .{{ .channel = .{s}, .points = ", .{@tagName(r.channel)});
                try writeFloats(w, &r.points);
                try w.writeAll(if (r.invert) ", .invert = true }" else ", .invert = false }");
            },
            .gradient => |g| {
                try w.writeAll(".gradient = .{ .from = ");
                try writeFloats(w, &g.from);
                try w.writeAll(", .to = ");
                try writeFloats(w, &g.to);
                try w.writeAll(" }");
            },
            .ellipse => |e| {
                try w.writeAll(".ellipse = .{ .centre = ");
                try writeFloats(w, &e.centre);
                try w.writeAll(", .radii = ");
                try writeFloats(w, &e.radii);
                try w.writeAll(", .angle = ");
                try writeFloat(w, e.angle);
                try w.writeAll(", .feather = ");
                try writeFloat(w, e.feather);
                try w.writeAll(" }");
            },
            .path => |pa| {
                try w.writeAll(".path = .{ .feather = ");
                try writeFloat(w, pa.feather);
                try w.writeAll(", .nodes = .{");
                try writeNodes(w, pa.nodes);
                try w.writeAll(" } }");
            },
            .named => |n| try w.print(".named = \"{s}\"", .{n}),
        }
        try w.writeAll(" },\n");
    }
    try indent(w, level);
    try w.writeByte('}');
}

/// A retouching spot, every field written.
fn writeSpot(w: *Writer, s: Spot) Writer.Error!void {
    switch (s.shape) {
        .circle => |c| {
            try w.writeAll(".{ .circle = .{ .centre = ");
            try writeFloats(w, &c.centre);
            try w.writeAll(", .radius = ");
            try writeFloat(w, c.radius);
            try w.writeAll(" }");
        },
        .path => |nodes| {
            try w.writeAll(".{ .path = .{");
            try writeNodes(w, nodes);
            try w.writeAll(" }");
        },
    }
    try w.writeAll(", .source = ");
    try writeFloats(w, &s.source);
    try w.writeAll(", .feather = ");
    try writeFloat(w, s.feather);
    try w.print(", .mode = .{s}, .opacity = ", .{@tagName(s.mode)});
    try writeFloat(w, s.opacity);
    try w.writeAll(" }");
}

/// A path's nodes, ` .{ .at = ... }, ...` (handles only off corners).
fn writeNodes(w: *Writer, nodes: []const pipe.mask.Node) Writer.Error!void {
    for (nodes, 0..) |n, k| {
        try w.writeAll(if (k == 0) " .{ .at = " else ", .{ .at = ");
        try writeFloats(w, &n.at);
        if (!n.isCorner()) {
            try w.writeAll(", .in = ");
            try writeFloats(w, &n.in);
            try w.writeAll(", .out = ");
            try writeFloats(w, &n.out);
        }
        try w.writeAll(" }");
    }
}

fn writeFloats(w: *Writer, vs: []const f32) Writer.Error!void {
    try w.writeAll(".{ ");
    for (vs, 0..) |v, n| {
        if (n != 0) try w.writeAll(", ");
        try writeFloat(w, v);
    }
    try w.writeAll(" }");
}

fn writeFloat(w: *Writer, v: f32) Writer.Error!void {
    return pipe.param.writeFloat(w, v);
}

/// `at` as `YYYY-MM-DDTHH:MM:SSZ`.
fn writeTime(w: *Writer, at: i64) Writer.Error!void {
    const secs: std.time.epoch.EpochSeconds = .{ .secs = @intCast(std.math.clamp(at, 0, max_time)) };
    const year_day = secs.getEpochDay().calculateYearDay();
    const month_day = year_day.calculateMonthDay();
    const day = secs.getDaySeconds();
    try w.print("{d:0>4}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:{d:0>2}Z", .{
        year_day.year,
        month_day.month.numeric(),
        @as(u32, month_day.day_index) + 1,
        day.getHoursIntoDay(),
        day.getMinutesIntoHour(),
        day.getSecondsIntoMinute(),
    });
}

/// The seconds since 1970 of `YYYY-MM-DDTHH:MM:SSZ`, a real date from 1970 to 9999.
pub fn parseTime(text: []const u8) ?i64 {
    if (text.len != 20) return null;
    const pattern = "dddd-dd-ddTdd:dd:ddZ";
    for (text, pattern) |c, p| {
        if (p == 'd') {
            if (!std.ascii.isDigit(c)) return null;
        } else if (c != p) return null;
    }
    const num = struct {
        fn of(t: []const u8) u32 {
            var n: u32 = 0;
            for (t) |c| n = n * 10 + (c - '0');
            return n;
        }
    }.of;
    const year = num(text[0..4]);
    const month = num(text[5..7]);
    const day = num(text[8..10]);
    const hour = num(text[11..13]);
    const minute = num(text[14..16]);
    const second = num(text[17..19]);
    if (year < 1970 or month < 1 or month > 12 or day < 1 or hour > 23 or minute > 59 or second > 59) return null;
    if (day > std.time.epoch.getDaysInMonth(@intCast(year), @fromBackingInt(@intCast(month)))) return null;
    return daysFromCivil(year, month, day) * std.time.epoch.secs_per_day + hour * 3600 + minute * 60 + second;
}

/// Days from 1970-01-01 to a date of the proleptic Gregorian calendar.
fn daysFromCivil(year: u32, month: u32, day: u32) i64 {
    const y: i64 = if (month <= 2) @as(i64, year) - 1 else year;
    const era = @divFloor(y, 400);
    const yoe = y - era * 400;
    const mp: i64 = (month + 9) % 12; // March is 0
    const doy = @divFloor(153 * mp + 2, 5) + day - 1;
    const doe = yoe * 365 + @divFloor(yoe, 4) - @divFloor(yoe, 100) + doy;
    return era * 146097 + doe - 719468;
}

// --- Reading --------------------------------------------------------------------------------

/// Reads a variant from the fields of `o` (`.edit`, and `.base`, `.history`, `.undone`,
/// `.snapshots` when there), the object at `at`. The result owns its memory and is checked as a
/// whole: every value in range, every reference resolved, and the history replays from the base
/// (that it gives the edit is not required: `recorded` tells). A snapshot whose point no longer
/// gives its edit (the history changed by hand) keeps the edit alone.
pub fn read(r: *const Reader, o: Reader.Object, at: zon.Node) Error!Variant {
    const gpa = r.gpa;
    var v: Variant = .{};
    errdefer v.deinit(gpa);
    v.edit = try r.edit(try r.need(o, at, "edit"));
    if (o.get("base")) |b| v.base = try r.edit(b);
    if (o.get("history")) |h| {
        const items = try r.list(h, max_history, "history too long");
        try v.history.ensureTotalCapacity(gpa, items.len);
        var replaces: usize = 0;
        var replayed = try v.base.clone(gpa);
        defer replayed.deinit(gpa);
        for (items) |item| {
            var entry = try r.entry(item);
            errdefer freeOp(gpa, &entry.op);
            replaces += @intFromBool(holdsEdit(entry.op));
            if (replaces > max_replaces) return r.fail(item.offset, "too many replace, preset or paste entries", error.InvalidEdit);
            var why: Diagnostic = .{ .reason = "invalid change" };
            applyOp(&replayed, gpa, entry.op, &why) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return r.fail(item.offset, why.reason, error.InvalidEdit),
            };
            v.history.appendAssumeCapacity(entry);
        }
    }
    if (r.version < auto_radius_schema) try legacyBase(&v, gpa);
    if (o.get("groups")) |g| {
        for (try r.list(g, modules.list.len, "too many groups")) |item| {
            const id = modules.byName(try r.literal(item)) orelse return r.fail(item.offset, "unknown module", error.Schema);
            if (!modules.info(id).repeatable) return r.fail(item.offset, "a group of a module that runs once", error.InvalidEdit);
            v.groups.insert(id);
        }
    }
    if (o.get("undone")) |n| {
        const undone = try r.integer(n);
        if (undone > v.history.items.len) return r.fail(n.offset, "more changes undone than in the history", error.InvalidEdit);
        v.undone = undone;
    }
    if (o.get("snapshots")) |sns| {
        const items = try r.list(sns, max_snapshots, "too many snapshots");
        try v.snapshots.ensureTotalCapacity(gpa, items.len);
        for (items) |item| {
            const so = try r.object(item, &.{ "at", "name", "step", "edit" });
            const at_node = try r.need(so, item, "at");
            const when = parseTime(try r.string(at_node)) orelse return r.fail(at_node.offset, "time not YYYY-MM-DDTHH:MM:SSZ from 1970", error.Schema);
            var step: ?usize = null;
            if (so.get("step")) |n| {
                const st = try r.integer(n);
                if (st > v.history.items.len) return r.fail(n.offset, "a snapshot past the history", error.InvalidEdit);
                step = st;
            }
            var label: []const u8 = "";
            if (so.get("name")) |n| {
                label = try r.string(n);
                if (!validLabel(label)) return r.fail(n.offset, "snapshot name not of 1 to 32 printable characters", error.InvalidEdit);
            }
            var e = try r.edit(try r.need(so, item, "edit"));
            errdefer e.deinit(gpa);
            if (step) |st| {
                if (v.pinnedAt(st) != null) return r.fail(item.offset, "two snapshots of one point", error.InvalidEdit);
                var replayed = try v.replay(gpa, st);
                defer replayed.deinit(gpa);
                if (!try same(gpa, &replayed, &e)) step = null;
            }
            v.snapshots.appendAssumeCapacity(.{ .at = when, .step = step, .edit = e, .name = try gpa.dupe(u8, label) });
        }
    }
    return v;
}

/// A change as a later Bayerz reads it: switching off an instance that is now always on (the
/// picture's own white balance or exposure, switchable before 0.11.1) becomes switching it on,
/// so the histories of older sidecars still replay.
fn switchedOn(text: []const u8) []const u8 {
    const eq = std.mem.indexOfScalar(u8, text, '=') orelse return text;
    if (!std.mem.eql(u8, text[eq + 1 ..], "false")) return text;
    const k = Edit.parseKey(text[0..eq], null) catch return text;
    if (!std.mem.eql(u8, k.field, pipe.enabled_field) or k.instance.len != 0 or modules.info(k.module).presence != .main) return text;
    // "KEY.enabled=false" → "KEY.enabled=true": the same text with its last word changed.
    return switched_on_texts.get(text[0..eq]) orelse text;
}

/// "KEY.enabled=true" for every picture's own instance, by "KEY.enabled".
const switched_on_texts = blk: {
    var pairs: []const struct { []const u8, []const u8 } = &.{};
    for (modules.infos) |about| if (about.presence == .main) {
        const key = about.name ++ "." ++ pipe.enabled_field;
        pairs = pairs ++ .{.{ key, key ++ "=true" }};
    };
    break :blk std.StaticStringMap([]const u8).initComptime(pairs);
};

/// Room for a parameter's value as a later Bayerz writes it.
const legacy_max = 32;

/// A parameter of an older Bayerz as a later one reads it: denoise's "grain" (the luminance
/// noise kept, before 0.11.3b) is its "luminance", 100 − grain. Null for any other.
fn legacyParam(id: modules.Id, name: []const u8, value: []const u8, buf: *[legacy_max]u8) ?[2][]const u8 {
    if (id != .denoise or !std.mem.eql(u8, name, "grain")) return null;
    const v = pipe.param.parseNumber(value) orelse return null;
    const text = std.fmt.bufPrint(buf, "{d}", .{100 - v}) catch return null;
    return .{ "luminance", text };
}

/// The first schema whose capture sharpening may read its radius from the photo.
pub const auto_radius_schema = 10;

/// The first schema with layers' labels (`.label`) and groups (`.groups`).
pub const label_schema = 11;

/// The first schema whose masks may have paths (`.path`).
pub const path_schema = 12;

/// The first schema with named masks renamed, deleted and detached (`.rename_mask`,
/// `.delete_mask`, `.detach_mask` entries).
pub const mask_ops_schema = 13;

/// The first schema with retouching's spots (`.spots`, `.spot`).
pub const spots_schema = 14;

/// The first schema that names the Bayerz that wrote it (`.written_by`).
pub const written_by_schema = 15;

/// The first schema with the photo's rating (`.rating`).
pub const rating_schema = 16;

/// The first schema with the photo's tags (`.tags`).
pub const tags_schema = 17;

/// For an edit of an older schema (its capture sharpening never read the radius from the
/// photo), the base gets capture sharpening with `auto_radius` off when the edit or the history
/// has it and the base does not: so the history, replayed, gives the edit as read.
fn legacyBase(v: *Variant, gpa: Allocator) Allocator.Error!void {
    if (v.base.find(.capture_sharpening, "") != null) return;
    var touched = v.edit.find(.capture_sharpening, "") != null;
    for (v.history.items) |entry| switch (entry.op) {
        .set => |text| touched = touched or std.mem.startsWith(u8, text, "capture_sharpening."),
        else => {},
    };
    if (!touched) return;
    v.base.set(gpa, "capture_sharpening.auto_radius", "false", null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => unreachable, // a known module's switch
    };
}

/// A change of an older Bayerz as a later one reads it (`legacyParam`), else `text` itself.
fn legacySet(text: []const u8, buf: *[legacy_max + 64]u8) []const u8 {
    const eq = std.mem.indexOfScalar(u8, text, '=') orelse return text;
    const k = Edit.parseKey(text[0..eq], null) catch return text;
    var value: [legacy_max]u8 = undefined;
    const l = legacyParam(k.module, k.field, text[eq + 1 ..], &value) orelse return text;
    const key = text[0 .. eq - k.field.len];
    return std.fmt.bufPrint(buf, "{s}{s}={s}", .{ key, l[0], l[1] }) catch text;
}

/// Turns the tree of a sidecar into its values; every allocation that outlives it is from `gpa`.
pub const Reader = struct {
    gpa: Allocator,
    diag: ?*Diagnostic,
    /// The schema of what is read.
    version: u64 = auto_radius_schema,

    pub fn fail(r: *const Reader, offset: usize, reason: []const u8, err: Error) Error {
        Diagnostic.set(r.diag, .{ .reason = reason, .offset = offset });
        return err;
    }

    pub const Object = struct {
        fields: []const zon.Field,

        pub fn get(o: Object, name: []const u8) ?zon.Node {
            for (o.fields) |f| if (std.mem.eql(u8, f.name, name)) return f.node;
            return null;
        }
    };

    /// `node` as fields, each named in `allowed` and given once.
    pub fn object(r: *const Reader, node: zon.Node, allowed: []const []const u8) Error!Object {
        const o = try r.anyObject(node);
        for (o.fields) |f| {
            for (allowed) |a| {
                if (std.mem.eql(u8, a, f.name)) break;
            } else return r.fail(f.offset, "unknown field", error.Schema);
        }
        return o;
    }

    /// `node` as fields of any names, each given once.
    pub fn anyObject(r: *const Reader, node: zon.Node) Error!Object {
        const fields = switch (node.value) {
            .fields => |f| f,
            else => return r.fail(node.offset, "expected .{ .field = value, ... }", error.Schema),
        };
        for (fields, 0..) |f, n| {
            for (fields[0..n]) |o| if (std.mem.eql(u8, o.name, f.name)) return r.fail(f.offset, "field given twice", error.Schema);
        }
        return .{ .fields = fields };
    }

    pub fn need(r: *const Reader, o: Object, at: zon.Node, comptime name: []const u8) Error!zon.Node {
        return o.get(name) orelse return r.fail(at.offset, "missing field ." ++ name, error.Schema);
    }

    /// `node` as a list of at most `max` items (`.{}` is an empty one).
    pub fn list(r: *const Reader, node: zon.Node, max: usize, too_many: []const u8) Error![]const zon.Node {
        const items = switch (node.value) {
            .items => |i| i,
            .fields => |f| if (f.len == 0) &.{} else return r.fail(node.offset, "expected a list", error.Schema),
            else => return r.fail(node.offset, "expected a list", error.Schema),
        };
        if (items.len > max) return r.fail(node.offset, too_many, error.InvalidEdit);
        return items;
    }

    pub fn string(r: *const Reader, node: zon.Node) Error![]const u8 {
        return switch (node.value) {
            .string => |s| s,
            else => return r.fail(node.offset, "expected a string", error.Schema),
        };
    }

    pub fn literal(r: *const Reader, node: zon.Node) Error![]const u8 {
        return switch (node.value) {
            .literal => |s| s,
            else => return r.fail(node.offset, "expected .name", error.Schema),
        };
    }

    pub fn boolean(r: *const Reader, node: zon.Node) Error!bool {
        return switch (node.value) {
            .boolean => |b| b,
            else => return r.fail(node.offset, "expected true or false", error.Schema),
        };
    }

    pub fn integer(r: *const Reader, node: zon.Node) Error!u32 {
        const text = switch (node.value) {
            .number => |t| t,
            else => return r.fail(node.offset, "expected a whole number", error.Schema),
        };
        return std.fmt.parseInt(u32, text, 10) catch return r.fail(node.offset, "expected a whole number", error.Schema);
    }

    pub fn float(r: *const Reader, node: zon.Node) Error!f32 {
        const text = switch (node.value) {
            .number => |t| t,
            else => return r.fail(node.offset, "expected a number", error.Schema),
        };
        const v = pipe.param.parseNumber(text) orelse return r.fail(node.offset, "not a plain finite number", error.Schema);
        return v + 0.0;
    }

    pub fn floats(r: *const Reader, comptime n: usize, node: zon.Node) Error![n]f32 {
        const items = switch (node.value) {
            .items => |i| i,
            else => return r.fail(node.offset, "expected a list of numbers", error.Schema),
        };
        if (items.len != n) return r.fail(node.offset, "wrong count of numbers", error.Schema);
        var out: [n]f32 = undefined;
        for (items, &out) |i, *o| o.* = try r.float(i);
        return out;
    }

    pub fn enumeration(r: *const Reader, comptime E: type, node: zon.Node, what: []const u8) Error!E {
        return std.meta.stringToEnum(E, try r.literal(node)) orelse return r.fail(node.offset, what, error.Schema);
    }

    pub fn edit(r: *const Reader, node: zon.Node) Error!Edit {
        return r.editIn(node, .whole);
    }

    /// An edit, or (`.part`) a part of one whose masks may name the edit's named masks.
    pub fn editIn(r: *const Reader, node: zon.Node, scope: Edit.Scope) Error!Edit {
        const o = try r.object(node, &.{ "instances", "masks" });
        var e: Edit = .{};
        errdefer e.deinit(r.gpa);
        if (o.get("masks")) |m| {
            const items = try r.list(m, Edit.max_masks, "too many named masks");
            try e.masks.ensureTotalCapacity(r.gpa, items.len);
            for (items) |item| {
                {
                    const mo = try r.object(item, &.{ "name", "refine", "components" });
                    const refine = try r.refinement(mo);
                    const name = try r.gpa.dupe(u8, try r.string(try r.need(mo, item, "name")));
                    errdefer r.gpa.free(name);
                    const comps = try r.components(try r.need(mo, item, "components"));
                    e.masks.appendAssumeCapacity(.{ .name = name, .components = comps, .refine = refine });
                }
                try r.check(&e, item, scope); // `e` owns the mask from here
            }
        }
        if (o.get("instances")) |list_node| {
            const items = try r.list(list_node, Edit.max_instances, "too many instances");
            try e.instances.ensureTotalCapacity(r.gpa, items.len);
            for (items) |item| {
                // In pipeline order, the file's order among the instances of one module: an
                // older Bayerz ran some modules in another order.
                // The picture's own white balance and exposure first among their module's.
                const i = try r.instance(item);
                const main = i.name.len == 0 and modules.info(i.id()).presence == .main;
                var at = e.instances.items.len;
                while (at > 0) : (at -= 1) {
                    const before = e.instances.items[at - 1].id();
                    if (@backingInt(before) < @backingInt(i.id()) or (before == i.id() and !main)) break;
                }
                e.instances.insertAssumeCapacity(at, i);
                try r.check(&e, item, scope);
            }
        }
        return e;
    }

    /// Checks `e` after `item` was added to it (masks come first, then the instances in
    /// order), so a mistake is reported where it is.
    pub fn check(r: *const Reader, e: *const Edit, item: zon.Node, scope: Edit.Scope) Error!void {
        var why: Diagnostic = .{ .reason = "invalid edit" };
        e.checkIn(scope, &why) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return r.fail(item.offset, why.reason, error.InvalidEdit),
        };
    }

    pub fn instance(r: *const Reader, node: zon.Node) Error!Edit.Instance {
        const o = try r.object(node, &.{ "module", "name", "label", "params", "opacity", "refine", "mask", "enabled", "spots" });
        const module_node = try r.need(o, node, "module");
        const id = modules.byName(try r.literal(module_node)) orelse return r.fail(module_node.offset, "unknown module", error.Schema);
        var params = modules.defaults(id);
        if (o.get("params")) |p| try r.parameters(id, &params, p);
        const opacity = if (o.get("opacity")) |n| try r.float(n) else 1;
        var enabled = if (o.get("enabled")) |n| try r.boolean(n) else true;
        const refine = try r.refinement(o);
        const name = try r.gpa.dupe(u8, if (o.get("name")) |n| try r.string(n) else "");
        // Switched off before it was always on (the picture's own white balance and exposure):
        // on, like every edit of a later Bayerz.
        if (name.len == 0 and modules.info(id).presence == .main) enabled = true;
        errdefer r.gpa.free(name);
        const label = try r.gpa.dupe(u8, if (o.get("label")) |n| try r.string(n) else "");
        errdefer r.gpa.free(label);
        const mask = if (o.get("mask")) |m| try r.components(m) else &.{};
        errdefer Edit.freeComponents(r.gpa, mask);
        const spot_list = if (o.get("spots")) |sp| try r.spots(sp) else &.{};
        return .{ .name = name, .params = params, .mask = mask, .opacity = opacity, .refine = refine, .enabled = enabled, .label = label, .spots = spot_list };
    }

    /// The `.refine` field of `o`, if any (missing fields: none of that refinement).
    pub fn refinement(r: *const Reader, o: Object) Error!Refine {
        const node = o.get("refine") orelse return .{};
        const ro = try r.object(node, &.{ "feather", "blur", "contrast" });
        var out: Refine = .{};
        if (ro.get("feather")) |n| out.feather = try r.float(n);
        if (ro.get("blur")) |n| out.blur = try r.float(n);
        if (ro.get("contrast")) |n| out.contrast = try r.float(n);
        return out;
    }

    pub fn parameters(r: *const Reader, id: modules.Id, params: *modules.Params, node: zon.Node) Error!void {
        const o = try r.anyObject(node);
        // Capture sharpening from before its radius could be read from the photo: the radius
        // stays the one it had.
        if (id == .capture_sharpening and r.version < auto_radius_schema) params.capture_sharpening.auto_radius = false;
        for (o.fields) |f| {
            var buf: [legacy_max]u8 = undefined;
            const old = if (f.node.value == .number) legacyParam(id, f.name, f.node.value.number, &buf) else null;
            const name = if (old) |l| l[0] else f.name;
            const field = for (modules.info(id).fields) |fd| {
                if (std.mem.eql(u8, fd.name, name)) break fd;
            } else return r.fail(f.offset, "unknown parameter", error.Schema);
            const text: []const u8 = if (old) |l| l[1] else switch (field.kind) {
                .float => switch (f.node.value) {
                    .number => |t| t,
                    else => return r.fail(f.node.offset, "expected a number", error.Schema),
                },
                .boolean => if (try r.boolean(f.node)) "true" else "false",
                .choice => try r.literal(f.node),
            };
            var why: Diagnostic = .{ .reason = "invalid value" };
            switch (params.*) {
                inline else => |*p| pipe.param.set(@TypeOf(p.*), p, name, text, &why) catch
                    return r.fail(f.node.offset, why.reason, error.InvalidEdit),
            }
        }
    }

    /// A list of mask components, owned by the caller (`Edit.freeComponents`).
    pub fn components(r: *const Reader, node: zon.Node) Error![]const Component {
        const items = try r.list(node, pipe.mask.max_components, "too many mask components");
        if (items.len == 0) return &.{};
        const out = try r.gpa.alloc(Component, items.len);
        var done: usize = 0;
        errdefer {
            Edit.freeOwned(r.gpa, out[0..done]);
            r.gpa.free(out);
        }
        for (items) |item| {
            out[done] = try r.component(item);
            done += 1;
        }
        return out;
    }

    /// A list of retouching spots, owned by the caller (`pipe.retouch.free`).
    pub fn spots(r: *const Reader, node: zon.Node) Error![]const Spot {
        const items = try r.list(node, pipe.retouch.max_spots, "256 spots at most");
        if (items.len == 0) return &.{};
        const out = try r.gpa.alloc(Spot, items.len);
        var done: usize = 0;
        errdefer {
            for (out[0..done]) |sp| freeSpot(r.gpa, sp);
            r.gpa.free(out);
        }
        for (items) |item| {
            out[done] = try r.spot(item);
            done += 1;
        }
        return out;
    }

    pub fn spot(r: *const Reader, node: zon.Node) Error!Spot {
        const o = try r.object(node, &.{ "circle", "path", "source", "feather", "mode", "opacity" });
        if ((o.get("circle") == null) == (o.get("path") == null)) return r.fail(node.offset, "a spot needs one of .circle, .path", error.Schema);
        var out: Spot = .{ .shape = undefined, .source = try r.floats(2, try r.need(o, node, "source")) };
        if (o.get("feather")) |n| out.feather = try r.float(n);
        if (o.get("mode")) |n| out.mode = try r.enumeration(pipe.retouch.Mode, n, "mode is .heal or .clone");
        if (o.get("opacity")) |n| out.opacity = try r.float(n);
        if (o.get("circle")) |n| {
            const co = try r.object(n, &.{ "centre", "radius" });
            out.shape = .{ .circle = .{ .centre = try r.floats(2, try r.need(co, n, "centre")), .radius = try r.float(try r.need(co, n, "radius")) } };
        } else {
            out.shape = .{ .path = try r.nodes(o.get("path").?) };
        }
        return out;
    }

    /// A path's nodes, owned by the caller.
    pub fn nodes(r: *const Reader, node: zon.Node) Error![]const pipe.mask.Node {
        const items = try r.list(node, pipe.mask.Path.max_nodes, "a path has 256 points at most");
        const out = try r.gpa.alloc(pipe.mask.Node, items.len);
        errdefer r.gpa.free(out);
        for (items, out) |item, *o| {
            const no = try r.object(item, &.{ "at", "in", "out" });
            o.* = .{ .at = try r.floats(2, try r.need(no, item, "at")) };
            if (no.get("in")) |v| o.in = try r.floats(2, v);
            if (no.get("out")) |v| o.out = try r.floats(2, v);
        }
        return out;
    }

    pub fn component(r: *const Reader, node: zon.Node) Error!Component {
        const o = try r.object(node, &.{ "op", "range", "gradient", "ellipse", "path", "named" });
        const op = try r.enumeration(pipe.mask.Op, try r.need(o, node, "op"), "op is .add, .intersect or .subtract");
        var count: usize = 0;
        for ([_][]const u8{ "range", "gradient", "ellipse", "path", "named" }) |k| count += @intFromBool(o.get(k) != null);
        if (count != 1) return r.fail(node.offset, "a component needs one of .range, .gradient, .ellipse, .path, .named", error.Schema);
        const source: pipe.mask.Source = if (o.get("range")) |n| blk: {
            const ro = try r.object(n, &.{ "channel", "points", "invert" });
            break :blk .{ .range = .{
                .channel = try r.enumeration(pipe.mask.Channel, try r.need(ro, n, "channel"), "unknown channel"),
                .points = try r.floats(4, try r.need(ro, n, "points")),
                .invert = if (ro.get("invert")) |i| try r.boolean(i) else false,
            } };
        } else if (o.get("gradient")) |n| blk: {
            const go = try r.object(n, &.{ "from", "to" });
            break :blk .{ .gradient = .{ .from = try r.floats(2, try r.need(go, n, "from")), .to = try r.floats(2, try r.need(go, n, "to")) } };
        } else if (o.get("ellipse")) |n| blk: {
            const eo = try r.object(n, &.{ "centre", "radii", "angle", "feather" });
            var e: pipe.mask.Ellipse = .{ .centre = try r.floats(2, try r.need(eo, n, "centre")), .radii = try r.floats(2, try r.need(eo, n, "radii")) };
            if (eo.get("angle")) |a| e.angle = try r.float(a);
            if (eo.get("feather")) |f| e.feather = try r.float(f);
            break :blk .{ .ellipse = e };
        } else if (o.get("path")) |n| blk: {
            const po = try r.object(n, &.{ "feather", "nodes" });
            const path_nodes = try r.nodes(try r.need(po, n, "nodes"));
            errdefer r.gpa.free(path_nodes);
            var pa: pipe.mask.Path = .{ .nodes = path_nodes };
            if (po.get("feather")) |f| pa.feather = try r.float(f);
            break :blk .{ .path = pa };
        } else .{ .named = try r.gpa.dupe(u8, try r.string(o.get("named").?)) };
        return .{ .op = op, .source = source };
    }

    pub fn entry(r: *const Reader, node: zon.Node) Error!Entry {
        const o = try r.object(node, &.{ "at", "set", "mask", "named_mask", "rename_mask", "delete_mask", "detach_mask", "spot", "remove", "reset", "replace", "preset", "paste" });
        const at_node = try r.need(o, node, "at");
        const at = parseTime(try r.string(at_node)) orelse return r.fail(at_node.offset, "time not YYYY-MM-DDTHH:MM:SSZ from 1970", error.Schema);
        if (o.fields.len != 2) return r.fail(node.offset, "an entry needs .at and one of .set, .mask, .named_mask, .rename_mask, .delete_mask, .detach_mask, .spot, .remove, .reset, .replace, .preset, .paste", error.Schema);
        if (o.get("set")) |n| {
            var buf: [legacy_max + 64]u8 = undefined;
            return .{ .at = at, .op = .{ .set = try r.gpa.dupe(u8, legacySet(switchedOn(try r.string(n)), &buf)) } };
        }
        if (o.get("remove")) |n| return .{ .at = at, .op = .{ .remove = try r.gpa.dupe(u8, try r.string(n)) } };
        if (o.get("reset")) |n| return .{ .at = at, .op = .{ .reset = try r.gpa.dupe(u8, try r.string(n)) } };
        if (o.get("delete_mask")) |n| return .{ .at = at, .op = .{ .delete_mask = try r.gpa.dupe(u8, try r.string(n)) } };
        if (o.get("rename_mask")) |n| {
            const mo = try r.object(n, &.{ "name", "to" });
            const name = try r.gpa.dupe(u8, try r.string(try r.need(mo, n, "name")));
            errdefer r.gpa.free(name);
            return .{ .at = at, .op = .{ .rename_mask = .{ .name = name, .to = try r.gpa.dupe(u8, try r.string(try r.need(mo, n, "to"))) } } };
        }
        if (o.get("spot")) |n| {
            const so = try r.object(n, &.{ "index", "spot" });
            const index = try r.integer(try r.need(so, n, "index"));
            return .{ .at = at, .op = .{ .spot = .{ .index = index, .spot = if (so.get("spot")) |sp| try r.spot(sp) else null } } };
        }
        if (o.get("detach_mask")) |n| {
            const mo = try r.object(n, &.{ "instance", "name" });
            const instance_name = try r.gpa.dupe(u8, try r.string(try r.need(mo, n, "instance")));
            errdefer r.gpa.free(instance_name);
            return .{ .at = at, .op = .{ .detach_mask = .{ .instance = instance_name, .name = try r.gpa.dupe(u8, try r.string(try r.need(mo, n, "name"))) } } };
        }
        if (o.get("mask")) |n| {
            const mo = try r.object(n, &.{ "instance", "opacity", "refine", "components" });
            const opacity = if (mo.get("opacity")) |x| try r.float(x) else 1;
            const refine = try r.refinement(mo);
            const instance_name = try r.gpa.dupe(u8, try r.string(try r.need(mo, n, "instance")));
            errdefer r.gpa.free(instance_name);
            return .{ .at = at, .op = .{ .mask = .{ .instance = instance_name, .opacity = opacity, .refine = refine, .components = try r.components(try r.need(mo, n, "components")) } } };
        }
        if (o.get("named_mask")) |n| {
            const mo = try r.object(n, &.{ "name", "refine", "components" });
            const refine = try r.refinement(mo);
            const name = try r.gpa.dupe(u8, try r.string(try r.need(mo, n, "name")));
            errdefer r.gpa.free(name);
            return .{ .at = at, .op = .{ .named_mask = .{ .name = name, .refine = refine, .components = try r.components(try r.need(mo, n, "components")) } } };
        }
        if (o.get("preset")) |n| {
            const po = try r.object(n, &.{ "name", "edit" });
            const name_node = try r.need(po, n, "name");
            const name = try r.string(name_node);
            if (!pipe.validName(name)) return r.fail(name_node.offset, "preset name not of 1 to 32 a-z 0-9 _ -, from a letter", error.InvalidEdit);
            // Written by 0.11.30 and before without the named masks it uses.
            var preset_edit = try r.editIn(try r.need(po, n, "edit"), .part);
            errdefer preset_edit.deinit(r.gpa);
            return .{ .at = at, .op = .{ .preset = .{ .name = try r.gpa.dupe(u8, name), .edit = preset_edit } } };
        }
        if (o.get("paste")) |n| {
            const po = try r.object(n, &.{ "from", "edit" });
            const from_node = try r.need(po, n, "from");
            const from = try r.string(from_node);
            if (!validFrom(from)) return r.fail(from_node.offset, "pasted from a name not of 1 to 64 printable characters", error.InvalidEdit);
            var pasted = try r.edit(try r.need(po, n, "edit"));
            errdefer pasted.deinit(r.gpa);
            return .{ .at = at, .op = .{ .paste = .{ .from = try r.gpa.dupe(u8, from), .edit = pasted } } };
        }
        const n = o.get("replace").?;
        return .{ .at = at, .op = .{ .replace = try r.edit(n) } };
    }
};
