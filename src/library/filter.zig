//! Narrowing the Library's photos by what the index knows of them: the rating, rejected or not,
//! edited or not, the camera's mode, camera, lens, day, ISO and focal length ranges, tags, and
//! words typed. Each group of choices counts its photos among those the other groups let through, so a
//! count says what a click would show.
//!
//! A filter is also a line of text (`write`, `read`): what is saved under a name, and what can
//! be typed. Its terms, separated by spaces (a value with spaces in double quotes):
//!   `stars=3` (exactly 3 stars), `stars>=3` (at least 3; `stars=0` none), `rejected` / `-rejected`, `edited` /
//!   `-edited`, `type=raw,jpg,other` (what the file is), `mode=high_res,live_nd` (`modeName`), `camera="OM-1"` and `lens="…"` (exactly,
//!   any case; `camera:om` holds the letters), `day=2025-04-23`, `iso=200,400` (any of these
//!   speeds), `iso=200..6400` (an end may be left out), `iso>=3200`, `focal<=50`
//!   (millimetres), `f<=4` (aperture), `name:_C09`, `tag="Monte Rosa"` (exactly, any case;
//!   `tag:rosa` holds the letters), `tagged` / `-tagged` (with tags or without);
//!   any other word is looked for in the name, camera, lens and tags.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const tags = @import("bz_core").tags;
const modes = @import("bz_raw").modes;
const Index = @import("Index.zig");
const timeline = @import("timeline.zig");
const scan = @import("scan.zig");

/// The groups of choices, in the bar's order.
pub const Group = enum { kind, stars, rejected, edited, mode, camera, lens, day, iso, focal, tag, text };

/// The camera's modes as the bar offers them.
pub const Mode = enum {
    single,
    high_res,
    live_nd,
    hdr,
    focus_stack,
    bracket,
    burst,
    /// Live composite, live time, multiple exposure, files of several frames.
    other,
};

/// What a photo's modes are taken for: what the camera merged first, else the series.
pub fn modeOf(m: modes.Mode) Mode {
    if (m.stack) |s| return switch (s.kind) {
        .high_res, .high_res_tripod, .high_res_handheld => .high_res,
        .live_nd, .live_gnd => .live_nd,
        .hdr => .hdr,
        .focus_stack => .focus_stack,
        .live_composite, .live_time, .multiple_exposure, .pixel_shift, .two_frames => .other,
    };
    if (m.series) |s| return switch (s.kind) {
        .bracket => .bracket,
        .burst, .pro_capture => .burst,
    };
    return .single;
}

/// A mode's name in a filter's text.
pub fn modeName(m: Mode) []const u8 {
    return @tagName(m);
}

/// What a file is, by its name.
pub const Kind = enum {
    raw,
    jpg,
    /// Any other picture.
    other,

    pub fn of(name: []const u8) Kind {
        const ext = std.fs.path.extension(name);
        if (std.ascii.eqlIgnoreCase(ext, ".jpg") or std.ascii.eqlIgnoreCase(ext, ".jpeg")) return .jpg;
        return if (scan.isPicture(name)) .other else .raw;
    }
};

pub const Flag = enum { any, yes, no };

/// From `min` to `max`, both kept; 0 leaves that end open.
pub const Range = struct {
    min: u32 = 0,
    max: u32 = 0,

    pub fn open(r: Range) bool {
        return r.min == 0 and r.max == 0;
    }

    pub fn holds(r: Range, v: u32) bool {
        if (r.open()) return true;
        if (v == 0) return false;
        return (r.min == 0 or v >= r.min) and (r.max == 0 or v <= r.max);
    }
};

/// Choices in a group of texts (cameras, lenses) or days, at most.
pub const max_picks = 32;
/// Bytes of a text picked, at most.
pub const max_pick = Index.max_string;
/// Bytes typed, at most.
pub const max_text = 1024;

/// What a photo is, for filtering.
pub const Facts = struct {
    /// The file's name.
    name: []const u8 = "",
    /// A RAW with its JPEG: of both kinds.
    jpeg: bool = false,
    camera: []const u8 = "",
    /// The camera's model alone: what it is shown by.
    model: []const u8 = "",
    lens: []const u8 = "",
    /// As `Index.Photo.rating`.
    rating: u8 = 0,
    edited: bool = false,
    mode: Mode = .single,
    /// `timeline.dayOf` its time; null: no date.
    day: ?i64 = null,
    iso: u32 = 0,
    /// Tenths of a millimetre.
    focal: u32 = 0,
    /// Tenths of an f-number.
    aperture: u16 = 0,
    /// Its tags (`core.tags`).
    tags: []const u8 = "",

    pub fn kinds(f: Facts) std.EnumSet(Kind) {
        var k: std.EnumSet(Kind) = .initOne(.of(f.name));
        if (f.jpeg) k.insert(.jpg);
        return k;
    }

    pub fn stars(f: Facts) u8 {
        return if (f.rating <= 5) f.rating else 0;
    }

    pub fn rejected(f: Facts) bool {
        return f.rating == Index.rating_rejected;
    }

    /// From the index's record (`name` its file's).
    pub fn of(x: *const Index, p: Index.Photo, name: []const u8) Facts {
        return .{
            .name = name,
            .camera = x.string(p.camera),
            .model = x.string(p.model),
            .lens = x.string(p.lens),
            .rating = p.rating,
            .edited = p.edited,
            .mode = modeOf(p.mode),
            .day = if (p.taken != Index.no_time) timeline.dayOf(p.taken) else null,
            .iso = p.iso,
            .focal = p.focal,
            .aperture = p.aperture,
            .tags = x.string(p.tags),
        };
    }
};

