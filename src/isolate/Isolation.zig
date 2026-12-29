//! How Bayerz reads a RAW file without parsing it itself: it asks a helper, and checks the
//! answer. Backends:
//! - `helper`: a channel to one helper process (`bayerz-decode`); the image arrives in a
//!   sealed shared memory region, mapped here without a copy. `Pool` runs several.
//! - `in_process`: the helper's code runs here, on the same messages; the fallback where no
//!   sandbox exists, and the way tests exercise the protocol.

const std = @import("std");
const Allocator = std.mem.Allocator;
const linux = std.os.linux;
const core = @import("bz_core");
const raw = @import("bz_raw");
const describe_ = @import("bz_describe");
const Diagnostic = core.Diagnostic;
const protocol = @import("protocol.zig");
const helper = @import("helper.zig");
const Channel = @import("Channel.zig");
const SharedMemory = @import("SharedMemory.zig");
const Request = protocol.Request;
const Reply = protocol.Reply;
const Isolation = @This();

backend: Backend,
/// Id of the next request.
next_id: u32 = 1,
/// How long the helper may take to answer, in milliseconds; null: no limit.
timeout_ms: ?u32 = null,

/// What a description holds and how it is written.
pub const Describe = protocol.Describe;
/// An embedded JPEG's place in the file.
pub const Preview = protocol.Preview;

pub const Backend = union(enum) {
    in_process,
    /// The channel stays the caller's.
    helper: Channel,
};

pub const Error = error{
    /// Not a format, layout or camera read yet.
    Unsupported,
    /// Damaged, or values that cannot be right.
    InvalidData,
    /// The file could not be read.
    ReadFailed,
    /// Larger than any RAW file.
    FileTooLarge,
    /// The helper is gone: it closed its end, or died (a crash, or its sandbox killed it).
    HelperGone,
    /// The helper did not answer in time.
    TimedOut,
    /// The helper refused the request, or answered outside the protocol; the report says
    /// which. A helper that did is not to be asked again.
    HelperFailed,
} || Allocator.Error;

/// Why a request failed. The reason may be text from the helper: it is kept here, valid as
/// long as the report.
pub const Report = struct {
    diagnostic: Diagnostic = .{ .reason = "" },
    text: [protocol.WireDiagnostic.max_reason]u8 = undefined,

    fn set(r: ?*Report, reason: []const u8) void {
        if (r) |x| x.diagnostic = .{ .reason = reason };
    }
};

pub fn init(backend: Backend) Isolation {
    return .{ .backend = backend };
}

/// A decoded file, read from the helper's answer.
pub const Decoded = struct {
    /// Its samples are a view of `memory` (writable: writes stay in this process); its black
    /// tables are owned. Free with `Decoded.deinit`, never `SensorImage.deinit`.
    image: raw.SensorImage,
    memory: Memory,

    pub const Memory = union(enum) {
        mapped: []align(std.heap.page_size_min) u8,
        heap: []align(std.heap.page_size_min) u8,
    };

    pub fn deinit(d: *Decoded, gpa: Allocator) void {
        d.image.deinitTables(gpa);
        free(gpa, d.memory);
        d.* = undefined;
    }
};

/// A reply of type `M` and what came with it.
fn Exchange(comptime M: type) type {
    return struct {
        reply: M.Fields,
        payload: Payload,

        const Payload = union(enum) {
            none,
            /// A descriptor received: the caller's to close.
            fd: linux.fd_t,
            /// The in-process helper's payload: the caller's to free.
            heap: []align(std.heap.page_size_min) u8,
        };

        fn release(x: @This(), gpa: Allocator) void {
            switch (x.payload) {
                .none => {},
                .fd => |fd| closeDescriptor(fd),
                .heap => |h| gpa.free(h),
            }
        }
    };
}

