//! ICC profiles of RGB spaces in matrix/TRC form: Bayerz's own written (`write`, ICC.1 v4.4,
//! a display profile with parametric curves), and a profile file read (`read`, version 2 or
//! 4) for what Bayerz can encode with: three colorants and three tone curves. Profiles that
//! only hold lookup tables, or that are not RGB, are refused with a reason.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const profile = core.profile;
const Mat3 = core.Mat3;

/// The largest profile read: a matrix/TRC profile is a few kilobytes, a LUT one some hundreds.
pub const max_size = 16 << 20;
/// The most samples a curve's table may have.
pub const max_table = 1 << 16;
const max_tags = 1024;
const header_size = 128;

/// D50 as the header and the white point state it, ICC.1's own numbers.
const d50_words = [3]i32{ 0xf6d6, 0x10000, 0xd32d };

// --- Writing ----------------------------------------------------------------------------

/// What `write` needs: a space whose curves are all parametric.
pub const Own = struct {
    rgb: profile.Rgb,
    /// Shown by viewers: plain ASCII.
    description: []const u8,
    /// Whether the space's white was D65 (the adaptation to D50 is then recorded as `chad`).
    white_d65: bool,

    pub fn ofBuiltin(b: profile.Builtin) Own {
        return .{ .rgb = b.rgb(), .description = b.title(), .white_d65 = b.whiteIsD65() };
    }
};

const copyright = "No copyright, use freely (CC0 1.0)";

/// The profile of `own`, a new slice the caller frees. Every byte follows from `own` (a fixed
/// date): the same space gives the same file. Its profile ID is the MD5 ICC.1 asks for.
pub fn write(gpa: Allocator, own: Own) Allocator.Error![]u8 {
    var data: std.Io.Writer.Allocating = .init(gpa);
    defer data.deinit();
    var tags: [10]Tag = undefined;
    return writeTags(gpa, own, &tags, &data) catch |err| switch (err) {
        error.OutOfMemory, error.WriteFailed => return error.OutOfMemory,
    };
}

const Tag = struct { sig: [4]u8, offset: u32, size: u32 };

/// Where an element begins in the tag data.
fn begin(data: *std.Io.Writer.Allocating) u32 {
    return @intCast(data.written().len);
}

/// The element written since `at` listed under each of `sigs`, then padded to 4 bytes.
fn end(data: *std.Io.Writer.Allocating, tags: []Tag, n: *usize, at: u32, sigs: []const *const [4]u8, base: u32) std.Io.Writer.Error!void {
    const size: u32 = @intCast(data.written().len - at);
    for (sigs) |s| {
        tags[n.*] = .{ .sig = s.*, .offset = base + at, .size = size };
        n.* += 1;
    }
    while (data.written().len % 4 != 0) try data.writer.writeByte(0);
}