/// Texts picked: their bytes owned.
pub const Picks = struct {
    items: std.ArrayList([]u8) = .empty,

    pub fn deinit(p: *Picks, gpa: Allocator) void {
        for (p.items.items) |s| gpa.free(s);
        p.items.deinit(gpa);
        p.* = undefined;
    }

    pub fn has(p: *const Picks, s: []const u8) bool {
        for (p.items.items) |x| if (tags.eql(x, s)) return true;
        return false;
    }

    /// `s` picked, or let go when it was.
    pub fn toggle(p: *Picks, gpa: Allocator, s: []const u8) Allocator.Error!void {
        for (p.items.items, 0..) |x, i| if (tags.eql(x, s)) {
            gpa.free(p.items.orderedRemove(i));
            return;
        };
        try p.add(gpa, s);
    }

    pub fn add(p: *Picks, gpa: Allocator, s: []const u8) Allocator.Error!void {
        if (s.len == 0 or s.len > max_pick or !std.unicode.utf8ValidateSlice(s) or p.items.items.len >= max_picks or p.has(s)) return;
        try p.items.ensureUnusedCapacity(gpa, 1);
        p.items.appendAssumeCapacity(try gpa.dupe(u8, s));
    }

    pub fn clear(p: *Picks, gpa: Allocator) void {
        for (p.items.items) |s| gpa.free(s);
        p.items.clearRetainingCapacity();
    }

    fn eql(a: *const Picks, b: *const Picks) bool {
        if (a.items.items.len != b.items.items.len) return false;
        for (a.items.items, b.items.items) |x, y| if (!std.mem.eql(u8, x, y)) return false;
        return true;
    }
};

