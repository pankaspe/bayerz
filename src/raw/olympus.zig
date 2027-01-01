//! Olympus and OM System maker notes: a header, then IFDs (main, Equipment, CameraSettings,
//! RawDevelopment, ImageProcessing, FocusInfo). Three layouts:
//!
//! - "OM SYSTEM\0\0\0" + byte order + version: IFD at 16, offsets from the note's start.
//! - "OLYMPUS\0" + byte order + version: IFD at 12, offsets from the note's start.
//! - "OLYMP\0" + version (old cameras): IFD at 8, offsets from the file's TIFF header.

const std = @import("std");
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const Tiff = @import("Tiff.zig");
const Exif = @import("Exif.zig");
const SensorImage = @import("SensorImage.zig");
const WhitePreset = SensorImage.WhitePreset;

/// Which header a maker note has.
pub const Style = enum { om_system, olympus, olympus_old };

/// Why a maker note could not be read.
pub const Error = error{ NotOlympus, InvalidMakerNote, InvalidIfd };

/// An opened maker note.
pub const MakerNote = struct {
    style: Style,
    /// The container of the note's IFDs.
    tiff: Tiff,
    /// Where `tiff`'s offset 0 is in the file's container.
    base: u64,
    main: Tiff.Ifd,

    /// The sub-IFD a main-IFD tag (`tag.main.equipment`, ...) points to, when readable.
    pub fn sub(m: MakerNote, t: u16) ?Tiff.Ifd {
        const offsets = m.main.pointers(m.main.find(t) orelse return null, 1) orelse return null;
        return m.tiff.ifd(offsets.get(0), null) catch null;
    }

    /// The values Bayerz uses, each null when missing or malformed.
    pub fn summary(m: MakerNote) Summary {
        var s: Summary = .{};
        if (m.sub(tag.main.equipment)) |eq| {
            s.serial_number = eq.text(tag.equipment.serial_number, Exif.max_text);
            s.lens_model = eq.text(tag.equipment.lens_model, Exif.max_text);
            s.lens_serial_number = eq.text(tag.equipment.lens_serial_number, Exif.max_text);
        }
        // Old bodies (E-10, E-20) give their black levels, white balance and depth in the main IFD
        // only; the ImageProcessing values, read after, win.
        if (m.main.ints(tag.main.black_level, 4)) |v| {
            if (v.len() == 4) s.black_levels = .{ v.get(0), v.get(1), v.get(2), v.get(3) };
        }
        if (m.main.int(tag.main.red_balance)) |r| if (m.main.int(tag.main.blue_balance)) |b| {
            s.wb_rb_levels = .{ r, b };
        };
        s.valid_bits = m.main.int(tag.main.valid_bits);
        if (m.sub(tag.main.image_processing)) |ip| {
            const T = tag.image_processing;
            if (ip.ints(T.wb_rb_levels, 4)) |v| {
                if (v.len() >= 2) s.wb_rb_levels = .{ v.get(0), v.get(1) };
            }
            // The camera's presets: sunny 5300 K, cloudy 6000 K, shade 7500 K, incandescent
            // 3000 K, fluorescent 4000 K.
            const presets = [_]struct { WhitePreset, u16 }{
                .{ .daylight, T.wb_rb_levels_5300k },
                .{ .cloudy, T.wb_rb_levels_6000k },
                .{ .shade, T.wb_rb_levels_7500k },
                .{ .tungsten, T.wb_rb_levels_3000k },
                .{ .fluorescent, T.wb_rb_levels_4000k },
            };
            for (presets) |p| if (ip.ints(p[1], 4)) |v| {
                if (v.len() >= 2) s.wb_presets[@backingInt(p[0])] = .{ v.get(0), v.get(1) };
            };
            if (ip.ints(T.black_level2, 4)) |v| {
                if (v.len() == 4) s.black_levels = .{ v.get(0), v.get(1), v.get(2), v.get(3) };
            }
            if (ip.ints(T.black_level_14bit, 4)) |v| {
                if (v.len() == 4) s.black_levels_14bit = .{ v.get(0), v.get(1), v.get(2), v.get(3) };
            }
            if (ip.int(T.valid_bits)) |v| s.valid_bits = v;
            if (ip.ints(T.sensor_calibration, 2)) |v| {
                if (v.len() == 2) s.baseline_exposure = exposureOf(v.get(1));
            }
            // The count before a 1 and two zero bytes; zero (E-M5 II High Res, not compressed)
            // is taken as not given.
            if (ip.int(T.raw_stream_header)) |n| s.stream_header = if (n == 0) null else n +| 2;
            if (ip.find(T.color_matrix)) |e| {
                // Stored as SHORT, meant as signed.
                if (e.type == .short or e.type == .sshort) if (ip.data(e, 18)) |d| if (d.len == 18) {
                    var cm: [9]i16 = undefined;
                    for (&cm, 0..) |*c, k| c.* = std.mem.readInt(i16, d[k * 2 ..][0..2], m.tiff.endian);
                    s.color_matrix = cm;
                };
            }
            const left = ip.int(T.crop_left);
            const top = ip.int(T.crop_top);
            const width = ip.int(T.crop_width);
            const height = ip.int(T.crop_height);
            if (left != null and top != null and width != null and height != null) {
                s.crop = .{ .left = left.?, .top = top.?, .width = width.?, .height = height.? };
            }
            // The coefficients the camera's own JPEG is made with; newer bodies also record a
            // second set, read only when the first is missing.
            for ([_]u16{ T.distortion, T.distortion2 }) |t| if (ip.reals(t, 4)) |v| if (v.len() == 4) {
                var d: [4]f32 = undefined;
                for (&d, 0..) |*k, i| k.* = @floatCast(v.get(i));
                s.distortion = d;
                break;
            };
            if (ip.ints(T.vignetting, SensorImage.Lens.knots)) |v| if (v.len() == SensorImage.Lens.knots) {
                var g: [SensorImage.Lens.knots]f32 = undefined;
                for (&g, 0..) |*k, i| k.* = @as(f32, @floatFromInt(v.get(i))) / 8192;
                s.vignetting = g;
            };
        }
        if (m.sub(tag.main.camera_settings)) |cs| {
            const T = tag.camera_settings;
            s.shading_compensated = (cs.int(T.shading_compensation) orelse 0) == 1;
            if (cs.int(T.preview_image_valid) == 1) {
                const start = cs.int(T.preview_image_start) orelse 0;
                const length = cs.int(T.preview_image_length) orelse 0;
                if (start != 0 and length != 0 and m.tiff.src.contains(start, length)) {
                    s.preview = .{ .offset = m.base + start, .length = length };
                }
            }
        }
        return s;
    }
};

