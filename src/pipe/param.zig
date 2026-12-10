//! A module's parameters, described once: a `Params` struct whose fields have defaults and
//! whose `meta` declaration gives each field its range, unit and doc. Parsing a value, checking
//! and clamping a whole struct, hashing it and listing it are all derived from that.
//!
//! Field types: `f32` (meta needs `min`, `max`), `bool`, and enums (named by their tags).

const std = @import("std");
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;

/// What a number measures, for people (the GUI's label, the CLI's schema).
pub const Unit = enum { none, ev, percent, kelvin, degrees };

/// What a number's slider shows along its track, when it is more than a quantity: cool to warm
/// light, green to magenta, grey to colour, dark to light, round the hues (`meta`'s `.track`).
pub const Track = enum { plain, temperature, tint, saturation, exposure, hue };

/// One field as `meta` and its default describe it.
pub const Field = struct {
    name: []const u8,
    doc: []const u8,
    unit: Unit,
    kind: Kind,
    /// Kept out of sight until asked for (the GUI's "advanced"): `meta`'s `.advanced = true`.
    advanced: bool = false,
    track: Track = .plain,
    /// A number counted in whole steps (`meta`'s `.whole = true`): shown without decimals.
    whole: bool = false,
    /// The group it is shown in (`meta`'s `.group = .name`): fields of one group stand
    /// together, under its name; null for none.
    group: ?[]const u8 = null,

    pub const Kind = union(enum) {
        float: struct { min: f32, max: f32, default: f32 },
        boolean: struct { default: bool },
        /// The enum's tags; `default` indexes them.
        choice: struct { names: []const []const u8, default: usize },
    };
};

pub const Error = error{ UnknownParameter, InvalidValue, OutOfRange };

/// The fields of `P`, checked: every field has a default and a `meta` entry with a `doc`, every
/// `meta` entry names a field, floats have `min` < `max` with the default between them. A
/// mistake is a compile error.
pub fn fields(comptime P: type) []const Field {
    comptime {
        @setEvalBranchQuota(20_000);
        const s = @typeInfo(P).@"struct";
        if (!@hasDecl(P, "meta")) @compileError(@typeName(P) ++ " has no meta");
        const meta_names = @typeInfo(@TypeOf(P.meta)).@"struct".field_names;
        for (meta_names) |m| {
            for (s.field_names) |f| {
                if (std.mem.eql(u8, m, f)) break;
            } else @compileError(@typeName(P) ++ ".meta." ++ m ++ " names no field");
        }
        var out: [s.field_names.len]Field = undefined;
        for (s.field_names, s.field_types, s.field_attrs, 0..) |name, F, attrs, i| {
            if (!@hasField(@TypeOf(P.meta), name)) @compileError(@typeName(P) ++ "." ++ name ++ " has no meta");
            const m = @field(P.meta, name);
            const default = attrs.defaultValue(F) orelse @compileError(@typeName(P) ++ "." ++ name ++ " has no default");
            if (!@hasField(@TypeOf(m), "doc") or m.doc.len == 0) @compileError(@typeName(P) ++ "." ++ name ++ " has no doc");
            const unit: Unit = if (@hasField(@TypeOf(m), "unit")) m.unit else .none;
            const kind: Field.Kind = switch (@typeInfo(F)) {
                .float => blk: {
                    if (F != f32) @compileError(@typeName(P) ++ "." ++ name ++ ": floats are f32");
                    if (!(m.min < m.max) or !(default >= m.min and default <= m.max))
                        @compileError(@typeName(P) ++ "." ++ name ++ ": needs min < max and the default between");
                    break :blk .{ .float = .{ .min = m.min, .max = m.max, .default = default } };
                },
                .bool => .{ .boolean = .{ .default = default } },
                .@"enum" => |e| blk: {
                    var names: [e.field_names.len][]const u8 = undefined;
                    for (e.field_names, 0..) |n, k| names[k] = n;
                    const final = names;
                    break :blk .{ .choice = .{ .names = &final, .default = indexOfTag(F, default) } };
                },
                else => @compileError(@typeName(P) ++ "." ++ name ++ ": f32, bool or enum only"),
            };
            const advanced = @hasField(@TypeOf(m), "advanced") and m.advanced;
            const whole = @hasField(@TypeOf(m), "whole") and m.whole;
            if (whole and kind != .float) @compileError(@typeName(P) ++ "." ++ name ++ ": only a number is whole");
            const track: Track = if (@hasField(@TypeOf(m), "track")) m.track else .plain;
            if (track != .plain and kind != .float) @compileError(@typeName(P) ++ "." ++ name ++ ": a track is a number's");
            const group: ?[]const u8 = if (@hasField(@TypeOf(m), "group")) @tagName(m.group) else null;
            if (i > 0 and (group == null) != (out[i - 1].group == null))
                @compileError(@typeName(P) ++ "." ++ name ++ ": every field in a group, or none");
            if (group) |g| if (i > 0 and !std.mem.eql(u8, out[i - 1].group.?, g)) for (out[0..i]) |o| {
                if (std.mem.eql(u8, o.group.?, g)) @compileError(@typeName(P) ++ "." ++ name ++ ": a group's fields stand together");
            };
            out[i] = .{ .name = name, .doc = m.doc, .unit = unit, .kind = kind, .advanced = advanced, .track = track, .whole = whole, .group = group };
        }
        const final = out;
        return &final;
    }
}

