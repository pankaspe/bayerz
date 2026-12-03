//! A photo's edit as the darkroom changes it, kept in its sidecar (`FILE.bz`) as the command
//! line keeps it: every change is an entry of the current variant's history, written at once,
//! the file replaced whole or not at all. A change being made (a slider held) is shown first
//! and recorded once it ends, so a drag is one entry. Before each change the file is read again:
//! a change made meanwhile by another program is kept, and this one goes on top. A sidecar that
//! cannot be read is never written over: the edit is shown as it can be and nothing changes.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const modules = @import("bz_modules");
const bz_edit = @import("bz_edit");
const Sidecar = bz_edit.Sidecar;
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
/// The sidecar's bytes as last read or written; null while there is no file.
known: ?[]u8 = null,
/// Why the edit cannot be changed: its sidecar could not be read.
locked: ?[]const u8 = null,
/// Why the last change could not be saved, until one is.
unsaved: ?[]const u8 = null,
/// The change being made: shown, not yet recorded.
pending: ?Change = null,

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

pub const Error = Allocator.Error || Edit.Error || error{ Locked, TooLong };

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
    return d;
}

pub fn deinit(d: *Document) void {
    d.gpa.free(d.path);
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

/// Records the change pending, if any, in the history of the current variant (on top of what
/// the sidecar holds now) and saves the sidecar. A failed save is kept in `unsaved`.
pub fn commit(d: *Document) Allocator.Error!void {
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

/// Puts instance `key`'s values back to its module's defaults (its switch and mask kept): one
/// entry, recorded at once. A change pending is recorded first.
pub fn reset(d: *Document, key: []const u8) Error!void {
    if (d.locked != null) return error.Locked;
    try d.commit();
    try d.refresh();
    if (d.locked == null) try d.record(.{ .reset = key });
    try d.reload();
}

/// `op` on top of the sidecar's current variant, saved. One the sidecar refuses as it is now
/// is dropped.
fn record(d: *Document, op: bz_edit.Variant.Op) Allocator.Error!void {
    const now = std.Io.Clock.real.now(d.io).toSeconds();
    if (d.sidecar.active().apply(d.gpa, op, now, null)) {
        try d.save();
    } else |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => {},
    }
}

/// The edit shown becomes the sidecar's.
fn reload(d: *Document) Allocator.Error!void {
    const next = try d.sidecar.active().edit.clone(d.gpa);
    d.edit.deinit(d.gpa);
    d.edit = next;
    d.generation += 1;
}

/// Takes what another program wrote to the sidecar since it was last read or written.
fn refresh(d: *Document) Allocator.Error!void {
    switch (try d.read()) {
        // Gone, or unreadable for now: what is here is saved over it.
        .none, .failed => {},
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

/// The plan of the edit shown.
pub fn plan(d: *const Document) modules.plan.Error!modules.plan.Plan {
    return modules.plan.make(d.gpa, &d.edit);
}