/// The default exposure a body asks for with the second of its two calibration numbers: half a
/// stop at 256, a stop less for every doubling, to a hundredth (as Adobe's converter writes it
/// for the same files). Null for a number no body writes.
pub fn exposureOf(calibration: u64) ?f64 {
    if (calibration < 32 or calibration > 2048) return null;
    const stops = 0.5 + @log2(256 / @as(f64, @floatFromInt(calibration)));
    return @round(stops * 100) / 100;
}

/// What Bayerz reads from the maker note.
pub const Summary = struct {
    serial_number: ?[]const u8 = null,
    lens_model: ?[]const u8 = null,
    lens_serial_number: ?[]const u8 = null,
    /// As-shot white balance: red and blue multipliers, 256 = the green one.
    wb_rb_levels: ?[2]u64 = null,
    /// The camera's white balance presets in the same form, by `WhitePreset`.
    wb_presets: [SensorImage.white_preset_count]?[2]u64 = @splat(null),
    /// Per colour, in the order R, G (on the red rows), G (on the blue rows), B; sensor values.
    black_levels: ?[4]u64 = null,
    /// The same at 14-bit scale (the 12-bit ones are rounded), on newer bodies.
    black_levels_14bit: ?[4]u64 = null,
    /// Bits of a sample that carry data.
    valid_bits: ?u64 = null,
    /// How many stops to brighten the picture by default.
    baseline_exposure: ?f64 = null,
    /// Bytes before the compressed sensor data.
    stream_header: ?u64 = null,
    /// Camera colour matrix, 256 = 1.0, rows summing to 256.
    color_matrix: ?[9]i16 = null,
    /// The recorded image area in sensor pixels.
    crop: ?struct { left: u64, top: u64, width: u64, height: u64 } = null,
    /// The large JPEG preview, offset in the file's container.
    preview: ?struct { offset: u64, length: u64 } = null,
    /// The lens's radial distortion: k1, k2, k3, scale (`SensorImage.Lens.distortion`).
    distortion: ?[4]f32 = null,
    /// The gains that undo the lens's light falloff, centre to corner.
    vignetting: ?[SensorImage.Lens.knots]f32 = null,
    /// The camera undid the falloff itself (its "shading compensation").
    shading_compensated: bool = false,

    /// What `SensorImage.lens` takes: values out of its ranges dropped, and the falloff when
    /// the camera already undid it.
    pub fn lens(s: Summary) SensorImage.Lens {
        var out: SensorImage.Lens = .{ .distortion = s.distortion };
        if (!out.valid()) out.distortion = null;
        if (!s.shading_compensated) {
            const v: SensorImage.Lens = .{ .vignetting = s.vignetting };
            if (v.valid()) out.vignetting = s.vignetting;
        }
        return out;
    }
};