/// Sends `request` about `file`, receives the reply of type `M` and checks its id.
fn exchange(iso: *Isolation, comptime M: type, gpa: Allocator, io: std.Io, fields: Request.Fields, file: std.Io.File, report: ?*Report) Error!Exchange(M) {
    var body = fields;
    body.id = iso.next_id;
    iso.next_id +%= 1;
    const request = Request.encode(body);
    switch (iso.backend) {
        .in_process => {
            var answer = helper.handle(gpa, io, &request, file, .heap);
            const payload: Exchange(M).Payload = if (answer.payload) |p| .{ .heap = p.heap } else .none;
            errdefer if (answer.payload) |*p| p.deinit(gpa);
            return .{ .reply = try decodeReply(M, answer.reply(), body.id, report), .payload = payload };
        },
        .helper => |channel| {
            channel.send(&request, file.handle) catch |err| return switch (err) {
                error.Closed => gone(report),
                else => failed(report, "cannot send to the helper"),
            };
            var buf: [M.size + 1]u8 = undefined;
            const packet = channel.receiveWithin(&buf, iso.timeout_ms) catch |err| return switch (err) {
                error.Closed => gone(report),
                error.TimedOut => {
                    Report.set(report, "helper did not answer in time");
                    return error.TimedOut;
                },
                error.InvalidPacket => failed(report, "helper sent a malformed packet"),
                error.SystemResources => failed(report, "cannot receive from the helper"),
            };
            errdefer if (packet.fd) |fd| closeDescriptor(fd);
            return .{ .reply = try decodeReply(M, packet.bytes, body.id, report), .payload = if (packet.fd) |fd| .{ .fd = fd } else .none };
        },
    }
}

/// The payload of an exchange whose status needs one (`ok`) and only then, mapped; null
/// for a failure status (whose error the report then holds).
fn payloadOf(comptime M: type, x: Exchange(M), size: usize, report: ?*Report) Error!Decoded.Memory {
    const has = x.payload != .none;
    if ((x.reply.status == .ok) != has) return failed(report, "helper reply and payload do not match");
    if (x.reply.status != .ok) return failure(x.reply.status, x.reply.diagnostic, report);
    return switch (x.payload) {
        .none => unreachable,
        .heap => |h| if (h.len == size) .{ .heap = h } else failed(report, "helper payload not of its size"),
        .fd => |fd| .{ .mapped = SharedMemory.receive(fd, size) catch |err| switch (err) {
            error.InvalidRegion => return failed(report, "helper payload not a sealed region of its size"),
            error.SystemResources => return error.OutOfMemory,
        } },
    };
}

/// Reads the RAW file `file` (open for reading; stays the caller's). On failure `report`,
/// when given, says why.
pub fn decode(iso: *Isolation, gpa: Allocator, io: std.Io, file: std.Io.File, report: ?*Report) Error!Decoded {
    const x = try iso.exchange(Reply, gpa, io, .{ .id = 0, .kind = .decode }, file, report);
    var memory: ?Decoded.Memory = null;
    defer closeFd(x); // the descriptor is closed here, once; a mapping outlives it
    errdefer if (memory) |m| free(gpa, m) else if (x.payload == .heap) x.release(gpa);
    const size = if (x.reply.status == .ok)
        (x.reply.image.layout() orelse return failed(report, "helper reply out of limits")).size
    else
        0;
    memory = try payloadOf(Reply, x, size, report);
    const image = try readImage(gpa, x.reply.image, bytesOf(memory.?), report);
    return .{ .image = image, .memory = memory.? };
}

/// A description of a file (`bayerz info`), checked: text or JSON as asked, nothing a
/// terminal would take as a command.
pub const Document = struct {
    bytes: []const u8,
    memory: Decoded.Memory,

    pub fn deinit(d: *Document, gpa: Allocator) void {
        free(gpa, d.memory);
        d.* = undefined;
    }
};

