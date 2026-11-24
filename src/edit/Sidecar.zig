//! A sidecar: the edit of one picture as it is kept next to it (`IMG.ORF.bz`), in ZON. It holds
//! the edit, the history of changes (each with the time it was made) and the base that history
//! starts from: replaying the history on the base gives the edit. Writing is canonical (one
//! order, one spelling of every number), so a diff of two sidecars shows what changed and
//! nothing else. Reading treats the bytes as untrusted: bounded, every field known, every value
//! checked, and the history must replay.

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
const Sidecar = @This();

/// What the history starts from: empty unless old entries were folded into it.
base: Edit = .{},
edit: Edit = .{},
/// Oldest first.
history: std.ArrayList(Entry) = .empty,

/// The version of the format this code writes; it reads this one and older.
pub const schema = 1;
/// The largest sidecar read.
pub const max_bytes = 16 << 20;
/// The most entries kept; older ones are folded into the base.
pub const max_history = 1000;
/// The most `replace` entries kept (each holds a whole edit); older ones are folded likewise.
pub const max_replaces = 16;
/// The latest time an entry may carry: 9999-12-31T23:59:59Z.
pub const max_time: i64 = 253402300799;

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
    mask: struct { instance: []const u8, components: []const Component, opacity: f32 = 1 },
    /// `Edit.setMask`.
    named_mask: struct { name: []const u8, components: []const Component },
    /// The edit became this one: how a change made outside Bayerz (by hand, by another program)
    /// enters the history.
    replace: Edit,
};

pub const Error = error{
    OutOfMemory,
    /// Over `max_bytes`.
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

pub fn deinit(s: *Sidecar, gpa: Allocator) void {
    s.base.deinit(gpa);
    s.edit.deinit(gpa);
    for (s.history.items) |*e| freeOp(gpa, &e.op);
    s.history.deinit(gpa);
    s.* = undefined;
}

/// Applies `op` to the edit and records it, made at `at` (seconds since 1970, clamped to
/// 0...`max_time`). When the edit is no longer what the history gives (it was changed
/// elsewhere), a `replace` with the edit as it is comes first, so nothing is lost. The oldest
/// entries are folded into the base past `max_history` or `max_replaces`. Nothing changes on
/// error.
pub fn apply(s: *Sidecar, gpa: Allocator, op: Op, at: i64, diag: ?*Diagnostic) Edit.Error!void {
    const when = std.math.clamp(at, 0, max_time);
    var next = try s.edit.clone(gpa);
    defer next.deinit(gpa);
    try applyOp(&next, gpa, op, diag);
    var owned = try dupeOp(gpa, op);
    errdefer freeOp(gpa, &owned);
    var replace: ?Op = if (try s.recorded(gpa)) null else .{ .replace = try s.edit.clone(gpa) };
    errdefer if (replace) |*r| freeOp(gpa, r);
    const added: usize = if (replace != null) 2 else 1;

    // What to fold: enough of the oldest entries to stay within both limits.
    var drop = (s.history.items.len + added) -| max_history;
    var replaces: usize = @intFromBool(replace != null) + @intFromBool(op == .replace);
    for (s.history.items) |e| replaces += @intFromBool(e.op == .replace);
    for (s.history.items[0..drop]) |e| replaces -= @intFromBool(e.op == .replace);
    while (replaces > max_replaces) : (drop += 1) {
        replaces -= @intFromBool(s.history.items[drop].op == .replace);
    }
    var base = try s.base.clone(gpa);
    errdefer base.deinit(gpa);
    for (s.history.items[0..drop]) |e| applyOp(&base, gpa, e.op, null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => unreachable, // the history replays from the base
    };
    try s.history.ensureUnusedCapacity(gpa, added);

    // Nothing below fails.
    for (s.history.items[0..drop]) |*e| freeOp(gpa, &e.op);
    const kept = s.history.items.len - drop;
    std.mem.copyForwards(Entry, s.history.items[0..kept], s.history.items[drop..]);
    s.history.items.len = kept;
    s.base.deinit(gpa);
    s.base = base;
    if (replace) |r| s.history.appendAssumeCapacity(.{ .at = when, .op = r });
    replace = null;
    s.history.appendAssumeCapacity(.{ .at = when, .op = owned });
    std.mem.swap(Edit, &s.edit, &next);
}

/// The edit as it was after the first `steps` entries of the history (all of them: the edit,
/// when nothing changed it elsewhere). The caller owns it.
pub fn replay(s: *const Sidecar, gpa: Allocator, steps: usize) Allocator.Error!Edit {
    var e = try s.base.clone(gpa);
    errdefer e.deinit(gpa);
    for (s.history.items[0..@min(steps, s.history.items.len)]) |entry| applyOp(&e, gpa, entry.op, null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => unreachable, // `parse` and `apply` keep the history replayable
    };
    return e;
}

/// Whether the history gives the edit: false when it was changed elsewhere.
pub fn recorded(s: *const Sidecar, gpa: Allocator) Allocator.Error!bool {
    var replayed = try s.replay(gpa, s.history.items.len);
    defer replayed.deinit(gpa);
    return same(gpa, &replayed, &s.edit);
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
        .mask => |m| try e.setInstanceMask(gpa, m.instance, m.components, m.opacity, diag),
        .named_mask => |m| try e.setMask(gpa, m.name, m.components, diag),
        .replace => |r| {
            r.check(diag) catch |err| return err;
            var copy = try r.clone(gpa);
            std.mem.swap(Edit, e, &copy);
            copy.deinit(gpa);
        },
    }
}

