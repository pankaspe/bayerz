//! A sidecar: how a picture is edited, kept next to it (`IMG.ORF.bz`) in ZON. It holds one or
//! more named variants of the edit ("natural", "punchy"), each with its own history, and which
//! one is current. Writing is canonical (one order, one spelling of every number), so a diff of
//! two sidecars shows what changed and nothing else. Reading treats the bytes as untrusted:
//! bounded, every field known, every value checked, every history replayed.

const std = @import("std");
const core = @import("bz_core");
const pipe = @import("bz_pipe");
const zon = @import("zon.zig");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const Diagnostic = core.Diagnostic;
const Sidecar = @This();
pub const Variant = @import("Variant.zig");

/// In the user's order; never empty.
variants: std.ArrayList(Named) = .empty,
/// Index of the current variant in `variants`.
current: usize = 0,
/// The Bayerz that last wrote it, as read ("Bayerz 0.11.37"); null before schema 15. Writing
/// always names this one.
written_by: ?[]u8 = null,
/// The photographer's verdict on the photo, whatever its variants.
rating: Rating = .none,
/// The photo's tags, whatever its variants (`core.tags`: a tag a line; owned).
tags: []u8 = &.{},

/// One to five stars, or rejected: never both.
pub const Rating = enum(u8) {
    none = 0,
    one = 1,
    two = 2,
    three = 3,
    four = 4,
    five = 5,
    rejected = 6,

    /// 0 when none or rejected.
    pub fn stars(r: Rating) u8 {
        return if (r == .rejected) 0 else @backingInt(r);
    }

    /// `n` stars (0: none); null past 5.
    pub fn ofStars(n: u32) ?Rating {
        return if (n <= 5) @fromBackingInt(@intCast(n)) else null;
    }
};

pub const Named = struct {
    name: []const u8,
    variant: Variant,
};

/// The version of the format this code writes; it reads this one and older.
/// 1: one edit and its history. 2: named variants. 3: undo (`.undone`), `.remove` entries.
/// 4: instances switched off (`.enabled = false`), presets applied (`.preset` entries).
/// 5: instances back to their defaults (`.reset` entries). 6: snapshots (`.snapshots`).
/// 7: another photo's edit pasted (`.paste` entries). 8: AgX's range, curve and look (an
/// older edit's AgX takes the new fields' defaults). 9: the unnamed exposure is the picture's
/// own, in stops (the camera's when missing; an older one's change from the camera's is read
/// as the whole), it and the unnamed white balance always on, capture sharpening on unless
/// switched off. 10: capture sharpening's radius read from the photo (`auto_radius`); in an
/// older edit it keeps the radius it had. 11: a named instance's label (`.label`), a variant's
/// groups of layers (`.groups`). 12: masks' paths (`.path`). 13: named masks renamed, deleted
/// (each user keeping a copy) and detached (`.rename_mask`, `.delete_mask`, `.detach_mask`).
/// 14: retouching's spots. 15: the Bayerz that wrote it (`.written_by`). 16: the photo's
/// rating (`.rating`: 1 to 5, or `.rejected`). 17: the photo's tags (`.tags`).
pub const schema = Variant.tags_schema;
/// What `.written_by` says of this build.
pub const writer = "Bayerz " ++ core.version;
/// Longest `.written_by` read.
pub const max_written_by = 64;
/// The largest sidecar read or written.
pub const max_bytes = 16 << 20;
pub const max_variants = 32;
/// The variant of a picture with no sidecar, and of a sidecar of schema 1.
pub const default_name = "default";

pub const Error = Variant.Error;

pub const ChangeError = error{
    OutOfMemory,
    /// Not 1 to 32 of a-z 0-9 _ -, from a letter.
    InvalidName,
    /// A variant of that name exists.
    Exists,
    /// No variant of that name.
    NotFound,
    TooMany,
    /// The only variant cannot be deleted.
    LastVariant,
};

/// What a picture without a sidecar has: one empty variant, `default`.
pub fn init(gpa: Allocator) Allocator.Error!Sidecar {
    var s: Sidecar = .{};
    errdefer s.deinit(gpa);
    try s.variants.ensureTotalCapacity(gpa, 1);
    s.variants.appendAssumeCapacity(.{ .name = try gpa.dupe(u8, default_name), .variant = .{} });
    return s;
}