/// Opens the maker note `note` of the file container `file`.
pub fn open(file: Tiff, note: Exif.MakerNote, diag: ?*Diagnostic) Error!MakerNote {
    // The longest header, or the whole note when shorter.
    const b = note.src.slice(0, @min(note.src.len(), 16)) catch &.{};
    const Layout = struct { style: Style, prefix: []const u8, header: u8 };
    const layouts = [_]Layout{
        .{ .style = .om_system, .prefix = "OM SYSTEM\x00\x00\x00", .header = 16 },
        .{ .style = .olympus, .prefix = "OLYMPUS\x00", .header = 12 },
        .{ .style = .olympus_old, .prefix = "OLYMP\x00", .header = 8 },
    };
    const layout = for (layouts) |l| {
        if (std.mem.startsWith(u8, b, l.prefix)) break l;
    } else {
        Diagnostic.set(diag, .{ .reason = "not an olympus maker note", .offset = note.offset });
        return error.NotOlympus;
    };
    var m: MakerNote = .{ .style = layout.style, .tiff = undefined, .base = undefined, .main = undefined };
    if (layout.style == .olympus_old) {
        m.tiff = file;
        m.tiff.first_ifd = note.offset + layout.header;
        m.base = 0;
    } else {
        if (note.src.len() < layout.header) {
            Diagnostic.set(diag, .{ .reason = "maker note shorter than its header", .offset = note.offset, .value = note.src.len(), .expected = layout.header });
            return error.InvalidMakerNote;
        }
        const mark = b[layout.prefix.len..][0..2];
        const endian: std.builtin.Endian = if (std.mem.eql(u8, mark, "II"))
            .little
        else if (std.mem.eql(u8, mark, "MM"))
            .big
        else {
            Diagnostic.set(diag, .{ .reason = "no byte order mark in maker note", .offset = note.offset + layout.prefix.len });
            return error.InvalidMakerNote;
        };
        m.tiff = Tiff.headless(note.src, endian, layout.header);
        m.base = note.offset;
    }
    m.main = m.tiff.ifd(m.tiff.first_ifd, diag) catch return error.InvalidIfd;
    return m;
}

/// The main-IFD tags that point to sub-IFDs, for `Tiff.walk`.
pub const child_tags = [_]u16{
    tag.main.equipment,        tag.main.camera_settings,  tag.main.raw_development,
    tag.main.raw_development2, tag.main.image_processing, tag.main.focus_info,
};

