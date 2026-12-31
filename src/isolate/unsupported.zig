//! A system whose sandbox is not written yet. Everything here fails, and nothing calls the
//! system: `Pool` starts no helper, and a helper started by hand does not serve.

const std = @import("std");

const OpenFile = std.Io.File.Handle;
const page = std.heap.page_size_min;

pub const Channel = struct {
    fd: OpenFile,

    pub const Error = error{ Closed, InvalidPacket, SystemResources };
    pub const Packet = struct { bytes: []u8, fd: ?OpenFile };

    pub fn pair() error{SystemResources}![2]Channel {
        return error.SystemResources;
    }

    /// No channel was ever made.
    pub fn close(_: Channel) void {}

    pub fn send(_: Channel, _: []const u8, _: ?OpenFile) Error!void {
        return error.SystemResources;
    }

    pub fn receive(_: Channel, _: []u8) Error!Packet {
        return error.SystemResources;
    }

    pub fn receiveWithin(_: Channel, _: []u8, _: ?u32) (Error || error{TimedOut})!Packet {
        return error.SystemResources;
    }
};

pub const SharedMemory = struct {
    fd: OpenFile,
    bytes: []align(page) u8,

    pub const Handle = OpenFile;
    pub const CreateError = error{ OutOfMemory, SystemResources };
    pub const ReceiveError = error{ InvalidRegion, SystemResources };

    pub fn create(_: usize) CreateError!SharedMemory {
        return error.SystemResources;
    }

    pub fn resize(_: *SharedMemory, _: usize) error{SystemResources}!void {
        return error.SystemResources;
    }

    pub fn populate(_: []align(page) u8) void {}

    pub fn seal(_: *SharedMemory) error{SystemResources}!SharedMemory.Handle {
        return error.SystemResources;
    }

    // No region was ever made or received: nothing to free.
    pub fn deinit(_: *SharedMemory) void {}
    pub fn close(_: SharedMemory.Handle) void {}
    pub fn unmap(_: []align(page) u8) void {}

    pub fn receive(_: SharedMemory.Handle, _: usize) ReceiveError![]align(page) u8 {
        return error.InvalidRegion;
    }
};

pub const sandbox = struct {
    pub const supported = false;
    pub const Error = error{ Unsupported, Refused };
    pub const Report = struct {};
    pub const Layers = struct {};

    pub fn enter(_: Layers) Error!Report {
        return error.Unsupported;
    }

    /// The channel a helper serves on: none, as `enter` always fails before.
    pub fn channel() Channel {
        unreachable;
    }
};

pub const process = struct {
    const Id = std.process.Child.Id;

    // No helper was ever started.
    pub fn hasExited(_: Id) bool {
        return true;
    }
    pub fn kill(_: Id) void {}
    pub fn pause(_: u32) void {}
    pub fn killedBySandbox(_: std.process.Child.Term) bool {
        return false;
    }
};

pub fn fileLength(io: std.Io, file: std.Io.File) ?u64 {
    return file.length(io) catch null;
}

test "no RAW file is read without a sandbox" {
    const Pool = @import("Pool.zig");
    const testing = std.testing;
    try testing.expectError(error.Unsupported, sandbox.enter(.{}));
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "a.orf", .data = "IIRO" });
    const file = try tmp.dir.openFile(testing.io, "a.orf", .{});
    defer file.close(testing.io);
    // Said before anything is started: the program named does not exist.
    var pool: Pool = try .init(testing.allocator, testing.io, .{ .argv = &.{ "no-such-helper", "--serve" }, .size = 1 });
    defer pool.deinit();
    var report: Pool.Report = .{};
    try testing.expectError(error.HelperUnavailable, pool.decode(testing.allocator, file, &report));
    try testing.expectEqualStrings(Pool.no_sandbox, report.diagnostic.reason);
}