pub fn deinit(s: *Sidecar, gpa: Allocator) void {
    for (s.variants.items) |*n| {
        gpa.free(n.name);
        n.variant.deinit(gpa);
    }
    s.variants.deinit(gpa);
    if (s.written_by) |w| gpa.free(w);
    gpa.free(s.tags);
    s.* = undefined;
}

/// The current variant.
pub fn active(s: *const Sidecar) *Variant {
    return &s.variants.items[s.current].variant;
}

pub fn currentName(s: *const Sidecar) []const u8 {
    return s.variants.items[s.current].name;
}

/// The index of the variant called `name`.
pub fn find(s: *const Sidecar, name: []const u8) ?usize {
    for (s.variants.items, 0..) |n, i| {
        if (std.mem.eql(u8, n.name, name)) return i;
    }
    return null;
}

/// Adds variant `name`, a copy of variant `from` (its edit and its history: a snapshot of it),
/// after the others, and makes it current. Nothing changes on error.
pub fn create(s: *Sidecar, gpa: Allocator, name: []const u8, from: []const u8) ChangeError!void {
    if (!pipe.validName(name)) return error.InvalidName;
    if (s.find(name) != null) return error.Exists;
    const source = s.find(from) orelse return error.NotFound;
    if (s.variants.items.len == max_variants) return error.TooMany;
    var copy = try s.variants.items[source].variant.clone(gpa);
    errdefer copy.deinit(gpa);
    const owned = try gpa.dupe(u8, name);
    errdefer gpa.free(owned);
    try s.variants.append(gpa, .{ .name = owned, .variant = copy });
    s.current = s.variants.items.len - 1;
}

/// Adds `variant` (taken: the sidecar owns it from here, also on error) as variant `name`,
/// after the others, and makes it current.
pub fn adopt(s: *Sidecar, gpa: Allocator, name: []const u8, variant: Variant) ChangeError!void {
    var v = variant;
    errdefer v.deinit(gpa);
    if (!pipe.validName(name)) return error.InvalidName;
    if (s.find(name) != null) return error.Exists;
    if (s.variants.items.len == max_variants) return error.TooMany;
    const owned = try gpa.dupe(u8, name);
    errdefer gpa.free(owned);
    try s.variants.append(gpa, .{ .name = owned, .variant = v });
    s.current = s.variants.items.len - 1;
}

/// Gives variant `name` the name `to`.
pub fn rename(s: *Sidecar, gpa: Allocator, name: []const u8, to: []const u8) ChangeError!void {
    const i = s.find(name) orelse return error.NotFound;
    if (!pipe.validName(to)) return error.InvalidName;
    if (std.mem.eql(u8, name, to)) return;
    if (s.find(to) != null) return error.Exists;
    const owned = try gpa.dupe(u8, to);
    gpa.free(s.variants.items[i].name);
    s.variants.items[i].name = owned;
}

/// A name no variant has: `stem`, else `stem-2`, `stem-3`… written in `buf`; null when the
/// stem is not a name or all are taken.
pub fn freeName(s: *const Sidecar, buf: []u8, stem: []const u8) ?[]const u8 {
    if (!pipe.validName(stem)) return null;
    if (s.find(stem) == null) return stem;
    var n: usize = 2;
    while (n <= max_variants + 1) : (n += 1) {
        const name = std.fmt.bufPrint(buf, "{s}-{d}", .{ stem, n }) catch return null;
        if (!pipe.validName(name)) return null;
        if (s.find(name) == null) return name;
    }
    return null;
}

/// Makes variant `name` the current one.
pub fn select(s: *Sidecar, name: []const u8) ChangeError!void {
    s.current = s.find(name) orelse return error.NotFound;
}

/// Deletes variant `name`. When it was the current one, the first left becomes current.
pub fn delete(s: *Sidecar, gpa: Allocator, name: []const u8) ChangeError!void {
    const i = s.find(name) orelse return error.NotFound;
    if (s.variants.items.len == 1) return error.LastVariant;
    var gone = s.variants.orderedRemove(i);
    gpa.free(gone.name);
    gone.variant.deinit(gpa);
    if (s.current == i) s.current = 0 else if (s.current > i) s.current -= 1;
}

