//! Shared memory between the helper and Bayerz, on Linux: a memfd the helper fills, then
//! seals against any change of size or content before handing over its descriptor.
//!
//! Sealing is what makes the receiving side safe: a region that could still shrink would kill
//! the reader with SIGBUS when it touched a page past the new end, and one that could still be
//! written could change after it was checked. The reader refuses a descriptor without the
//! seals, and maps it copy-on-write: its own writes stay its own.

const std = @import("std");
const linux = @import("bz_core").linux;
const SharedMemory = @This();

fd: linux.fd_t,
/// The region, mapped shared and writable until `seal`.
bytes: []align(std.heap.page_size_min) u8,

pub const CreateError = error{ OutOfMemory, SystemResources };

/// Seals a received region must carry.
pub const required_seals = linux.F.SEAL_SHRINK | linux.F.SEAL_GROW | linux.F.SEAL_WRITE | linux.F.SEAL_SEAL;

/// A new region of `size` bytes, zeroed; `size` may be 0.
pub fn create(size: usize) CreateError!SharedMemory {
    const fd = try check(linux.memfd_create("bayerz-payload", linux.MFD.CLOEXEC | linux.MFD.ALLOW_SEALING));
    errdefer _ = linux.close(@intCast(fd));
    _ = try check(linux.ftruncate(@intCast(fd), @intCast(size)));
    const bytes = try map(@intCast(fd), size, .{ .READ = true, .WRITE = true }, .SHARED);
    return .{ .fd = @intCast(fd), .bytes = bytes };
}

/// What names a region to the system, and travels to the other process.
pub const Handle = linux.fd_t;

/// Makes the region exactly `size` bytes; existing content stays.
pub fn resize(m: *SharedMemory, size: usize) error{SystemResources}!void {
    if (m.bytes.len == size) return;
    unmap(m.bytes);
    m.bytes = &.{};
    _ = check(linux.ftruncate(m.fd, @intCast(size))) catch return error.SystemResources;
    m.bytes = map(m.fd, size, .{ .READ = true, .WRITE = true }, .SHARED) catch return error.SystemResources;
}

/// Faults every page of a region in, writable, so that whoever fills it does not wait for them.
pub fn populate(bytes: []align(std.heap.page_size_min) u8) void {
    // MADV_POPULATE_WRITE (Linux 5.14). Older kernels refuse it: the pages then come when touched.
    _ = linux.madvise(bytes.ptr, bytes.len, 23);
}

/// Closes a handle sent or received. It has one owner: closing it twice would close whatever
/// another thread opened under the same number meanwhile, so a second close is a bug.
pub fn close(fd: Handle) void {
    if (linux.errno(linux.close(fd)) == .BADF) unreachable;
}

/// Unmaps the region and seals it; the descriptor is then the only handle on it, and still
/// the caller's to close (after sending it).
pub fn seal(m: *SharedMemory) error{SystemResources}!linux.fd_t {
    unmap(m.bytes);
    m.bytes = &.{};
    // Fails only if a writable mapping is left, which cannot be: the only one is gone.
    _ = check(linux.fcntl(m.fd, linux.F.ADD_SEALS, required_seals)) catch return error.SystemResources;
    return m.fd;
}

/// Frees a region that was not sent.
pub fn deinit(m: *SharedMemory) void {
    unmap(m.bytes);
    _ = linux.close(m.fd);
    m.* = undefined;
}

pub const ReceiveError = error{
    /// Not a sealed memory region of the expected size.
    InvalidRegion,
    SystemResources,
};

/// Maps the received region `fd` (a sealed memfd of exactly `size` bytes) copy-on-write.
/// `fd` stays the caller's (it may be closed at once). Free the result with `unmap`.
pub fn receive(fd: linux.fd_t, size: usize) ReceiveError![]align(std.heap.page_size_min) u8 {
    // Only memory files carry seals: anything else (a pipe, a device, a disk file) fails here.
    const seals = check(linux.fcntl(fd, linux.F.GET_SEALS, 0)) catch return error.InvalidRegion;
    if (seals & required_seals != required_seals) return error.InvalidRegion;
    const end = linux.lseek(fd, 0, linux.SEEK.END);
    if (linux.errno(end) != .SUCCESS or end != size) return error.InvalidRegion;
    return map(fd, size, .{ .READ = true, .WRITE = true }, .PRIVATE) catch |err| switch (err) {
        error.OutOfMemory => error.SystemResources,
        // Not ENOMEM: a region that cannot be mapped (a huge-page file, say) is the sender's.
        error.SystemResources => error.InvalidRegion,
    };
}

