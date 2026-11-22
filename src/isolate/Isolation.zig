//! How Bayerz reads a RAW file without parsing it itself: it asks a helper, and checks the
//! answer. Backends:
//! - `helper`: a channel to a helper process (`bayerz-decode`); the image arrives in a sealed
//!   shared memory region, mapped here without a copy.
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
/// The text of the last diagnostic from the helper.
reason: [protocol.WireDiagnostic.max_reason]u8 = undefined,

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
    /// The helper is gone, refused the request, or answered outside the protocol; the
    /// diagnostic says which. Never a reason to trust the file less or more: ask again.
    HelperFailed,
} || Allocator.Error;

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
        protocol.freeTables(gpa, &d.image);
        switch (d.memory) {
            .mapped => |m| SharedMemory.unmap(m),
            .heap => |h| gpa.free(h),
        }
        d.* = undefined;
    }
};

/// Reads the RAW file `file` (open for reading; stays the caller's). On failure `diag`, when
/// given, says why; its reason is valid until the next call on `iso`.
pub fn decode(iso: *Isolation, gpa: Allocator, io: std.Io, file: std.Io.File, diag: ?*Diagnostic) Error!Decoded {
    const id = iso.next_id;
    iso.next_id +%= 1;
    const request = Request.encode(.{ .id = id, .kind = .decode });
    switch (iso.backend) {
        .in_process => {
            var answer = helper.handle(gpa, io, &request, file, .heap);
            errdefer if (answer.payload) |*p| p.deinit(gpa);
            const payload: ?[]align(std.heap.page_size_min) u8 = if (answer.payload) |p| p.heap else null;
            const image = try iso.accept(gpa, id, &answer.reply, payload, diag);
            return .{ .image = image, .memory = .{ .heap = payload.? } };
        },
        .helper => |channel| {
            channel.send(&request, file.handle) catch |err| return helperFailed(diag, switch (err) {
                error.Closed => "helper gone",
                else => "cannot send to the helper",
            });
            var buf: [Reply.size + 1]u8 = undefined;
            const packet = channel.receive(&buf) catch |err| return helperFailed(diag, switch (err) {
                error.Closed => "helper gone",
                error.InvalidPacket => "helper sent a malformed packet",
                error.SystemResources => "cannot receive from the helper",
            });
            defer if (packet.fd) |fd| {
                _ = linux.close(fd);
            };
            const reply = try decodeReply(packet.bytes, id, diag);
            if ((reply.status == .ok) != (packet.fd != null)) return helperFailed(diag, "helper reply and payload do not match");
            if (reply.status != .ok) return iso.failure(reply, diag);
            const layout = reply.image.layout() orelse return helperFailed(diag, "helper reply out of limits");
            const mapped = SharedMemory.receive(packet.fd.?, layout.size) catch |err| switch (err) {
                error.InvalidRegion => return helperFailed(diag, "helper payload not a sealed region of its size"),
                error.SystemResources => return error.OutOfMemory,
            };
            errdefer SharedMemory.unmap(mapped);
            const image = try readImage(gpa, reply.image, mapped, diag);
            return .{ .image = image, .memory = .{ .mapped = mapped } };
        },
    }
}

/// The image of reply `packet`, with `payload` (present when the status is ok).
fn accept(iso: *Isolation, gpa: Allocator, id: u32, packet: []const u8, payload: ?[]align(std.heap.page_size_min) u8, diag: ?*Diagnostic) Error!raw.SensorImage {
    const reply = try decodeReply(packet, id, diag);
    if ((reply.status == .ok) != (payload != null)) return helperFailed(diag, "helper reply and payload do not match");
    if (reply.status != .ok) return iso.failure(reply, diag);
    return readImage(gpa, reply.image, payload.?, diag);
}

fn decodeReply(packet: []const u8, id: u32, diag: ?*Diagnostic) Error!Reply.Fields {
    const reply = Reply.decode(packet) catch |err| return helperFailed(diag, switch (err) {
        error.WrongVersion => "helper speaks another protocol version",
        error.InvalidMessage => "helper sent a malformed reply",
    });
    if (reply.id != id) return helperFailed(diag, "helper answered another request");
    return reply;
}

fn readImage(gpa: Allocator, h: protocol.Header, payload: []align(std.heap.page_size_min) u8, diag: ?*Diagnostic) Error!raw.SensorImage {
    var why: Diagnostic = .{ .reason = "" };
    return protocol.readImage(gpa, h, payload, &why) catch |err| switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        error.InvalidMessage, error.WrongVersion => {
            // The helper's image breaks a promise: say which, as the helper's fault.
            Diagnostic.set(diag, .{ .reason = "helper sent an invalid image", .value = why.value });
            return error.HelperFailed;
        },
    };
}

/// The error a reply with a failure status stands for, its diagnostic copied for the caller.
fn failure(iso: *Isolation, reply: Reply.Fields, diag: ?*Diagnostic) Error {
    const d = reply.diagnostic.toDiagnostic(&iso.reason) catch return helperFailed(diag, "helper sent a malformed diagnostic");
    if (d) |v| Diagnostic.set(diag, v);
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

fn helperFailed(diag: ?*Diagnostic, reason: []const u8) Error {
    Diagnostic.set(diag, .{ .reason = reason });
    return error.HelperFailed;
}

test {
    _ = @import("tests/isolation_test.zig");
}
