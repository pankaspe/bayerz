const std = @import("std");
const core = @import("bz_core");
const dbus = @import("../dbus/root.zig");
const wire = dbus.wire;
const portal = dbus.portal;
const address = dbus.address;
const Value = wire.Value;
const testing = std.testing;
const Allocator = std.mem.Allocator;

/// `s` `n` times.
fn rep(comptime s: []const u8, comptime n: usize) *const [s.len * n]u8 {
    comptime {
        var out: [s.len * n]u8 = undefined;
        for (0..n) |i| @memcpy(out[i * s.len ..][0..s.len], s);
        const final = out;
        return &final;
    }
}

test "signatures: complete types, nesting limits" {
    for ([_][]const u8{ "", "y", "ssa{sv}", "a(sa(us))", "(sa(us))", "aay", "a{oa{sa{sv}}}", "v", "(i(ii))" }) |s| try wire.checkSignature(s);
    for ([_][]const u8{ "a", "(", "()", "{sv}", "a{vs}", "a{s}", "a{sss}", "(i", "z", "a{(i)s}", ")" }) |s|
        try testing.expectError(error.BadSignature, wire.checkSignature(s));
    try testing.expectError(error.TooDeep, wire.checkSignature(comptime rep("a", 33) ++ "y"));
    try wire.checkSignature(comptime rep("a", 32) ++ "y");
    try testing.expectError(error.TooDeep, wire.checkSignature(comptime rep("(", 33) ++ "y" ++ rep(")", 33)));
    try testing.expectError(error.BadSignature, wire.checkSignature(comptime rep("y", 256)));
    try wire.checkSingle("a{sv}");
    try testing.expectError(error.BadSignature, wire.checkSingle("ss"));
}

test "object paths" {
    for ([_][]const u8{ "/", "/a", "/org/freedesktop/DBus", "/a_1/B2" }) |p| try testing.expect(wire.validPath(p));
    for ([_][]const u8{ "", "a", "/a/", "//a", "/a-b", "/a.b" }) |p| try testing.expect(!wire.validPath(p));
}

/// A body with every kind of value.
fn sample(arena: Allocator) ![]const Value {
    const inner = try arena.create(Value);
    inner.* = .{ .array = &.{ .{ .string = "a" }, .{ .string = "bc" } } };
    const entries = try arena.alloc(Value, 2);
    const e0 = try arena.create([2]Value);
    e0.* = .{ .{ .string = "uris" }, .{ .variant = .{ .signature = "as", .value = inner } } };
    const n = try arena.create(Value);
    n.* = .{ .int64 = -5 };
    const e1 = try arena.create([2]Value);
    e1.* = .{ .{ .string = "n" }, .{ .variant = .{ .signature = "x", .value = n } } };
    entries[0] = .{ .entry = e0 };
    entries[1] = .{ .entry = e1 };
    const out = try arena.alloc(Value, 12);
    out[0] = .{ .byte = 7 };
    out[1] = .{ .boolean = true };
    out[2] = .{ .int16 = -3 };
    out[3] = .{ .uint16 = 65000 };
    out[4] = .{ .int32 = -70000 };
    out[5] = .{ .uint64 = 1 << 40 };
    out[6] = .{ .double = 1.5 };
    out[7] = .{ .object_path = "/x/y" };
    out[8] = .{ .signature = "a{sv}" };
    out[9] = .{ .bytes = "raw\x00bytes" };
    out[10] = .{ .array = entries };
    out[11] = .{ .structure = &.{ .{ .uint32 = 9 }, .{ .array = &.{} } } };
    return out;
}
const sample_sig = "ybnqitdogaya{sv}(uas)";

test "a message written and read back is the same" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const body = try sample(arena);
    const bytes = try wire.encode(testing.allocator, .{
        .type = .signal,
        .serial = 42,
        .path = "/org/freedesktop/portal/desktop/request/1_7/t",
        .interface = "org.freedesktop.portal.Request",
        .member = "Response",
        .signature = sample_sig,
        .body = body,
    });
    defer testing.allocator.free(bytes);
    try testing.expectEqual(bytes.len, try wire.frameLength(bytes[0..wire.head_size]));
    const m = try wire.decode(arena, bytes);
    try testing.expectEqual(wire.Type.signal, m.type);
    try testing.expectEqual(@as(u32, 42), m.serial);
    try testing.expectEqualStrings("Response", m.member.?);
    try testing.expectEqualStrings(sample_sig, m.signature);
    try testing.expectEqual(body.len, m.body.len);
    for (body, m.body) |a, b| try testing.expect(a.eql(b));
    const uris = m.body[10].lookup("uris").?.unwrap();
    try testing.expectEqualStrings("bc", uris.array[1].string);
    try testing.expect(m.body[10].lookup("none") == null);
}

