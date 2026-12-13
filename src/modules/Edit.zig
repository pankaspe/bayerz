//! An edit: how the modules are used on one picture. A list of instances, each a module with its
//! parameters (and, for a module that takes them, a mask and an opacity), always kept in
//! pipeline order; and the named masks any instance may use. It owns all its memory.
//!
//! An instance is named in keys as `module` (its unnamed instance) or `module:name`; a key
//! for a parameter adds `.field`: `exposure.ev`, `exposure:sky.ev`. Every instance also has the
//! pseudo-parameter `enabled` (`exposure:sky.enabled=false`): switched off, it keeps its values
//! and does nothing; a module always on (the demosaic, AgX) cannot be, nor the picture's own
//! white balance and exposure (their unnamed instances, which take no mask either: they come
//! first among their module's). `module:*.enabled` switches every instance of the module that
//! can be at once. A named instance also has `label` (`exposure:sky.label=Blue sky`): words
//! of the user's shown in place of its name, which its key keeps.

const std = @import("std");
const core = @import("bz_core");
const pipe = @import("bz_pipe");
const modules = @import("root.zig");
const Allocator = std.mem.Allocator;
const Diagnostic = core.Diagnostic;
const Component = pipe.mask.Component;
const Refine = pipe.mask.Refine;
const Spot = pipe.retouch.Spot;
const Id = modules.Id;
const Params = modules.Params;
const Edit = @This();

instances: std.ArrayList(Instance) = .empty,
masks: std.ArrayList(NamedMask) = .empty,

pub const Instance = struct {
    /// Empty for the module's unnamed instance.
    name: []const u8,
    params: Params,
    /// Where it acts; empty: the whole picture.
    mask: []const Component = &.{},
    /// How much of its effect is kept, 0 to 1.
    opacity: f32 = 1,
    /// What is done to the mask once combined.
    refine: Refine = .{},
    /// Off: kept with its values, doing nothing.
    enabled: bool = true,
    /// Shown in place of its name (`pipe.validLabel`); empty: none. A named instance's only.
    label: []const u8 = "",
    /// Retouching's spots, in order (`setSpots`); empty for every other module.
    spots: []const Spot = &.{},

    pub fn id(i: Instance) Id {
        return std.meta.activeTag(i.params);
    }
};

pub const NamedMask = struct {
    name: []const u8,
    components: []const Component,
    refine: Refine = .{},
};

/// The most instances and named masks an edit may have.
pub const max_instances = 128;
pub const max_masks = 64;

pub const Error = error{
    OutOfMemory,
    /// A key that is not `module[:instance][.field]`.
    InvalidKey,
    UnknownModule,
    /// A name given to the instance of a module that has only one.
    NotRepeatable,
    TooMany,
    /// A mask on a module that takes none, or a reference to a mask the edit lacks.
    InvalidMask,
    /// An instance or a named mask whose name is taken, or out of order.
    InvalidEdit,
    /// An instance the edit does not have.
    NoSuchInstance,
    /// An instance always on, switched off.
    AlwaysOn,
} || pipe.param.Error;

/// The parts of a key.
pub const Key = struct {
    module: Id,
    /// Empty for the unnamed instance.
    instance: []const u8,
    /// Empty when the key names an instance only.
    field: []const u8,
};

/// Splits `text` into its parts, checking the module and the instance's name.
pub fn parseKey(text: []const u8, diag: ?*Diagnostic) Error!Key {
    const dot = std.mem.indexOfScalar(u8, text, '.');
    const head = text[0 .. dot orelse text.len];
    const field = if (dot) |d| text[d + 1 ..] else "";
    if (dot != null and field.len == 0) return fail(diag, "empty parameter name", error.InvalidKey);
    const colon = std.mem.indexOfScalar(u8, head, ':');
    const module_name = head[0 .. colon orelse head.len];
    const instance = if (colon) |c| head[c + 1 ..] else "";
    const id = modules.byName(module_name) orelse return fail(diag, "unknown module", error.UnknownModule);
    if (colon != null) {
        if (!modules.info(id).repeatable) return fail(diag, "module has one instance only", error.NotRepeatable);
        if (!pipe.validName(instance)) return fail(diag, "instance name not of 1 to 32 a-z 0-9 _ -, from a letter", error.InvalidKey);
    }
    return .{ .module = id, .instance = instance, .field = field };
}

fn fail(diag: ?*Diagnostic, reason: []const u8, err: Error) Error {
    Diagnostic.set(diag, .{ .reason = reason });
    return err;
}

pub fn deinit(e: *Edit, gpa: Allocator) void {
    for (e.instances.items) |i| freeInstance(gpa, i);
    e.instances.deinit(gpa);
    for (e.masks.items) |m| {
        gpa.free(m.name);
        freeComponents(gpa, m.components);
    }
    e.masks.deinit(gpa);
    e.* = undefined;
}