/// Tag numbers, one namespace per IFD.
pub const tag = struct {
    pub const main = struct {
        pub const thumbnail_image: u16 = 0x0100;
        pub const special_mode: u16 = 0x0200;
        pub const camera_id: u16 = 0x0209;
        pub const black_level: u16 = 0x1012;
        pub const red_balance: u16 = 0x1017;
        pub const blue_balance: u16 = 0x1018;
        pub const valid_bits: u16 = 0x102c;
        pub const equipment: u16 = 0x2010;
        pub const camera_settings: u16 = 0x2020;
        pub const raw_development: u16 = 0x2030;
        pub const raw_development2: u16 = 0x2031;
        pub const image_processing: u16 = 0x2040;
        pub const focus_info: u16 = 0x2050;
    };
    pub const equipment = struct {
        pub const equipment_version: u16 = 0x0000;
        pub const camera_type: u16 = 0x0100;
        pub const serial_number: u16 = 0x0101;
        pub const internal_serial_number: u16 = 0x0102;
        pub const focal_plane_diagonal: u16 = 0x0103;
        pub const body_firmware_version: u16 = 0x0104;
        pub const lens_type: u16 = 0x0201;
        pub const lens_serial_number: u16 = 0x0202;
        pub const lens_model: u16 = 0x0203;
        pub const lens_firmware_version: u16 = 0x0204;
        pub const max_aperture_at_min_focal: u16 = 0x0205;
        pub const max_aperture_at_max_focal: u16 = 0x0206;
        pub const min_focal_length: u16 = 0x0207;
        pub const max_focal_length: u16 = 0x0208;
        pub const max_aperture: u16 = 0x020A;
        pub const lens_properties: u16 = 0x020B;
    };
    pub const camera_settings = struct {
        pub const camera_settings_version: u16 = 0x0000;
        pub const preview_image_valid: u16 = 0x0100;
        pub const preview_image_start: u16 = 0x0101;
        pub const preview_image_length: u16 = 0x0102;
        pub const exposure_mode: u16 = 0x0200;
        pub const ae_lock: u16 = 0x0201;
        pub const metering_mode: u16 = 0x0202;
        pub const exposure_shift: u16 = 0x0203;
        pub const macro_mode: u16 = 0x0300;
        pub const focus_mode: u16 = 0x0301;
        pub const focus_process: u16 = 0x0302;
        pub const af_search: u16 = 0x0303;
        pub const af_areas: u16 = 0x0304;
        pub const flash_mode: u16 = 0x0400;
        pub const white_balance2: u16 = 0x0500;
        pub const white_balance_temperature: u16 = 0x0501;
        pub const custom_saturation: u16 = 0x0503;
        pub const contrast_setting: u16 = 0x0505;
        pub const sharpness_setting: u16 = 0x0506;
        pub const color_space: u16 = 0x0507;
        pub const noise_reduction: u16 = 0x050A;
        pub const shading_compensation: u16 = 0x050C;
        pub const picture_mode: u16 = 0x0520;
        pub const drive_mode: u16 = 0x0600;
        pub const image_stabilization: u16 = 0x0604;
        pub const stacked_image: u16 = 0x0804;
    };
    pub const raw_development = struct {
        pub const raw_dev_version: u16 = 0x0000;
    };
    pub const image_processing = struct {
        pub const image_processing_version: u16 = 0x0000;
        pub const wb_rb_levels: u16 = 0x0100;
        pub const wb_rb_levels_3000k: u16 = 0x0102;
        pub const wb_rb_levels_4000k: u16 = 0x0106;
        pub const wb_rb_levels_5300k: u16 = 0x010a;
        pub const wb_rb_levels_6000k: u16 = 0x010b;
        pub const wb_rb_levels_7500k: u16 = 0x010d;
        pub const color_matrix: u16 = 0x0200;
        pub const black_level2: u16 = 0x0600;
        pub const black_level_14bit: u16 = 0x0606;
        pub const valid_bits: u16 = 0x0611;
        pub const raw_stream_header: u16 = 0x0653;
        pub const sensor_calibration: u16 = 0x0805;
        pub const vignetting: u16 = 0x0801;
        pub const distortion: u16 = 0x150a;
        pub const distortion2: u16 = 0x1510;
        pub const crop_left: u16 = 0x0612;
        pub const crop_top: u16 = 0x0613;
        pub const crop_width: u16 = 0x0614;
        pub const crop_height: u16 = 0x0615;
    };
    pub const focus_info = struct {
        pub const focus_info_version: u16 = 0x0000;
    };
};

comptime {
    for (@typeInfo(tag).@"struct".decl_names) |name| Tiff.expectUniqueTags(@field(tag, name));
}

test {
    _ = @import("tests/olympus_test.zig");
}
