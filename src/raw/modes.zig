//! The camera's computational modes, as its maker note records them: a picture made in the
//! camera from several exposures (High Res, Live ND/GND, HDR, focus stacking, live
//! composite), and the series a file belongs to (a bracket, a burst), with the grouping of a
//! folder's files into those series.

const std = @import("std");
const Tiff = @import("Tiff.zig");
const olympus = @import("olympus.zig");
const panasonic = @import("panasonic.zig");
const Metadata = @import("Metadata.zig");
const pentax = @import("pentax.zig");
const dng = @import("dng.zig");

/// A picture the camera made from several exposures.
pub const Stack = struct {
    kind: Kind,
    /// Strength of a Live ND/GND, range of a Panasonic HDR, in stops.
    stops: ?u8 = null,
    /// Exposures merged (live composite, live time, focus stacking).
    frames: ?u32 = null,
    /// Olympus's HDR1 or HDR2.
    variant: ?u8 = null,

    pub const Kind = enum {
        high_res,
        high_res_tripod,
        high_res_handheld,
        live_nd,
        live_gnd,
        live_composite,
        live_time,
        hdr,
        focus_stack,
        multiple_exposure,
        /// The file holds several frames and only the first is developed: Pentax's four, each a
        /// photosite apart; Fujifilm's EXR and SR sensors' two.
        pixel_shift,
        two_frames,
    };
};

/// What a bracket varies from frame to frame.
pub const Setting = enum { exposure, white_balance, flash, focus, iso, aperture };

/// A file's place in a series of frames shot together.
pub const Series = struct {
    kind: Kind,
    /// What a bracket varies; empty for a burst, or when the camera does not say.
    varies: std.EnumSet(Setting) = .empty,
    /// The frame's number, 1 the first; null when not recorded.
    shot: ?u32 = null,
    /// Frames in the series, when recorded.
    of: ?u32 = null,

    pub const Kind = enum { bracket, burst, pro_capture };
};

pub const Mode = struct {
    stack: ?Stack = null,
    series: ?Series = null,

    pub fn any(m: Mode) bool {
        return m.stack != null or m.series != null;
    }
};

/// The modes of the file whose metadata is `m`.
pub fn of(m: Metadata) Mode {
    if (m.olympus_note) |n| return fromOlympus(n);
    if (m.panasonic_note) |n| return fromPanasonic(n);
    if (m.raf) |r| return if (r.hasSecondFrame()) .{ .stack = .{ .kind = .two_frames, .frames = 2 } } else .{};
    if (pentax.note(m)) |n| if (pentax.pixelShift(n) and holdsMosaic(m)) return .{ .stack = .{ .kind = .pixel_shift, .frames = 4 } };
    return .{};
}

/// Whether the sensor data is the camera's own: a converter's DNG may keep the maker note of a photo
/// whose frames it has merged.
fn holdsMosaic(m: Metadata) bool {
    if (m.ifd0.find(Tiff.tag.dng_version) == null) return true;
    return (dng.open(m.tiff, null) catch return false).cfa != null;
}

/// From an Olympus / OM System maker note's CameraSettings: StackedImage and DriveMode.
pub fn fromOlympus(note: olympus.MakerNote) Mode {
    const T = olympus.tag.camera_settings;
    const cs = note.sub(olympus.tag.main.camera_settings) orelse return .{};
    var mode: Mode = .{};
    if (cs.ints(T.stacked_image, 2)) |v| if (v.len() == 2) {
        mode.stack = olympusStack(v.get(0), v.get(1));
    };
    if (cs.ints(T.drive_mode, 8)) |v| {
        var d: [8]u64 = @splat(0);
        for (0..v.len()) |k| d[k] = v.get(k);
        mode.series = olympusSeries(d[0..v.len()]);
    }
    return mode;
}