/// Unmaps a region from `create` or `receive`.
pub fn unmap(bytes: []align(std.heap.page_size_min) u8) void {
    if (bytes.len != 0) _ = linux.munmap(bytes.ptr, bytes.len);
}

fn map(fd: linux.fd_t, size: usize, prot: linux.PROT, kind: linux.MAP_TYPE) CreateError![]align(std.heap.page_size_min) u8 {
    if (size == 0) return &.{};
    const addr = try check(linux.mmap(null, size, prot, .{ .TYPE = kind }, fd, 0));
    const ptr: [*]align(std.heap.page_size_min) u8 = @ptrFromInt(addr);
    return ptr[0..size];
}

fn check(rc: usize) CreateError!usize {
    return switch (linux.errno(rc)) {
        .SUCCESS => rc,
        .NOMEM => error.OutOfMemory,
        else => error.SystemResources,
    };
}

const testing = std.testing;

test "a sealed region arrives intact and cannot change" {
    var m: SharedMemory = try .create(10_000);
    @memset(m.bytes, 0x5a);
    m.bytes[9_999] = 7;
    const fd = try m.seal();
    defer _ = linux.close(fd);

    const got = try receive(fd, 10_000);
    defer unmap(got);
    try testing.expectEqual(@as(u8, 0x5a), got[0]);
    try testing.expectEqual(@as(u8, 7), got[9_999]);

    // The reader's writes are its own.
    got[0] = 1;
    const again = try receive(fd, 10_000);
    defer unmap(again);
    try testing.expectEqual(@as(u8, 0x5a), again[0]);

    // The sender can neither shrink, grow, nor write it any more.
    try testing.expect(linux.errno(linux.ftruncate(fd, 10)) != .SUCCESS);
    try testing.expect(linux.errno(linux.ftruncate(fd, 1 << 20)) != .SUCCESS);
    try testing.expect(linux.errno(linux.mmap(null, 4096, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, fd, 0)) != .SUCCESS);
    try testing.expect(linux.errno(linux.fcntl(fd, linux.F.ADD_SEALS, 0)) != .SUCCESS);
}

test "an empty region" {
    var m: SharedMemory = try .create(0);
    const fd = try m.seal();
    defer _ = linux.close(fd);
    const got = try receive(fd, 0);
    try testing.expectEqual(@as(usize, 0), got.len);
}

test "refused: wrong size, unsealed, not memory" {
    var m: SharedMemory = try .create(4096);
    const fd = try m.seal();
    defer _ = linux.close(fd);
    try testing.expectError(error.InvalidRegion, receive(fd, 4095));
    try testing.expectError(error.InvalidRegion, receive(fd, 8192));

    // Unsealed: the sender could still shrink it under the reader.
    var open: SharedMemory = try .create(4096);
    defer open.deinit();
    try testing.expectError(error.InvalidRegion, receive(open.fd, 4096));

    // Partly sealed.
    const partial = try check(linux.memfd_create("t", linux.MFD.CLOEXEC | linux.MFD.ALLOW_SEALING));
    defer _ = linux.close(@intCast(partial));
    _ = try check(linux.ftruncate(@intCast(partial), 4096));
    _ = try check(linux.fcntl(@intCast(partial), linux.F.ADD_SEALS, linux.F.SEAL_GROW | linux.F.SEAL_WRITE));
    try testing.expectError(error.InvalidRegion, receive(@intCast(partial), 4096));

    // A pipe.
    var pipe: [2]linux.fd_t = undefined;
    _ = try check(linux.pipe2(&pipe, .{ .CLOEXEC = true }));
    defer for (pipe) |p| {
        _ = linux.close(p);
    };
    try testing.expectError(error.InvalidRegion, receive(pipe[0], 0));
}
