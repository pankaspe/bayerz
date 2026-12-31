//! `Watch` on a system whose folders are not watched yet: `init` says so, and the places are read
//! again only when Bayerz opens or is asked to.

const std = @import("std");
const Allocator = std.mem.Allocator;
const NoWatch = @This();

pub const InitError = error{Unavailable};

pub fn init(_: Allocator, _: std.Io) InitError!NoWatch {
    return error.Unavailable;
}

// None was ever made.
pub fn deinit(_: *NoWatch) void {}
pub fn drop(_: *NoWatch, _: ?u16) void {}

pub fn add(_: *NoWatch, _: []const u8, _: u16) Allocator.Error!bool {
    return false;
}

pub fn changed(_: *NoWatch, out: *std.StaticBitSet(256), _: i32) bool {
    out.* = .empty;
    return false;
}