/// StackedImage: a kind and a count (frames, or the ND filter's factor).
fn olympusStack(kind: u64, n: u64) ?Stack {
    return switch (kind) {
        1 => .{ .kind = .live_composite, .frames = frames(n) },
        3 => .{ .kind = .live_nd, .stops = stops(n) orelse return null },
        4 => .{ .kind = .live_time, .frames = frames(n) },
        5 => .{ .kind = .hdr, .variant = 1 },
        6 => .{ .kind = .hdr, .variant = 2 },
        8 => .{ .kind = .high_res_tripod },
        9 => .{ .kind = .focus_stack, .frames = frames(n) },
        11 => .{ .kind = .high_res_handheld },
        13 => .{ .kind = .live_gnd, .stops = stops(n) orelse return null },
        else => null,
    };
}

/// DriveMode: mode, shot number, bracket bits, (unknown), shutter, shooting mode (newer
/// bodies).
fn olympusSeries(d: []const u64) ?Series {
    if (d.len == 0) return null;
    const shot: ?u32 = if (d.len > 1 and d[1] > 0) std.math.cast(u32, d[1]) else null;
    if (d[0] == 5) {
        var s: Series = .{ .kind = .bracket, .shot = shot };
        const bits = if (d.len > 2) d[2] else 0;
        const by_bit = [_]?Setting{ .exposure, .white_balance, .flash, .focus, .iso, .exposure, .focus };
        for (by_bit, 0..) |setting, k| if (bits & (@as(u64, 1) << @intCast(k)) != 0) {
            if (setting) |x| s.varies.insert(x);
        };
        return s;
    }
    if (d.len >= 6 and d[5] != 0) return switch (d[5]) {
        // Sequential L, H, plain, SH1, SH2, with each shutter.
        0x02, 0x03, 0x07, 0x12, 0x13, 0x17, 0x22, 0x23, 0x27, 0x28, 0x29 => .{ .kind = .burst, .shot = shot },
        0x41, 0x42, 0x43, 0x48, 0x49 => .{ .kind = .pro_capture, .shot = shot },
        else => null,
    };
    return switch (d[0]) {
        1 => .{ .kind = .burst, .shot = shot },
        2 => .{ .kind = .bracket, .varies = .initOne(.exposure), .shot = shot },
        3 => .{ .kind = .bracket, .varies = .initOne(.white_balance), .shot = shot },
        4 => .{ .kind = .bracket, .varies = .initMany(&.{ .exposure, .white_balance }), .shot = shot },
        else => null,
    };
}

/// From a Panasonic maker note.
pub fn fromPanasonic(note: Tiff.Ifd) Mode {
    const T = panasonic.tag;
    var mode: Mode = .{};
    if (note.int(T.video_burst_mode) == 0x1001) mode.stack = .{ .kind = .high_res };
    if (note.int(T.multi_exposure) == 2) mode.stack = .{ .kind = .multiple_exposure };
    if (note.int(T.hdr)) |v| if (v != 0) {
        // 100 a stop; 0x8000 marks an automatic range.
        mode.stack = .{ .kind = .hdr, .stops = std.math.cast(u8, (v & 0x7FFF) / 100) };
        if (mode.stack.?.stops == 0) mode.stack.?.stops = null;
    };
    const shot: ?u32 = if (note.int(T.sequence_number)) |n| (if (n > 0) std.math.cast(u32, n) else null) else null;
    const burst = note.int(T.burst_mode) orelse return mode;
    var s: Series = switch (burst) {
        1, 4, 17 => .{ .kind = .burst },
        2 => .{ .kind = .bracket, .varies = .initOne(.exposure) },
        3 => .{ .kind = .bracket, .varies = .initOne(.focus) },
        8 => .{ .kind = .bracket, .varies = .initOne(.white_balance) },
        18 => .{ .kind = .bracket, .varies = .initOne(.aperture) },
        else => return mode,
    };
    s.shot = shot;
    if (burst == 2) if (note.int(T.bracket_settings)) |b| {
        s.of = switch (b) {
            1, 2 => 3,
            3, 4 => 5,
            5, 6 => 7,
            else => null,
        };
    };
    mode.series = s;
    return mode;
}

fn frames(n: u64) ?u32 {
    return if (n == 0) null else std.math.cast(u32, n);
}