test "a big-endian message is read too" {
    // A method return to serial 1, body "s" = "ok", written by hand big-endian.
    const bytes = "B\x02\x00\x01" ++ "\x00\x00\x00\x07" ++ "\x00\x00\x00\x05" ++ "\x00\x00\x00\x0f" ++
        "\x05\x01u\x00" ++ "\x00\x00\x00\x01" ++ "\x08\x01g\x00\x01s\x00" ++ "\x00" ++
        "\x00\x00\x00\x02ok\x00";
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const m = try wire.decode(arena_state.allocator(), bytes);
    try testing.expectEqual(wire.Type.method_return, m.type);
    try testing.expectEqual(@as(?u32, 1), m.reply_serial);
    try testing.expectEqualStrings("ok", m.firstString().?);
}

fn encodeFor(arena: Allocator, sig: []const u8, values: []const Value) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    try wire.encodeValues(arena, &out, sig, values);
    return out.items;
}

test "values the specification forbids are refused" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const le = std.builtin.Endian.little;
    // Boolean 2; a string with a NUL inside or without its NUL; a pad byte not zero.
    try testing.expectError(error.BadValue, wire.decodeValues(a, "\x02\x00\x00\x00", le, "b"));
    try testing.expectError(error.BadValue, wire.decodeValues(a, "\x02\x00\x00\x00a\x00\x00", le, "s"));
    try testing.expectError(error.BadValue, wire.decodeValues(a, "\x01\x00\x00\x00ab", le, "s"));
    try testing.expectError(error.BadValue, wire.decodeValues(a, "\x01\x01\x00\x00\x05\x00\x00\x00", le, "yu"));
    // Not UTF-8; a bad path; a bad signature; a descriptor.
    try testing.expectError(error.BadValue, wire.decodeValues(a, "\x01\x00\x00\x00\xff\x00", le, "s"));
    try testing.expectError(error.BadValue, wire.decodeValues(a, "\x01\x00\x00\x00x\x00", le, "o"));
    try testing.expectError(error.BadValue, wire.decodeValues(a, "\x01(\x00", le, "g"));
    try testing.expectError(error.BadValue, wire.decodeValues(a, "\x00\x00\x00\x00", le, "h"));
    // An array longer than its bytes; longer than allowed; elements overrunning it.
    try testing.expectError(error.Truncated, wire.decodeValues(a, "\x08\x00\x00\x00\x01\x00\x00\x00", le, "au"));
    try testing.expectError(error.TooLarge, wire.decodeValues(a, "\x00\x00\x00\x05", le, "ay"));
    try testing.expectError(error.BadValue, wire.decodeValues(a, "\x06\x00\x00\x00\x01\x00\x00\x00\x02\x00\x00\x00", le, "au"));
    // A variant of two types; bytes left over.
    try testing.expectError(error.BadValue, wire.decodeValues(a, "\x02yy\x00\x01\x02", le, "v"));
    try testing.expectError(error.BadValue, wire.decodeValues(a, "\x01\x02", le, "y"));
}

test "variants nested deeper than 64 are refused" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var bytes: std.ArrayList(u8) = .empty;
    for (0..70) |_| try bytes.appendSlice(a, "\x01v\x00");
    try bytes.appendSlice(a, "\x01y\x00\x05");
    try testing.expectError(error.TooDeepValue, wire.decodeValues(a, bytes.items, .little, "v"));
}