pub const Filter = struct {
    /// Any of these; none: any kind.
    kinds: std.EnumSet(Kind) = .empty,
    /// This many stars (or more, `stars_more`); 0: any.
    stars: u8 = 0,
    stars_more: bool = false,
    /// Yes: only the rejected; no: all but them.
    rejected: Flag = .any,
    edited: Flag = .any,
    /// Any of these; none: any mode.
    modes: std.EnumSet(Mode) = .empty,
    cameras: Picks = .{},
    lenses: Picks = .{},
    /// Any of these days (`timeline.dayOf`).
    days: std.ArrayList(i64) = .empty,
    /// Any of these speeds (none: any), within `iso`.
    isos: std.ArrayList(u32) = .empty,
    iso: Range = .{},
    /// Tenths of a millimetre.
    focal: Range = .{},
    /// Photos with any of these tags.
    tags: Picks = .{},
    /// Yes: only photos with tags; no: only those without.
    tagged: Flag = .any,
    /// What was typed (owned).
    text: std.ArrayList(u8) = .empty,

    pub fn deinit(f: *Filter, gpa: Allocator) void {
        f.cameras.deinit(gpa);
        f.lenses.deinit(gpa);
        f.tags.deinit(gpa);
        f.days.deinit(gpa);
        f.isos.deinit(gpa);
        f.text.deinit(gpa);
        f.* = undefined;
    }

    /// Lets every photo through.
    pub fn empty(f: *const Filter) bool {
        return f.active() == 0;
    }

    /// How many groups narrow.
    pub fn active(f: *const Filter) usize {
        var n: usize = 0;
        for (std.enums.values(Group)) |g| n += @intFromBool(f.narrows(g));
        return n;
    }

    pub fn narrows(f: *const Filter, g: Group) bool {
        return switch (g) {
            .kind => f.kinds.count() > 0,
            .stars => f.stars > 0,
            .rejected => f.rejected != .any,
            .edited => f.edited != .any,
            .mode => f.modes.count() > 0,
            .camera => f.cameras.items.items.len > 0,
            .lens => f.lenses.items.items.len > 0,
            .day => f.days.items.len > 0,
            .iso => !f.iso.open() or f.isos.items.len > 0,
            .focal => !f.focal.open(),
            .tag => f.tags.items.items.len > 0 or f.tagged != .any,
            .text => std.mem.trim(u8, f.text.items, " ").len > 0,
        };
    }

    /// Every group let go.
    pub fn clear(f: *Filter, gpa: Allocator) void {
        f.kinds = .empty;
        f.stars = 0;
        f.stars_more = false;
        f.rejected = .any;
        f.edited = .any;
        f.modes = .empty;
        f.cameras.clear(gpa);
        f.lenses.clear(gpa);
        f.tags.clear(gpa);
        f.tagged = .any;
        f.days.clearRetainingCapacity();
        f.isos.clearRetainingCapacity();
        f.iso = .{};
        f.focal = .{};
        f.text.clearRetainingCapacity();
    }

    pub fn toggleDay(f: *Filter, gpa: Allocator, day: i64) Allocator.Error!void {
        if (std.mem.indexOfScalar(i64, f.days.items, day)) |i| {
            _ = f.days.orderedRemove(i);
            return;
        }
        if (f.days.items.len >= max_picks) return;
        try f.days.append(gpa, day);
    }

    pub fn hasDay(f: *const Filter, day: i64) bool {
        return std.mem.indexOfScalar(i64, f.days.items, day) != null;
    }

    /// The speed `iso` picked, or let go when it was; kept in order.
    pub fn toggleIso(f: *Filter, gpa: Allocator, iso: u32) Allocator.Error!void {
        if (std.mem.indexOfScalar(u32, f.isos.items, iso)) |i| {
            _ = f.isos.orderedRemove(i);
            return;
        }
        if (iso == 0 or f.isos.items.len >= max_picks) return;
        var at: usize = 0;
        while (at < f.isos.items.len and f.isos.items[at] < iso) at += 1;
        try f.isos.insert(gpa, at, iso);
    }

    pub fn hasIso(f: *const Filter, iso: u32) bool {
        return std.mem.indexOfScalar(u32, f.isos.items, iso) != null;
    }

    /// Whether a photo of speed `iso` passes the ISO group.
    pub fn holdsIso(f: *const Filter, iso: u32) bool {
        if (!f.iso.holds(iso)) return false;
        return f.isos.items.len == 0 or f.hasIso(iso);
    }

    /// What is typed replaced by `s` (cut to `max_text`).
    pub fn setText(f: *Filter, gpa: Allocator, s: []const u8) Allocator.Error!void {
        f.text.clearRetainingCapacity();
        try f.text.appendSlice(gpa, cutUtf8(s, max_text));
    }

    pub fn eql(a: *const Filter, b: *const Filter) bool {
        return a.kinds.eql(b.kinds) and a.stars == b.stars and (a.stars == 0 or a.stars_more == b.stars_more) and a.rejected == b.rejected and a.edited == b.edited and
            a.modes.eql(b.modes) and a.cameras.eql(&b.cameras) and a.lenses.eql(&b.lenses) and a.tags.eql(&b.tags) and a.tagged == b.tagged and
            std.mem.eql(i64, a.days.items, b.days.items) and std.mem.eql(u32, a.isos.items, b.isos.items) and std.meta.eql(a.iso, b.iso) and
            std.meta.eql(a.focal, b.focal) and std.mem.eql(u8, a.text.items, b.text.items);
    }

    /// A copy, owning its own texts.
    pub fn clone(f: *const Filter, gpa: Allocator) Allocator.Error!Filter {
        var c: Filter = .{ .kinds = f.kinds, .stars = f.stars, .stars_more = f.stars_more, .rejected = f.rejected, .edited = f.edited, .modes = f.modes, .iso = f.iso, .focal = f.focal, .tagged = f.tagged };
        errdefer c.deinit(gpa);
        for (f.cameras.items.items) |s| try c.cameras.add(gpa, s);
        for (f.lenses.items.items) |s| try c.lenses.add(gpa, s);
        for (f.tags.items.items) |s| try c.tags.add(gpa, s);
        try c.days.appendSlice(gpa, f.days.items);
        try c.isos.appendSlice(gpa, f.isos.items);
        try c.text.appendSlice(gpa, f.text.items);
        return c;
    }
};

fn cutUtf8(s: []const u8, max: usize) []const u8 {
    if (s.len <= max) return s;
    var n = max;
    while (n > 0 and s[n] & 0xC0 == 0x80) n -= 1;
    return s[0..n];
}

// --- Words typed.

pub const Field = enum { any, name, camera, lens, stars, iso, focal, f, mode, day, rejected, edited, tag, tagged };
pub const Op = enum { has, eq, ge, le, gt, lt, range };

pub const Term = struct {
    field: Field,
    op: Op,
    /// Not: `-word`.
    negated: bool = false,
    /// The text asked for (in the line read).
    text: []const u8 = "",
    /// A number (focal and aperture in tenths), or a range's ends (0: open).
    lo: u32 = 0,
    hi: u32 = 0,
    day: i64 = 0,
    mode: Mode = .single,
};

/// Terms read at most from a line.
pub const max_terms = 64;

/// The terms of `line` (texts point into it), each word that is no term a word to look for.
/// At most `max_terms`; the rest are left out.
pub fn terms(a: Allocator, line: []const u8) Allocator.Error![]Term {
    var out: std.ArrayList(Term) = .empty;
    var it: Words = .{ .s = line };
    while (it.next()) |word| {
        if (out.items.len >= max_terms) break;
        try out.append(a, termOf(word));
    }
    return out.toOwnedSlice(a);
}

const Words = struct {
    s: []const u8,
    at: usize = 0,

    /// The next word: spaces between, a part in double quotes kept whole (quotes left in).
    fn next(w: *Words) ?[]const u8 {
        while (w.at < w.s.len and isSpace(w.s[w.at])) w.at += 1;
        if (w.at >= w.s.len) return null;
        const start = w.at;
        var in_quotes = false;
        while (w.at < w.s.len) : (w.at += 1) {
            const c = w.s[w.at];
            if (c == '"') in_quotes = !in_quotes else if (!in_quotes and isSpace(c)) break;
        }
        return w.s[start..w.at];
    }
};

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r';
}

