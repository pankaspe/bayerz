//! The helper's side: read the file a request names, answer with the image. Runs in the
//! sandboxed `bayerz-decode`, or in Bayerz itself for the in-process backend; the code is the
//! same, only where the payload lives differs.

const std = @import("std");
const Allocator = std.mem.Allocator;
const linux = std.os.linux;
const core = @import("bz_core");
const raw = @import("bz_raw");
const protocol = @import("protocol.zig");
const Channel = @import("Channel.zig");
const SharedMemory = @import("SharedMemory.zig");
const Request = protocol.Request;
const Reply = protocol.Reply;

/// Where a reply's payload is built.
pub const Memory = enum {
    /// A sealed memfd, to send to another process.
    shared,
    /// Memory from the allocator, for a reader in this process.
    heap,
};

/// A payload ready to hand over.
pub const Payload = union(Memory) {
    /// A sealed memfd.
    shared: linux.fd_t,
    heap: []align(std.heap.page_size_min) u8,

    /// Frees a payload that was not handed over.
    pub fn deinit(p: *Payload, gpa: Allocator) void {
        switch (p.*) {
            .shared => |fd| _ = linux.close(fd),
            .heap => |h| gpa.free(h),
        }
        p.* = undefined;
    }
};

/// A reply, and its payload when the status is `ok`.
pub const Answer = struct {
    reply: [Reply.size]u8,
    payload: ?Payload = null,
};

/// Answers the request in `packet`, about `file` (the descriptor that came with it; not
/// closed here). Never fails: every failure is a reply.
pub fn handle(gpa: Allocator, io: std.Io, packet: []const u8, file: ?std.Io.File, memory: Memory) Answer {
    const request = Request.decode(packet) catch |err| return refuse(0, .bad_request, switch (err) {
        error.WrongVersion => "request of another protocol version",
        error.InvalidMessage => "malformed request",
    });
    const f = file orelse return refuse(request.id, .bad_request, "request without a file");
    return switch (request.kind) {
        .decode => decode(gpa, io, request.id, f, memory),
    };
}

fn decode(gpa: Allocator, io: std.Io, id: u32, file: std.Io.File, memory: Memory) Answer {
    // The length through the descriptor alone: the sandbox allows no call that takes a path.
    const end = linux.lseek(file.handle, 0, linux.SEEK.END);
    if (linux.errno(end) != .SUCCESS) return refuse(id, .read_failed, "file length unknown");
    var paged = raw.PagedFile.initSized(gpa, io, file, end) catch |err| return switch (err) {
        error.OutOfMemory => refuse(id, .out_of_memory, "out of memory"),
        error.FileTooLarge => refuse(id, .too_large, "file larger than any raw file"),
    };
    defer paged.deinit(gpa);

    var diag: core.Diagnostic = .{ .reason = "" };
    var image = raw.load(gpa, io, paged.source(), &diag) catch |err| {
        if (paged.read_failed) return refuse(id, .read_failed, "read error");
        const status: protocol.Status = switch (err) {
            error.OutOfMemory => .out_of_memory,
            error.Unsupported => .unsupported,
            error.InvalidData => .invalid_data,
            error.Canceled => .read_failed,
        };
        return fail(id, status, diag);
    };
    defer image.deinit(gpa);

    const header: protocol.Header = .of(image);
    const size = header.layout().?.size;
    const payload: Payload = switch (memory) {
        .shared => .{ .shared = shared(image, size) catch return refuse(id, .out_of_memory, "shared memory unavailable") },
        .heap => blk: {
            const bytes = gpa.alignedAlloc(u8, .fromByteUnits(std.heap.page_size_min), size) catch
                return refuse(id, .out_of_memory, "out of memory for the payload");
            protocol.writePayload(image, bytes);
            break :blk .{ .heap = bytes };
        },
    };
    return .{
        .reply = Reply.encode(.{ .id = id, .status = .ok, .diagnostic = .{}, .image = header }),
        .payload = payload,
    };
}

/// A sealed memfd holding `image`'s payload of `size` bytes.
fn shared(image: raw.SensorImage, size: usize) (SharedMemory.CreateError || error{SystemResources})!linux.fd_t {
    var m: SharedMemory = try .create(size);
    errdefer m.deinit();
    protocol.writePayload(image, m.bytes);
    return m.seal();
}

fn refuse(id: u32, status: protocol.Status, reason: []const u8) Answer {
    return fail(id, status, .{ .reason = reason });
}

fn fail(id: u32, status: protocol.Status, diag: core.Diagnostic) Answer {
    return .{ .reply = Reply.encode(.{ .id = id, .status = status, .diagnostic = .from(diag), .image = .{} }) };
}

pub const ServeError = error{SystemResources};

/// Answers requests on `channel` until the other end closes it.
pub fn serve(gpa: Allocator, io: std.Io, channel: Channel) ServeError!void {
    var buf: [Request.size + 1]u8 = undefined;
    while (true) {
        const packet = channel.receive(&buf) catch |err| switch (err) {
            error.Closed => return,
            // Refused and its descriptors closed; say so and go on.
            error.InvalidPacket => {
                try sendAnswer(channel, refuse(0, .bad_request, "malformed request"));
                continue;
            },
            error.SystemResources => return error.SystemResources,
        };
        const file: ?std.Io.File = if (packet.fd) |fd| .{ .handle = fd, .flags = .{ .nonblocking = false } } else null;
        defer if (packet.fd) |fd| {
            _ = linux.close(fd);
        };
        try sendAnswer(channel, handle(gpa, io, packet.bytes, file, .shared));
    }
}

fn sendAnswer(channel: Channel, answer: Answer) ServeError!void {
    const fd: ?linux.fd_t = if (answer.payload) |p| p.shared else null;
    defer if (fd) |f| {
        _ = linux.close(f);
    };
    channel.send(&answer.reply, fd) catch |err| switch (err) {
        // The requester is gone: nothing to answer; the next receive ends the loop.
        error.Closed => {},
        else => return error.SystemResources,
    };
}
