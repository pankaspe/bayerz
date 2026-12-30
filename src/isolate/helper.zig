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
const describe_ = @import("bz_describe");
const protocol = @import("protocol.zig");
const picture_ = @import("picture.zig");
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

/// A reply, and its payload when there is one.
pub const Answer = struct {
    buf: [protocol.max_reply]u8 = undefined,
    len: usize = 0,
    payload: ?Payload = null,

    /// The reply's bytes.
    pub fn reply(a: *const Answer) []const u8 {
        return a.buf[0..a.len];
    }

    fn of(comptime M: type, fields: M.Fields) Answer {
        var a: Answer = .{ .len = M.size };
        a.buf[0..M.size].* = M.encode(fields);
        return a;
    }
};

/// Answers the request in `packet`, about `file` (the descriptor that came with it; not
/// closed here). Never fails: every failure is a reply.
pub fn handle(gpa: Allocator, io: std.Io, packet: []const u8, file: ?std.Io.File, memory: Memory) Answer {
    const request = Request.decode(packet) catch |err| return refuse(0, .bad_request, switch (err) {
        error.WrongVersion => "request of another protocol version",
        error.InvalidMessage => "malformed request",
    });
    const f = file orelse {
        const why: core.Diagnostic = .{ .reason = "request without a file" };
        return switch (request.kind) {
            .decode => failAs(Reply, request.id, .bad_request, why),
            .describe => failAs(protocol.DescribeReply, request.id, .bad_request, why),
            .preview => failAs(protocol.PreviewReply, request.id, .bad_request, why),
            .small => failAs(protocol.SmallReply, request.id, .bad_request, why),
            .picture => failAs(protocol.PictureReply, request.id, .bad_request, why),
        };
    };
    return switch (request.kind) {
        .decode => decode(gpa, io, request.id, f, memory),
        .describe => describe(gpa, io, request.id, request.describe, f, memory),
        .preview => preview(gpa, io, request.id, f),
        .small => small(gpa, io, request.id, f, memory),
        .picture => picture(gpa, io, request.id, request.box, f, memory),
    };
}

/// The file's length through the descriptor alone: the sandbox allows no call that takes a
/// path.
fn fileLength(file: std.Io.File) ?u64 {
    const end = linux.lseek(file.handle, 0, linux.SEEK.END);
    return if (linux.errno(end) == .SUCCESS) end else null;
}

/// The file's metadata, or the answer saying why there is none (as a reply of type `M`).
fn metadata(comptime M: type, paged: *raw.PagedFile, id: u32) union(enum) { ok: raw.Metadata, answer: Answer } {
    var diag: core.Diagnostic = .{ .reason = "" };
    const m = raw.Metadata.read(paged.source(), &diag) catch |err| {
        if (paged.read_failed) return .{ .answer = failAs(M, id, .read_failed, .{ .reason = "read error" }) };
        return .{ .answer = failAs(M, id, switch (err) {
            error.NotTiff => .unsupported,
            error.InvalidIfd => .invalid_data,
        }, diag) };
    };
    return .{ .ok = m };
}

fn openPaged(comptime M: type, gpa: Allocator, io: std.Io, id: u32, file: std.Io.File) union(enum) { ok: raw.PagedFile, answer: Answer } {
    const len = fileLength(file) orelse return .{ .answer = failAs(M, id, .read_failed, .{ .reason = "file length unknown" }) };
    const paged = raw.PagedFile.initSized(gpa, io, file, len) catch |err| return .{ .answer = switch (err) {
        error.OutOfMemory => failAs(M, id, .out_of_memory, .{ .reason = "out of memory" }),
        error.FileTooLarge => failAs(M, id, .too_large, .{ .reason = "file larger than any raw file" }),
    } };
    return .{ .ok = paged };
}

