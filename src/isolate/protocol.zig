//! The messages between Bayerz and its decoder helper. Each is one packet of a fixed size,
//! defined by its Zig type (`wire`): a magic, the hash of the layout, then the body. A request
//! travels with the file to read (a descriptor); a successful reply with a sealed shared
//! memory region, the payload: the samples, then the black level tables, in this machine's
//! byte order (both ends run on it).
//!
//! The receiving side checks everything: the packet's size, magic and layout, every field,
//! the payload's size against the header, and the image against `SensorImage.validate`. A
//! helper that sends anything else is broken or hostile, and its reply is refused.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const raw = @import("bz_raw");
const Diagnostic = core.Diagnostic;
const SensorImage = raw.SensorImage;
const wire = @import("wire.zig");

/// The exit code of a helper that could not enter its sandbox (it does not serve unconfined).
pub const exit_no_sandbox: u8 = 3;

/// Why a packet is not a message of this protocol.
pub const Error = error{
    /// The other end speaks another version of the protocol (a helper from another build).
    WrongVersion,
    /// Wrong size, wrong magic, or a field no message can hold.
    InvalidMessage,
};

/// What the helper is asked to do.
pub const Kind = enum(u8) {
    /// Read the file into a `SensorImage`: answered by a `Reply`.
    decode,
    /// Describe what the file says about itself (`bayerz info`): a `DescribeReply`.
    describe,
    /// Find the largest embedded JPEG: a `PreviewReply`.
    preview,
    /// Read a JPEG at an eighth of its size: the file itself when it is one, else the largest
    /// embedded in the RAW. A `SmallReply`.
    small,
    /// Read a picture that is not a RAW, whole or made small: a `PictureReply`.
    picture,
};

/// A request from Bayerz to the helper. Comes with the file's descriptor, open for reading.
pub const Request = Message("BZRQ", struct {
    /// Chosen by the requester, echoed in the reply.
    id: u32,
    kind: Kind,
    /// For `describe`; ignored otherwise.
    describe: Describe = .{},
    /// For `picture`: its longer side at least this, when the file's is (0: the whole).
    box: u32 = 0,
});

/// What a description holds and how it is written.
pub const Describe = struct {
    /// The IFD tree instead of the summary.
    structure: bool = false,
    json: bool = false,
};

/// The answer to `describe`. With status `ok` it comes with the document as payload, `len`
/// bytes (at most `bz_describe.max_document`) of text or JSON.
pub const DescribeReply = Message("BZRD", struct {
    id: u32,
    status: Status,
    diagnostic: WireDiagnostic,
    len: u32,
});

/// The answer to `preview`: where the largest embedded JPEG lies in the file, if any. Its
/// bytes are not sent: Bayerz copies them from the file itself, without parsing them.
pub const PreviewReply = Message("BZRV", struct {
    id: u32,
    status: Status,
    diagnostic: WireDiagnostic,
    preview: ?Preview,
});

/// An embedded JPEG: where its bytes are in the file, and its size.
pub const Preview = raw.previews.Preview;

/// The answer to `small`. With status `ok` it comes with the picture as payload: `width` ×
/// `height` RGB pixels, three bytes each, row after row (at most `max_small_pixels`), as the
/// JPEG holds them; `orientation` is the RAW's (a camera's preview is stored as the sensor
/// lies), `normal` for a JPEG file.
pub const SmallReply = Message("BZRS", struct {
    id: u32,
    status: Status,
    diagnostic: WireDiagnostic,
    width: u32,
    height: u32,
    orientation: core.Orientation = .normal,
});

/// Most pixels of a small picture.
pub const max_small_pixels = raw.jpeg_small.max_pixels;

/// The answer to `picture`. With status `ok` it comes with the picture as payload: `width` ×
/// `height` pixels in sRGB, three bytes each, row after row, as the file holds them (not yet
/// turned by `orientation`). `full_width` × `full_height` is the whole picture's size.
pub const PictureReply = Message("BZRJ", struct {
    id: u32,
    status: Status,
    diagnostic: WireDiagnostic,
    width: u32 = 0,
    height: u32 = 0,
    full_width: u32 = 0,
    full_height: u32 = 0,
    orientation: core.Orientation = .normal,
});