test "headers: version, serial, required fields, descriptors, sizes" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const good = try wire.encode(a, .{ .type = .method_return, .serial = 3, .reply_serial = 1 });
    _ = try wire.decode(a, good);
    // Serial 0.
    var bad = try a.dupe(u8, good);
    @memset(bad[8..12], 0);
    try testing.expectError(error.BadHeader, wire.decode(a, bad));
    // Version 2; endianness 'x'.
    bad = try a.dupe(u8, good);
    bad[3] = 2;
    try testing.expectError(error.BadHeader, wire.decode(a, bad));
    bad[3] = 1;
    bad[0] = 'x';
    try testing.expectError(error.BadHeader, wire.decode(a, bad));
    // A return without its reply serial; a signal without a member.
    try testing.expectError(error.BadHeader, wire.decode(a, try wire.encode(a, .{ .type = .method_return, .serial = 3 })));
    try testing.expectError(error.BadHeader, wire.decode(a, try wire.encode(a, .{ .type = .signal, .serial = 3, .path = "/", .interface = "a.b" })));
    // A body without a signature.
    bad = try a.alloc(u8, good.len + 8);
    @memcpy(bad[0..good.len], good);
    @memset(bad[good.len..], 0);
    std.mem.writeInt(u32, bad[4..8], 8, .little);
    try testing.expectError(error.BadHeader, wire.decode(a, bad));
    // Too large, and one byte short.
    var head = good[0..wire.head_size].*;
    std.mem.writeInt(u32, head[4..8], wire.max_message, .little);
    try testing.expectError(error.TooLarge, wire.frameLength(&head));
    try testing.expectError(error.Truncated, wire.decode(a, good[0 .. good.len - 1]));
    // Descriptors announced (field 9).
    const fds_inner: Value = .{ .uint32 = 1 };
    const fields = [_]Value{
        .{ .structure = &.{ .{ .byte = 5 }, .{ .variant = .{ .signature = "u", .value = &Value{ .uint32 = 1 } } } } },
        .{ .structure = &.{ .{ .byte = 9 }, .{ .variant = .{ .signature = "u", .value = &fds_inner } } } },
    };
    var msg: std.ArrayList(u8) = .empty;
    try msg.appendSlice(a, "l\x02\x00\x01\x00\x00\x00\x00\x03\x00\x00\x00");
    try wire.encodeValue(a, &msg, "a(yv)", .{ .array = &fields });
    while (msg.items.len % 8 != 0) try msg.append(a, 0);
    try testing.expectError(error.BadHeader, wire.decode(a, msg.items));
    // A field of the wrong type (path as a string).
    const wrong = [_]Value{
        .{ .structure = &.{ .{ .byte = 5 }, .{ .variant = .{ .signature = "u", .value = &Value{ .uint32 = 1 } } } } },
        .{ .structure = &.{ .{ .byte = 1 }, .{ .variant = .{ .signature = "s", .value = &Value{ .string = "/" } } } } },
    };
    msg.clearRetainingCapacity();
    try msg.appendSlice(a, "l\x02\x00\x01\x00\x00\x00\x00\x03\x00\x00\x00");
    try wire.encodeValue(a, &msg, "a(yv)", .{ .array = &wrong });
    while (msg.items.len % 8 != 0) try msg.append(a, 0);
    try testing.expectError(error.BadHeader, wire.decode(a, msg.items));
}

test "writing a value that is not of its type fails" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    try testing.expectError(error.Mismatch, encodeFor(a, "s", &.{.{ .uint32 = 1 }}));
    try testing.expectError(error.Mismatch, encodeFor(a, "s", &.{.{ .string = "a\x00b" }}));
    try testing.expectError(error.Mismatch, encodeFor(a, "o", &.{.{ .object_path = "x" }}));
    try testing.expectError(error.Mismatch, encodeFor(a, "ss", &.{.{ .string = "a" }}));
    try testing.expectError(error.Mismatch, encodeFor(a, "(uu)", &.{.{ .structure = &.{.{ .uint32 = 1 }} }}));
    try testing.expectError(error.Mismatch, encodeFor(a, "au", &.{.{ .bytes = "x" }}));
}

test "the bus address" {
    var s = try address.parse("unix:path=/run/user/1000/bus");
    try testing.expectEqualStrings("/run/user/1000/bus", s.path());
    try testing.expect(!s.abstract);
    s = try address.parse("tcp:host=x,port=1;unix:abstract=/tmp/dbus-%41b,guid=0123");
    try testing.expectEqualStrings("/tmp/dbus-Ab", s.path());
    try testing.expect(s.abstract);
    s = try address.parse("unix:guid=1,path=/a%2cb");
    try testing.expectEqualStrings("/a,b", s.path());
    for ([_][]const u8{ "", "unix:", "unix:path=", "unix:path=rel", "unix:path=/a%2", "unix:path=/a%zz", "unix:path=/a%+1", "unix:path=/a%00b", "unix:path=/a,abstract=b", "tcp:host=localhost", "unix:path=/" ++ comptime rep("a", 107) }) |bad|
        try testing.expectError(error.NoBus, address.parse(bad));
    s = try address.session(null, "/run/user/7/");
    try testing.expectEqualStrings("/run/user/7/bus", s.path());
    s = try address.session("", "/run/user/7");
    try testing.expectEqualStrings("/run/user/7/bus", s.path());
    try testing.expectError(error.NoBus, address.session(null, null));
    try testing.expectError(error.NoBus, address.session(null, "relative"));
}