fn freeInstance(gpa: Allocator, i: Instance) void {
    gpa.free(i.name);
    gpa.free(i.label);
    freeComponents(gpa, i.mask);
    pipe.retouch.free(gpa, i.spots);
}

/// A copy of `e` that owns its own memory.
pub fn clone(e: *const Edit, gpa: Allocator) Allocator.Error!Edit {
    var out: Edit = .{};
    errdefer out.deinit(gpa);
    try out.instances.ensureTotalCapacity(gpa, e.instances.items.len);
    for (e.instances.items) |i| {
        const name = try gpa.dupe(u8, i.name);
        errdefer gpa.free(name);
        const label = try gpa.dupe(u8, i.label);
        errdefer gpa.free(label);
        const mask = try dupeComponents(gpa, i.mask);
        errdefer freeComponents(gpa, mask);
        const spots = try pipe.retouch.dupe(gpa, i.spots);
        out.instances.appendAssumeCapacity(.{ .name = name, .params = i.params, .mask = mask, .opacity = i.opacity, .refine = i.refine, .enabled = i.enabled, .label = label, .spots = spots });
    }
    try out.masks.ensureTotalCapacity(gpa, e.masks.items.len);
    for (e.masks.items) |m| {
        const name = try gpa.dupe(u8, m.name);
        errdefer gpa.free(name);
        const components = try dupeComponents(gpa, m.components);
        out.masks.appendAssumeCapacity(.{ .name = name, .components = components, .refine = m.refine });
    }
    return out;
}

/// The instance of module `id` called `name` (empty: the unnamed one).
pub fn find(e: *const Edit, id: Id, name: []const u8) ?*Instance {
    for (e.instances.items) |*i| {
        if (i.id() == id and std.mem.eql(u8, i.name, name)) return i;
    }
    return null;
}

/// The named mask called `name`.
pub fn findMask(e: *const Edit, name: []const u8) ?*NamedMask {
    for (e.masks.items) |*m| {
        if (std.mem.eql(u8, m.name, name)) return m;
    }
    return null;
}

/// Sets one parameter: `key` is `module[:instance].field`, `value` its text. The instance is
/// added (with its defaults) when the edit lacks it. Nothing changes on error.
pub fn set(e: *Edit, gpa: Allocator, key: []const u8, value: []const u8, diag: ?*Diagnostic) Error!void {
    if (parseEvery(key)) |id| {
        const on = try parseSwitch(.{ .module = id, .instance = every, .field = pipe.enabled_field }, value, diag);
        var any = false;
        for (e.instances.items) |*i| if (i.id() == id and !modules.info(id).fixed(i.name)) {
            i.enabled = on;
            any = true;
        };
        if (!any) return fail(diag, "the edit has no instance of that module to switch", error.NoSuchInstance);
        return;
    }
    const k = try parseKey(key, diag);
    if (k.field.len == 0) return fail(diag, "key names no parameter", error.InvalidKey);
    if (std.mem.eql(u8, k.field, pipe.label_field)) {
        try checkLabel(k, value, diag);
        const i = e.find(k.module, k.instance) orelse return fail(diag, "the edit has no such instance", error.NoSuchInstance);
        const owned = try gpa.dupe(u8, value);
        gpa.free(i.label);
        i.label = owned;
        return;
    }
    if (std.mem.eql(u8, k.field, pipe.enabled_field)) {
        const on = try parseSwitch(k, value, diag);
        // Always on: nothing to change (nor an instance to add, at defaults that may not be
        // the picture's: its own exposure is the camera's while the edit lacks it).
        if (modules.info(k.module).fixed(k.instance)) return;
        const i = try e.instanceFor(gpa, k, diag);
        i.enabled = on;
        return;
    }
    var params = if (e.find(k.module, k.instance)) |i| i.params else modules.defaults(k.module);
    switch (params) {
        inline else => |*p| try pipe.param.set(@TypeOf(p.*), p, k.field, value, diag),
    }
    modules.afterSet(&params, k.field);
    const i = try e.instanceFor(gpa, k, diag);
    i.params = params;
}