/// Most pixels of a picture.
pub const max_picture_pixels = raw.jpeg.max_pixels;

/// Bytes of the longest reply of any kind.
pub const max_reply = @max(Reply.size, DescribeReply.size, PreviewReply.size, SmallReply.size, PictureReply.size);

/// How a request ended.
pub const Status = enum(u8) {
    ok,
    /// Not a format, layout or camera read yet.
    unsupported,
    /// Damaged, or values that cannot be right.
    invalid_data,
    /// The file could not be read (I/O error, or it got shorter).
    read_failed,
    /// Larger than any RAW file Bayerz accepts.
    too_large,
    /// The helper ran out of memory.
    out_of_memory,
    /// The request itself was malformed.
    bad_request,
};

/// The helper's answer. With status `ok` it comes with the payload; else `diagnostic` says
/// why, when the reader said, and `image` is zero.
pub const Reply = Message("BZRP", struct {
    id: u32,
    status: Status,
    diagnostic: WireDiagnostic,
    image: Header,
});

/// A `Diagnostic` with its reason as text: printable ASCII, cut to `max_reason` bytes.
pub const WireDiagnostic = struct {
    /// 0 when there is no diagnostic.
    reason_len: u8 = 0,
    reason: [max_reason]u8 = @splat(0),
    offset: ?u64 = null,
    value: ?u64 = null,
    expected: ?u64 = null,

    /// Longest reason carried; longer ones are cut.
    pub const max_reason = 128;

    /// `d`'s values; a reason byte that is not printable ASCII becomes '?'.
    pub fn from(d: Diagnostic) WireDiagnostic {
        var w: WireDiagnostic = .{ .offset = d.offset, .value = d.value, .expected = d.expected };
        const n = @min(d.reason.len, max_reason);
        w.reason_len = @intCast(n);
        for (w.reason[0..n], d.reason[0..n]) |*o, c| o.* = if (printable(c)) c else '?';
        return w;
    }

    /// The diagnostic, its reason copied into `buf`; null when there is none. Refuses text
    /// that `from` cannot produce: what reaches a terminal is plain text, never control codes.
    pub fn toDiagnostic(w: WireDiagnostic, buf: *[max_reason]u8) Error!?Diagnostic {
        if (w.reason_len > max_reason) return error.InvalidMessage;
        const text = w.reason[0..w.reason_len];
        for (text) |c| if (!printable(c)) return error.InvalidMessage;
        if (!std.mem.allEqual(u8, w.reason[w.reason_len..], 0)) return error.InvalidMessage;
        if (w.reason_len == 0 and w.offset == null and w.value == null and w.expected == null) return null;
        @memcpy(buf[0..text.len], text);
        return .{ .reason = buf[0..text.len], .offset = w.offset, .value = w.value, .expected = w.expected };
    }

    fn printable(c: u8) bool {
        return c >= 0x20 and c < 0x7f;
    }
};