/// Describes the file `file` (see `bz_describe`). The document is checked before it is
/// returned (`bz_describe.check`).
pub fn describe(iso: *Isolation, gpa: Allocator, io: std.Io, file: std.Io.File, options: protocol.Describe, report: ?*Report) Error!Document {
    const x = try iso.exchange(protocol.DescribeReply, gpa, io, .{ .id = 0, .kind = .describe, .describe = options }, file, report);
    var memory: ?Decoded.Memory = null;
    defer closeFd(x); // the descriptor is closed here, once; a mapping outlives it
    errdefer if (memory) |m| free(gpa, m) else if (x.payload == .heap) x.release(gpa);
    if (x.reply.status == .ok and (x.reply.len == 0 or x.reply.len > describe_.max_document)) return failed(report, "helper document out of limits");
    memory = try payloadOf(protocol.DescribeReply, x, x.reply.len, report);
    const bytes = bytesOf(memory.?);
    describe_.check(gpa, bytes, options.json) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidDocument => return failed(report, "helper sent an invalid document"),
    };
    return .{ .bytes = bytes, .memory = memory.? };
}

/// Where the largest JPEG embedded in `file` lies, or null when there is none. The range is
/// checked against the file's length; its bytes are the caller's to copy, without parsing.
pub fn preview(iso: *Isolation, gpa: Allocator, io: std.Io, file: std.Io.File, report: ?*Report) Error!?protocol.Preview {
    const x = try iso.exchange(protocol.PreviewReply, gpa, io, .{ .id = 0, .kind = .preview }, file, report);
    defer x.release(gpa);
    if (x.payload != .none) return failed(report, "helper reply and payload do not match");
    if (x.reply.status != .ok) return failure(x.reply.status, x.reply.diagnostic, report);
    const p = x.reply.preview orelse return null;
    const len = file.length(io) catch return error.ReadFailed;
    if (p.length < 4 or p.offset > len or p.length > len - p.offset) return failed(report, "helper preview outside the file");
    return p;
}

/// A JPEG read at an eighth of its size (`bz_codec.jpeg_small`): RGB, three bytes a pixel.
pub const Small = struct {
    width: u32,
    height: u32,
    /// How the picture must be turned to stand upright.
    orientation: core.Orientation = .normal,
    pixels: []const u8,
    memory: Decoded.Memory,

    pub fn deinit(s: *Small, gpa: Allocator) void {
        free(gpa, s.memory);
        s.* = undefined;
    }
};

/// `file` read small: the file itself when it is a JPEG, else the largest JPEG embedded in
/// the RAW. The size is checked against the payload's.
pub fn small(iso: *Isolation, gpa: Allocator, io: std.Io, file: std.Io.File, report: ?*Report) Error!Small {
    const M = protocol.SmallReply;
    const x = try iso.exchange(M, gpa, io, .{ .id = 0, .kind = .small }, file, report);
    var memory: ?Decoded.Memory = null;
    defer closeFd(x);
    errdefer if (memory) |m| free(gpa, m) else if (x.payload == .heap) x.release(gpa);
    const r = x.reply;
    const pixels = @as(u64, r.width) * r.height;
    if (r.status == .ok and (pixels == 0 or pixels > protocol.max_small_pixels)) return failed(report, "helper picture out of limits");
    if (r.status != .ok and (r.width != 0 or r.height != 0)) return failed(report, "helper sent a malformed reply");
    memory = try payloadOf(M, x, @intCast(pixels * 3), report);
    return .{ .width = r.width, .height = r.height, .orientation = r.orientation, .pixels = bytesOf(memory.?), .memory = memory.? };
}

/// A picture that is not a RAW, in sRGB: three bytes a pixel, not yet turned upright.
pub const Picture = struct {
    width: u32,
    height: u32,
    /// The whole picture's size, when it was read smaller.
    full_width: u32,
    full_height: u32,
    orientation: core.Orientation,
    pixels: []const u8,
    memory: Decoded.Memory,

    pub fn deinit(p: *Picture, gpa: Allocator) void {
        free(gpa, p.memory);
        p.* = undefined;
    }
};