/// `key=value` as `set` would store it: the value in its canonical spelling (`+0.50` is `0.5`),
/// so a history reads the same whoever typed it. Checks both; the caller owns the result.
pub fn normalize(gpa: Allocator, key: []const u8, value: []const u8, diag: ?*Diagnostic) Error![]u8 {
    if (parseEvery(key)) |id| {
        const on = try parseSwitch(.{ .module = id, .instance = every, .field = pipe.enabled_field }, value, diag);
        return std.fmt.allocPrint(gpa, "{s}={s}", .{ key, if (on) "true" else "false" });
    }
    const k = try parseKey(key, diag);
    if (k.field.len == 0) return fail(diag, "key names no parameter", error.InvalidKey);
    if (std.mem.eql(u8, k.field, pipe.label_field)) {
        try checkLabel(k, value, diag);
        return std.fmt.allocPrint(gpa, "{s}={s}", .{ key, value });
    }
    if (std.mem.eql(u8, k.field, pipe.enabled_field)) {
        const on = try parseSwitch(k, value, diag);
        return std.fmt.allocPrint(gpa, "{s}={s}", .{ key, if (on) "true" else "false" });
    }
    var params = modules.defaults(k.module);
    var w: std.Io.Writer.Allocating = .init(gpa);
    defer w.deinit();
    switch (params) {
        inline else => |*p| {
            const P = @TypeOf(p.*);
            try pipe.param.set(P, p, k.field, value, diag);
            w.writer.print("{s}=", .{key}) catch return error.OutOfMemory;
            pipe.param.write(P, p.*, k.field, &w.writer) catch |err| switch (err) {
                error.WriteFailed => return error.OutOfMemory,
                error.UnknownParameter => unreachable, // `set` took it
            };
        },
    }
    return w.toOwnedSlice() catch error.OutOfMemory;
}

/// The instance part of a key naming every instance of a module: `exposure:*.enabled`.
pub const every = "*";

/// The module of `key` when it is `module:*.enabled`: every instance of it that can be
/// switched, at once.
pub fn parseEvery(key: []const u8) ?Id {
    const tail = ":" ++ every ++ "." ++ pipe.enabled_field;
    if (!std.mem.endsWith(u8, key, tail)) return null;
    const id = modules.byName(key[0 .. key.len - tail.len]) orelse return null;
    return if (modules.info(id).repeatable) id else null;
}

/// A label for instance `k`: a named instance's, empty or `pipe.validLabel`.
fn checkLabel(k: Key, value: []const u8, diag: ?*Diagnostic) Error!void {
    if (k.instance.len == 0) return fail(diag, "only a named instance takes a label", error.InvalidKey);
    if (value.len != 0 and !pipe.validLabel(value)) return fail(diag, "label not of 1 to 32 printable characters but \" and \\, no space at either end", error.InvalidValue);
}

/// The value of an `enabled` key for instance `k`: `true` or `false`; an instance always on
/// cannot be switched off.
fn parseSwitch(k: Key, value: []const u8, diag: ?*Diagnostic) Error!bool {
    const on = if (std.mem.eql(u8, value, "true")) true else if (std.mem.eql(u8, value, "false")) false else return fail(diag, "enabled is true or false", error.InvalidValue);
    if (!on and modules.info(k.module).fixed(k.instance)) return fail(diag, always_on, error.AlwaysOn);
    return on;
}

const always_on = "always on: it cannot be switched off";
const own_unmasked = "the picture's own white balance or exposure takes no mask: give another instance one";

/// Whether `i` is the picture's own white balance or exposure (always on, unmasked, first).
fn isMain(i: Instance) bool {
    return i.name.len == 0 and modules.info(i.id()).presence == .main;
}

/// The prefix of a key that names a named mask: `named-mask:sky`.
pub const named_mask_prefix = "named-mask:";

/// Removes instance `key` (`module[:instance]`): a repeatable module's instance goes, a module
/// that runs once goes back to its defaults. `named-mask:NAME` removes that named mask, when no
/// instance uses it. Nothing changes on error.
pub fn remove(e: *Edit, gpa: Allocator, key: []const u8, diag: ?*Diagnostic) Error!void {
    if (std.mem.startsWith(u8, key, named_mask_prefix)) return e.removeMask(gpa, key[named_mask_prefix.len..], diag);
    const k = try parseKey(key, diag);
    if (k.field.len != 0) return fail(diag, "key names a parameter, not an instance", error.InvalidKey);
    for (e.instances.items, 0..) |i, n| {
        if (i.id() == k.module and std.mem.eql(u8, i.name, k.instance)) {
            freeInstance(gpa, e.instances.orderedRemove(n));
            return;
        }
    }
    return fail(diag, "the edit has no such instance", error.NoSuchInstance);
}

/// Puts instance `key`'s parameters back to its module's defaults; its switch, its mask and
/// its place stay. The picture's own white balance and exposure go back to the camera's (the
/// instance leaves the edit: the camera's exposure is the picture's, not a value). Retouching's
/// spots go. Nothing changes on error.
pub fn reset(e: *Edit, gpa: Allocator, key: []const u8, diag: ?*Diagnostic) Error!void {
    const k = try parseKey(key, diag);
    if (k.field.len != 0) return fail(diag, "key names a parameter, not an instance", error.InvalidKey);
    if (k.instance.len == 0 and modules.info(k.module).presence == .main) {
        if (e.find(k.module, "") != null) try e.remove(gpa, key, diag);
        return;
    }
    const i = e.find(k.module, k.instance) orelse return fail(diag, "the edit has no such instance", error.NoSuchInstance);
    i.params = modules.defaults(k.module);
    pipe.retouch.free(gpa, i.spots);
    i.spots = &.{};
}