/// A `SensorImage` without its arrays: those travel in the payload, their lengths here.
pub const Header = struct {
    width: u32 = 0,
    height: u32 = 0,
    channels: u8 = 0,
    cfa: ?SensorImage.Cfa = null,
    black_rows: u8 = 0,
    black_columns: u8 = 0,
    black_levels: u32 = 0,
    black_delta_h: u32 = 0,
    black_delta_v: u32 = 0,
    white: [4]f32 = @splat(0),
    active_area: core.Rect = .{},
    crop: core.Rect = .{},
    color: SensorImage.Color = .{},
    orientation: core.Orientation = .normal,
    lens: Lens = .{},
    shading_columns: u8 = 0,
    shading_rows: u8 = 0,
    shading_planes: u8 = 0,

    /// `SensorImage.Lens` in fewer bytes: its gains in steps of 1 / `gain_unit`.
    pub const Lens = struct {
        distortion: ?[4]f32 = null,
        vignetting: ?[SensorImage.Lens.knots]u16 = null,
        centre: [2]f32 = .{ 0, 0 },

        fn of(l: SensorImage.Lens) Lens {
            var out: Lens = .{ .distortion = l.distortion, .centre = l.centre };
            if (l.vignetting) |v| {
                var g: [SensorImage.Lens.knots]u16 = undefined;
                for (&g, v) |*o, x| o.* = @intFromFloat(std.math.clamp(@round(x * SensorImage.Lens.gain_unit), 0, 65535));
                out.vignetting = g;
            }
            return out;
        }

        fn image(l: Lens) SensorImage.Lens {
            var out: SensorImage.Lens = .{ .distortion = l.distortion, .centre = l.centre };
            if (l.vignetting) |v| {
                var g: [SensorImage.Lens.knots]f32 = undefined;
                for (&g, v) |*o, x| o.* = @as(f32, @floatFromInt(x)) / SensorImage.Lens.gain_unit;
                out.vignetting = g;
            }
            return out;
        }
    };

    /// `s` without its arrays.
    pub fn of(s: SensorImage) Header {
        return .{
            .width = s.width,
            .height = s.height,
            .channels = s.channels,
            .cfa = s.cfa,
            .black_rows = s.black.rows,
            .black_columns = s.black.columns,
            .black_levels = @intCast(s.black.levels.len),
            .black_delta_h = @intCast(s.black.delta_h.len),
            .black_delta_v = @intCast(s.black.delta_v.len),
            .white = s.white,
            .active_area = s.active_area,
            .crop = s.crop,
            .color = s.color,
            .orientation = s.orientation,
            .lens = .of(s.lens),
            .shading_columns = s.shading.columns,
            .shading_rows = s.shading.rows,
            .shading_planes = s.shading.planes,
        };
    }

    /// Gains in the shading table.
    fn shadingLen(h: Header) u64 {
        return @as(u64, h.shading_columns) * h.shading_rows * h.shading_planes;
    }

    /// Where each array lies in the payload; null when the lengths are beyond any image's,
    /// so the sizes below never overflow.
    pub fn layout(h: Header) ?Layout {
        const limits = core.limits;
        if (h.width > limits.max_dimension or h.height > limits.max_dimension) return null;
        const samples = @as(u64, h.width) * h.height * h.channels;
        if (samples > limits.max_samples) return null;
        // A table can be no longer than the active area's side; the image check does the rest.
        const max_table = limits.max_dimension * @as(u64, 4);
        if (h.black_levels > max_table or h.black_delta_h > max_table or h.black_delta_v > max_table) return null;
        const max_shading = SensorImage.Shading.max_side * SensorImage.Shading.max_side * 3;
        if (h.shadingLen() > max_shading) return null;
        const pixels = samples * @sizeOf(u16);
        const levels = std.mem.alignForward(u64, pixels, @alignOf(f32));
        const delta_h = levels + @as(u64, h.black_levels) * @sizeOf(f32);
        const delta_v = delta_h + @as(u64, h.black_delta_h) * @sizeOf(f32);
        const shading = delta_v + @as(u64, h.black_delta_v) * @sizeOf(f32);
        const end = shading + h.shadingLen() * @sizeOf(f32);
        return .{
            .samples = @intCast(samples),
            .levels = @intCast(levels),
            .delta_h = @intCast(delta_h),
            .delta_v = @intCast(delta_v),
            .shading = @intCast(shading),
            .size = @intCast(end),
        };
    }
};

/// Byte offsets of the arrays in a payload.
pub const Layout = struct {
    /// Samples at offset 0.
    samples: usize,
    levels: usize,
    delta_h: usize,
    delta_v: usize,
    shading: usize,
    /// Bytes of the whole payload.
    size: usize,
};