/// Writes the sidecar in its canonical form: the same sidecar always gives the same bytes.
pub fn write(s: *const Sidecar, w: *Writer) Writer.Error!void {
    try w.print(".{{\n    .schema = {d},\n    .written_by = \"{s}\",\n", .{ schema, writer });
    switch (s.rating) {
        .none => {},
        .rejected => try w.writeAll(rating_line ++ ".rejected,\n"),
        else => try w.print(rating_line ++ "{d},\n", .{s.rating.stars()}),
    }
    if (s.tags.len > 0) {
        try w.writeAll(tags_line ++ ".{");
        var it = core.tags.iterate(s.tags);
        var first = true;
        while (it.next()) |x| {
            try w.print("{s} \"{s}\"", .{ if (first) "" else ",", x });
            first = false;
        }
        try w.writeAll(" },\n");
    }
    try w.print("    .current = \"{s}\",\n    .variants = .{{\n", .{s.currentName()});
    for (s.variants.items) |n| {
        try w.print("        .{{\n            .name = \"{s}\",\n", .{n.name});
        try n.variant.writeFields(w, 3);
        try w.writeAll("        },\n");
    }
    try w.writeAll("    },\n}\n");
}

/// Reads a sidecar of any schema up to `schema`; one of schema 1 becomes the variant `default`.
/// The result owns its memory.
pub fn parse(gpa: Allocator, bytes: []const u8, diag: ?*Diagnostic) Error!Sidecar {
    if (bytes.len > max_bytes) {
        Diagnostic.set(diag, .{ .reason = "sidecar too large", .value = bytes.len, .expected = max_bytes });
        return error.TooLarge;
    }
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const root = try zon.parse(arena.allocator(), bytes, diag);
    var r: Variant.Reader = .{ .gpa = gpa, .diag = diag };
    const version_node = try r.need(try r.anyObject(root), root, "schema");
    const version = try r.integer(version_node);
    r.version = version;
    if (version == 0) return r.fail(version_node.offset, "schema version 0", error.Schema);
    if (version > schema) {
        Diagnostic.set(diag, .{ .reason = "written by a newer Bayerz", .offset = version_node.offset, .value = version, .expected = schema });
        return error.NewerSchema;
    }

    var s: Sidecar = .{};
    errdefer s.deinit(gpa);
    if (version == 1) {
        const top = try r.object(root, &.{ "schema", "edit", "base", "history" });
        try s.variants.ensureTotalCapacity(gpa, 1);
        const name = try gpa.dupe(u8, default_name);
        errdefer gpa.free(name);
        s.variants.appendAssumeCapacity(.{ .name = name, .variant = try Variant.read(&r, top, root) });
        return s;
    }

    const top = if (version >= Variant.tags_schema)
        try r.object(root, &.{ "schema", "written_by", "rating", "tags", "current", "variants" })
    else if (version >= Variant.rating_schema)
        try r.object(root, &.{ "schema", "written_by", "rating", "current", "variants" })
    else if (version >= Variant.written_by_schema)
        try r.object(root, &.{ "schema", "written_by", "current", "variants" })
    else
        try r.object(root, &.{ "schema", "current", "variants" });
    if (top.get("written_by")) |node| {
        const by = try r.string(node);
        // Plain ASCII, as every sidecar string.
        if (by.len == 0 or by.len > max_written_by) return r.fail(node.offset, "written_by not of 1 to 64 characters", error.InvalidEdit);
        s.written_by = try gpa.dupe(u8, by);
    }
    if (top.get("rating")) |node| s.rating = try readRating(&r, node);
    if (top.get("tags")) |node| s.tags = try readTags(&r, node);
    const items = try r.list(try r.need(top, root, "variants"), max_variants, "too many variants");
    if (items.len == 0) return r.fail(root.offset, "no variants", error.Schema);
    try s.variants.ensureTotalCapacity(gpa, items.len);
    for (items) |item| {
        const o = try r.object(item, &.{ "name", "edit", "base", "history", "undone", "snapshots", "groups" });
        const name_node = try r.need(o, item, "name");
        const name_text = try r.string(name_node);
        if (!pipe.validName(name_text)) return r.fail(name_node.offset, "variant name not of 1 to 32 a-z 0-9 _ -, from a letter", error.InvalidEdit);
        if (s.find(name_text) != null) return r.fail(name_node.offset, "two variants of one name", error.InvalidEdit);
        const name = try gpa.dupe(u8, name_text);
        errdefer gpa.free(name);
        s.variants.appendAssumeCapacity(.{ .name = name, .variant = try Variant.read(&r, o, item) });
    }
    const current_node = try r.need(top, root, "current");
    s.current = s.find(try r.string(current_node)) orelse return r.fail(current_node.offset, "no variant of that name", error.InvalidEdit);
    return s;
}