fn removeMask(e: *Edit, gpa: Allocator, name: []const u8, diag: ?*Diagnostic) Error!void {
    for (e.masks.items, 0..) |m, n| {
        if (!std.mem.eql(u8, m.name, name)) continue;
        for (e.instances.items) |i| for (i.mask) |c| {
            if (c.source == .named and std.mem.eql(u8, c.source.named, name)) return fail(diag, "an instance still uses that named mask", error.InvalidMask);
        };
        const gone = e.masks.orderedRemove(n);
        gpa.free(gone.name);
        freeComponents(gpa, gone.components);
        return;
    }
    return fail(diag, "the edit has no named mask of that name", error.NoSuchInstance);
}

/// Renames the named mask `name` to `to`, and every reference to it. Nothing changes on error.
pub fn renameMask(e: *Edit, gpa: Allocator, name: []const u8, to: []const u8, diag: ?*Diagnostic) Error!void {
    if (!pipe.validName(to)) return fail(diag, "mask name not of 1 to 32 a-z 0-9 _ -, from a letter", error.InvalidKey);
    const m = e.findMask(name) orelse return fail(diag, "the edit has no named mask of that name", error.NoSuchInstance);
    if (std.mem.eql(u8, name, to)) return;
    if (e.findMask(to) != null) return fail(diag, "a named mask already has that name", error.InvalidEdit);
    // Every new name first, then nothing can fail.
    var count: usize = 1;
    for (e.instances.items) |i| for (i.mask) |c| {
        if (c.source == .named and std.mem.eql(u8, c.source.named, name)) count += 1;
    };
    const names = try gpa.alloc([]u8, count);
    defer gpa.free(names);
    var made: usize = 0;
    errdefer for (names[0..made]) |n| gpa.free(n);
    while (made < count) : (made += 1) names[made] = try gpa.dupe(u8, to);
    var k: usize = 1;
    for (e.instances.items) |i| for (i.mask) |*c| {
        if (c.source == .named and std.mem.eql(u8, c.source.named, name)) {
            const was = c.source.named;
            @constCast(c).source.named = names[k];
            gpa.free(was);
            k += 1;
        }
    };
    // `name` may be the mask's own (freed last).
    const was = m.name;
    m.name = names[0];
    gpa.free(was);
}

/// The first name free among `stem_2`, `stem_3`, …, in `buf`: a copy of named mask `stem` (a
/// copy's copy counts on from its stem: `sky_2` gives `sky_3`).
pub fn copyName(e: *const Edit, stem_in: []const u8, buf: *[pipe.max_name]u8) []const u8 {
    var stem = stem_in;
    if (std.mem.lastIndexOfScalar(u8, stem, '_')) |u| {
        const tail = stem[u + 1 ..];
        if (u > 0 and tail.len > 0 and (std.fmt.parseInt(u32, tail, 10) catch null) != null) stem = stem[0..u];
    }
    var n: u32 = 2;
    while (true) : (n += 1) {
        var digits: [12]u8 = undefined;
        const suffix = std.fmt.bufPrint(&digits, "_{d}", .{n}) catch unreachable; // a u32 fits
        const keep = @min(stem.len, pipe.max_name - suffix.len);
        @memcpy(buf[0..keep], stem[0..keep]);
        @memcpy(buf[keep..][0..suffix.len], suffix);
        const out = buf[0 .. keep + suffix.len];
        if (e.findMask(out) == null) return out;
    }
}

/// Instance `key` gets a named mask of its own, a copy of `name` (`copyName`), in place of
/// `name`: nothing changes on the picture, and later changes to `name` no longer reach it.
/// Nothing changes on error.
pub fn detachMask(e: *Edit, gpa: Allocator, key: []const u8, name: []const u8, diag: ?*Diagnostic) Error!void {
    const k = try parseKey(key, diag);
    if (k.field.len != 0) return fail(diag, "key names a parameter, not an instance", error.InvalidKey);
    const i = e.find(k.module, k.instance) orelse return fail(diag, "the edit has no such instance", error.NoSuchInstance);
    if (!usedBy(&.{i.*}, name)) return fail(diag, "the instance does not use that named mask", error.InvalidMask);
    const m = e.findMask(name).?; // `check` holds
    if (e.masks.items.len == max_masks) return fail(diag, "too many named masks", error.TooMany);
    var buf: [pipe.max_name]u8 = undefined;
    const copy_name = e.copyName(name, &buf);
    const mask = try dupeComponents(gpa, i.mask);
    errdefer freeComponents(gpa, mask);
    for (mask) |*c| if (c.source == .named and std.mem.eql(u8, c.source.named, name)) {
        const owned = try gpa.dupe(u8, copy_name);
        gpa.free(c.source.named);
        @constCast(c).source.named = owned;
    };
    const owned_name = try gpa.dupe(u8, copy_name);
    errdefer gpa.free(owned_name);
    const components = try dupeComponents(gpa, m.components);
    errdefer freeComponents(gpa, components);
    try e.masks.append(gpa, .{ .name = owned_name, .components = components, .refine = m.refine });
    freeComponents(gpa, i.mask);
    i.mask = mask;
}