fn dupeOp(gpa: Allocator, op: Op) Allocator.Error!Op {
    switch (op) {
        .set => |t| return .{ .set = try gpa.dupe(u8, t) },
        .mask => |m| {
            const instance = try gpa.dupe(u8, m.instance);
            errdefer gpa.free(instance);
            return .{ .mask = .{ .instance = instance, .components = try Edit.dupeComponents(gpa, m.components), .opacity = m.opacity + 0.0 } };
        },
        .named_mask => |m| {
            const name = try gpa.dupe(u8, m.name);
            errdefer gpa.free(name);
            return .{ .named_mask = .{ .name = name, .components = try Edit.dupeComponents(gpa, m.components) } };
        },
        .replace => |r| return .{ .replace = try r.clone(gpa) },
    }
}

fn freeOp(gpa: Allocator, op: *Op) void {
    switch (op.*) {
        .set => |t| gpa.free(t),
        .mask => |m| {
            gpa.free(m.instance);
            Edit.freeComponents(gpa, m.components);
        },
        .named_mask => |m| {
            gpa.free(m.name);
            Edit.freeComponents(gpa, m.components);
        },
        .replace => |*r| r.deinit(gpa),
    }
}

// --- Writing --------------------------------------------------------------------------------

/// Writes the sidecar in its canonical form: the same sidecar always gives the same bytes.
pub fn write(s: *const Sidecar, w: *Writer) Writer.Error!void {
    try w.print(".{{\n    .schema = {d},\n    .edit = ", .{schema});
    try writeEdit(w, &s.edit, 1);
    try w.writeAll(",\n");
    if (s.base.instances.items.len != 0 or s.base.masks.items.len != 0) {
        try w.writeAll("    .base = ");
        try writeEdit(w, &s.base, 1);
        try w.writeAll(",\n");
    }
    if (s.history.items.len == 0) {
        try w.writeAll("    .history = .{},\n}\n");
        return;
    }
    try w.writeAll("    .history = .{\n");
    for (s.history.items) |e| {
        try w.writeAll("        .{ .at = \"");
        try writeTime(w, e.at);
        try w.writeAll("\", ");
        switch (e.op) {
            .set => |t| try w.print(".set = \"{s}\"", .{t}),
            .mask => |m| {
                try w.print(".mask = .{{ .instance = \"{s}\", .opacity = ", .{m.instance});
                try writeFloat(w, m.opacity);
                try w.writeAll(", .components = ");
                try writeComponents(w, m.components, 2);
                try w.writeAll(" }");
            },
            .named_mask => |m| {
                try w.print(".named_mask = .{{ .name = \"{s}\", .components = ", .{m.name});
                try writeComponents(w, m.components, 2);
                try w.writeAll(" }");
            },
            .replace => |*r| {
                try w.writeAll(".replace = ");
                try writeEdit(w, r, 2);
            },
        }
        try w.writeAll(" },\n");
    }
    try w.writeAll("    },\n}\n");
}