fn writeTags(gpa: Allocator, own: Own, tags: *[10]Tag, data: *std.Io.Writer.Allocating) (Allocator.Error || std.Io.Writer.Error)![]u8 {
    var n: usize = 0;
    // Tag data starts after the header and the tag table.
    const base: u32 = header_size + 4 + 12 * @as(u32, if (own.white_d65) 10 else 9);
    const w = &data.writer;
    var at = begin(data);
    try mluc(w, own.description);
    try end(data, tags, &n, at, &.{"desc"}, base);
    at = begin(data);
    try mluc(w, copyright);
    try end(data, tags, &n, at, &.{"cprt"}, base);
    at = begin(data);
    try w.writeAll("XYZ \x00\x00\x00\x00");
    for (d50_words) |v| try w.writeInt(i32, v, .big);
    try end(data, tags, &n, at, &.{"wtpt"}, base);
    if (own.white_d65) {
        const adapt = core.color.Cat.bradford.adaptation(core.color.xyzOf(core.color.illuminant.d65, 1), profile.pcs_white, 1) orelse unreachable;
        at = begin(data);
        try w.writeAll("sf32\x00\x00\x00\x00");
        for (adapt.rows) |row| for (row) |v| try w.writeInt(i32, fixed(v), .big);
        try end(data, tags, &n, at, &.{"chad"}, base);
    }
    const names = [3]*const [4]u8{ "rXYZ", "gXYZ", "bXYZ" };
    for (names, 0..) |name, col| {
        at = begin(data);
        try w.writeAll("XYZ \x00\x00\x00\x00");
        for (0..3) |row| try w.writeInt(i32, fixed(own.rgb.colorants.rows[row][col]), .big);
        try end(data, tags, &n, at, &.{name}, base);
    }
    // One curve for the three channels when they are alike (the built-in spaces), else one each.
    const trc = [3]*const [4]u8{ "rTRC", "gTRC", "bTRC" };
    const same = std.meta.eql(own.rgb.curves[0], own.rgb.curves[1]) and std.meta.eql(own.rgb.curves[0], own.rgb.curves[2]);
    for (0..if (same) 1 else 3) |c| {
        at = begin(data);
        try para(w, own.rgb.curves[c].para);
        try end(data, tags, &n, at, if (same) &trc else trc[c .. c + 1], base);
    }
    std.debug.assert(base == header_size + 4 + 12 * n);

    const total: u32 = base + @as(u32, @intCast(data.written().len));
    const out = try gpa.alloc(u8, total);
    errdefer gpa.free(out);
    @memset(out[0..base], 0);
    std.mem.writeInt(u32, out[0..4], total, .big);
    std.mem.writeInt(u32, out[8..12], 0x04400000, .big);
    out[12..16].* = "mntr".*;
    out[16..20].* = "RGB ".*;
    out[20..24].* = "XYZ ".*;
    // 2026-12-13 00:00:00: the day this writer was made, for every profile.
    for ([6]u16{ 2026, 12, 13, 0, 0, 0 }, 0..) |v, i| std.mem.writeInt(u16, out[24 + 2 * i ..][0..2], v, .big);
    out[36..40].* = "acsp".*;
    for (d50_words, 0..) |v, i| std.mem.writeInt(i32, out[68 + 4 * i ..][0..4], v, .big);
    std.mem.writeInt(u32, out[header_size..][0..4], @intCast(n), .big);
    for (tags[0..n], 0..) |t, i| {
        const e = out[header_size + 4 + 12 * i ..][0..12];
        e[0..4].* = t.sig;
        std.mem.writeInt(u32, e[4..8], t.offset, .big);
        std.mem.writeInt(u32, e[8..12], t.size, .big);
    }
    @memcpy(out[base..], data.written());
    // The profile ID: MD5 of the whole with the flags, the intent and the ID itself zero (they
    // are zero already).
    var id: [16]u8 = undefined;
    std.crypto.hash.Md5.hash(out, &id, .{});
    out[84..100].* = id;
    return out;
}

/// A value as s15Fixed16Number.
fn fixed(v: f64) i32 {
    return @intFromFloat(@round(std.math.clamp(v, -32768, 32767) * 65536));
}

/// `text` (ASCII) as a multiLocalizedUnicodeType with one record, en-US.
fn mluc(w: *std.Io.Writer, text: []const u8) std.Io.Writer.Error!void {
    try w.writeAll("mluc\x00\x00\x00\x00");
    try w.writeInt(u32, 1, .big);
    try w.writeInt(u32, 12, .big);
    try w.writeAll("enUS");
    try w.writeInt(u32, @intCast(text.len * 2), .big);
    try w.writeInt(u32, 28, .big);
    for (text) |ch| try w.writeInt(u16, ch, .big);
}

fn para(w: *std.Io.Writer, p: profile.Para) std.Io.Writer.Error!void {
    const kind = p.functionType();
    try w.writeAll("para\x00\x00\x00\x00");
    try w.writeInt(u16, kind, .big);
    try w.writeInt(u16, 0, .big);
    const all = [7]f64{ p.g, p.a, p.b, p.c, p.d, p.e, p.f };
    for (all[0..paramCount(kind)]) |v| try w.writeInt(i32, fixed(v), .big);
}

fn paramCount(kind: u16) usize {
    return switch (kind) {
        0 => 1,
        1 => 3,
        2 => 4,
        3 => 5,
        else => 7,
    };
}

// --- Reading ----------------------------------------------------------------------------

pub const ReadError = Allocator.Error || error{
    /// Not an ICC profile, or one whose structure does not hold together.
    InvalidProfile,
    /// A CMYK, grey or other space that is not RGB.
    NotRgb,
    /// An RGB profile made of lookup tables (or with a Lab connection space): not read yet.
    LutOnly,
    /// An input, abstract, link or named-colour profile: not one to write pictures in.
    NotOutput,
};