/// Takes the named mask `name` out of the edit; each instance that uses it gets its own copy
/// first (`detachMask`, in the edit's order): nothing changes on the picture. Nothing changes
/// on error.
pub fn deleteMask(e: *Edit, gpa: Allocator, name: []const u8, diag: ?*Diagnostic) Error!void {
    if (e.findMask(name) == null) return fail(diag, "the edit has no named mask of that name", error.NoSuchInstance);
    var next = try e.clone(gpa);
    errdefer next.deinit(gpa);
    var key_buf: [2 * pipe.max_name + 1]u8 = undefined;
    for (0..next.instances.items.len) |n| {
        const i = next.instances.items[n];
        if (!usedBy(&.{i}, name)) continue;
        var wr: std.Io.Writer = .fixed(&key_buf);
        writeKey(i, &wr) catch unreachable; // a module's name and an instance's
        try next.detachMask(gpa, key_buf[0..wr.end], name, diag);
    }
    try next.removeMask(gpa, name, diag);
    std.mem.swap(Edit, e, &next);
    next.deinit(gpa);
}

/// Writes the key of instance `i`: `module` or `module:name`.
pub fn writeKey(i: Instance, w: *std.Io.Writer) std.Io.Writer.Error!void {
    try w.writeAll(@tagName(i.id()));
    if (i.name.len != 0) try w.print(":{s}", .{i.name});
}

/// Gives instance `key` (`module[:instance]`) a mask, its refinement and an opacity, adding
/// the instance when the edit lacks it. References to named masks must name masks of the edit.
pub fn setInstanceMask(e: *Edit, gpa: Allocator, key: []const u8, components: []const Component, refine: Refine, opacity: f32, diag: ?*Diagnostic) Error!void {
    const k = try parseKey(key, diag);
    if (k.field.len != 0) return fail(diag, "key names a parameter, not an instance", error.InvalidKey);
    if (!modules.info(k.module).masks) return fail(diag, "module takes no mask", error.InvalidMask);
    if (k.instance.len == 0 and modules.info(k.module).presence == .main) return fail(diag, own_unmasked, error.InvalidMask);
    if (!(opacity >= 0 and opacity <= 1)) return fail(diag, "opacity out of 0 to 1", error.OutOfRange);
    refine.check() catch return fail(diag, "feather and blur of 0 to 500, contrast of -1 to 1", error.InvalidMask);
    try e.checkComponents(components, true, diag);
    const copy = try dupeComponents(gpa, components);
    errdefer freeComponents(gpa, copy);
    const i = try e.instanceFor(gpa, k, diag);
    freeComponents(gpa, i.mask);
    i.mask = copy;
    i.opacity = opacity + 0.0;
    i.refine = canonical(refine);
}

/// Gives retouching the spots `spots` (in order), adding its instance when the edit lacks it.
/// Nothing changes on error.
pub fn setSpots(e: *Edit, gpa: Allocator, spots: []const Spot, diag: ?*Diagnostic) Error!void {
    if (pipe.retouch.problem(spots)) |why| return fail(diag, why, error.OutOfRange);
    const copy = try canonicalSpots(gpa, spots);
    errdefer pipe.retouch.free(gpa, copy);
    const i = try e.instanceFor(gpa, .{ .module = .retouch, .instance = "", .field = "" }, diag);
    pipe.retouch.free(gpa, i.spots);
    i.spots = copy;
}

/// Adds, replaces or removes one of retouching's spots: `spot` at `index` (the count of spots:
/// added last), or the spot at `index` taken away when `spot` is null. Adds retouching's
/// instance when the edit lacks it. Nothing changes on error.
pub fn setSpot(e: *Edit, gpa: Allocator, index: usize, spot: ?Spot, diag: ?*Diagnostic) Error!void {
    const now: []const Spot = if (e.find(.retouch, "")) |i| i.spots else &.{};
    if (spot == null and index >= now.len) return fail(diag, "no spot of that number", error.NoSuchInstance);
    if (spot != null and index > now.len) return fail(diag, "a spot is added after the last one", error.NoSuchInstance);
    var next: std.ArrayList(Spot) = .empty;
    defer next.deinit(gpa);
    try next.appendSlice(gpa, now);
    if (spot) |s| {
        if (index == now.len) try next.append(gpa, s) else next.items[index] = s;
    } else _ = next.orderedRemove(index);
    return e.setSpots(gpa, next.items, diag);
}