fn indent(w: *Writer, level: usize) Writer.Error!void {
    try w.splatByteAll(' ', 4 * level);
}

/// `e` as a ZON value whose closing brace is at `level`.
fn writeEdit(w: *Writer, e: *const Edit, level: usize) Writer.Error!void {
    try w.writeAll(".{\n");
    try indent(w, level + 1);
    if (e.instances.items.len == 0) try w.writeAll(".instances = .{},\n") else {
        try w.writeAll(".instances = .{\n");
        for (e.instances.items) |i| {
            try indent(w, level + 2);
            try w.print(".{{ .module = .{s}", .{@tagName(i.id())});
            if (i.name.len != 0) try w.print(", .name = \"{s}\"", .{i.name});
            try w.writeAll(", .params = ");
            switch (i.params) {
                inline else => |p| try writeParams(w, p),
            }
            if (i.opacity != 1) {
                try w.writeAll(", .opacity = ");
                try writeFloat(w, i.opacity);
            }
            if (i.mask.len != 0) {
                try w.writeAll(", .mask = ");
                try writeComponents(w, i.mask, level + 2);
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
            try w.print(".{{ .name = \"{s}\", .components = ", .{m.name});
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
            .named => |n| try w.print(".named = \"{s}\"", .{n}),
        }
        try w.writeAll(" },\n");
    }
    try indent(w, level);
    try w.writeByte('}');
}

fn writeFloats(w: *Writer, vs: []const f32) Writer.Error!void {
    try w.writeAll(".{ ");
    for (vs, 0..) |v, n| {
        if (n != 0) try w.writeAll(", ");
        try writeFloat(w, v);
    }
    try w.writeAll(" }");
}

/// The shortest decimal that reads back as the same `f32` (-0 as 0); in exponent form when the
/// plain one would be long (tiny or huge values), so every number stays readable by
/// `pipe.param.parseNumber`.
fn writeFloat(w: *Writer, v: f32) Writer.Error!void {
    var buf: [64]u8 = undefined;
    const x = v + 0.0;
    const plain = std.fmt.bufPrint(&buf, "{d}", .{x}) catch unreachable;
    if (plain.len <= 24) return w.writeAll(plain);
    try w.print("{e}", .{x});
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

/// Reads a sidecar. The result owns its memory and is checked as a whole: every value in
/// range, every reference resolved, and the history replays from the base (that it gives the
/// edit is not required: `recorded` tells).
pub fn parse(gpa: Allocator, bytes: []const u8, diag: ?*Diagnostic) Error!Sidecar {
    if (bytes.len > max_bytes) {
        Diagnostic.set(diag, .{ .reason = "sidecar too large", .value = bytes.len, .expected = max_bytes });
        return error.TooLarge;
    }
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const root = try zon.parse(arena.allocator(), bytes, diag);
    var r: Reader = .{ .gpa = gpa, .diag = diag };
    const top = try r.object(root, &.{ "schema", "edit", "base", "history" });
    const version_node = try r.need(top, root, "schema");
    const version = try r.integer(version_node);
    if (version == 0) return r.fail(version_node.offset, "schema version 0", error.Schema);
    if (version > schema) {
        Diagnostic.set(diag, .{ .reason = "written by a newer Bayerz", .offset = version_node.offset, .value = version, .expected = schema });
        return error.NewerSchema;
    }

    var s: Sidecar = .{};
    errdefer s.deinit(gpa);
    s.edit = try r.edit(try r.need(top, root, "edit"));
    if (top.get("base")) |b| s.base = try r.edit(b);
    if (top.get("history")) |h| {
        const items = try r.list(h, max_history, "history too long");
        try s.history.ensureTotalCapacity(gpa, items.len);
        var replaces: usize = 0;
        var replayed = try s.base.clone(gpa);
        defer replayed.deinit(gpa);
        for (items) |item| {
            var entry = try r.entry(item);
            errdefer freeOp(gpa, &entry.op);
            replaces += @intFromBool(entry.op == .replace);
            if (replaces > max_replaces) return r.fail(item.offset, "too many replace entries", error.InvalidEdit);
            var why: Diagnostic = .{ .reason = "invalid change" };
            applyOp(&replayed, gpa, entry.op, &why) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return r.fail(item.offset, why.reason, error.InvalidEdit),
            };
            s.history.appendAssumeCapacity(entry);
        }
    }
    return s;
}

/// Turns the tree into a sidecar; every allocation that outlives it is from `gpa`.
const Reader = struct {
    gpa: Allocator,
    diag: ?*Diagnostic,

    fn fail(r: *const Reader, offset: usize, reason: []const u8, err: Error) Error {
        Diagnostic.set(r.diag, .{ .reason = reason, .offset = offset });
        return err;
    }

    const Object = struct {
        fields: []const zon.Field,

        fn get(o: Object, name: []const u8) ?zon.Node {
            for (o.fields) |f| if (std.mem.eql(u8, f.name, name)) return f.node;
            return null;
        }
    };

    /// `node` as fields, each named in `allowed` and given once.
    fn object(r: *const Reader, node: zon.Node, allowed: []const []const u8) Error!Object {
        const o = try r.anyObject(node);
        for (o.fields) |f| {
            for (allowed) |a| {
                if (std.mem.eql(u8, a, f.name)) break;
            } else return r.fail(f.offset, "unknown field", error.Schema);
        }
        return o;
    }

    /// `node` as fields of any names, each given once.
    fn anyObject(r: *const Reader, node: zon.Node) Error!Object {
        const fields = switch (node.value) {
            .fields => |f| f,
            else => return r.fail(node.offset, "expected .{ .field = value, ... }", error.Schema),
        };
        for (fields, 0..) |f, n| {
            for (fields[0..n]) |o| if (std.mem.eql(u8, o.name, f.name)) return r.fail(f.offset, "field given twice", error.Schema);
        }
        return .{ .fields = fields };
    }

    fn need(r: *const Reader, o: Object, at: zon.Node, comptime name: []const u8) Error!zon.Node {
        return o.get(name) orelse return r.fail(at.offset, "missing field ." ++ name, error.Schema);
    }

    /// `node` as a list of at most `max` items (`.{}` is an empty one).
    fn list(r: *const Reader, node: zon.Node, max: usize, too_many: []const u8) Error![]const zon.Node {
        const items = switch (node.value) {
            .items => |i| i,
            .fields => |f| if (f.len == 0) &.{} else return r.fail(node.offset, "expected a list", error.Schema),
            else => return r.fail(node.offset, "expected a list", error.Schema),
        };
        if (items.len > max) return r.fail(node.offset, too_many, error.InvalidEdit);
        return items;
    }

    fn string(r: *const Reader, node: zon.Node) Error![]const u8 {
        return switch (node.value) {
            .string => |s| s,
            else => return r.fail(node.offset, "expected a string", error.Schema),
        };
    }

    fn literal(r: *const Reader, node: zon.Node) Error![]const u8 {
        return switch (node.value) {
            .literal => |s| s,
            else => return r.fail(node.offset, "expected .name", error.Schema),
        };
    }

    fn boolean(r: *const Reader, node: zon.Node) Error!bool {
        return switch (node.value) {
            .boolean => |b| b,
            else => return r.fail(node.offset, "expected true or false", error.Schema),
        };
    }

    fn integer(r: *const Reader, node: zon.Node) Error!u32 {
        const text = switch (node.value) {
            .number => |t| t,
            else => return r.fail(node.offset, "expected a whole number", error.Schema),
        };
        return std.fmt.parseInt(u32, text, 10) catch return r.fail(node.offset, "expected a whole number", error.Schema);
    }

    fn float(r: *const Reader, node: zon.Node) Error!f32 {
        const text = switch (node.value) {
            .number => |t| t,
            else => return r.fail(node.offset, "expected a number", error.Schema),
        };
        const v = pipe.param.parseNumber(text) orelse return r.fail(node.offset, "not a plain finite number", error.Schema);
        return v + 0.0;
    }

    fn floats(r: *const Reader, comptime n: usize, node: zon.Node) Error![n]f32 {
        const items = switch (node.value) {
            .items => |i| i,
            else => return r.fail(node.offset, "expected a list of numbers", error.Schema),
        };
        if (items.len != n) return r.fail(node.offset, "wrong count of numbers", error.Schema);
        var out: [n]f32 = undefined;
        for (items, &out) |i, *o| o.* = try r.float(i);
        return out;
    }

    fn enumeration(r: *const Reader, comptime E: type, node: zon.Node, what: []const u8) Error!E {
        return std.meta.stringToEnum(E, try r.literal(node)) orelse return r.fail(node.offset, what, error.Schema);
    }

    fn edit(r: *const Reader, node: zon.Node) Error!Edit {
        const o = try r.object(node, &.{ "instances", "masks" });
        var e: Edit = .{};
        errdefer e.deinit(r.gpa);
        if (o.get("masks")) |m| {
            const items = try r.list(m, Edit.max_masks, "too many named masks");
            try e.masks.ensureTotalCapacity(r.gpa, items.len);
            for (items) |item| {
                {
                    const mo = try r.object(item, &.{ "name", "components" });
                    const name = try r.gpa.dupe(u8, try r.string(try r.need(mo, item, "name")));
                    errdefer r.gpa.free(name);
                    const comps = try r.components(try r.need(mo, item, "components"));
                    e.masks.appendAssumeCapacity(.{ .name = name, .components = comps });
                }
                try r.check(&e, item); // `e` owns the mask from here
            }
        }
        if (o.get("instances")) |list_node| {
            const items = try r.list(list_node, Edit.max_instances, "too many instances");
            try e.instances.ensureTotalCapacity(r.gpa, items.len);
            for (items) |item| {
                e.instances.appendAssumeCapacity(try r.instance(item));
                try r.check(&e, item);
            }
        }
        return e;
    }

    /// Checks `e` after `item` was added to it (masks come first, then the instances in
    /// order), so a mistake is reported where it is.
    fn check(r: *const Reader, e: *const Edit, item: zon.Node) Error!void {
        var why: Diagnostic = .{ .reason = "invalid edit" };
        e.check(&why) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return r.fail(item.offset, why.reason, error.InvalidEdit),
        };
    }

    fn instance(r: *const Reader, node: zon.Node) Error!Edit.Instance {
        const o = try r.object(node, &.{ "module", "name", "params", "opacity", "mask" });
        const module_node = try r.need(o, node, "module");
        const id = modules.byName(try r.literal(module_node)) orelse return r.fail(module_node.offset, "unknown module", error.Schema);
        var params = modules.defaults(id);
        if (o.get("params")) |p| try r.parameters(id, &params, p);
        const opacity = if (o.get("opacity")) |n| try r.float(n) else 1;
        const name = try r.gpa.dupe(u8, if (o.get("name")) |n| try r.string(n) else "");
        errdefer r.gpa.free(name);
        const mask = if (o.get("mask")) |m| try r.components(m) else &.{};
        return .{ .name = name, .params = params, .mask = mask, .opacity = opacity };
    }

    fn parameters(r: *const Reader, id: modules.Id, params: *modules.Params, node: zon.Node) Error!void {
        const o = try r.anyObject(node);
        for (o.fields) |f| {
            const field = for (modules.info(id).fields) |fd| {
                if (std.mem.eql(u8, fd.name, f.name)) break fd;
            } else return r.fail(f.offset, "unknown parameter", error.Schema);
            const text: []const u8 = switch (field.kind) {
                .float => switch (f.node.value) {
                    .number => |t| t,
                    else => return r.fail(f.node.offset, "expected a number", error.Schema),
                },
                .boolean => if (try r.boolean(f.node)) "true" else "false",
                .choice => try r.literal(f.node),
            };
            var why: Diagnostic = .{ .reason = "invalid value" };
            switch (params.*) {
                inline else => |*p| pipe.param.set(@TypeOf(p.*), p, f.name, text, &why) catch
                    return r.fail(f.node.offset, why.reason, error.InvalidEdit),
            }
        }
    }

    /// A list of mask components, owned by the caller (`Edit.freeComponents`).
    fn components(r: *const Reader, node: zon.Node) Error![]const Component {
        const items = try r.list(node, pipe.mask.max_components, "too many mask components");
        if (items.len == 0) return &.{};
        const out = try r.gpa.alloc(Component, items.len);
        var done: usize = 0;
        errdefer {
            for (out[0..done]) |c| if (c.source == .named) r.gpa.free(c.source.named);
            r.gpa.free(out);
        }
        for (items) |item| {
            out[done] = try r.component(item);
            done += 1;
        }
        return out;
    }

    fn component(r: *const Reader, node: zon.Node) Error!Component {
        const o = try r.object(node, &.{ "op", "range", "gradient", "ellipse", "named" });
        const op = try r.enumeration(pipe.mask.Op, try r.need(o, node, "op"), "op is .add, .intersect or .subtract");
        var count: usize = 0;
        for ([_][]const u8{ "range", "gradient", "ellipse", "named" }) |k| count += @intFromBool(o.get(k) != null);
        if (count != 1) return r.fail(node.offset, "a component needs one of .range, .gradient, .ellipse, .named", error.Schema);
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
        } else .{ .named = try r.gpa.dupe(u8, try r.string(o.get("named").?)) };
        return .{ .op = op, .source = source };
    }

    fn entry(r: *const Reader, node: zon.Node) Error!Entry {
        const o = try r.object(node, &.{ "at", "set", "mask", "named_mask", "replace" });
        const at_node = try r.need(o, node, "at");
        const at = parseTime(try r.string(at_node)) orelse return r.fail(at_node.offset, "time not YYYY-MM-DDTHH:MM:SSZ from 1970", error.Schema);
        if (o.fields.len != 2) return r.fail(node.offset, "an entry needs .at and one of .set, .mask, .named_mask, .replace", error.Schema);
        if (o.get("set")) |n| return .{ .at = at, .op = .{ .set = try r.gpa.dupe(u8, try r.string(n)) } };
        if (o.get("mask")) |n| {
            const mo = try r.object(n, &.{ "instance", "opacity", "components" });
            const opacity = if (mo.get("opacity")) |x| try r.float(x) else 1;
            const instance_name = try r.gpa.dupe(u8, try r.string(try r.need(mo, n, "instance")));
            errdefer r.gpa.free(instance_name);
            return .{ .at = at, .op = .{ .mask = .{ .instance = instance_name, .opacity = opacity, .components = try r.components(try r.need(mo, n, "components")) } } };
        }
        if (o.get("named_mask")) |n| {
            const mo = try r.object(n, &.{ "name", "components" });
            const name = try r.gpa.dupe(u8, try r.string(try r.need(mo, n, "name")));
            errdefer r.gpa.free(name);
            return .{ .at = at, .op = .{ .named_mask = .{ .name = name, .components = try r.components(try r.need(mo, n, "components")) } } };
        }
        const n = o.get("replace").?;
        return .{ .at = at, .op = .{ .replace = try r.edit(n) } };
    }
};