fn describe(gpa: Allocator, io: std.Io, id: u32, options: protocol.Describe, file: std.Io.File, memory: Memory) Answer {
    const M = protocol.DescribeReply;
    var paged = switch (openPaged(M, gpa, io, id, file)) {
        .ok => |p| p,
        .answer => |a| return a,
    };
    defer paged.deinit(gpa);
    // Values are read while the document is written: it counts only if every read succeeded.
    var doc: std.Io.Writer.Allocating = .init(gpa);
    defer doc.deinit();
    const other = if (options.structure) null else raw.identify.identify(paged.source());
    const len = paged.region.len;
    paged.load(0, @min(len, picture_.head_len)) catch return failAs(M, id, .read_failed, .{ .reason = "read error" });
    const kind = picture_.Kind.of(paged.region[0..@min(len, picture_.head_len)]);
    (if (other) |i| describe_.writeIdentity(&doc.writer, options.json, len, i) else if (kind != null and kind != .tiff) blk: {
        const exif = if (kind == .jpeg) jpeg: {
            // What it says of itself is at its start; the whole file only when that was not enough.
            var why: raw.jpeg.Error = error.InvalidData;
            const said = for ([_]usize{ @min(len, 256 << 10), len }) |n| {
                paged.load(0, n) catch return failAs(M, id, .read_failed, .{ .reason = "read error" });
                break raw.jpeg.info(paged.region[0..n]) catch |err| {
                    why = err;
                    continue;
                };
            } else return if (why == error.Unsupported)
                failAs(M, id, .unsupported, .{ .reason = unread_jpeg })
            else
                failAs(M, id, .invalid_data, .{ .reason = "damaged JPEG" });
            break :jpeg said.exif;
        } else picture_.exifIn(paged.source(), kind.?);
        // Its EXIF is a TIFF of its own: read as a RAW's. A picture without it says its kind.
        if (exif) |b| if (raw.Metadata.read(.init(b), null)) |meta| {
            var m = meta;
            m.picture = kind.?.name();
            break :blk describe_.write(&doc.writer, .{ .structure = options.structure, .json = options.json }, len, m);
        } else |_| {};
        break :blk describe_.writePicture(&doc.writer, options.json, len, kind.?.name());
    } else switch (metadata(M, &paged, id)) {
        .ok => |meta| blk: {
            var m = meta;
            if (raw.tiff_picture.isPicture(m)) m.picture = picture_.Kind.tiff.name();
            break :blk describe_.write(&doc.writer, .{ .structure = options.structure, .json = options.json }, len, m);
        },
        .answer => |a| return a,
    }) catch
        return failAs(M, id, .out_of_memory, .{ .reason = "out of memory" });
    if (paged.read_failed) return failAs(M, id, .read_failed, .{ .reason = "read error" });
    const text = doc.written();
    if (text.len > describe_.max_document) return failAs(M, id, .invalid_data, .{ .reason = "description too large", .value = text.len, .expected = describe_.max_document });
    const payload: Payload = switch (memory) {
        .shared => .{ .shared = sealedCopy(text) catch return failAs(M, id, .out_of_memory, .{ .reason = "shared memory unavailable" }) },
        .heap => blk: {
            const bytes = gpa.alignedAlloc(u8, .fromByteUnits(page), text.len) catch
                return failAs(M, id, .out_of_memory, .{ .reason = "out of memory for the payload" });
            @memcpy(bytes, text);
            break :blk .{ .heap = bytes };
        },
    };
    var a: Answer = .of(M, .{ .id = id, .status = .ok, .diagnostic = .{}, .len = @intCast(text.len) });
    a.payload = payload;
    return a;
}

/// A sealed memfd holding a copy of `bytes`.
fn sealedCopy(bytes: []const u8) (SharedMemory.CreateError || error{SystemResources})!linux.fd_t {
    var m: SharedMemory = try .create(bytes.len);
    errdefer m.deinit();
    @memcpy(m.bytes, bytes);
    return m.seal();
}

fn preview(gpa: Allocator, io: std.Io, id: u32, file: std.Io.File) Answer {
    const M = protocol.PreviewReply;
    var paged = switch (openPaged(M, gpa, io, id, file)) {
        .ok => |p| p,
        .answer => |a| return a,
    };
    defer paged.deinit(gpa);
    const m = switch (metadata(M, &paged, id)) {
        .ok => |v| v,
        .answer => |a| return a,
    };
    const found = largestPreview(m, &paged) catch return failAs(M, id, .read_failed, .{ .reason = "read error" });
    return .of(M, .{ .id = id, .status = .ok, .diagnostic = .{}, .preview = found });
}

fn small(gpa: Allocator, io: std.Io, id: u32, file: std.Io.File, memory: Memory) Answer {
    const M = protocol.SmallReply;
    var paged = switch (openPaged(M, gpa, io, id, file)) {
        .ok => |p| p,
        .answer => |a| return a,
    };
    defer paged.deinit(gpa);
    const len = paged.region.len;
    paged.load(0, @min(len, 2)) catch return failAs(M, id, .read_failed, .{ .reason = "read error" });
    var at: usize = 0;
    var size: usize = len;
    var orientation: core.Orientation = .normal;
    if (len < 2 or paged.region[0] != 0xff or paged.region[1] != 0xd8) {
        const m = switch (metadata(M, &paged, id)) {
            .ok => |v| v,
            .answer => |a| return a,
        };
        const p = (largestPreview(m, &paged) catch return failAs(M, id, .read_failed, .{ .reason = "read error" })) orelse
            return failAs(M, id, .unsupported, .{ .reason = "no JPEG embedded in the file" });
        if (p.offset > len or p.length > len - p.offset) return failAs(M, id, .invalid_data, .{ .reason = "embedded JPEG outside the file" });
        at = @intCast(p.offset);
        size = @intCast(p.length);
        orientation = core.Orientation.fromTag(m.exif.orientation orelse 1) orelse .normal;
    }
    paged.load(at, size) catch return failAs(M, id, .read_failed, .{ .reason = "read error" });
    var read = raw.jpeg_small.decode(gpa, paged.region[at..][0..size]) catch |err| return switch (err) {
        error.OutOfMemory => failAs(M, id, .out_of_memory, .{ .reason = "out of memory" }),
        error.InvalidData => failAs(M, id, .invalid_data, .{ .reason = "damaged JPEG" }),
        error.Unsupported => failAs(M, id, .unsupported, .{ .reason = "JPEG of a kind not read (progressive, 12-bit, too large)" }),
    };
    defer read.deinit(gpa);
    const payload = payloadOf(gpa, read.pixels, memory) catch |err| return failAs(M, id, .out_of_memory, .{ .reason = @errorName(err) });
    var a: Answer = .of(M, .{ .id = id, .status = .ok, .diagnostic = .{}, .width = read.width, .height = read.height, .orientation = orientation });
    a.payload = payload;
    return a;
}