/// A copy of `spots` with no negative zeros, so equal spots are written alike.
fn canonicalSpots(gpa: Allocator, spots: []const Spot) Allocator.Error![]const Spot {
    const out = try pipe.retouch.dupe(gpa, spots);
    for (@constCast(out)) |*s| {
        s.source = .{ s.source[0] + 0.0, s.source[1] + 0.0 };
        s.feather += 0.0;
        s.opacity += 0.0;
        switch (s.shape) {
            .circle => |*c| c.* = .{ .centre = .{ c.centre[0] + 0.0, c.centre[1] + 0.0 }, .radius = c.radius + 0.0 },
            .path => |nodes| for (@constCast(nodes)) |*n| {
                n.* = .{ .at = .{ n.at[0] + 0.0, n.at[1] + 0.0 }, .in = .{ n.in[0] + 0.0, n.in[1] + 0.0 }, .out = .{ n.out[0] + 0.0, n.out[1] + 0.0 } };
            },
        }
    }
    return out;
}

/// `r` with no negative zeros, so equal refinements are written alike.
fn canonical(r: Refine) Refine {
    return .{ .feather = r.feather + 0.0, .blur = r.blur + 0.0, .contrast = r.contrast + 0.0 };
}

/// Adds or replaces the named mask `name`. A named mask cannot refer to another.
pub fn setMask(e: *Edit, gpa: Allocator, name: []const u8, components: []const Component, refine: Refine, diag: ?*Diagnostic) Error!void {
    if (!pipe.validName(name)) return fail(diag, "mask name not of 1 to 32 a-z 0-9 _ -, from a letter", error.InvalidKey);
    refine.check() catch return fail(diag, "feather and blur of 0 to 500, contrast of -1 to 1", error.InvalidMask);
    try e.checkComponents(components, false, diag);
    const copy = try dupeComponents(gpa, components);
    errdefer freeComponents(gpa, copy);
    if (e.findMask(name)) |m| {
        freeComponents(gpa, m.components);
        m.components = copy;
        m.refine = canonical(refine);
        return;
    }
    if (e.masks.items.len == max_masks) return fail(diag, "too many named masks", error.TooMany);
    const owned = try gpa.dupe(u8, name);
    errdefer gpa.free(owned);
    try e.masks.append(gpa, .{ .name = owned, .components = copy, .refine = canonical(refine) });
}

/// Merges `from` (a preset) into the edit: its named masks replace those of the same name, its
/// instances those of the same key (parameters, mask, opacity, refinement, switch), the others
/// are added where they belong. The rest of the edit stays. Nothing changes on error.
pub fn merge(e: *Edit, gpa: Allocator, from: *const Edit, diag: ?*Diagnostic) Error!void {
    var next = try e.clone(gpa);
    errdefer next.deinit(gpa);
    for (from.masks.items) |m| try next.setMask(gpa, m.name, m.components, m.refine, diag);
    for (from.instances.items) |i| {
        const k: Key = .{ .module = i.id(), .instance = i.name, .field = "" };
        if (i.name.len != 0 and !modules.info(k.module).repeatable) return fail(diag, "module has one instance only", error.NotRepeatable);
        const mask = try dupeComponents(gpa, i.mask);
        errdefer freeComponents(gpa, mask);
        // Its label when it has one, else the one it replaces keeps its own.
        const label: ?[]const u8 = if (i.label.len != 0) try gpa.dupe(u8, i.label) else null;
        errdefer if (label) |l| gpa.free(l);
        const spots = try pipe.retouch.dupe(gpa, i.spots);
        errdefer pipe.retouch.free(gpa, spots);
        const to = try next.instanceFor(gpa, k, diag);
        freeComponents(gpa, to.mask);
        pipe.retouch.free(gpa, to.spots);
        if (label != null) gpa.free(to.label);
        to.* = .{ .name = to.name, .params = i.params, .mask = mask, .opacity = i.opacity, .refine = i.refine, .enabled = i.enabled, .label = label orelse to.label, .spots = spots };
    }
    try next.check(diag);
    std.mem.swap(Edit, e, &next);
    next.deinit(gpa);
}