/// A profile read: its space, and a name for it.
pub const Read = struct {
    rgb: profile.Rgb,
    /// The profile's description made plain (printable ASCII, single spaces, 1 to 79
    /// characters: what PNG accepts as a profile's name); "ICC profile" when it has none.
    description: []u8,
    tables: [3][]u16,

    pub fn deinit(r: *Read, gpa: Allocator) void {
        for (r.tables) |t| gpa.free(t);
        gpa.free(r.description);
        r.* = undefined;
    }
};

/// Reads the RGB matrix/TRC space of the profile in `bytes` (untrusted).
pub fn read(gpa: Allocator, bytes: []const u8) ReadError!Read {
    if (bytes.len < header_size + 4 or bytes.len > max_size) return error.InvalidProfile;
    const size = std.mem.readInt(u32, bytes[0..4], .big);
    if (size < header_size + 4 or size > bytes.len) return error.InvalidProfile;
    const b = bytes[0..size];
    if (!std.mem.eql(u8, b[36..40], "acsp")) return error.InvalidProfile;
    const class = b[12..16];
    if (!(std.mem.eql(u8, class, "mntr") or std.mem.eql(u8, class, "prtr") or std.mem.eql(u8, class, "spac"))) return error.NotOutput;
    if (!std.mem.eql(u8, b[16..20], "RGB ")) return error.NotRgb;
    const pcs_xyz = std.mem.eql(u8, b[20..24], "XYZ ");
    if (!pcs_xyz and !std.mem.eql(u8, b[20..24], "Lab ")) return error.InvalidProfile;

    const count = std.mem.readInt(u32, b[header_size..][0..4], .big);
    if (count > max_tags or header_size + 4 + @as(u64, count) * 12 > size) return error.InvalidProfile;
    var found: struct {
        xyz: [3]?[]const u8 = @splat(null),
        trc: [3]?[]const u8 = @splat(null),
        desc: ?[]const u8 = null,
        lut: bool = false,
    } = .{};
    for (0..count) |i| {
        const e = b[header_size + 4 + 12 * i ..][0..12];
        const offset = std.mem.readInt(u32, e[4..8], .big);
        const len = std.mem.readInt(u32, e[8..12], .big);
        if (@as(u64, offset) + len > size or len < 8) return error.InvalidProfile;
        const element = b[offset..][0..len];
        const sig = e[0..4];
        inline for (.{ "rXYZ", "gXYZ", "bXYZ" }, 0..) |s, c| if (std.mem.eql(u8, sig, s)) {
            found.xyz[c] = element;
        };
        inline for (.{ "rTRC", "gTRC", "bTRC" }, 0..) |s, c| if (std.mem.eql(u8, sig, s)) {
            found.trc[c] = element;
        };
        if (std.mem.eql(u8, sig, "desc")) found.desc = element;
        if (std.mem.eql(u8, sig, "A2B0") or std.mem.eql(u8, sig, "B2A0")) found.lut = true;
    }
    for (found.xyz ++ found.trc) |f| if (f == null or !pcs_xyz) return if (found.lut or !pcs_xyz) error.LutOnly else error.InvalidProfile;

    var columns: [3][3]f64 = undefined;
    for (found.xyz, &columns) |element, *col| {
        const x = element.?;
        if (x.len < 20 or !std.mem.eql(u8, x[0..4], "XYZ ")) return error.InvalidProfile;
        for (col, 0..) |*v, k| v.* = s15At(x[8 + 4 * k ..][0..4]);
    }
    const colorants = Mat3.fromColumns(columns[0], columns[1], columns[2]);
    var r: Read = .{ .rgb = .{ .colorants = colorants, .curves = undefined }, .description = &.{}, .tables = @splat(&.{}) };
    errdefer {
        for (r.tables) |t| gpa.free(t);
    }
    for (found.trc, 0..) |element, c| {
        r.rgb.curves[c] = try curveOf(gpa, element.?, &r.tables[c]);
    }
    if (r.rgb.toDevice() == null) return error.InvalidProfile;
    r.description = try describe(gpa, found.desc);
    return r;
}