fn indexOfTag(comptime E: type, comptime v: E) usize {
    for (@typeInfo(E).@"enum".field_names, 0..) |n, k| {
        if (std.mem.eql(u8, n, @tagName(v))) return k;
    }
    unreachable;
}

/// Sets field `name` of `p` from `text`: a number (finite, within the field's range), `true` or
/// `false`, or an enum's tag. `p` is unchanged on error.
pub fn set(comptime P: type, p: *P, name: []const u8, text: []const u8, diag: ?*Diagnostic) Error!void {
    const s = @typeInfo(P).@"struct";
    inline for (s.field_names, s.field_types) |f, F| {
        if (std.mem.eql(u8, f, name)) {
            @field(p, f) = try parseValue(F, @field(P.meta, f), text, diag);
            return;
        }
    }
    Diagnostic.set(diag, .{ .reason = "unknown parameter" });
    return error.UnknownParameter;
}

fn parseValue(comptime F: type, comptime m: anytype, text: []const u8, diag: ?*Diagnostic) Error!F {
    switch (@typeInfo(F)) {
        .float => {
            const v = parseNumber(text) orelse {
                Diagnostic.set(diag, .{ .reason = "not a number" });
                return error.InvalidValue;
            };
            if (!(v >= m.min and v <= m.max)) {
                Diagnostic.set(diag, .{ .reason = "out of range" });
                return error.OutOfRange;
            }
            return v + 0.0; // -0 is 0: one value, one hash
        },
        .bool => {
            if (std.mem.eql(u8, text, "true")) return true;
            if (std.mem.eql(u8, text, "false")) return false;
            Diagnostic.set(diag, .{ .reason = "not true or false" });
            return error.InvalidValue;
        },
        .@"enum" => return std.meta.stringToEnum(F, text) orelse {
            Diagnostic.set(diag, .{ .reason = "not one of the choices" });
            return error.InvalidValue;
        },
        else => comptime unreachable,
    }
}

/// A plain decimal number (an optional sign, digits, a point, an exponent); `nan`, `inf`, hex
/// and `_` separators are refused, so the text means the same to people and to programs.
pub fn parseNumber(text: []const u8) ?f32 {
    if (text.len == 0 or text.len > 32) return null;
    for (text) |c| switch (c) {
        '0'...'9', '.', '+', '-', 'e', 'E' => {},
        else => return null,
    };
    const v = std.fmt.parseFloat(f32, text) catch return null;
    return if (std.math.isFinite(v)) v else null;
}

/// Writes the value of field `name` of `p` as `set` reads it back: the shortest decimal for a
/// number, `true`/`false`, an enum's tag.
pub fn write(comptime P: type, p: P, name: []const u8, w: *std.Io.Writer) (error{UnknownParameter} || std.Io.Writer.Error)!void {
    const s = @typeInfo(P).@"struct";
    inline for (s.field_names, s.field_types) |f, F| {
        if (std.mem.eql(u8, f, name)) {
            const v = @field(p, f);
            switch (@typeInfo(F)) {
                .float => try writeFloat(w, v),
                .bool => try w.writeAll(if (v) "true" else "false"),
                .@"enum" => try w.writeAll(@tagName(v)),
                else => comptime unreachable,
            }
            return;
        }
    }
    return error.UnknownParameter;
}