/// `s` without the double quotes around it.
fn unquote(s: []const u8) []const u8 {
    if (s.len >= 2 and s[0] == '"' and s[s.len - 1] == '"') return s[1 .. s.len - 1];
    if (s.len >= 1 and s[0] == '"') return s[1..];
    return s;
}

fn termOf(word: []const u8) Term {
    var w = word;
    var negated = false;
    if (w.len > 1 and w[0] == '-') {
        negated = true;
        w = w[1..];
    }
    const plain: Term = .{ .field = .any, .op = .has, .negated = negated, .text = unquote(w) };
    if (std.ascii.eqlIgnoreCase(w, "rejected")) return .{ .field = .rejected, .op = .eq, .negated = negated };
    if (std.ascii.eqlIgnoreCase(w, "edited")) return .{ .field = .edited, .op = .eq, .negated = negated };
    if (std.ascii.eqlIgnoreCase(w, "tagged")) return .{ .field = .tagged, .op = .eq, .negated = negated };
    // The field's name, then its operator.
    var n: usize = 0;
    while (n < w.len and (std.ascii.isAlphabetic(w[n]) or w[n] == '_')) n += 1;
    if (n == 0 or n == w.len) return plain;
    const field = fieldOf(w[0..n]) orelse return plain;
    const rest = w[n..];
    const op: Op, const value = if (std.mem.startsWith(u8, rest, ">=")) .{ .ge, rest[2..] } else if (std.mem.startsWith(u8, rest, "<=")) .{ .le, rest[2..] } else if (rest[0] == '>') .{ .gt, rest[1..] } else if (rest[0] == '<') .{ .lt, rest[1..] } else if (rest[0] == '=') .{ .eq, rest[1..] } else if (rest[0] == ':') .{ .has, rest[1..] } else return plain;
    const v = unquote(value);
    var t: Term = .{ .field = field, .op = op, .negated = negated, .text = v };
    switch (field) {
        .any, .rejected, .edited, .tagged => return plain,
        .name, .camera, .lens, .tag => {
            if (op != .has and op != .eq) return plain;
        },
        .mode => {
            if (op != .has and op != .eq) return plain;
            t.op = .eq;
            t.mode = std.meta.stringToEnum(Mode, v) orelse return plain;
        },
        .day => {
            if (op != .eq and op != .has) return plain;
            t.op = .eq;
            t.day = dayOfText(v) orelse return plain;
        },
        .stars, .iso, .focal, .f => {
            // ISO speeds listed: any of them.
            if (field == .iso and (op == .eq or op == .has) and std.mem.indexOfScalar(u8, v, ',') != null) {
                var vs = std.mem.splitScalar(u8, v, ',');
                while (vs.next()) |x| _ = std.fmt.parseInt(u32, x, 10) catch return plain;
                t.op = .eq;
                return t;
            }
            const scale: u32 = if (field == .focal or field == .f) 10 else 1;
            if (op == .eq or op == .has) if (std.mem.indexOf(u8, v, "..")) |dots| {
                t.op = .range;
                t.lo = if (dots == 0) 0 else (number(v[0..dots], scale) orelse return plain);
                t.hi = if (dots + 2 == v.len) 0 else (number(v[dots + 2 ..], scale) orelse return plain);
                return t;
            };
            t.lo = number(v, scale) orelse return plain;
            if (op == .has) t.op = .eq;
            if (field == .stars and t.lo > 5) return plain;
        },
    }
    return t;
}

fn fieldOf(s: []const u8) ?Field {
    const names = [_]struct { []const u8, Field }{
        .{ "name", .name }, .{ "camera", .camera }, .{ "lens", .lens }, .{ "stars", .stars },
        .{ "iso", .iso },   .{ "focal", .focal },   .{ "mm", .focal },  .{ "f", .f },
        .{ "mode", .mode }, .{ "day", .day },       .{ "tag", .tag },
    };
    for (names) |x| if (std.ascii.eqlIgnoreCase(s, x[0])) return x[1];
    return null;
}

/// A whole or decimal number (a comma as a point) times `scale`; null when it is none or too
/// large.
fn number(s: []const u8, scale: u32) ?u32 {
    if (s.len == 0 or s.len > 12) return null;
    var buf: [12]u8 = undefined;
    for (s, 0..) |c, i| buf[i] = if (c == ',') '.' else c;
    const v = std.fmt.parseFloat(f64, buf[0..s.len]) catch return null;
    if (!std.math.isFinite(v) or v < 0 or v * @as(f64, @floatFromInt(scale)) > 1e9) return null;
    return @intFromFloat(@round(v * @as(f64, @floatFromInt(scale))));
}

/// `YYYY-MM-DD` as a day number.
pub fn dayOfText(s: []const u8) ?i64 {
    if (s.len != 10 or s[4] != '-' or s[7] != '-') return null;
    const y = std.fmt.parseInt(i32, s[0..4], 10) catch return null;
    const m = std.fmt.parseInt(u8, s[5..7], 10) catch return null;
    const d = std.fmt.parseInt(u8, s[8..10], 10) catch return null;
    if (m < 1 or m > 12 or d < 1 or d > 31) return null;
    const day = timeline.dayFromCivil(y, m, d);
    // Not a day that is (the 31st of April).
    const c = timeline.civil(day);
    if (c.year != y or c.month != m or c.day != d) return null;
    return day;
}