fn s15At(p: *const [4]u8) f64 {
    return @as(f64, @floatFromInt(std.mem.readInt(i32, p, .big))) / 65536;
}

/// A `curv` or `para` element as a curve; a table goes into `table` (owned).
fn curveOf(gpa: Allocator, e: []const u8, table: *[]u16) ReadError!profile.Curve {
    if (e.len < 12) return error.InvalidProfile;
    if (std.mem.eql(u8, e[0..4], "curv")) {
        const n = std.mem.readInt(u32, e[8..12], .big);
        if (n > max_table or 12 + @as(u64, n) * 2 > e.len) return error.InvalidProfile;
        if (n == 0) return .{ .para = .{ .g = 1 } };
        if (n == 1) {
            const g = @as(f64, @floatFromInt(std.mem.readInt(u16, e[12..14], .big))) / 256;
            if (!(g > 0)) return error.InvalidProfile;
            return .{ .para = .{ .g = g } };
        }
        const t = try gpa.alloc(u16, n);
        for (t, 0..) |*v, i| v.* = std.mem.readInt(u16, e[12 + 2 * i ..][0..2], .big);
        table.* = t;
        return .{ .table = t };
    }
    if (!std.mem.eql(u8, e[0..4], "para")) return error.InvalidProfile;
    const kind = std.mem.readInt(u16, e[8..10], .big);
    if (kind > 4) return error.InvalidProfile;
    const n = paramCount(kind);
    if (e.len < 12 + 4 * n) return error.InvalidProfile;
    var v: [7]f64 = @splat(0);
    for (v[0..n], 0..) |*x, i| x.* = s15At(e[12 + 4 * i ..][0..4]);
    const g = v[0];
    if (!(g > 0 and g < 64)) return error.InvalidProfile;
    if (kind != 0 and v[1] == 0) return error.InvalidProfile;
    return .{ .para = switch (kind) {
        0 => .{ .g = g },
        1 => .{ .g = g, .a = v[1], .b = v[2], .d = -v[2] / v[1] },
        2 => .{ .g = g, .a = v[1], .b = v[2], .d = -v[2] / v[1], .e = v[3], .f = v[3] },
        3 => .{ .g = g, .a = v[1], .b = v[2], .c = v[3], .d = v[4] },
        else => .{ .g = g, .a = v[1], .b = v[2], .c = v[3], .d = v[4], .e = v[5], .f = v[6] },
    } };
}

/// The description element (`desc` in version 2, `mluc` in 4) as a plain name, owned.
fn describe(gpa: Allocator, e: ?[]const u8) Allocator.Error![]u8 {
    var buf: [79]u8 = undefined;
    var len: usize = 0;
    if (e) |d| if (d.len >= 12) {
        if (std.mem.eql(u8, d[0..4], "desc")) {
            const n = std.mem.readInt(u32, d[8..12], .big);
            const last = @min(d.len, 12 + @as(u64, n));
            for (d[12..last]) |ch| len = plain(&buf, len, ch);
        } else if (std.mem.eql(u8, d[0..4], "mluc") and d.len >= 28) {
            const strlen = std.mem.readInt(u32, d[20..24], .big);
            const at = std.mem.readInt(u32, d[24..28], .big);
            if (@as(u64, at) + strlen <= d.len) {
                var i: usize = 0;
                while (i + 1 < strlen) : (i += 2) {
                    const u = std.mem.readInt(u16, d[at + i ..][0..2], .big);
                    len = plain(&buf, len, if (u < 128) @intCast(u) else '?');
                }
            }
        }
    };
    // No space at the end.
    while (len > 0 and buf[len - 1] == ' ') len -= 1;
    return gpa.dupe(u8, if (len == 0) "ICC profile" else buf[0..len]);
}

/// `ch` appended to `buf[0..len]` the way a PNG name allows: printable ASCII, no space first
/// or after another; the new length.
fn plain(buf: *[79]u8, len: usize, ch: u8) usize {
    if (len == buf.len or ch == 0) return len;
    const c: u8 = if (ch < 32 or ch > 126) ' ' else ch;
    if (c == ' ' and (len == 0 or buf[len - 1] == ' ')) return len;
    buf[len] = c;
    return len + 1;
}

test {
    _ = @import("tests/icc_test.zig");
}