/// The part of the edit made of the instances of modules `ids` (all of them when null) and the
/// named masks those use: what a preset keeps. The caller owns it.
pub fn extract(e: *const Edit, gpa: Allocator, ids: ?[]const Id) Allocator.Error!Edit {
    var out: Edit = .{};
    errdefer out.deinit(gpa);
    for (e.instances.items) |i| {
        if (ids) |list| if (std.mem.indexOfScalar(Id, list, i.id()) == null) continue;
        const name = try gpa.dupe(u8, i.name);
        errdefer gpa.free(name);
        const label = try gpa.dupe(u8, i.label);
        errdefer gpa.free(label);
        const mask = try dupeComponents(gpa, i.mask);
        errdefer freeComponents(gpa, mask);
        const spots = try pipe.retouch.dupe(gpa, i.spots);
        errdefer pipe.retouch.free(gpa, spots);
        try out.instances.append(gpa, .{ .name = name, .params = i.params, .mask = mask, .opacity = i.opacity, .refine = i.refine, .enabled = i.enabled, .label = label, .spots = spots });
    }
    try out.carryMasks(gpa, e);
    return out;
}

/// Adds to `part` the named masks of `from` its instances use and it lacks, in `from`'s
/// order: a part of an edit (a preset, a history entry) that reads on its own.
pub fn carryMasks(part: *Edit, gpa: Allocator, from: *const Edit) Allocator.Error!void {
    for (from.masks.items) |m| {
        if (!usedBy(part.instances.items, m.name) or part.findMask(m.name) != null) continue;
        const name = try gpa.dupe(u8, m.name);
        errdefer gpa.free(name);
        const components = try dupeComponents(gpa, m.components);
        errdefer freeComponents(gpa, components);
        try part.masks.append(gpa, .{ .name = name, .components = components, .refine = m.refine });
    }
}

/// Whether one of `instances` uses the named mask `name`.
fn usedBy(instances: []const Instance, name: []const u8) bool {
    for (instances) |i| for (i.mask) |c| {
        if (c.source == .named and std.mem.eql(u8, c.source.named, name)) return true;
    };
    return false;
}

/// The instance `k` names, added with its defaults where it belongs when missing.
fn instanceFor(e: *Edit, gpa: Allocator, k: Key, diag: ?*Diagnostic) Error!*Instance {
    if (e.find(k.module, k.instance)) |i| return i;
    if (e.instances.items.len == max_instances) return fail(diag, "too many instances", error.TooMany);
    const name = try gpa.dupe(u8, k.instance);
    errdefer gpa.free(name);
    // After every instance of the modules before it: pipeline order. The module's own
    // (unnamed) instance first among its own, a named one after them: the user's order.
    const own = k.instance.len == 0;
    var at: usize = 0;
    for (e.instances.items, 0..) |i, n| {
        if (@backingInt(i.id()) < @backingInt(k.module) or (!own and i.id() == k.module)) at = n + 1;
    }
    try e.instances.insert(gpa, at, .{ .name = name, .params = modules.defaults(k.module) });
    return &e.instances.items[at];
}

fn checkComponents(e: *const Edit, components: []const Component, allow_named: bool, diag: ?*Diagnostic) Error!void {
    return e.componentsWithin(components, allow_named, .whole, diag);
}

fn componentsWithin(e: *const Edit, components: []const Component, allow_named: bool, scope: Scope, diag: ?*Diagnostic) Error!void {
    if (pipe.mask.problem(components, allow_named)) |why| return fail(diag, why, error.InvalidMask);
    if (scope == .part) return;
    for (components) |c| switch (c.source) {
        .named => |n| if (e.findMask(n) == null) return fail(diag, "no named mask of that name", error.InvalidMask),
        else => {},
    };
}

/// What `checkIn` holds an edit to: a whole edit, or a part of one (a history entry's) whose
/// named masks may live in the edit it is applied to.
pub const Scope = enum { whole, part };

/// Whether the edit is well formed as a whole: instances in pipeline order, names valid and
/// distinct, one instance at most (unnamed) of a module that is not repeatable, values in range,
/// masks only where a module takes them and naming masks that exist. What every way of
/// changing an edit keeps true; for edits read from elsewhere.
pub fn check(e: *const Edit, diag: ?*Diagnostic) Error!void {
    return e.checkIn(.whole, diag);
}