/// A message type: `magic`, the layout hash of `Body`, then `Body`.
pub fn Message(comptime magic: *const [4]u8, comptime Body: type) type {
    return struct {
        /// The body's fields.
        pub const Fields = Body;
        /// Bytes of one message.
        pub const size = 8 + wire.size(Body);
        /// Changes whenever the body's layout does.
        pub const layout = wire.layoutHash(Body);

        /// The message carrying `body`.
        pub fn encode(body: Body) [size]u8 {
            var out: [size]u8 = undefined;
            out[0..4].* = magic.*;
            std.mem.writeInt(u32, out[4..8], layout, .little);
            wire.encode(Body, body, out[8..]);
            return out;
        }

        /// The body of the message in `packet`, which must be exactly one message.
        pub fn decode(packet: []const u8) Error!Body {
            if (packet.len != size or !std.mem.eql(u8, packet[0..4], magic)) return error.InvalidMessage;
            if (std.mem.readInt(u32, packet[4..8], .little) != layout) return error.WrongVersion;
            return wire.decode(Body, packet[8..size]);
        }
    };
}

/// Writes `s`'s arrays into `payload`, which is `Header.of(s).layout().?.size` bytes.
pub fn writePayload(s: SensorImage, payload: []u8) void {
    const l = Header.of(s).layout().?;
    @memcpy(payload[0 .. l.samples * 2], std.mem.sliceAsBytes(s.pixels));
    writeTables(s, payload);
}

/// `writePayload` for a payload that already holds the samples (decoded into it): writes the
/// rest, never reading `s.pixels`.
pub fn writeTables(s: SensorImage, payload: []u8) void {
    const l = Header.of(s).layout().?;
    std.debug.assert(payload.len == l.size);
    @memset(payload[l.samples * 2 .. l.levels], 0);
    @memcpy(payload[l.levels..l.delta_h], std.mem.sliceAsBytes(s.black.levels));
    @memcpy(payload[l.delta_h..l.delta_v], std.mem.sliceAsBytes(s.black.delta_h));
    @memcpy(payload[l.delta_v..l.shading], std.mem.sliceAsBytes(s.black.delta_v));
    @memcpy(payload[l.shading..l.size], std.mem.sliceAsBytes(s.shading.gains));
}

/// The image a reply describes. Its samples are a view of `payload`, which must outlive it
/// and be aligned for u16; the tables are copied, owned by the caller (`freeTables`).
/// The image has passed `SensorImage.validate`.
pub fn readImage(gpa: Allocator, h: Header, payload: []align(@alignOf(u16)) u8, diag: ?*Diagnostic) (Error || Allocator.Error)!SensorImage {
    const l = h.layout() orelse return error.InvalidMessage;
    if (payload.len != l.size) return error.InvalidMessage;
    if (!std.mem.allEqual(u8, payload[l.samples * 2 .. l.levels], 0)) return error.InvalidMessage;
    var s: SensorImage = .{
        .width = h.width,
        .height = h.height,
        .channels = h.channels,
        .pixels = @ptrCast(payload[0 .. l.samples * 2]),
        .cfa = h.cfa,
        .black = .{ .rows = h.black_rows, .columns = h.black_columns },
        .white = h.white,
        .active_area = h.active_area,
        .crop = h.crop,
        .color = h.color,
        .orientation = h.orientation,
        .lens = h.lens.image(),
        .shading = .{ .columns = h.shading_columns, .rows = h.shading_rows, .planes = h.shading_planes },
    };
    errdefer freeTables(gpa, &s);
    s.black.levels = try copyTable(gpa, payload[l.levels..l.delta_h]);
    s.black.delta_h = try copyTable(gpa, payload[l.delta_h..l.delta_v]);
    s.black.delta_v = try copyTable(gpa, payload[l.delta_v..l.shading]);
    s.shading.gains = try copyTable(gpa, payload[l.shading..l.size]);
    s.validate(diag) catch return error.InvalidMessage;
    return s;
}

/// Frees the tables of an image from `readImage`; the samples are the payload's.
pub fn freeTables(gpa: Allocator, s: *SensorImage) void {
    s.deinitTables(gpa);
}

fn copyTable(gpa: Allocator, bytes: []const u8) Allocator.Error![]f32 {
    const out = try gpa.alloc(f32, bytes.len / @sizeOf(f32));
    @memcpy(std.mem.sliceAsBytes(out), bytes);
    return out;
}

test {
    _ = @import("tests/protocol_test.zig");
}
