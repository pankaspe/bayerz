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

    const Memory = union(enum) {
        mapped: []align(std.heap.page_size_min) u8,
        heap: []align(std.heap.page_size_min) u8,
    };

    pub fn deinit(d: *Decoded, gpa: Allocator) void {
        d.image.deinitTables(gpa);
        switch (d.memory) {
            .mapped => |m| SharedMemory.unmap(m),
            .heap => |h| gpa.free(h),
        }
        d.* = undefined;
    }
};

/// Reads the RAW file `file` (open for reading; stays the caller's). On failure `report`,
/// when given, says why.
pub fn decode(iso: *Isolation, gpa: Allocator, io: std.Io, file: std.Io.File, report: ?*Report) Error!Decoded {
    const id = iso.next_id;
    iso.next_id +%= 1;
    const request = Request.encode(.{ .id = id, .kind = .decode });
    switch (iso.backend) {
        .in_process => {
            var answer = helper.handle(gpa, io, &request, file, .heap);
            errdefer if (answer.payload) |*p| p.deinit(gpa);
            const payload: ?[]align(std.heap.page_size_min) u8 = if (answer.payload) |p| p.heap else null;
            const image = try accept(gpa, id, &answer.reply, payload, report);
            return .{ .image = image, .memory = .{ .heap = payload.? } };
        },
        .helper => |channel| {
            channel.send(&request, file.handle) catch |err| return switch (err) {
                error.Closed => gone(report),
                else => failed(report, "cannot send to the helper"),
            };
            var buf: [Reply.size + 1]u8 = undefined;
            const packet = channel.receiveWithin(&buf, iso.timeout_ms) catch |err| return switch (err) {
                error.Closed => gone(report),
                error.TimedOut => {
                    Report.set(report, "helper did not answer in time");
                    return error.TimedOut;
                },
                error.InvalidPacket => failed(report, "helper sent a malformed packet"),
                error.SystemResources => failed(report, "cannot receive from the helper"),
            };
            defer if (packet.fd) |fd| {
                _ = linux.close(fd);
            };
            const reply = try decodeReply(packet.bytes, id, report);
            if ((reply.status == .ok) != (packet.fd != null)) return failed(report, "helper reply and payload do not match");
            if (reply.status != .ok) return failure(reply, report);
            const layout = reply.image.layout() orelse return failed(report, "helper reply out of limits");
            const mapped = SharedMemory.receive(packet.fd.?, layout.size) catch |err| switch (err) {
                error.InvalidRegion => return failed(report, "helper payload not a sealed region of its size"),
                error.SystemResources => return error.OutOfMemory,
            };
            errdefer SharedMemory.unmap(mapped);
            const image = try readImage(gpa, reply.image, mapped, report);
            return .{ .image = image, .memory = .{ .mapped = mapped } };
        },
    }
}

/// The image of reply `packet`, with `payload` (present when the status is ok).
fn accept(gpa: Allocator, id: u32, packet: []const u8, payload: ?[]align(std.heap.page_size_min) u8, report: ?*Report) Error!raw.SensorImage {
    const reply = try decodeReply(packet, id, report);
    if ((reply.status == .ok) != (payload != null)) return failed(report, "helper reply and payload do not match");
    if (reply.status != .ok) return failure(reply, report);
    return readImage(gpa, reply.image, payload.?, report);
}

fn decodeReply(packet: []const u8, id: u32, report: ?*Report) Error!Reply.Fields {
    const reply = Reply.decode(packet) catch |err| return failed(report, switch (err) {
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

/// The error a reply with a failure status stands for, its diagnostic copied for the caller.
fn failure(reply: Reply.Fields, report: ?*Report) Error {
    var scratch: [protocol.WireDiagnostic.max_reason]u8 = undefined;
    const text = if (report) |r| &r.text else &scratch;
    const d = reply.diagnostic.toDiagnostic(text) catch return failed(report, "helper sent a malformed diagnostic");
    if (report) |r| r.diagnostic = d orelse .{ .reason = "" };
    return switch (reply.status) {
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