test "file URIs to paths" {
    const gpa = testing.allocator;
    const cases = [_][2][]const u8{
        .{ "file:///home/a/b.ORF", "/home/a/b.ORF" },
        .{ "file://localhost/x%20y/%C3%A8.dng", "/x y/\xc3\xa8.dng" },
        .{ "FILE:///a", "/a" },
    };
    for (cases) |c| {
        const p = try portal.pathOfUri(gpa, c[0]);
        defer gpa.free(p);
        try testing.expectEqualStrings(c[1], p);
    }
    for ([_][]const u8{ "", "file:/a", "file://host/a", "http://x/a", "file:///a%2", "file:///a%00", "file:///a%+1", "file:///a%-1", "file:///a?b", "file://" }) |bad|
        try testing.expectError(error.NotAFile, portal.pathOfUri(gpa, bad));
}

test "the request path is known before the call" {
    var buf: [portal.max_request_path]u8 = undefined;
    try testing.expectEqualStrings("/org/freedesktop/portal/desktop/request/1_42/bayerz_open", portal.requestPath(&buf, ":1.42", "bayerz_open"));
    try testing.expect(wire.validPath(portal.requestPath(&buf, ":" ++ comptime rep("1.", 127), comptime rep("t", portal.max_token))));
}

/// A `Response` signal's bytes: `code`, then `uris` (as strings) in the results.
fn response(arena: Allocator, code: u32, uris: []const []const u8) ![]u8 {
    const list = try arena.alloc(Value, uris.len);
    for (list, uris) |*v, u| v.* = .{ .string = u };
    const inner = try arena.create(Value);
    inner.* = .{ .array = list };
    const pair = try arena.create([2]Value);
    pair.* = .{ .{ .string = "uris" }, .{ .variant = .{ .signature = "as", .value = inner } } };
    const results = try arena.alloc(Value, 1);
    results[0] = .{ .entry = pair };
    return wire.encode(arena, .{
        .type = .signal,
        .serial = 9,
        .path = "/org/freedesktop/portal/desktop/request/1_7/bayerz_open",
        .interface = "org.freedesktop.portal.Request",
        .member = "Response",
        .signature = "ua{sv}",
        .body = &.{ .{ .uint32 = code }, .{ .array = results } },
    });
}

test "the dialog's answer: paths, cancelled, failed" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var m = try wire.decode(a, try response(a, 0, &.{ "file:///p/a.ORF", "sftp://h/b", "file:///p/c%20d.dng" }));
    var o = try portal.responseOf(testing.allocator, &m);
    defer o.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 2), o.chosen.len);
    try testing.expectEqualStrings("/p/a.ORF", o.chosen[0]);
    try testing.expectEqualStrings("/p/c d.dng", o.chosen[1]);
    m = try wire.decode(a, try response(a, 1, &.{}));
    try testing.expectEqual(portal.Outcome.cancelled, try portal.responseOf(testing.allocator, &m));
    m = try wire.decode(a, try response(a, 0, &.{"http://x/y"}));
    try testing.expectEqual(portal.Outcome.cancelled, try portal.responseOf(testing.allocator, &m));
    m = try wire.decode(a, try response(a, 2, &.{}));
    try testing.expectError(error.PortalFailed, portal.responseOf(testing.allocator, &m));
}

fn answerOf(gpa: Allocator, bytes: []const u8) !void {
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const m = try wire.decode(arena_state.allocator(), bytes);
    var o = try portal.responseOf(gpa, &m);
    o.deinit(gpa);
}

test "reading the answer fails cleanly when memory runs out" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    try core.testing.expectAllocationFailureSafe(answerOf, try response(a, 0, &.{ "file:///p/a.ORF", "x", "file:///b" }));
    try core.testing.expectAllocationFailureSafe(readAny, try a.dupe(u8, try wire.encode(a, .{ .type = .signal, .serial = 1, .path = "/a", .interface = "a.b", .member = "C", .signature = sample_sig, .body = try sample(a) })));
}