/// How the rating starts its line in the canonical form.
const rating_line = "    .rating = ";
/// How the tags start theirs, right after it.
const tags_line = "    .tags = ";

fn readRating(r: *const Variant.Reader, node: zon.Node) Error!Rating {
    const why = "rating not 1 to 5 nor .rejected";
    return switch (node.value) {
        .literal => |l| if (std.mem.eql(u8, l, "rejected")) .rejected else r.fail(node.offset, why, error.InvalidEdit),
        .number => blk: {
            const n = try r.integer(node);
            if (n == 0) break :blk r.fail(node.offset, why, error.InvalidEdit);
            break :blk Rating.ofStars(n) orelse r.fail(node.offset, why, error.InvalidEdit);
        },
        else => r.fail(node.offset, why, error.InvalidEdit),
    };
}

/// The tags in order, none twice, each one that may be: else the sidecar is refused.
fn readTags(r: *const Variant.Reader, node: zon.Node) Error![]u8 {
    const items = try r.list(node, core.tags.max_set, "too many tags");
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(r.gpa);
    for (items) |item| {
        const x = try r.string(item);
        if (!core.tags.valid(x)) return r.fail(item.offset, "tag not of 1 to 32 printable characters without commas", error.InvalidEdit);
        if (core.tags.has(out.items, x)) return r.fail(item.offset, "a tag twice", error.InvalidEdit);
        if (out.items.len + 1 + x.len > core.tags.max_set) return r.fail(item.offset, "too many tags", error.InvalidEdit);
        if (out.items.len > 0) try out.append(r.gpa, '\n');
        try out.appendSlice(r.gpa, x);
    }
    return core.tags.change(r.gpa, "", out.items, "") catch |err| switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        error.TooManyTags => r.fail(node.offset, "too many tags", error.InvalidEdit),
    };
}

/// What a sidecar says of its photo, whatever the edit.
pub const Said = struct {
    rating: Rating = .none,
    /// Owned by the caller.
    tags: []u8 = &.{},
};

/// The rating a sidecar of these bytes holds (`saidOf`).
pub fn ratingOf(gpa: Allocator, bytes: []const u8) Allocator.Error!Rating {
    const said = try saidOf(gpa, bytes);
    gpa.free(said.tags);
    return said.rating;
}

/// The rating and the tags a sidecar of these bytes holds, read without its variants: nothing
/// when it cannot be read (an unreadable sidecar's photo shows none).
pub fn saidOf(gpa: Allocator, bytes: []const u8) Allocator.Error!Said {
    if (bytes.len > max_bytes) return .{};
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const root = zon.parse(arena.allocator(), bytes, null) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return .{},
    };
    const fields = switch (root.value) {
        .fields => |f| f,
        else => return .{},
    };
    const r: Variant.Reader = .{ .gpa = gpa, .diag = null };
    var version: u32 = 0;
    var said: Said = .{};
    var tags_node: ?zon.Node = null;
    for (fields) |f| {
        if (std.mem.eql(u8, f.name, "schema")) version = r.integer(f.node) catch return .{};
        if (std.mem.eql(u8, f.name, "rating")) said.rating = readRating(&r, f.node) catch return .{};
        if (std.mem.eql(u8, f.name, "tags")) tags_node = f.node;
    }
    if (version < Variant.rating_schema or version > schema) return .{};
    if (tags_node) |node| {
        if (version < Variant.tags_schema) return .{};
        said.tags = readTags(&r, node) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return .{},
        };
    }
    return said;
}