/// A copy of `bytes` to hand over.
fn payloadOf(gpa: Allocator, bytes: []const u8, memory: Memory) error{ SharedMemoryUnavailable, OutOfMemory }!Payload {
    switch (memory) {
        .shared => return .{ .shared = sealedCopy(bytes) catch return error.SharedMemoryUnavailable },
        .heap => {
            const copy = try gpa.alignedAlloc(u8, .fromByteUnits(page), bytes.len);
            @memcpy(copy, bytes);
            return .{ .heap = copy };
        },
    }
}

const unread_jpeg = "JPEG of a kind not read (CMYK, 12-bit, arithmetic-coded, too large)";

fn picture(gpa: Allocator, io: std.Io, id: u32, box: u32, file: std.Io.File, memory: Memory) Answer {
    const M = protocol.PictureReply;
    var paged = switch (openPaged(M, gpa, io, id, file)) {
        .ok => |p| p,
        .answer => |a| return a,
    };
    defer paged.deinit(gpa);
    const len = paged.region.len;
    paged.load(0, @min(len, picture_.head_len)) catch return failAs(M, id, .read_failed, .{ .reason = "read error" });
    const kind = picture_.Kind.of(paged.region[0..@min(len, picture_.head_len)]) orelse return failAs(M, id, .unsupported, .{ .reason = "not a picture of a kind read" });
    paged.load(0, len) catch return failAs(M, id, .read_failed, .{ .reason = "read error" });
    var read = picture_.read(gpa, paged.region[0..len], box) catch |err| return switch (err) {
        error.OutOfMemory => failAs(M, id, .out_of_memory, .{ .reason = "out of memory" }),
        error.InvalidData => failAs(M, id, .invalid_data, .{ .reason = switch (kind) {
            inline else => |k| "damaged " ++ comptime k.name(),
        } }),
        error.Unsupported => failAs(M, id, .unsupported, .{ .reason = switch (kind) {
            .jpeg => unread_jpeg,
            .png => "PNG too large",
            .webp => "WebP of a kind not read",
            .tiff => "TIFF of a kind not read (CMYK, Lab, a sensor's data, a rare compression, too large)",
        } }),
    };
    defer read.deinit(gpa);
    const payload = payloadOf(gpa, read.pixels, memory) catch |err| return failAs(M, id, .out_of_memory, .{ .reason = @errorName(err) });
    var a: Answer = .of(M, .{
        .id = id,
        .status = .ok,
        .diagnostic = .{},
        .width = read.width,
        .height = read.height,
        .full_width = read.full_width,
        .full_height = read.full_height,
        .orientation = read.orientation,
    });
    a.payload = payload;
    return a;
}

/// The largest embedded JPEG. A read failure while looking is an error: the candidate it hid
/// may have been the largest, so a smaller one is never taken for it.
pub fn largestPreview(m: raw.Metadata, paged: *const raw.PagedFile) error{ReadFailed}!?raw.previews.Preview {
    const p = raw.previews.find(m).largest();
    if (paged.read_failed) return error.ReadFailed;
    return p;
}

fn failAs(comptime M: type, id: u32, status: protocol.Status, diag: core.Diagnostic) Answer {
    var fields: M.Fields = undefined;
    fields.id = id;
    fields.status = status;
    fields.diagnostic = .from(diag);
    switch (M) {
        Reply => fields.image = .{},
        protocol.DescribeReply => fields.len = 0,
        protocol.PreviewReply => fields.preview = null,
        protocol.SmallReply => {
            fields.width = 0;
            fields.height = 0;
            fields.orientation = .normal;
        },
        protocol.PictureReply => fields = .{ .id = id, .status = status, .diagnostic = .from(diag) },
        else => @compileError("not a reply"),
    }
    return .of(M, fields);
}

fn decode(gpa: Allocator, io: std.Io, id: u32, file: std.Io.File, memory: Memory) Answer {
    var paged = switch (openPaged(Reply, gpa, io, id, file)) {
        .ok => |p| p,
        .answer => |a| return a,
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
    var a: Answer = .of(Reply, .{ .id = id, .status = .ok, .diagnostic = .{}, .image = header });
    a.payload = payload;
    return a;
}

/// A decode reply with a failure status.
fn refuse(id: u32, status: protocol.Status, reason: []const u8) Answer {
    return failAs(Reply, id, status, .{ .reason = reason });
}

fn fail(id: u32, status: protocol.Status, diag: core.Diagnostic) Answer {
    return failAs(Reply, id, status, diag);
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
    channel.send(answer.reply(), fd) catch |err| switch (err) {
        // The requester is gone: nothing to answer; the next receive ends the loop.
        error.Closed => {},
        else => return error.SystemResources,
    };
}
