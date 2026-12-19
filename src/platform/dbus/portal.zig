//! The desktop's own file dialog through `xdg-desktop-portal`'s FileChooser: the dialog the
//! user knows (bookmarks, recent files, network places), whatever the desktop. A call returns
//! a request at once; the answer comes as the request's `Response` signal when the user is
//! done. The paths come back as `file://` URIs, checked and decoded here.

const std = @import("std");
const Allocator = std.mem.Allocator;
const builtin = @import("builtin");
const wire = @import("wire.zig");
const Value = wire.Value;
const Connection = if (builtin.os.tag == .linux) @import("Connection.zig") else void;

const chooser = @import("../chooser.zig");
pub const Filter = chooser.Filter;
pub const Options = chooser.Options;
pub const Outcome = chooser.Outcome;
pub const freePaths = chooser.freePaths;

pub const Error = (if (builtin.os.tag == .linux) Connection.Error else error{}) || error{
    /// The portal answered with an error, or something it should not.
    PortalFailed,
};

/// Errors a bus may name for a service, object or method that is not there.
const missing = [_][]const u8{
    "org.freedesktop.DBus.Error.ServiceUnknown",
    "org.freedesktop.DBus.Error.NameHasNoOwner",
    "org.freedesktop.DBus.Error.UnknownMethod",
    "org.freedesktop.DBus.Error.UnknownInterface",
    "org.freedesktop.DBus.Error.UnknownObject",
};

/// Longest request path: the prefix, a unique name, `/` and a token.
pub const max_request_path = 39 + wire.max_name + 1 + max_token;
pub const max_token = 32;

/// The path the portal gives the request made with `token` by `unique` (known before the
/// call, so the answer cannot arrive before we listen for it).
pub fn requestPath(buf: *[max_request_path]u8, unique: []const u8, token: []const u8) []const u8 {
    std.debug.assert(token.len <= max_token and unique.len >= 1 and unique.len <= wire.max_name);
    const prefix = "/org/freedesktop/portal/desktop/request/";
    @memcpy(buf[0..prefix.len], prefix);
    var n: usize = prefix.len;
    for (unique[1..]) |ch| {
        buf[n] = if (ch == '.') '_' else ch;
        n += 1;
    }
    buf[n] = '/';
    n += 1;
    @memcpy(buf[n..][0..token.len], token);
    return buf[0 .. n + token.len];
}

/// Opens the file dialog and waits until the user closes it (or `Connection.cancel`).
/// `token` names the request: `[A-Za-z0-9_]`, unique within the connection.
pub const openFile = if (builtin.os.tag == .linux) openFileOn else void;

fn openFileOn(gpa: Allocator, c: *Connection, options: Options, token: []const u8) Error!Outcome {
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var path_buf: [max_request_path]u8 = undefined;
    const expected = requestPath(&path_buf, c.unique(), token);
    try c.addMatch(try matchRule(arena, expected), 10_000);

    // A portal started on demand may take a while to answer the first time.
    var reply = try c.call(.{
        .destination = "org.freedesktop.portal.Desktop",
        .path = "/org/freedesktop/portal/desktop",
        .interface = "org.freedesktop.portal.FileChooser",
        .member = "OpenFile",
        .signature = "ssa{sv}",
        .body = try openFileBody(arena, options, token),
        .serial = 0,
    }, 30_000);
    defer reply.deinit();
    if (reply.message.type == .@"error") {
        const name = reply.message.error_name.?;
        for (missing) |m| if (std.mem.eql(u8, name, m)) return .no_portal;
        return error.PortalFailed;
    }
    if (!std.mem.eql(u8, reply.message.signature, "o")) return error.PortalFailed;
    const handle = try arena.dupe(u8, reply.message.body[0].object_path);
    // The bus delivers a signal sent to us whatever our match rules say: only the portal
    // that answered may answer the request.
    const portal_name: ?[]const u8 = if (reply.message.sender) |n| try arena.dupe(u8, n) else null;
    // An older portal chose its own path.
    if (!std.mem.eql(u8, handle, expected)) try c.addMatch(try matchRule(arena, handle), 10_000);

    while (true) {
        var r = try c.receive(null);
        defer r.deinit();
        const m = &r.message;
        if (m.type != .signal) continue;
        if (!sameName(m.sender, portal_name)) continue;
        if (!std.mem.eql(u8, m.path.?, handle) or !std.mem.eql(u8, m.member.?, "Response") or
            !std.mem.eql(u8, m.interface.?, "org.freedesktop.portal.Request")) continue;
        return responseOf(gpa, m);
    }
}

fn sameName(a: ?[]const u8, b: ?[]const u8) bool {
    if (a == null or b == null) return a == null and b == null;
    return std.mem.eql(u8, a.?, b.?);
}

fn matchRule(arena: Allocator, path: []const u8) Allocator.Error![]const u8 {
    return std.fmt.allocPrint(arena, "type='signal',sender='org.freedesktop.portal.Desktop',interface='org.freedesktop.portal.Request',member='Response',path='{s}'", .{path});
}

