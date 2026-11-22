//! The helper's side: read the file a request names, answer with the image. Runs in the
//! sandboxed `bayerz-decode`, or in Bayerz itself for the in-process backend; the code is the
//! same, only where the payload lives differs.
//!
//! In the helper process the samples are decoded straight into the memory file that becomes
//! the payload, so there is no copy. A sealed payload cannot be reused, and a new memory file
//! costs its pages, so the next one is prepared as soon as a reply is sent: its pages are
//! populated by a thread while the helper waits for the next request, or decodes it.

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
const page = std.heap.page_size_min;

/// Where a reply's payload is built.
pub const Memory = union(enum) {
    /// Sealed memory files, to send to another process.
    shared: *Payloads,
    /// Memory from the allocator, for a reader in this process.
    heap,
};

/// A payload ready to hand over.
pub const Payload = union(enum) {
    /// A sealed memfd.
    shared: linux.fd_t,
    heap: []align(page) u8,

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

    const pixels: Allocator = switch (memory) {
        .shared => |p| p.allocator(),
        .heap => gpa,
    };
    var diag: core.Diagnostic = .{ .reason = "" };
    var image = raw.loadInto(gpa, pixels, io, paged.source(), &diag) catch |err| {
        if (paged.read_failed) return refuse(id, .read_failed, "read error");
        const status: protocol.Status = switch (err) {
            error.OutOfMemory => .out_of_memory,
            error.Unsupported => .unsupported,
            error.InvalidData => .invalid_data,
            error.Canceled => .read_failed,
        };
        return fail(id, status, diag);
    };
    defer image.deinitTables(gpa);
    // Shared samples are released by `finish` (they become the payload), or here on failure.
    defer switch (memory) {
        .shared => |p| p.taken = false,
        .heap => gpa.free(image.pixels),
    };

    const header: protocol.Header = .of(image);
    const size = header.layout().?.size;
    const payload: Payload = switch (memory) {
        .shared => |p| .{ .shared = p.finish(image, size) catch return refuse(id, .out_of_memory, "shared memory unavailable") },
        .heap => blk: {
            const bytes = gpa.alignedAlloc(u8, .fromByteUnits(page), size) catch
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

fn refuse(id: u32, status: protocol.Status, reason: []const u8) Answer {
    return fail(id, status, .{ .reason = reason });
}

fn fail(id: u32, status: protocol.Status, diag: core.Diagnostic) Answer {
    return .{ .reply = Reply.encode(.{ .id = id, .status = status, .diagnostic = .from(diag), .image = .{} }) };
}

/// The memory file the next payload is decoded into: created ahead, its pages populated by a
/// thread. Its allocator serves one allocation, the samples, from the start of the file.
pub const Payloads = struct {
    file: ?SharedMemory = null,
    populator: ?std.Thread = null,
    /// The samples are allocated from the file.
    taken: bool = false,

    /// Creates the next file, of `size` bytes, and starts populating its pages. Without
    /// memory for it, nothing is prepared: the next request creates its file itself.
    pub fn prepare(p: *Payloads, size: usize) void {
        std.debug.assert(p.file == null);
        p.file = SharedMemory.create(size) catch return;
        p.populator = std.Thread.spawn(.{ .stack_size = 64 * 1024 }, populate, .{p.file.?.bytes}) catch null;
    }

    fn populate(bytes: []align(page) u8) void {
        // MADV_POPULATE_WRITE (Linux 5.14): fault every page in, writable. Older kernels
        // refuse it; the decoder then faults them itself.
        _ = linux.madvise(bytes.ptr, bytes.len, 23);
    }

    fn join(p: *Payloads) void {
        if (p.populator) |t| t.join();
        p.populator = null;
    }

    /// Frees a prepared file.
    pub fn deinit(p: *Payloads) void {
        p.join();
        if (p.file) |*f| f.deinit();
        p.* = .{};
    }

    /// Makes the file hold exactly `size` bytes, mapped. Existing content stays.
    fn resize(p: *Payloads, size: usize) error{SystemResources}!void {
        p.join();
        const f = &p.file.?;
        if (f.bytes.len == size) return;
        SharedMemory.unmap(f.bytes);
        f.bytes = &.{};
        if (linux.errno(linux.ftruncate(f.fd, @intCast(size))) != .SUCCESS) return error.SystemResources;
        const addr = linux.mmap(null, size, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, f.fd, 0);
        if (linux.errno(addr) != .SUCCESS) return error.SystemResources;
        f.bytes = @as([*]align(page) u8, @ptrFromInt(addr))[0..size];
    }

    /// Writes the rest of `image`'s payload (its samples are already in the file), seals the
    /// file and returns it; the next request gets a new one, prepared here.
    fn finish(p: *Payloads, image: raw.SensorImage, size: usize) error{SystemResources}!linux.fd_t {
        std.debug.assert(p.taken and @intFromPtr(image.pixels.ptr) == @intFromPtr(p.file.?.bytes.ptr));
        p.taken = false;
        try p.resize(size);
        protocol.writeTables(image, p.file.?.bytes);
        var f = p.file.?;
        p.file = null;
        const fd = f.seal() catch |err| {
            f.deinit();
            return err;
        };
        p.prepare(size);
        return fd;
    }

    fn allocator(p: *Payloads) Allocator {
        return .{ .ptr = p, .vtable = &.{
            .alloc = alloc,
            .resize = Allocator.noResize,
            .remap = Allocator.noRemap,
            .free = free,
        } };
    }

    fn alloc(ctx: *anyopaque, len: usize, alignment: std.mem.Alignment, ret_addr: usize) ?[*]u8 {
        _ = ret_addr;
        const p: *Payloads = @ptrCast(@alignCast(ctx));
        if (p.taken or alignment.toByteUnits() > page) return null;
        if (p.file == null) {
            p.file = SharedMemory.create(len) catch return null;
        } else if (p.file.?.bytes.len < len) {
            p.resize(len) catch return null;
        }
        p.taken = true;
        return p.file.?.bytes.ptr;
    }

    fn free(ctx: *anyopaque, memory: []u8, alignment: std.mem.Alignment, ret_addr: usize) void {
        _ = memory;
        _ = alignment;
        _ = ret_addr;
        const p: *Payloads = @ptrCast(@alignCast(ctx));
        p.taken = false;
    }
};

pub const ServeError = error{SystemResources};

/// Answers requests on `channel` until the other end closes it.
pub fn serve(gpa: Allocator, io: std.Io, channel: Channel) ServeError!void {
    var payloads: Payloads = .{};
    defer payloads.deinit();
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
        try sendAnswer(channel, handle(gpa, io, packet.bytes, file, .{ .shared = &payloads }));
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