/// The shortest decimal that reads back as the same `f32` (-0 as 0); in exponent form when the
/// plain one would be long (tiny or huge values), so every number stays readable by
/// `parseNumber`.
pub fn writeFloat(w: *std.Io.Writer, v: f32) std.Io.Writer.Error!void {
    var buf: [64]u8 = undefined;
    const x = v + 0.0;
    const plain = std.fmt.bufPrint(&buf, "{d}", .{x}) catch unreachable;
    if (plain.len <= 24) return w.writeAll(plain);
    try w.print("{e}", .{x});
}

/// Whether every value of `p` is one its field accepts (finite and in range).
pub fn check(comptime P: type, p: P) Error!void {
    const s = @typeInfo(P).@"struct";
    inline for (s.field_names, s.field_types) |f, F| {
        if (F == f32) {
            const v = @field(p, f);
            const m = @field(P.meta, f);
            if (!(v >= m.min and v <= m.max)) return error.OutOfRange;
        }
    }
}

/// `p` with every value brought into its field's range (NaN becomes the default).
pub fn clamp(comptime P: type, p: P) P {
    var out = p;
    const s = @typeInfo(P).@"struct";
    inline for (s.field_names, s.field_types, s.field_attrs) |f, F, attrs| {
        if (F == f32) {
            const m = @field(P.meta, f);
            const v = @field(p, f);
            @field(out, f) = if (std.math.isNan(v)) attrs.defaultValue(F).? else std.math.clamp(v, m.min, m.max) + 0.0;
        }
    }
    return out;
}

/// Feeds `p` to `h` canonically: field names with their values (floats as bits, -0 as 0;
/// enums by tag name), so reordering the fields or an enum's tags changes nothing.
pub fn hash(comptime P: type, p: P, h: *std.hash.Wyhash) void {
    const s = @typeInfo(P).@"struct";
    inline for (s.field_names, s.field_types) |f, F| {
        h.update(f);
        h.update("=");
        const v = @field(p, f);
        switch (@typeInfo(F)) {
            .float => h.update(std.mem.asBytes(&@as(u32, @bitCast(v + 0.0)))),
            .bool => h.update(if (v) "1" else "0"),
            .@"enum" => h.update(@tagName(v)),
            else => comptime unreachable,
        }
        h.update(";");
    }
}

const testing = std.testing;

const Sample = struct {
    gain: f32 = 0.5,
    on: bool = true,
    mode: enum { soft, hard } = .hard,
    steps: f32 = 3,

    pub const meta = .{
        .gain = .{ .min = -2.0, .max = 2.0, .unit = .ev, .track = .exposure, .doc = "How much" },
        .on = .{ .doc = "Whether" },
        .mode = .{ .doc = "Which" },
        .steps = .{ .min = 1.0, .max = 9.0, .whole = true, .doc = "How many" },
    };
};

test "fields come from the declaration" {
    const fs = comptime fields(Sample);
    try testing.expectEqual(4, fs.len);
    try testing.expect(fs[3].whole and !fs[0].whole);
    try testing.expectEqualStrings("gain", fs[0].name);
    try testing.expectEqual(Unit.ev, fs[0].unit);
    try testing.expectEqual(Track.exposure, fs[0].track);
    try testing.expectEqual(Track.plain, fs[1].track);
    try testing.expectEqual(@as(f32, 0.5), fs[0].kind.float.default);
    try testing.expectEqual(@as(f32, 2), fs[0].kind.float.max);
    try testing.expect(fs[1].kind.boolean.default);
    try testing.expectEqual(Unit.none, fs[1].unit);
    try testing.expectEqual(2, fs[2].kind.choice.names.len);
    try testing.expectEqualStrings("soft", fs[2].kind.choice.names[0]);
    try testing.expectEqual(1, fs[2].kind.choice.default);
    try testing.expectEqual(0, comptime fields(struct {
        pub const meta = .{};
    }).len);
    try testing.expectEqual(null, fs[0].group);
    const grouped = comptime fields(struct {
        a: f32 = 0,
        b: bool = false,
        pub const meta = .{ .a = .{ .min = 0.0, .max = 1.0, .group = .one, .doc = "A" }, .b = .{ .group = .two, .doc = "B" } };
    });
    try testing.expectEqualStrings("one", grouped[0].group.?);
    try testing.expectEqualStrings("two", grouped[1].group.?);
}