/// `check`; for a `.part`, a mask may name a named mask the part lacks.
pub fn checkIn(e: *const Edit, scope: Scope, diag: ?*Diagnostic) Error!void {
    if (e.instances.items.len > max_instances or e.masks.items.len > max_masks)
        return fail(diag, "too many instances or masks", error.TooMany);
    for (e.masks.items, 0..) |m, n| {
        if (!pipe.validName(m.name)) return fail(diag, "invalid mask name", error.InvalidEdit);
        for (e.masks.items[0..n]) |o| if (std.mem.eql(u8, o.name, m.name)) return fail(diag, "two masks of one name", error.InvalidEdit);
        try e.componentsWithin(m.components, false, scope, diag);
        m.refine.check() catch return fail(diag, "feather and blur of 0 to 500, contrast of -1 to 1", error.InvalidMask);
    }
    for (e.instances.items, 0..) |i, n| {
        const id = i.id();
        const about = modules.info(id);
        if (n > 0 and @backingInt(e.instances.items[n - 1].id()) > @backingInt(id)) return fail(diag, "instances out of pipeline order", error.InvalidEdit);
        if (i.name.len != 0 and (!about.repeatable or !pipe.validName(i.name))) return fail(diag, "invalid instance name", error.InvalidEdit);
        if (i.label.len != 0 and (i.name.len == 0 or !pipe.validLabel(i.label))) return fail(diag, "invalid label (a named instance's, 1 to 32 printable characters)", error.InvalidEdit);
        for (e.instances.items[0..n]) |o| {
            if (o.id() == id and std.mem.eql(u8, o.name, i.name)) return fail(diag, "two instances of one name", error.InvalidEdit);
        }
        if (n > 0 and isMain(i) and e.instances.items[n - 1].id() == id) return fail(diag, "the picture's own white balance or exposure after another instance", error.InvalidEdit);
        switch (i.params) {
            inline else => |p| pipe.param.check(@TypeOf(p), p) catch return fail(diag, "parameter out of range", error.OutOfRange),
        }
        if (!(i.opacity >= 0 and i.opacity <= 1)) return fail(diag, "opacity out of 0 to 1", error.OutOfRange);
        if (!i.enabled and about.fixed(i.name)) return fail(diag, always_on, error.AlwaysOn);
        if (isMain(i) and (i.mask.len != 0 or i.opacity != 1 or !i.refine.isNone())) return fail(diag, own_unmasked, error.InvalidMask);
        if (!about.masks and (i.mask.len != 0 or i.opacity != 1 or !i.refine.isNone())) return fail(diag, "module takes no mask", error.InvalidMask);
        i.refine.check() catch return fail(diag, "feather and blur of 0 to 500, contrast of -1 to 1", error.InvalidMask);
        try e.componentsWithin(i.mask, true, scope, diag);
        if (i.spots.len != 0 and id != .retouch) return fail(diag, "only retouching has spots", error.InvalidEdit);
        if (pipe.retouch.problem(i.spots)) |why| return fail(diag, why, error.OutOfRange);
    }
}

/// A hash of what changes the picture: the instances in order, each with the named masks it
/// uses. Masks no instance uses, and the order masks were defined in, change nothing.
pub fn hash(e: *const Edit) u64 {
    var h: std.hash.Wyhash = .init(0);
    for (e.instances.items) |i| e.hashInstance(i, &h);
    return h.final();
}

/// Feeds instance `i` to `h`: module, name, parameters, opacity and its mask, with the content
/// of every named mask it refers to (so changing that mask changes the hash of its users).
pub fn hashInstance(e: *const Edit, i: Instance, h: *std.hash.Wyhash) void {
    h.update(@tagName(i.id()));
    h.update(":");
    h.update(i.name);
    // Switched off it does nothing, whatever its values.
    if (!i.enabled) return h.update("{off}");
    h.update("{");
    switch (i.params) {
        inline else => |p| pipe.param.hash(@TypeOf(p), p, h),
    }
    h.update(std.mem.asBytes(&@as(u32, @bitCast(i.opacity + 0.0))));
    i.refine.hash(h);
    pipe.retouch.hash(i.spots, h);
    for (i.mask) |c| {
        pipe.mask.hash(&.{c}, h);
        if (c.source == .named) {
            const m = e.findMask(c.source.named) orelse continue; // `check` refuses it
            h.update("(");
            pipe.mask.hash(m.components, h);
            m.refine.hash(h);
            h.update(")");
        }
    }
    h.update("}");
}

/// A copy of `components` owned by the caller (free with `freeComponents`).
pub fn dupeComponents(gpa: Allocator, components: []const Component) Allocator.Error![]const Component {
    if (components.len == 0) return &.{};
    const out = try gpa.dupe(Component, components);
    var done: usize = 0;
    errdefer {
        freeOwned(gpa, out[0..done]);
        gpa.free(out);
    }
    for (out) |*c| {
        switch (c.source) {
            .named => |n| c.source.named = try gpa.dupe(u8, n),
            .path => |pa| c.source.path.nodes = try gpa.dupe(pipe.mask.Node, pa.nodes),
            else => {},
        }
        done += 1;
    }
    return out;
}

/// Frees what the components own (a named mask's name, a path's nodes), not the slice.
pub fn freeOwned(gpa: Allocator, components: []const Component) void {
    for (components) |c| switch (c.source) {
        .named => |n| gpa.free(n),
        .path => |pa| gpa.free(pa.nodes),
        else => {},
    };
}

/// Frees what `dupeComponents` returned.
pub fn freeComponents(gpa: Allocator, components: []const Component) void {
    if (components.len == 0) return;
    freeOwned(gpa, components);
    gpa.free(components);
}