test "the dialog's arguments" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const body = try portal.openFileBody(a, .{
        .title = "Open photos",
        .accept_label = "Open",
        .multiple = true,
        .filters = &.{.{ .name = "RAW photos", .globs = &.{ "*.orf", "*.ORF" } }},
        .folder = "/home/x",
    }, "bayerz_open");
    const bytes = try wire.encode(a, .{ .serial = 1, .path = "/a", .member = "OpenFile", .signature = "ssa{sv}", .body = body });
    const m = try wire.decode(a, bytes);
    const opts = m.body[2];
    try testing.expectEqualStrings("bayerz_open", opts.lookup("handle_token").?.unwrap().string);
    try testing.expect(opts.lookup("multiple").?.unwrap().boolean);
    try testing.expectEqualStrings("/home/x\x00", opts.lookup("current_folder").?.unwrap().bytes);
    const filter = opts.lookup("current_filter").?.unwrap().structure;
    try testing.expectEqualStrings("RAW photos", filter[0].string);
    try testing.expectEqualStrings("*.ORF", filter[1].array[1].structure[1].string);
    try testing.expect(opts.lookup("directory") == null);
}

test "a folder asked of the dialog: no filters" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const body = try portal.openFileBody(a, .{
        .title = "Copy to folder",
        .directory = true,
        .filters = &.{.{ .name = "RAW photos", .globs = &.{"*.orf"} }},
    }, "bayerz_folder");
    const bytes = try wire.encode(a, .{ .serial = 1, .path = "/a", .member = "OpenFile", .signature = "ssa{sv}", .body = body });
    const opts = (try wire.decode(a, bytes)).body[2];
    try testing.expect(opts.lookup("directory").?.unwrap().boolean);
    try testing.expect(opts.lookup("filters") == null);
    try testing.expect(opts.lookup("current_filter") == null);
}

/// Any bytes as a message; a message read is written and read back the same.
fn readAny(gpa: Allocator, bytes: []const u8) anyerror!void {
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const m = try wire.decode(a, bytes);
    var out: std.ArrayList(u8) = .empty;
    wire.encodeValues(a, &out, m.signature, m.body) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => @panic("a message read cannot be written back"),
    };
    const again = wire.decodeValues(a, out.items, .little, m.signature) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => @panic("a message written cannot be read back"),
    };
    for (m.body, again) |x, y| if (!x.eql(y)) @panic("a value changed on the way back");
}

fn addressOf(_: Allocator, bytes: []const u8) anyerror!void {
    const s = address.parse(bytes) catch return;
    if (s.len == 0 or std.mem.indexOfScalar(u8, s.path(), 0) != null) @panic("bad socket path");
}

fn uriOf(gpa: Allocator, bytes: []const u8) anyerror!void {
    const p = try portal.pathOfUri(gpa, bytes);
    defer gpa.free(p);
    if (p.len == 0 or p[0] != '/' or std.mem.indexOfScalar(u8, p, 0) != null) @panic("bad path");
}

test "any bytes from the bus are read safely" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const seeds = [_][]const u8{
        try wire.encode(a, .{ .type = .signal, .serial = 1, .path = "/a", .interface = "a.b", .member = "C", .signature = sample_sig, .body = try sample(a) }),
        try response(a, 0, &.{"file:///a"}),
        try wire.encode(a, .{ .type = .@"error", .serial = 2, .reply_serial = 1, .error_name = "x.y", .signature = "s", .body = &.{.{ .string = "no" }} }),
    };
    for (seeds) |s| try readAny(testing.allocator, s);
    try core.testing.fuzzParser(readAny, &seeds);
}

test "any bus address is read safely" {
    try core.testing.fuzzParser(addressOf, &.{ "unix:path=/run/user/1000/bus", "unix:abstract=x%41,guid=1;tcp:" });
}

test "any URI is read safely" {
    try core.testing.fuzzParser(uriOf, &.{ "file:///a%20b", "file://localhost/x" });
}

test "the file manager asked to show files" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var m = try dbus.file_manager.showItemsMessage(a, &.{ "file:///p/a.ORF", "file:///p/b%20c.ORF" });
    m.serial = 7;
    const back = try wire.decode(a, try wire.encode(a, m));
    try testing.expectEqualStrings("ShowItems", back.member.?);
    try testing.expectEqualStrings("ass", back.signature);
    try testing.expectEqualStrings("file:///p/b%20c.ORF", back.body[0].array[1].string);
    try testing.expectEqualStrings("", back.body[1].string);
}

test "the desktop asked to open an address" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var m = try dbus.open_uri.openMessage(a, "https://example.org/wiki");
    m.serial = 7;
    const back = try wire.decode(a, try wire.encode(a, m));
    try testing.expectEqualStrings("org.freedesktop.portal.OpenURI", back.interface.?);
    try testing.expectEqualStrings("ssa{sv}", back.signature);
    try testing.expectEqualStrings("https://example.org/wiki", back.body[1].string);
}
