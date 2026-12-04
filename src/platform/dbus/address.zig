//! Where the session bus listens: `DBUS_SESSION_BUS_ADDRESS` (`unix:path=…` or
//! `unix:abstract=…`, alternatives separated by `;`, values %-escaped), else
//! `$XDG_RUNTIME_DIR/bus`. The variable comes from the environment: checked, never trusted.

const std = @import("std");

/// A Unix socket path holds at most this many bytes (the NUL excluded).
pub const max_path = 107;

pub const Socket = struct {
    /// In the abstract namespace (a leading NUL), not the file system.
    abstract: bool,
    len: u8,
    bytes: [max_path]u8,

    pub fn path(s: *const Socket) []const u8 {
        return s.bytes[0..s.len];
    }
};

pub const Error = error{
    /// No entry of the address is a Unix socket we can reach.
    NoBus,
};

/// The first `unix:path=` or `unix:abstract=` entry of `address`.
pub fn parse(address: []const u8) Error!Socket {
    var entries = std.mem.splitScalar(u8, address, ';');
    while (entries.next()) |entry| {
        if (socketOf(entry)) |s| return s;
    }
    return error.NoBus;
}

fn socketOf(entry: []const u8) ?Socket {
    const colon = std.mem.indexOfScalar(u8, entry, ':') orelse return null;
    if (!std.mem.eql(u8, entry[0..colon], "unix")) return null;
    var found: ?Socket = null;
    var pairs = std.mem.splitScalar(u8, entry[colon + 1 ..], ',');
    while (pairs.next()) |pair| {
        const eq = std.mem.indexOfScalar(u8, pair, '=') orelse return null;
        const key = pair[0..eq];
        const abstract = std.mem.eql(u8, key, "abstract");
        if (!abstract and !std.mem.eql(u8, key, "path")) continue;
        // Two places in one entry: not an address we understand.
        if (found != null) return null;
        var s: Socket = .{ .abstract = abstract, .len = 0, .bytes = undefined };
        s.len = unescape(pair[eq + 1 ..], &s.bytes) orelse return null;
        if (s.len == 0) return null;
        if (!abstract and s.bytes[0] != '/') return null;
        if (std.mem.indexOfScalar(u8, s.path(), 0) != null) return null;
        found = s;
    }
    return found;
}

/// `%XX` decoded into `out`; null when malformed or too long.
fn unescape(value: []const u8, out: *[max_path]u8) ?u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < value.len) : (n += 1) {
        if (n >= out.len) return null;
        if (value[i] == '%') {
            if (value.len - i < 3) return null;
            const hex = value[i + 1 ..][0..2];
            if (!std.ascii.isHex(hex[0]) or !std.ascii.isHex(hex[1])) return null;
            out[n] = std.fmt.parseInt(u8, hex, 16) catch unreachable;
            i += 3;
        } else {
            out[n] = value[i];
            i += 1;
        }
    }
    return @intCast(n);
}

/// The session bus's socket: the environment's address, else the runtime folder's `bus`.
pub fn session(bus_address: ?[]const u8, runtime_dir: ?[]const u8) Error!Socket {
    if (bus_address) |a| if (a.len > 0) return parse(a);
    const dir = runtime_dir orelse return error.NoBus;
    if (dir.len == 0 or dir[0] != '/') return error.NoBus;
    var s: Socket = .{ .abstract = false, .len = 0, .bytes = undefined };
    const p = std.fmt.bufPrint(&s.bytes, "{s}/bus", .{std.mem.trimEnd(u8, dir, "/")}) catch return error.NoBus;
    if (std.mem.indexOfScalar(u8, p, 0) != null) return error.NoBus;
    s.len = @intCast(p.len);
    return s;
}