/// What a `Response` signal says: the code, then the results' `uris`.
pub fn responseOf(gpa: Allocator, m: *const wire.Message) (Allocator.Error || error{PortalFailed})!Outcome {
    if (!std.mem.eql(u8, m.signature, "ua{sv}")) return error.PortalFailed;
    switch (m.body[0].uint32) {
        0 => {},
        1 => return .cancelled,
        else => return error.PortalFailed,
    }
    const uris = (m.body[1].lookup("uris") orelse return error.PortalFailed).unwrap();
    const items = switch (uris) {
        .array => |a| a,
        else => return error.PortalFailed,
    };
    var paths: std.ArrayList([]const u8) = .empty;
    errdefer {
        for (paths.items) |p| gpa.free(p);
        paths.deinit(gpa);
    }
    for (items) |item| {
        const uri = switch (item) {
            .string => |s| s,
            else => return error.PortalFailed,
        };
        const p = pathOfUri(gpa, uri) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            // A place that is no file here (another machine, a URI we cannot open).
            error.NotAFile => continue,
        };
        paths.append(gpa, p) catch |err| {
            gpa.free(p);
            return err;
        };
    }
    if (paths.items.len == 0) return .cancelled;
    return .{ .chosen = try paths.toOwnedSlice(gpa) };
}

/// The local path of a `file://` URI (no host, or `localhost`), %-escapes decoded; owned.
pub fn pathOfUri(gpa: Allocator, uri: []const u8) error{ NotAFile, OutOfMemory }![]u8 {
    const scheme = "file://";
    if (uri.len < scheme.len or !std.ascii.eqlIgnoreCase(uri[0..scheme.len], scheme)) return error.NotAFile;
    const rest = uri[scheme.len..];
    const slash = std.mem.indexOfScalar(u8, rest, '/') orelse return error.NotAFile;
    const host = rest[0..slash];
    if (host.len != 0 and !std.ascii.eqlIgnoreCase(host, "localhost")) return error.NotAFile;
    const encoded = rest[slash..];
    if (std.mem.indexOfAny(u8, encoded, "?#") != null) return error.NotAFile;
    const out = try gpa.alloc(u8, encoded.len);
    errdefer gpa.free(out);
    var n: usize = 0;
    var i: usize = 0;
    while (i < encoded.len) : (n += 1) {
        if (encoded[i] == '%') {
            if (encoded.len - i < 3) return error.NotAFile;
            const hex = encoded[i + 1 ..][0..2];
            if (!std.ascii.isHex(hex[0]) or !std.ascii.isHex(hex[1])) return error.NotAFile;
            out[n] = std.fmt.parseInt(u8, hex, 16) catch unreachable;
            i += 3;
        } else {
            out[n] = encoded[i];
            i += 1;
        }
    }
    if (std.mem.indexOfScalar(u8, out[0..n], 0) != null) return error.NotAFile;
    return gpa.realloc(out, n);
}

fn entry(arena: Allocator, key: []const u8, signature: []const u8, v: Value) Allocator.Error!Value {
    const inner = try arena.create(Value);
    inner.* = v;
    const pair = try arena.create([2]Value);
    pair.* = .{ .{ .string = key }, .{ .variant = .{ .signature = signature, .value = inner } } };
    return .{ .entry = pair };
}

fn filterValue(arena: Allocator, f: Filter) Allocator.Error!Value {
    const globs = try arena.alloc(Value, f.globs.len);
    for (globs, f.globs) |*g, s| {
        const pair = try arena.alloc(Value, 2);
        pair[0] = .{ .uint32 = 0 };
        pair[1] = .{ .string = s };
        g.* = .{ .structure = pair };
    }
    const fields = try arena.alloc(Value, 2);
    fields[0] = .{ .string = f.name };
    fields[1] = .{ .array = globs };
    return .{ .structure = fields };
}

/// `OpenFile`'s arguments: parent window, title, options.
pub fn openFileBody(arena: Allocator, o: Options, token: []const u8) Allocator.Error![]const Value {
    var opts: std.ArrayList(Value) = .empty;
    try opts.append(arena, try entry(arena, "handle_token", "s", .{ .string = token }));
    if (o.accept_label) |l| try opts.append(arena, try entry(arena, "accept_label", "s", .{ .string = l }));
    try opts.append(arena, try entry(arena, "modal", "b", .{ .boolean = true }));
    try opts.append(arena, try entry(arena, "multiple", "b", .{ .boolean = o.multiple }));
    if (o.directory) try opts.append(arena, try entry(arena, "directory", "b", .{ .boolean = true }));
    if (o.filters.len > 0 and !o.directory) {
        const fs = try arena.alloc(Value, o.filters.len);
        for (fs, o.filters) |*v, f| v.* = try filterValue(arena, f);
        try opts.append(arena, try entry(arena, "filters", "a(sa(us))", .{ .array = fs }));
        try opts.append(arena, try entry(arena, "current_filter", "(sa(us))", fs[0]));
    }
    if (o.folder) |dir| {
        // A NUL-ended byte string.
        const bytes = try arena.alloc(u8, dir.len + 1);
        @memcpy(bytes[0..dir.len], dir);
        bytes[dir.len] = 0;
        try opts.append(arena, try entry(arena, "current_folder", "ay", .{ .bytes = bytes }));
    }
    const body = try arena.alloc(Value, 3);
    body[0] = .{ .string = o.parent };
    body[1] = .{ .string = o.title };
    body[2] = .{ .array = opts.items };
    return body;
}