/// Whether `facts` answers `t`.
pub fn matches(t: Term, facts: Facts) bool {
    const yes = switch (t.field) {
        .any => contains(facts.name, t.text) or contains(facts.camera, t.text) or contains(facts.lens, t.text) or tags.contains(facts.tags, typedText(t)),
        .name => text(facts.name, t),
        .camera => text(facts.camera, t),
        .lens => text(facts.lens, t),
        .rejected => facts.rejected(),
        .edited => facts.edited,
        .tagged => facts.tags.len > 0,
        .tag => if (t.op == .eq) tags.has(facts.tags, typedText(t)) else tags.contains(facts.tags, typedText(t)),
        .mode => facts.mode == t.mode,
        .day => facts.day != null and facts.day.? == t.day,
        .stars => compare(facts.stars(), t, true),
        .iso => if (std.mem.indexOfScalar(u8, t.text, ',') != null and t.op == .eq) listed(facts.iso, t.text) else compare(facts.iso, t, false),
        .focal => compare(facts.focal, t, false),
        .f => compare(facts.aperture, t, false),
    };
    return yes != t.negated;
}

/// Whether `v` is one of the comma-separated whole numbers of `list`.
fn listed(v: u32, list: []const u8) bool {
    if (v == 0) return false;
    var vs = std.mem.splitScalar(u8, list, ',');
    while (vs.next()) |x| if ((std.fmt.parseInt(u32, x, 10) catch continue) == v) return true;
    return false;
}

/// The term's text, as text it is: nothing a tag holds when it is not UTF-8.
fn typedText(t: Term) []const u8 {
    return if (std.unicode.utf8ValidateSlice(t.text)) t.text else "\xef\xbf\xbf";
}

fn text(have: []const u8, t: Term) bool {
    return if (t.op == .eq) std.ascii.eqlIgnoreCase(have, t.text) else contains(have, t.text);
}

/// `v` against the term's number; an unknown value (0) answers nothing but for the stars.
fn compare(v: u32, t: Term, zero_known: bool) bool {
    if (v == 0 and !zero_known) return false;
    return switch (t.op) {
        .eq, .has => v == t.lo,
        .ge => v >= t.lo,
        .le => v <= t.lo,
        .gt => v > t.lo,
        .lt => v < t.lo,
        .range => (t.lo == 0 or v >= t.lo) and (t.hi == 0 or v <= t.hi),
    };
}

fn contains(have: []const u8, want: []const u8) bool {
    if (want.len == 0) return true;
    if (want.len > have.len) return false;
    for (0..have.len - want.len + 1) |i| if (std.ascii.startsWithIgnoreCase(have[i..], want)) return true;
    return false;
}

// --- Applying.

/// A text of the photos shown, what it is shown by (a camera by its model), and how many
/// hold it.
pub const Value = struct { text: []const u8, label: []const u8, count: u32 };
pub const DayCount = struct { day: i64, count: u32 };
/// A number held by some of the photos (an ISO speed, a focal length in tenths) and how many
/// of them a click would show (0: none now).
pub const NumberCount = struct { value: u32, count: u32 };

/// What each choice would show, the other groups as they are.
pub const Counts = struct {
    /// Photos given, and let through.
    total: u32 = 0,
    shown: u32 = 0,
    /// A RAW with its JPEG in both; `any_kind` has it once.
    kinds: std.EnumArray(Kind, u32) = .initFill(0),
    any_kind: u32 = 0,
    /// The kinds of the photos given, whatever is let through.
    given: std.EnumSet(Kind) = .empty,
    /// `stars[n]`: with at least `n` stars (`stars[0]`: all).
    stars: [6]u32 = @splat(0),
    /// `stars_exact[n]`: with `n` stars (0: none, or rejected).
    stars_exact: [6]u32 = @splat(0),
    rejected: u32 = 0,
    not_rejected: u32 = 0,
    edited: u32 = 0,
    not_edited: u32 = 0,
    modes: std.EnumArray(Mode, u32) = .initFill(0),
    /// Most photos first (texts point into the facts given).
    cameras: []Value = &.{},
    lenses: []Value = &.{},
    tags: []Value = &.{},
    untagged: u32 = 0,
    /// Some of the photos given have tags, whatever is let through.
    given_tags: bool = false,
    /// Newest first.
    days: []DayCount = &.{},
    /// The lowest and highest of the photos given (0: none known); not narrowed, so the
    /// ranges' ends stay still.
    iso: Range = .{},
    focal: Range = .{},
    /// Every speed and focal length of the photos given, lowest first, so they stay still;
    /// each counted among the photos the other groups let through.
    isos: []NumberCount = &.{},
    focals: []NumberCount = &.{},
};

/// Whether `f` lets through a file only its name is known of: nothing but words typed, all in
/// its name.
pub fn passesByName(a: Allocator, f: *const Filter, name: []const u8) Allocator.Error!bool {
    for (std.enums.values(Group)) |g| if (g != .text and g != .kind and f.narrows(g)) return false;
    if (f.kinds.count() > 0 and !f.kinds.contains(.of(name))) return false;
    for (try terms(a, f.text.items)) |t| {
        if (t.field != .any and t.field != .name) return false;
        if (!matches(t, .{ .name = name })) return false;
    }
    return true;
}