test "values are parsed, checked and refused" {
    var p: Sample = .{};
    try set(Sample, &p, "gain", "+1.25", null);
    try testing.expectEqual(@as(f32, 1.25), p.gain);
    try set(Sample, &p, "gain", "-2", null);
    try set(Sample, &p, "gain", "1e-1", null);
    try testing.expectEqual(@as(f32, 0.1), p.gain);
    try set(Sample, &p, "on", "false", null);
    try testing.expect(!p.on);
    try set(Sample, &p, "mode", "soft", null);
    try testing.expectEqual(.soft, p.mode);

    var d: Diagnostic = undefined;
    const before = p;
    try testing.expectError(error.OutOfRange, set(Sample, &p, "gain", "2.01", &d));
    try testing.expectEqualStrings("out of range", d.reason);
    for ([_][]const u8{ "", "nan", "inf", "-inf", "0x1p1", "1_0", " 1", "1 ", "one", "1.2.3", "--1" }) |bad| {
        try testing.expectError(error.InvalidValue, set(Sample, &p, "gain", bad, null));
    }
    try testing.expectError(error.InvalidValue, set(Sample, &p, "on", "1", null));
    try testing.expectError(error.InvalidValue, set(Sample, &p, "mode", "Soft", null));
    try testing.expectError(error.UnknownParameter, set(Sample, &p, "gian", "1", &d));
    try testing.expectEqualStrings("unknown parameter", d.reason);
    try testing.expectEqual(before, p);

    // -0 is stored as 0.
    try set(Sample, &p, "gain", "-0", null);
    try testing.expectEqual(@as(u32, 0), @as(u32, @bitCast(p.gain)));
}

test "values are written as they are read" {
    var buf: [64]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    const p: Sample = .{ .gain = -0.0, .on = false, .mode = .soft };
    for ([_][]const u8{ "gain", "on", "mode" }) |name| {
        try write(Sample, p, name, &w);
        try w.writeByte(' ');
    }
    try testing.expectEqualStrings("0 false soft ", w.buffered());
    try testing.expectError(error.UnknownParameter, write(Sample, p, "gian", &w));
    for ([_]f32{ 0.1, -1.25, 1e-30, 3.4e38, std.math.floatTrueMin(f32) }) |v| {
        w = .fixed(&buf);
        try writeFloat(&w, v);
        try testing.expectEqual(v, parseNumber(w.buffered()).?);
    }
}

test "check and clamp" {
    try check(Sample, .{});
    try testing.expectError(error.OutOfRange, check(Sample, .{ .gain = 3 }));
    try testing.expectError(error.OutOfRange, check(Sample, .{ .gain = std.math.nan(f32) }));
    try testing.expectEqual(@as(f32, 2), clamp(Sample, .{ .gain = 3 }).gain);
    try testing.expectEqual(@as(f32, -2), clamp(Sample, .{ .gain = -std.math.inf(f32) }).gain);
    try testing.expectEqual(@as(f32, 0.5), clamp(Sample, .{ .gain = std.math.nan(f32) }).gain);
}

fn hashOf(p: Sample) u64 {
    var h: std.hash.Wyhash = .init(0);
    hash(Sample, p, &h);
    return h.final();
}

test "the hash follows the values, not their spelling" {
    try testing.expectEqual(hashOf(.{}), hashOf(.{}));
    try testing.expectEqual(hashOf(.{ .gain = 0 }), hashOf(.{ .gain = -0.0 }));
    try testing.expect(hashOf(.{}) != hashOf(.{ .gain = 0.25 }));
    try testing.expect(hashOf(.{}) != hashOf(.{ .on = false }));
    try testing.expect(hashOf(.{}) != hashOf(.{ .mode = .soft }));
}
