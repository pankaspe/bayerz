//! The time spent in the named phases of one task, one after another: each `mark` closes the
//! phase that began at the previous mark (or at `start`). For finding where a command's time
//! goes, on any backend.

const std = @import("std");

const Phases = @This();

/// The most phases kept; later marks add their time to `rest`.
pub const max = 24;

pub const Entry = struct {
    /// A string that outlives the record (a literal).
    name: []const u8,
    ns: u64,
};

io: std.Io,
last: std.Io.Timestamp,
entries: [max]Entry = undefined,
len: u8 = 0,
/// Nanoseconds of the phases past `max`.
rest: u64 = 0,

/// A record whose first phase begins now.
pub fn start(io: std.Io) Phases {
    return .{ .io = io, .last = .now(io, .awake) };
}

/// Ends the phase `name` now; the next one begins.
pub fn mark(p: *Phases, name: []const u8) void {
    const now: std.Io.Timestamp = .now(p.io, .awake);
    const d = p.last.durationTo(now).nanoseconds;
    const ns: u64 = if (d <= 0) 0 else @intCast(@min(d, std.math.maxInt(u64)));
    p.last = now;
    if (p.len < max) {
        p.entries[p.len] = .{ .name = name, .ns = ns };
        p.len += 1;
    } else p.rest +|= ns;
}

/// Starts the next phase now without recording the time since the last mark (time spent on
/// something that is not to be counted).
pub fn skip(p: *Phases) void {
    p.last = .now(p.io, .awake);
}

/// The phases marked, in order.
pub fn list(p: *const Phases) []const Entry {
    return p.entries[0..p.len];
}

/// The sum of every phase marked.
pub fn total(p: *const Phases) u64 {
    var t: u64 = p.rest;
    for (p.list()) |e| t +|= e.ns;
    return t;
}

test {
    _ = @import("tests/phases_test.zig");
}