/// Which photos of `facts` `f` lets through (`keep`, one each) and what each choice would
/// show; `Counts`' lists in `a`.
pub fn apply(a: Allocator, f: *const Filter, facts: []const Facts, keep: []bool) Allocator.Error!Counts {
    std.debug.assert(keep.len == facts.len);
    const typed = try terms(a, f.text.items);
    var c: Counts = .{ .total = @intCast(facts.len) };
    var cameras: std.StringArrayHashMapUnmanaged(Tally) = .empty;
    var lenses: std.StringArrayHashMapUnmanaged(Tally) = .empty;
    // By their small letters, shown as first met.
    var tagged: std.StringArrayHashMapUnmanaged(Tally) = .empty;
    var days: std.AutoArrayHashMapUnmanaged(i64, u32) = .empty;
    var isos: std.AutoArrayHashMapUnmanaged(u32, u32) = .empty;
    var focals: std.AutoArrayHashMapUnmanaged(u32, u32) = .empty;
    const G = std.EnumSet(Group);
    for (facts, keep) |p, *k| {
        if (p.iso > 0) {
            if (c.iso.min == 0 or p.iso < c.iso.min) c.iso.min = p.iso;
            c.iso.max = @max(c.iso.max, p.iso);
        }
        if (p.focal > 0) {
            if (c.focal.min == 0 or p.focal < c.focal.min) c.focal.min = p.focal;
            c.focal.max = @max(c.focal.max, p.focal);
        }
        // Every value listed, whatever its count.
        const iso_n = if (p.iso > 0) try isos.getOrPutValue(a, p.iso, 0) else null;
        const focal_n = if (p.focal > 0) try focals.getOrPutValue(a, p.focal, 0) else null;
        var fails: G = .empty;
        const kinds = p.kinds();
        c.given.setUnion(kinds);
        c.given_tags = c.given_tags or p.tags.len > 0;
        if (f.kinds.count() > 0 and f.kinds.intersectWith(kinds).count() == 0) fails.insert(.kind);
        if (f.stars > 0 and (if (f.stars_more) p.stars() < f.stars else p.stars() != f.stars)) fails.insert(.stars);
        switch (f.rejected) {
            .any => {},
            .yes => if (!p.rejected()) fails.insert(.rejected),
            .no => if (p.rejected()) fails.insert(.rejected),
        }
        switch (f.edited) {
            .any => {},
            .yes => if (!p.edited) fails.insert(.edited),
            .no => if (p.edited) fails.insert(.edited),
        }
        if (f.modes.count() > 0 and !f.modes.contains(p.mode)) fails.insert(.mode);
        if (f.cameras.items.items.len > 0 and !f.cameras.has(p.camera)) fails.insert(.camera);
        if (f.lenses.items.items.len > 0 and !f.lenses.has(p.lens)) fails.insert(.lens);
        if (f.days.items.len > 0 and (p.day == null or !f.hasDay(p.day.?))) fails.insert(.day);
        if (!f.holdsIso(p.iso)) fails.insert(.iso);
        if (!f.focal.holds(p.focal)) fails.insert(.focal);
        switch (f.tagged) {
            .any => {},
            .yes => if (p.tags.len == 0) fails.insert(.tag),
            .no => if (p.tags.len > 0) fails.insert(.tag),
        }
        if (f.tags.items.items.len > 0) {
            for (f.tags.items.items) |x| {
                if (tags.has(p.tags, x)) break;
            } else fails.insert(.tag);
        }
        for (typed) |t| if (!matches(t, p)) {
            fails.insert(.text);
            break;
        };
        k.* = fails.count() == 0;
        if (k.*) c.shown += 1;
        // Counted in a group when only that group (or none) turns it away.
        if (fails.count() > 1) continue;
        const only: ?Group = if (fails.count() == 1) blk: {
            var it = fails.iterator();
            break :blk it.next();
        } else null;
        const counts = struct {
            fn in(o: ?Group, g: Group) bool {
                return o == null or o.? == g;
            }
        };
        if (counts.in(only, .kind)) {
            c.any_kind += 1;
            var each = kinds.iterator();
            while (each.next()) |kind| c.kinds.getPtr(kind).* += 1;
        }
        if (counts.in(only, .stars)) {
            for (0..p.stars() + 1) |n| c.stars[n] += 1;
            c.stars_exact[p.stars()] += 1;
        }
        if (counts.in(only, .rejected)) {
            if (p.rejected()) c.rejected += 1 else c.not_rejected += 1;
        }
        if (counts.in(only, .edited)) {
            if (p.edited) c.edited += 1 else c.not_edited += 1;
        }
        if (counts.in(only, .mode)) c.modes.getPtr(p.mode).* += 1;
        if (counts.in(only, .camera) and p.camera.len > 0) (try cameras.getOrPutValue(a, p.camera, .{ .label = if (p.model.len > 0) p.model else p.camera })).value_ptr.count += 1;
        if (counts.in(only, .lens) and p.lens.len > 0) (try lenses.getOrPutValue(a, p.lens, .{ .label = p.lens })).value_ptr.count += 1;
        if (counts.in(only, .tag)) {
            if (p.tags.len == 0) c.untagged += 1;
            var it = tags.iterate(p.tags);
            while (it.next()) |x| (try tagged.getOrPutValue(a, try tags.fold(a, x), .{ .label = x })).value_ptr.count += 1;
        }
        if (counts.in(only, .day)) if (p.day) |d| {
            (try days.getOrPutValue(a, d, 0)).value_ptr.* += 1;
        };
        if (counts.in(only, .iso)) if (iso_n) |n| {
            n.value_ptr.* += 1;
        };
        if (counts.in(only, .focal)) if (focal_n) |n| {
            n.value_ptr.* += 1;
        };
    }
    c.isos = try numbers(a, &isos);
    c.focals = try numbers(a, &focals);
    c.cameras = try values(a, &cameras);
    c.lenses = try values(a, &lenses);
    c.tags = try values(a, &tagged);
    // Picked as written, not by its small letters.
    for (c.tags) |*v| v.text = v.label;
    c.days = try a.alloc(DayCount, days.count());
    for (days.keys(), days.values(), c.days) |d, n, *out| out.* = .{ .day = d, .count = n };
    std.mem.sort(DayCount, c.days, {}, struct {
        fn newer(_: void, x: DayCount, y: DayCount) bool {
            return x.day > y.day;
        }
    }.newer);
    return c;
}

