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
    return assemble(gpa, .{ .class = "mntr", .space = "RGB ", .pcs = "XYZ " }, tags[0..n], data.written());
}

const Kind = struct { class: *const [4]u8, space: *const [4]u8, pcs: *const [4]u8 };

/// The profile: header, tag table and tag data (laid out for `tags.len` entries), its ID set.
fn assemble(gpa: Allocator, kind: Kind, tags: []const Tag, data: []const u8) Allocator.Error![]u8 {
    const base: u32 = header_size + 4 + 12 * @as(u32, @intCast(tags.len));
    const total: u32 = base + @as(u32, @intCast(data.len));
    const out = try gpa.alloc(u8, total);
    errdefer gpa.free(out);
    @memset(out[0..base], 0);
    std.mem.writeInt(u32, out[0..4], total, .big);
    std.mem.writeInt(u32, out[8..12], 0x04400000, .big);
    out[12..16].* = kind.class.*;
    out[16..20].* = kind.space.*;
    out[20..24].* = kind.pcs.*;
    // 2026-12-13 00:00:00: the day this writer was made, for every profile.
    for ([6]u16{ 2026, 12, 13, 0, 0, 0 }, 0..) |v, i| std.mem.writeInt(u16, out[24 + 2 * i ..][0..2], v, .big);
    out[36..40].* = "acsp".*;
    for (d50_words, 0..) |v, i| std.mem.writeInt(i32, out[68 + 4 * i ..][0..4], v, .big);
    std.mem.writeInt(u32, out[header_size..][0..4], @intCast(tags.len), .big);
    for (tags, 0..) |t, i| {
        const e = out[header_size + 4 + 12 * i ..][0..12];
        e[0..4].* = t.sig;
        std.mem.writeInt(u32, e[4..8], t.offset, .big);
        std.mem.writeInt(u32, e[8..12], t.size, .big);
    }
    @memcpy(out[base..], data);
    // The profile ID: MD5 of the whole with the flags, the intent and the ID itself zero (they
    // are zero already).
    var id: [16]u8 = undefined;
    std.crypto.hash.Md5.hash(out, &id, .{});
    out[84..100].* = id;
    return out;
}

/// What `writePrinter` needs: the press's grids and its paper.
pub const Printer = struct {
    /// Shown by viewers: plain ASCII.
    description: []const u8,
    /// The paper's XYZ under D50.
    media_white: core.color.Xyz,
    tables: *const core.press.Tables,
};

/// The CMYK output profile of `p` (ICC.1 v4.4, Lab connection, lut16 tables: A2B0/1 and
/// B2A0/1, intent 2 as 0, the gamut tag), a new slice the caller frees; the same press gives the
/// same file.
pub fn writePrinter(gpa: Allocator, p: Printer) Allocator.Error![]u8 {
    var data: std.Io.Writer.Allocating = .init(gpa);
    defer data.deinit();
    var tags: [10]Tag = undefined;
    return writePrinterTags(gpa, p, &tags, &data) catch |err| switch (err) {
        error.OutOfMemory, error.WriteFailed => return error.OutOfMemory,
    };
}

fn writePrinterTags(gpa: Allocator, p: Printer, tags: *[10]Tag, data: *std.Io.Writer.Allocating) (Allocator.Error || std.Io.Writer.Error)![]u8 {
    var n: usize = 0;
    const base: u32 = header_size + 4 + 12 * 10;
    const w = &data.writer;
    var at = begin(data);
    try mluc(w, p.description);
    try end(data, tags, &n, at, &.{"desc"}, base);
    at = begin(data);
    try mluc(w, copyright);
    try end(data, tags, &n, at, &.{"cprt"}, base);
    at = begin(data);
    try w.writeAll("XYZ \x00\x00\x00\x00");
    for (p.media_white) |v| try w.writeInt(i32, fixed(v), .big);
    try end(data, tags, &n, at, &.{"wtpt"}, base);
    const t = p.tables;
    const grids = [_]struct { grid: core.press.Grid, sigs: []const *const [4]u8 }{
        .{ .grid = t.a2b0, .sigs = &.{ "A2B0", "A2B2" } },
        .{ .grid = t.a2b1, .sigs = &.{"A2B1"} },
        .{ .grid = t.b2a0, .sigs = &.{ "B2A0", "B2A2" } },
        .{ .grid = t.b2a1, .sigs = &.{"B2A1"} },
        .{ .grid = t.gamut, .sigs = &.{"gamt"} },
    };
    for (grids) |g| {
        at = begin(data);
        try lut16(w, g.grid);
        try end(data, tags, &n, at, g.sigs, base);
    }
    std.debug.assert(base == header_size + 4 + 12 * n);
    return assemble(gpa, .{ .class = "prtr", .space = "CMYK", .pcs = "Lab " }, tags[0..n], data.written());
}