/// The picture in `file` (JPEG, PNG, WebP, TIFF), its longer side at least `box` when the file's is (0: the
/// whole). The sizes are checked against each other and the payload's.
pub fn picture(iso: *Isolation, gpa: Allocator, io: std.Io, file: std.Io.File, box: u32, report: ?*Report) Error!Picture {
    const M = protocol.PictureReply;
    const x = try iso.exchange(M, gpa, io, .{ .id = 0, .kind = .picture, .box = box }, file, report);
    var memory: ?Decoded.Memory = null;
    defer closeFd(x);
    errdefer if (memory) |m| free(gpa, m) else if (x.payload == .heap) x.release(gpa);
    const r = x.reply;
    const pixels = @as(u64, r.width) * r.height;
    if (r.status == .ok) {
        if (pixels == 0 or @as(u64, r.full_width) * r.full_height > protocol.max_picture_pixels or r.width > r.full_width or r.height > r.full_height)
            return failed(report, "helper picture out of limits");
    } else if (r.width != 0 or r.height != 0 or r.full_width != 0 or r.full_height != 0) return failed(report, "helper sent a malformed reply");
    memory = try payloadOf(M, x, @intCast(if (r.status == .ok) pixels * 3 else 0), report);
    return .{ .width = r.width, .height = r.height, .full_width = r.full_width, .full_height = r.full_height, .orientation = r.orientation, .pixels = bytesOf(memory.?), .memory = memory.? };
}

fn closeFd(x: anytype) void {
    if (x.payload == .fd) closeDescriptor(x.payload.fd);
}

/// A descriptor the helper sent us has one owner; closing it twice would close whatever
/// another thread opened under the same number meanwhile, so a second close is a bug.
fn closeDescriptor(fd: linux.fd_t) void {
    if (linux.errno(linux.close(fd)) == .BADF) unreachable;
}

fn bytesOf(m: Decoded.Memory) []align(std.heap.page_size_min) u8 {
    return switch (m) {
        .mapped, .heap => |b| b,
    };
}

fn free(gpa: Allocator, m: Decoded.Memory) void {
    switch (m) {
        .mapped => |b| SharedMemory.unmap(b),
        .heap => |h| gpa.free(h),
    }
}

fn decodeReply(comptime M: type, packet: []const u8, id: u32, report: ?*Report) Error!M.Fields {
    const reply = M.decode(packet) catch |err| return failed(report, switch (err) {
        error.WrongVersion => "helper speaks another protocol version",
        error.InvalidMessage => "helper sent a malformed reply",
    });
    if (reply.id != id) return failed(report, "helper answered another request");
    return reply;
}

fn readImage(gpa: Allocator, h: protocol.Header, payload: []align(std.heap.page_size_min) u8, report: ?*Report) Error!raw.SensorImage {
    var why: Diagnostic = .{ .reason = "" };
    return protocol.readImage(gpa, h, payload, &why) catch |err| switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        error.InvalidMessage, error.WrongVersion => {
            // The helper's image breaks a promise: say which, as the helper's fault.
            if (report) |r| r.diagnostic = .{ .reason = "helper sent an invalid image", .value = why.value };
            return error.HelperFailed;
        },
    };
}

/// The error a failure status stands for, its diagnostic copied for the caller.
fn failure(status: protocol.Status, diagnostic: protocol.WireDiagnostic, report: ?*Report) Error {
    var scratch: [protocol.WireDiagnostic.max_reason]u8 = undefined;
    const text = if (report) |r| &r.text else &scratch;
    const d = diagnostic.toDiagnostic(text) catch return failed(report, "helper sent a malformed diagnostic");
    if (report) |r| r.diagnostic = d orelse .{ .reason = "" };
    return switch (status) {
        .ok => unreachable,
        .unsupported => error.Unsupported,
        .invalid_data => error.InvalidData,
        .read_failed => error.ReadFailed,
        .too_large => error.FileTooLarge,
        .out_of_memory => error.OutOfMemory,
        .bad_request => error.HelperFailed,
    };
}

fn failed(report: ?*Report, reason: []const u8) Error {
    Report.set(report, reason);
    return error.HelperFailed;
}

fn gone(report: ?*Report) Error {
    Report.set(report, "helper gone");
    return error.HelperGone;
}

test {
    _ = @import("tests/isolation_test.zig");
}