fn numbers(a: Allocator, m: *const std.AutoArrayHashMapUnmanaged(u32, u32)) Allocator.Error![]NumberCount {
    const out = try a.alloc(NumberCount, m.count());
    for (m.keys(), m.values(), out) |k, n, *o| o.* = .{ .value = k, .count = n };
    std.mem.sort(NumberCount, out, {}, struct {
        fn lower(_: void, x: NumberCount, y: NumberCount) bool {
            return x.value < y.value;
        }
    }.lower);
    return out;
}

const Tally = struct { label: []const u8, count: u32 = 0 };

fn values(a: Allocator, m: *const std.StringArrayHashMapUnmanaged(Tally)) Allocator.Error![]Value {
    const out = try a.alloc(Value, m.count());
    for (m.keys(), m.values(), out) |k, n, *o| o.* = .{ .text = k, .label = n.label, .count = n.count };
    std.mem.sort(Value, out, {}, struct {
        fn more(_: void, x: Value, y: Value) bool {
            if (x.count != y.count) return x.count > y.count;
            return std.mem.order(u8, x.text, y.text) == .lt;
        }
    }.more);
    return out;
}

// --- As a line of text.

/// `f` as a line `read` gives back.
pub fn write(f: *const Filter, w: *Writer) Writer.Error!void {
    var sep = false;
    const S = struct {
        fn space(wr: *Writer, s: *bool) Writer.Error!void {
            if (s.*) try wr.writeByte(' ');
            s.* = true;
        }
    };
    if (f.kinds.count() > 0) {
        try S.space(w, &sep);
        try w.writeAll("type=");
        var it = f.kinds.iterator();
        var first = true;
        while (it.next()) |k| {
            if (!first) try w.writeByte(',');
            first = false;
            try w.writeAll(@tagName(k));
        }
    }
    if (f.stars > 0) {
        try S.space(w, &sep);
        try w.print("stars{s}{d}", .{ if (f.stars_more) ">=" else "=", f.stars });
    }
    if (f.rejected != .any) {
        try S.space(w, &sep);
        try w.writeAll(if (f.rejected == .yes) "rejected" else "-rejected");
    }
    if (f.edited != .any) {
        try S.space(w, &sep);
        try w.writeAll(if (f.edited == .yes) "edited" else "-edited");
    }
    if (f.modes.count() > 0) {
        try S.space(w, &sep);
        try w.writeAll("mode=");
        var it = f.modes.iterator();
        var first = true;
        while (it.next()) |m| {
            if (!first) try w.writeByte(',');
            first = false;
            try w.writeAll(modeName(m));
        }
    }
    for (f.cameras.items.items) |s| {
        try S.space(w, &sep);
        try quoted(w, "camera=", s);
    }
    for (f.lenses.items.items) |s| {
        try S.space(w, &sep);
        try quoted(w, "lens=", s);
    }
    for (f.days.items) |d| {
        try S.space(w, &sep);
        const cv = timeline.civil(d);
        try w.print("day={d:0>4}-{d:0>2}-{d:0>2}", .{ @as(u32, @intCast(@max(cv.year, 0))), cv.month, cv.day });
    }
    if (f.isos.items.len > 0) {
        try S.space(w, &sep);
        try w.writeAll("iso=");
        for (f.isos.items, 0..) |v, i| {
            if (i > 0) try w.writeByte(',');
            try w.print("{d}", .{v});
        }
    }
    if (!f.iso.open()) {
        try S.space(w, &sep);
        try w.writeAll("iso=");
        if (f.iso.min > 0) try w.print("{d}", .{f.iso.min});
        try w.writeAll("..");
        if (f.iso.max > 0) try w.print("{d}", .{f.iso.max});
    }
    if (!f.focal.open()) {
        try S.space(w, &sep);
        try w.writeAll("focal=");
        if (f.focal.min > 0) try tenths(w, f.focal.min);
        try w.writeAll("..");
        if (f.focal.max > 0) try tenths(w, f.focal.max);
    }
    for (f.tags.items.items) |s| {
        try S.space(w, &sep);
        try quoted(w, "tag=", s);
    }
    if (f.tagged != .any) {
        try S.space(w, &sep);
        try w.writeAll(if (f.tagged == .yes) "tagged" else "-tagged");
    }
    const typed = std.mem.trim(u8, f.text.items, " ");
    if (typed.len > 0) {
        try S.space(w, &sep);
        try w.writeAll(typed);
    }
}