/// The stops of an ND factor (2, 4, 8, …).
fn stops(factor: u64) ?u8 {
    if (factor < 2 or factor > 1 << 20 or !std.math.isPowerOfTwo(factor)) return null;
    return @intCast(std.math.log2_int(u64, factor));
}

// --- Series ---------------------------------------------------------------------------------

/// What grouping needs of one file.
pub const Shot = struct {
    series: ?Series,
    /// Whatever tells two bodies apart (model and serial number).
    camera: []const u8 = "",
    /// When it was taken, in seconds (`secondsOf`); null when not known.
    time: ?i64 = null,
    /// The exposure, in seconds.
    exposure_s: f64 = 0,
};

/// Seconds allowed between frames of one series, beyond the exposure: the camera's pace (a
/// burst) or a refocus and a meter (a bracket).
pub const burst_gap_s = 2;
pub const bracket_gap_s = 10;

/// Whether `next`, the file after `prev` in shooting order, carries on `prev`'s series.
pub fn continues(prev: Shot, next: Shot) bool {
    const a = prev.series orelse return false;
    const b = next.series orelse return false;
    if (a.kind != b.kind or !a.varies.eql(b.varies)) return false;
    if (!std.mem.eql(u8, prev.camera, next.camera)) return false;
    if (b.shot) |n| {
        if (n <= 1) return false;
        if (a.shot) |m| if (n != m +| 1) return false;
    }
    if (a.of) |x| if (b.of) |y| if (x != y) return false;
    if (a.of) |x| if (a.shot) |m| if (m >= x) return false;
    if (prev.time) |t0| if (next.time) |t1| {
        const slack: f64 = if (a.kind == .bracket) bracket_gap_s else burst_gap_s;
        const gap: f64 = @floatFromInt(t1 -| t0);
        if (gap < 0 or gap > slack + @max(prev.exposure_s, 0)) return false;
    };
    return true;
}

/// Groups `shots`, in shooting order: `first[i]` is the index of the first file of `i`'s
/// series, `i` itself when it starts one or is in none.
pub fn group(shots: []const Shot, first: []usize) void {
    std.debug.assert(first.len == shots.len);
    for (shots, 0..) |s, i| {
        first[i] = if (i > 0 and continues(shots[i - 1], s)) first[i - 1] else i;
    }
}

/// "YYYY:MM:DD HH:MM:SS" (EXIF's date) as seconds since 1970 in the camera's clock; null when
/// it is not such a date.
pub fn secondsOf(text: []const u8) ?i64 {
    if (text.len < 19) return null;
    const t = text[0..19];
    for (t, 0..) |c, k| switch (k) {
        4, 7 => if (c != ':' and c != '-') return null,
        10 => if (c != ' ' and c != 'T') return null,
        13, 16 => if (c != ':') return null,
        else => if (!std.ascii.isDigit(c)) return null,
    };
    const num = struct {
        fn of(s: []const u8) i64 {
            var v: i64 = 0;
            for (s) |c| v = v * 10 + (c - '0');
            return v;
        }
    }.of;
    const y = num(t[0..4]);
    const mo = num(t[5..7]);
    const d = num(t[8..10]);
    const h = num(t[11..13]);
    const mi = num(t[14..16]);
    const s = num(t[17..19]);
    if (y == 0 or mo < 1 or mo > 12 or d < 1 or d > 31 or h > 23 or mi > 59 or s > 60) return null;
    // Days from the civil date (proleptic Gregorian).
    const yy = if (mo <= 2) y - 1 else y;
    const era = @divFloor(yy, 400);
    const yoe = yy - era * 400;
    const mp = @mod(mo + 9, 12);
    const doy = @divFloor(153 * mp + 2, 5) + d - 1;
    const doe = yoe * 365 + @divFloor(yoe, 4) - @divFloor(yoe, 100) + doy;
    const days = era * 146097 + doe - 719468;
    return days * 86400 + h * 3600 + mi * 60 + s;
}

test {
    _ = @import("tests/modes_test.zig");
}