/// The bytes of a sidecar without its rating's and its tags' lines, as two pieces: what the
/// edit is, whatever they are (a canonical sidecar's; another's stay in).
pub fn withoutSaid(bytes: []const u8) [2][]const u8 {
    const rated = std.mem.indexOf(u8, bytes, "\n" ++ rating_line);
    const at = rated orelse std.mem.indexOf(u8, bytes, "\n" ++ tags_line) orelse return .{ bytes, "" };
    var end = std.mem.indexOfScalarPos(u8, bytes, at + 1, '\n') orelse return .{ bytes, "" };
    // Both: one after the other.
    if (rated != null and std.mem.startsWith(u8, bytes[end + 1 ..], tags_line)) {
        end = std.mem.indexOfScalarPos(u8, bytes, end + 1, '\n') orelse return .{ bytes, "" };
    }
    return .{ bytes[0 .. at + 1], bytes[end + 1 ..] };
}

/// What the edit of a sidecar of these bytes is, without its rating and tags (`withoutSaid`);
/// null when it is the edit of a photo without one: a sidecar kept only for them, by this
/// Bayerz or an earlier one.
pub fn editPart(bytes: []const u8) ?[2][]const u8 {
    const parts = withoutSaid(bytes);
    var one = [1]Named{.{ .name = default_name, .variant = .{} }};
    var empty: Sidecar = .{ .variants = .initBuffer(&one) };
    empty.variants.items.len = one.len;
    var buf: [512]u8 = undefined;
    var w: Writer = .fixed(&buf);
    empty.write(&w) catch return parts;
    const b = w.buffered();
    var ours: ContentLines = .{ .parts = .{ b, "" } };
    var its: ContentLines = .{ .parts = parts };
    while (true) {
        const x = ours.next();
        const y = its.next();
        if (x == null and y == null) return null;
        if (x == null or y == null or !std.mem.eql(u8, x.?, y.?)) return parts;
    }
}

/// The lines of a sidecar but for those that say who wrote it.
const ContentLines = struct {
    parts: [2][]const u8,

    fn next(l: *ContentLines) ?[]const u8 {
        while (true) {
            if (l.parts[0].len == 0) {
                if (l.parts[1].len == 0) return null;
                l.parts = .{ l.parts[1], "" };
            }
            const p = l.parts[0];
            const end = std.mem.indexOfScalar(u8, p, '\n') orelse p.len;
            l.parts[0] = p[@min(end + 1, p.len)..];
            const line = p[0..end];
            const said = std.mem.trimStart(u8, line, " ");
            // Only the top level's: indented by four.
            if (line.len - said.len == 4 and (std.mem.startsWith(u8, said, ".schema = ") or std.mem.startsWith(u8, said, ".written_by = "))) continue;
            return line;
        }
    }
};

/// Whether `s` holds nothing but what a photo without a sidecar has: one empty variant
/// `default` with no history, no rating and no tags.
pub fn bare(s: *const Sidecar, gpa: Allocator) Allocator.Error!bool {
    if (s.rating != .none or s.tags.len > 0) return false;
    var empty = try init(gpa);
    defer empty.deinit(gpa);
    const a = s.serialize(gpa) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.TooLarge => return false,
    };
    defer gpa.free(a);
    const b = empty.serialize(gpa) catch return error.OutOfMemory;
    defer gpa.free(b);
    return std.mem.eql(u8, a, b);
}

/// The canonical bytes of `s`, owned by the caller; `error.TooLarge` when over `max_bytes` (it
/// could not be read back).
pub fn serialize(s: *const Sidecar, gpa: Allocator) error{ OutOfMemory, TooLarge }![]u8 {
    var w: Writer.Allocating = .init(gpa);
    defer w.deinit();
    s.write(&w.writer) catch return error.OutOfMemory;
    if (w.written().len > max_bytes) return error.TooLarge;
    return w.toOwnedSlice();
}