fn quoted(w: *Writer, field: []const u8, s: []const u8) Writer.Error!void {
    try w.writeAll(field);
    try w.writeByte('"');
    // A double quote inside cannot be written back: left out.
    for (s) |c| if (c != '"') try w.writeByte(c);
    try w.writeByte('"');
}

fn tenths(w: *Writer, v: u32) Writer.Error!void {
    if (v % 10 == 0) try w.print("{d}", .{v / 10}) else try w.print("{d}.{d}", .{ v / 10, v % 10 });
}

/// The filter a line written by `write` (or typed) is: the terms the bar's choices can hold
/// become them, the rest stays as typed text.
pub fn read(gpa: Allocator, line: []const u8) Allocator.Error!Filter {
    var f: Filter = .{};
    errdefer f.deinit(gpa);
    var rest: std.ArrayList(u8) = .empty;
    defer rest.deinit(gpa);
    var it: Words = .{ .s = cutUtf8(line, max_text * 4) };
    var n: usize = 0;
    while (it.next()) |word| : (n += 1) {
        if (n >= max_terms) break;
        if (!try lift(gpa, &f, word)) {
            if (rest.items.len > 0) try rest.append(gpa, ' ');
            try rest.appendSlice(gpa, word);
        }
    }
    try f.setText(gpa, rest.items);
    return f;
}

/// The bar's choice `word` stands for, made in `f`; false when it is none.
fn lift(gpa: Allocator, f: *Filter, word: []const u8) Allocator.Error!bool {
    if (std.mem.eql(u8, word, "rejected") or std.mem.eql(u8, word, "-rejected")) {
        f.rejected = if (word[0] == '-') .no else .yes;
        return true;
    }
    if (std.mem.eql(u8, word, "edited") or std.mem.eql(u8, word, "-edited")) {
        f.edited = if (word[0] == '-') .no else .yes;
        return true;
    }
    if (std.mem.eql(u8, word, "tagged") or std.mem.eql(u8, word, "-tagged")) {
        f.tagged = if (word[0] == '-') .no else .yes;
        return true;
    }
    if (std.mem.startsWith(u8, word, "iso=") and std.mem.indexOf(u8, word, "..") == null) {
        // One speed or several, each a whole number.
        var list: std.ArrayList(u32) = .empty;
        defer list.deinit(gpa);
        var vs = std.mem.splitScalar(u8, word["iso=".len..], ',');
        while (vs.next()) |v| {
            const n = std.fmt.parseInt(u32, v, 10) catch return false;
            if (n == 0 or n > 10_000_000) return false;
            try list.append(gpa, n);
        }
        for (list.items) |n| if (!f.hasIso(n)) try f.toggleIso(gpa, n);
        return true;
    }
    if (std.mem.startsWith(u8, word, "type=")) {
        var set: std.EnumSet(Kind) = .empty;
        var names = std.mem.splitScalar(u8, word["type=".len..], ',');
        while (names.next()) |k| set.insert(std.meta.stringToEnum(Kind, k) orelse return false);
        f.kinds = set;
        return true;
    }
    if (std.mem.startsWith(u8, word, "mode=")) {
        var set: std.EnumSet(Mode) = .empty;
        var names = std.mem.splitScalar(u8, word["mode=".len..], ',');
        while (names.next()) |m| set.insert(std.meta.stringToEnum(Mode, m) orelse return false);
        f.modes = set;
        return true;
    }
    const t = termOf(word);
    if (t.negated) return false;
    switch (t.field) {
        .stars => if ((t.op == .ge or t.op == .eq) and t.lo >= 1 and t.lo <= 5) {
            f.stars = @intCast(t.lo);
            f.stars_more = t.op == .ge;
            return true;
        },
        .camera, .lens, .tag => if (t.op == .eq and t.text.len > 0 and word[word.len - 1] == '"') {
            try (switch (t.field) {
                .camera => &f.cameras,
                .lens => &f.lenses,
                else => &f.tags,
            }).add(gpa, t.text);
            return true;
        },
        .day => if (t.op == .eq) {
            if (!f.hasDay(t.day) and f.days.items.len < max_picks) try f.days.append(gpa, t.day);
            return true;
        },
        .iso, .focal => if (t.op == .range and (t.lo == 0 or t.hi == 0 or t.lo <= t.hi)) {
            const r: Range = .{ .min = t.lo, .max = t.hi };
            if (t.field == .iso) f.iso = r else f.focal = r;
            return true;
        },
        else => {},
    }
    return false;
}

test {
    _ = @import("tests/filter_test.zig");
}