/// `g` as a lut16Type: identity matrix and curves (two entries each), then the grid.
fn lut16(w: *std.Io.Writer, g: core.press.Grid) std.Io.Writer.Error!void {
    try w.writeAll("mft2\x00\x00\x00\x00");
    try w.writeAll(&.{ g.inputs, g.outputs, g.points, 0 });
    for (0..3) |r| for (0..3) |c| try w.writeInt(i32, if (r == c) 0x10000 else 0, .big);
    try w.writeInt(u16, 2, .big);
    try w.writeInt(u16, 2, .big);
    for (0..g.inputs) |_| {
        try w.writeInt(u16, 0, .big);
        try w.writeInt(u16, 65535, .big);
    }
    for (g.data) |v| try w.writeInt(u16, v, .big);
    for (0..g.outputs) |_| {
        try w.writeInt(u16, 0, .big);
        try w.writeInt(u16, 65535, .big);
    }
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
    /// A device space other than RGB and CMYK (grey, multi-ink).
    UnsupportedSpace,
    /// No table from the connection space to the device (B2A0 or B2A1).
    NoOutputTable,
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
    // Untrusted bytes: checked in every build.
    @setRuntimeSafety(true);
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
    // Untrusted bytes: checked in every build.
    @setRuntimeSafety(true);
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

// --- Lookup tables ----------------------------------------------------------------------

const lut = core.lut;

/// The most samples a table's grid may hold.
pub const max_grid_samples = 1 << 22;
/// The most entries of a lut16's curves.
const max_lut16_entries = 4096;

/// A profile's way to its device, read: everything lives in `arena`.
pub const Device = struct {
    arena: std.heap.ArenaAllocator,
    output: lut.Output,
    /// As `Read.description`.
    description: []u8,

    pub fn deinit(d: *Device) void {
        d.arena.deinit();
        d.* = undefined;
    }
};

/// Reads the tables of the RGB or CMYK output profile in `bytes` (untrusted): its perceptual
/// table to the device (else the colorimetric one), and the way back of the same intent.
pub fn readDevice(gpa: Allocator, bytes: []const u8) ReadError!Device {
    if (bytes.len < header_size + 4 or bytes.len > max_size) return error.InvalidProfile;
    const size = std.mem.readInt(u32, bytes[0..4], .big);
    if (size < header_size + 4 or size > bytes.len) return error.InvalidProfile;
    const b = bytes[0..size];
    if (!std.mem.eql(u8, b[36..40], "acsp")) return error.InvalidProfile;
    const class = b[12..16];
    if (!(std.mem.eql(u8, class, "mntr") or std.mem.eql(u8, class, "prtr") or std.mem.eql(u8, class, "spac"))) return error.NotOutput;
    const channels: u8 = if (std.mem.eql(u8, b[16..20], "RGB ")) 3 else if (std.mem.eql(u8, b[16..20], "CMYK")) 4 else return error.UnsupportedSpace;
    const lab = std.mem.eql(u8, b[20..24], "Lab ");
    if (!lab and !std.mem.eql(u8, b[20..24], "XYZ ")) return error.InvalidProfile;

    const count = std.mem.readInt(u32, b[header_size..][0..4], .big);
    if (count > max_tags or header_size + 4 + @as(u64, count) * 12 > size) return error.InvalidProfile;
    const sigs = [_]*const [4]u8{ "B2A0", "B2A1", "A2B0", "A2B1", "desc" };
    var found: [sigs.len]?[]const u8 = @splat(null);
    for (0..count) |i| {
        const e = b[header_size + 4 + 12 * i ..][0..12];
        const offset = std.mem.readInt(u32, e[4..8], .big);
        const len = std.mem.readInt(u32, e[8..12], .big);
        if (@as(u64, offset) + len > size or len < 8) return error.InvalidProfile;
        for (sigs, &found) |sig, *f| if (std.mem.eql(u8, e[0..4], sig)) {
            f.* = b[offset..][0..len];
        };
    }
    const perceptual = found[0] != null;
    const to = found[0] orelse found[1] orelse return error.NoOutputTable;
    const back = if (perceptual) found[2] orelse found[3] else found[3] orelse found[2];

    var d: Device = .{ .arena = .init(gpa), .output = undefined, .description = &.{} };
    errdefer d.arena.deinit();
    const a = d.arena.allocator();
    const forward = try lutOf(a, to, 3, channels, .pcs_in, lab);
    d.output = .{ .channels = channels, .to_device = forward.lut, .to_pcs = forward.pcs, .perceptual_v4 = perceptual and b[8] >= 4 };
    if (back) |e| {
        const r = try lutOf(a, e, channels, 3, .pcs_out, lab);
        d.output.from_device = r.lut;
        d.output.from_pcs = r.pcs;
    }
    d.description = try describe(a, found[4]);
    return d;
}

const Side = enum { pcs_in, pcs_out };
const Parsed = struct { lut: lut.Lut, pcs: lut.Pcs };

/// A lut8, lut16, lutAtoB or lutBtoA element from `inputs` to `outputs` channels; the
/// connection space is on side `side`, Lab when `lab` (else XYZ).
fn lutOf(a: Allocator, e: []const u8, inputs: u8, outputs: u8, side: Side, lab: bool) ReadError!Parsed {
    if (e.len < 32) return error.InvalidProfile;
    const kind = e[0..4];
    if (e[8] != inputs or e[9] != outputs) return error.InvalidProfile;
    if (std.mem.eql(u8, kind, "mft1") or std.mem.eql(u8, kind, "mft2")) {
        const wide = kind[3] == '2';
        const pcs: lut.Pcs = if (!lab) .xyz else if (wide) .lab_legacy else .lab;
        return .{ .lut = try lutMft(a, e, inputs, outputs, wide, side == .pcs_in and !lab), .pcs = pcs };
    }
    if ((std.mem.eql(u8, kind, "mAB ") and side == .pcs_out) or (std.mem.eql(u8, kind, "mBA ") and side == .pcs_in)) {
        return .{ .lut = try lutMab(a, e, inputs, outputs, side == .pcs_out), .pcs = if (lab) .lab else .xyz };
    }
    return error.InvalidProfile;
}

fn lutMft(a: Allocator, e: []const u8, inputs: u8, outputs: u8, wide: bool, matrix_used: bool) ReadError!lut.Lut {
    const points = e[10];
    if (points < 2) return error.InvalidProfile;
    var grid: [lut.max_channels]u8 = @splat(0);
    for (grid[0..inputs]) |*g| g.* = points;
    const samples = lut.Clut.samples(inputs, outputs, grid);
    if (samples > max_grid_samples) return error.InvalidProfile;
    var n: u64 = 256;
    var m: u64 = 256;
    var at: u64 = 48;
    if (wide) {
        if (e.len < 52) return error.InvalidProfile;
        n = std.mem.readInt(u16, e[48..50], .big);
        m = std.mem.readInt(u16, e[50..52], .big);
        if (n < 2 or m < 2 or n > max_lut16_entries or m > max_lut16_entries) return error.InvalidProfile;
        at = 52;
    }
    const step: u64 = if (wide) 2 else 1;
    if (at + (inputs * n + samples + outputs * m) * step > e.len) return error.InvalidProfile;

    var stages: [4]lut.Stage = undefined;
    var count: usize = 0;
    if (matrix_used) {
        var mx: lut.Matrix = .{ .m = undefined };
        var identity = true;
        for (0..3) |r| for (0..3) |c| {
            mx.m[r][c] = s15At(e[12 + 4 * (3 * r + c) ..][0..4]);
            if (mx.m[r][c] != @as(f64, if (r == c) 1 else 0)) identity = false;
        };
        if (!identity) {
            stages[count] = .{ .matrix = mx };
            count += 1;
        }
    }
    const word = struct {
        fn f(bytes: []const u8, pos: u64, w: bool) u16 {
            const p: usize = @intCast(pos);
            return if (w) std.mem.readInt(u16, bytes[p..][0..2], .big) else @as(u16, bytes[p]) * 257;
        }
    }.f;
    stages[count] = .{ .curves = try tablesAt(a, e, at, inputs, n, wide) };
    count += 1;
    at += inputs * n * step;
    const data = try a.alloc(f32, @intCast(samples));
    for (data, 0..) |*v, i| v.* = @as(f32, @floatFromInt(word(e, at + i * step, wide))) / 65535;
    stages[count] = .{ .clut = .{ .inputs = inputs, .outputs = outputs, .grid = grid, .data = data } };
    count += 1;
    at += samples * step;
    stages[count] = .{ .curves = try tablesAt(a, e, at, outputs, m, wide) };
    count += 1;
    return .{ .inputs = inputs, .outputs = outputs, .stages = try a.dupe(lut.Stage, stages[0..count]) };
}

/// `channels` curves of `entries` samples each from `at`, as tables.
fn tablesAt(a: Allocator, e: []const u8, at: u64, channels: u8, entries: u64, wide: bool) Allocator.Error![]profile.Curve {
    const curves = try a.alloc(profile.Curve, channels);
    for (curves, 0..) |*c, k| {
        const t = try a.alloc(u16, @intCast(entries));
        for (t, 0..) |*v, i| {
            const pos: usize = @intCast(at + (k * entries + i) * @as(u64, if (wide) 2 else 1));
            v.* = if (wide) std.mem.readInt(u16, e[pos..][0..2], .big) else @as(u16, e[pos]) * 257;
        }
        c.* = .{ .table = t };
    }
    return curves;
}

/// lutAtoB (`a_to_b`: A curves, grid, M curves, matrix, B curves) or lutBtoA (the reverse).
fn lutMab(a: Allocator, e: []const u8, inputs: u8, outputs: u8, a_to_b: bool) ReadError!lut.Lut {
    const off = struct {
        fn f(x: []const u8, k: usize) u32 {
            return std.mem.readInt(u32, x[12 + 4 * k ..][0..4], .big);
        }
    };
    const b_at = off.f(e, 0);
    const matrix_at = off.f(e, 1);
    const m_at = off.f(e, 2);
    const clut_at = off.f(e, 3);
    const a_at = off.f(e, 4);
    if (b_at == 0) return error.InvalidProfile;
    if (clut_at == 0 and inputs != outputs) return error.InvalidProfile;
    // Channels where the matrix and M curves sit: the PCS side's 3.
    if ((matrix_at != 0 or m_at != 0) and (if (a_to_b) outputs else inputs) != 3) return error.InvalidProfile;
    var stages: [5]lut.Stage = undefined;
    var n: usize = 0;
    if (a_to_b) {
        if (a_at != 0) {
            stages[n] = .{ .curves = try curvesAt(a, e, a_at, inputs) };
            n += 1;
        }
        if (clut_at != 0) {
            stages[n] = .{ .clut = try clutAt(a, e, clut_at, inputs, outputs) };
            n += 1;
        }
        if (m_at != 0) {
            stages[n] = .{ .curves = try curvesAt(a, e, m_at, outputs) };
            n += 1;
        }
        if (matrix_at != 0) {
            stages[n] = .{ .matrix = try matrixAt(e, matrix_at) };
            n += 1;
        }
        stages[n] = .{ .curves = try curvesAt(a, e, b_at, outputs) };
        n += 1;
    } else {
        stages[n] = .{ .curves = try curvesAt(a, e, b_at, inputs) };
        n += 1;
        if (matrix_at != 0) {
            stages[n] = .{ .matrix = try matrixAt(e, matrix_at) };
            n += 1;
        }
        if (m_at != 0) {
            stages[n] = .{ .curves = try curvesAt(a, e, m_at, inputs) };
            n += 1;
        }
        if (clut_at != 0) {
            stages[n] = .{ .clut = try clutAt(a, e, clut_at, inputs, outputs) };
            n += 1;
        }
        if (a_at != 0) {
            stages[n] = .{ .curves = try curvesAt(a, e, a_at, outputs) };
            n += 1;
        }
    }
    return .{ .inputs = inputs, .outputs = outputs, .stages = try a.dupe(lut.Stage, stages[0..n]) };
}

/// `count` curve elements one after the other from `at`, each padded to 4 bytes.
fn curvesAt(a: Allocator, e: []const u8, at: u32, count: u8) ReadError![]profile.Curve {
    const curves = try a.alloc(profile.Curve, count);
    var pos: u64 = at;
    for (curves) |*c| {
        if (pos + 12 > e.len) return error.InvalidProfile;
        const p: usize = @intCast(pos);
        var len: u64 = 0;
        if (std.mem.eql(u8, e[p..][0..4], "curv")) {
            len = 12 + 2 * @as(u64, std.mem.readInt(u32, e[p + 8 ..][0..4], .big));
        } else if (std.mem.eql(u8, e[p..][0..4], "para")) {
            const kind = std.mem.readInt(u16, e[p + 8 ..][0..2], .big);
            if (kind > 4) return error.InvalidProfile;
            len = 12 + 4 * @as(u64, paramCount(kind));
        } else return error.InvalidProfile;
        if (pos + len > e.len) return error.InvalidProfile;
        var table: []u16 = &.{};
        c.* = try curveOf(a, e[p..][0..@intCast(len)], &table);
        pos += (len + 3) / 4 * 4;
    }
    return curves;
}

fn matrixAt(e: []const u8, at: u32) ReadError!lut.Matrix {
    if (@as(u64, at) + 48 > e.len) return error.InvalidProfile;
    var m: lut.Matrix = .{ .m = undefined };
    for (0..3) |r| for (0..3) |c| {
        m.m[r][c] = s15At(e[at + 4 * (3 * r + c) ..][0..4]);
    };
    for (&m.offset, 0..) |*o, r| o.* = s15At(e[at + 36 + 4 * r ..][0..4]);
    return m;
}

fn clutAt(a: Allocator, e: []const u8, at: u32, inputs: u8, outputs: u8) ReadError!lut.Clut {
    if (@as(u64, at) + 20 > e.len) return error.InvalidProfile;
    var grid: [lut.max_channels]u8 = @splat(0);
    for (grid[0..inputs], 0..) |*g, k| {
        g.* = e[at + k];
        if (g.* < 2) return error.InvalidProfile;
    }
    const precision = e[at + 16];
    if (precision != 1 and precision != 2) return error.InvalidProfile;
    const samples = lut.Clut.samples(inputs, outputs, grid);
    if (samples > max_grid_samples or at + 20 + samples * precision > e.len) return error.InvalidProfile;
    const data = try a.alloc(f32, @intCast(samples));
    const from = at + 20;
    for (data, 0..) |*v, i| {
        const w: u16 = if (precision == 2) std.mem.readInt(u16, e[from + 2 * i ..][0..2], .big) else @as(u16, e[from + i]) * 257;
        v.* = @as(f32, @floatFromInt(w)) / 65535;
    }
    return .{ .inputs = inputs, .outputs = outputs, .grid = grid, .data = data };
}

/// The description element (`desc` in version 2, `mluc` in 4) as a plain name, owned.
fn describe(gpa: Allocator, e: ?[]const u8) Allocator.Error![]u8 {
    // Untrusted bytes: checked in every build.
    @setRuntimeSafety(true);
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
