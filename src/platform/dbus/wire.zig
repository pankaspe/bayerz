//! D-Bus messages, both ways: values written from a signature, and messages from the bus read
//! into a tree of values. What the bus sends is untrusted: every length, alignment pad,
//! string, signature and nesting level is checked, and a message is at most `max_message`
//! bytes (far below the bus's 128 MiB: the replies we ask for are small).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Endian = std.builtin.Endian;

/// The largest message read or written.
pub const max_message = 1 << 20;
/// Arrays, and structs, each nest at most this deep in a signature (the specification's).
pub const max_nesting = 32;
/// Containers of any kind, variants included, nest at most this deep in a value.
pub const max_depth = 64;
pub const max_signature = 255;
/// Longest name (interface, member, bus name, error) the specification allows.
pub const max_name = 255;
/// An array's bytes, at most (the specification's).
const max_array = 64 << 20;

pub const Type = enum(u8) {
    method_call = 1,
    method_return = 2,
    @"error" = 3,
    signal = 4,
    _,
};

pub const flag_no_reply = 0x1;
pub const flag_no_auto_start = 0x2;
pub const flag_interactive = 0x4;

/// A value of any D-Bus type. Byte arrays are kept whole (`bytes`); a dictionary is an array
/// of `entry`.
pub const Value = union(enum) {
    byte: u8,
    boolean: bool,
    int16: i16,
    uint16: u16,
    int32: i32,
    uint32: u32,
    int64: i64,
    uint64: u64,
    double: f64,
    string: []const u8,
    object_path: []const u8,
    signature: []const u8,
    bytes: []const u8,
    array: []const Value,
    structure: []const Value,
    entry: *const [2]Value,
    variant: Variant,

    pub fn eql(a: Value, b: Value) bool {
        if (std.meta.activeTag(a) != std.meta.activeTag(b)) return false;
        return switch (a) {
            .double => |x| @as(u64, @bitCast(x)) == @as(u64, @bitCast(b.double)),
            .string, .object_path, .signature, .bytes => |s| std.mem.eql(u8, s, switch (b) {
                inline .string, .object_path, .signature, .bytes => |t| t,
                else => unreachable,
            }),
            .array, .structure => |items| blk: {
                const other = switch (b) {
                    inline .array, .structure => |t| t,
                    else => unreachable,
                };
                if (items.len != other.len) break :blk false;
                for (items, other) |x, y| if (!x.eql(y)) break :blk false;
                break :blk true;
            },
            .entry => |e| e[0].eql(b.entry[0]) and e[1].eql(b.entry[1]),
            .variant => |v| std.mem.eql(u8, v.signature, b.variant.signature) and v.value.eql(b.variant.value.*),
            inline else => |x, tag| x == @field(b, @tagName(tag)),
        };
    }

    /// The string a `string`, `object_path` or `signature` holds; null for any other value.
    pub fn text(v: Value) ?[]const u8 {
        return switch (v) {
            .string, .object_path, .signature => |s| s,
            else => null,
        };
    }

    /// The value inside a variant; the value itself otherwise.
    pub fn unwrap(v: Value) Value {
        return switch (v) {
            .variant => |x| x.value.*,
            else => v,
        };
    }

    /// In a dictionary (`a{sv}`, `a{s…}`), the value under `key`.
    pub fn lookup(v: Value, key: []const u8) ?Value {
        const items = switch (v) {
            .array => |a| a,
            else => return null,
        };
        for (items) |item| switch (item) {
            .entry => |e| if (e[0].text()) |k| if (std.mem.eql(u8, k, key)) return e[1],
            else => return null,
        };
        return null;
    }
};

pub const Variant = struct {
    /// One complete type.
    signature: []const u8,
    value: *const Value,
};

pub const SignatureError = error{
    /// Not a sequence of complete types, a character no type has, or longer than 255.
    BadSignature,
    /// Arrays or structs nested deeper than the specification allows.
    TooDeep,
};

fn isBasic(c: u8) bool {
    return switch (c) {
        'y', 'b', 'n', 'q', 'i', 'u', 'x', 't', 'd', 's', 'o', 'g', 'h' => true,
        else => false,
    };
}

/// The index just after the complete type that starts at `sig[i]`.
fn completeType(sig: []const u8, i: usize, arrays: u8, structs: u8) SignatureError!usize {
    if (i >= sig.len) return error.BadSignature;
    switch (sig[i]) {
        'y', 'b', 'n', 'q', 'i', 'u', 'x', 't', 'd', 's', 'o', 'g', 'h', 'v' => return i + 1,
        'a' => {
            if (arrays >= max_nesting) return error.TooDeep;
            if (i + 1 < sig.len and sig[i + 1] == '{') {
                if (structs >= max_nesting) return error.TooDeep;
                const key = i + 2;
                if (key >= sig.len or !isBasic(sig[key])) return error.BadSignature;
                const end = try completeType(sig, key + 1, arrays + 1, structs + 1);
                if (end >= sig.len or sig[end] != '}') return error.BadSignature;
                return end + 1;
            }
            return completeType(sig, i + 1, arrays + 1, structs);
        },
        '(' => {
            if (structs >= max_nesting) return error.TooDeep;
            var j = i + 1;
            if (j < sig.len and sig[j] == ')') return error.BadSignature;
            while (true) {
                if (j >= sig.len) return error.BadSignature;
                if (sig[j] == ')') return j + 1;
                j = try completeType(sig, j, arrays, structs + 1);
            }
        },
        else => return error.BadSignature,
    }
}

/// Checks a signature: complete types one after another, 255 bytes at most.
pub fn checkSignature(sig: []const u8) SignatureError!void {
    if (sig.len > max_signature) return error.BadSignature;
    var i: usize = 0;
    while (i < sig.len) i = try completeType(sig, i, 0, 0);
}

/// Checks that `sig` is exactly one complete type.
pub fn checkSingle(sig: []const u8) SignatureError!void {
    try checkSignature(sig);
    if (sig.len == 0 or try completeType(sig, 0, 0, 0) != sig.len) return error.BadSignature;
}

/// `sig` split into its complete types, one per call (the signature already checked).
pub const Types = struct {
    sig: []const u8,
    i: usize = 0,

    pub fn next(t: *Types) ?[]const u8 {
        if (t.i >= t.sig.len) return null;
        const start = t.i;
        t.i = completeType(t.sig, start, 0, 0) catch unreachable;
        return t.sig[start..t.i];
    }
};

fn alignmentOf(c: u8) usize {
    return switch (c) {
        'y', 'g', 'v' => 1,
        'n', 'q' => 2,
        'b', 'i', 'u', 'h', 's', 'o', 'a' => 4,
        'x', 't', 'd', '(', '{' => 8,
        else => unreachable,
    };
}

/// An object path: `/`, or `/`-separated non-empty elements of `[A-Za-z0-9_]`.
pub fn validPath(p: []const u8) bool {
    if (p.len == 0 or p[0] != '/') return false;
    if (p.len == 1) return true;
    if (p[p.len - 1] == '/') return false;
    var prev: u8 = '/';
    for (p[1..]) |c| {
        if (c == '/') {
            if (prev == '/') return false;
        } else if (!(std.ascii.isAlphanumeric(c) or c == '_')) return false;
        prev = c;
    }
    return true;
}

// --- Reading ------------------------------------------------------------------------------

pub const DecodeError = SignatureError || error{
    /// The bytes end before the value or message does.
    Truncated,
    /// A pad byte that is not zero, a boolean other than 0 or 1, a string with a NUL or not
    /// UTF-8, a bad object path, an array whose elements overrun its length, a descriptor.
    BadValue,
    /// Values nested deeper than `max_depth`.
    TooDeepValue,
    /// Longer than `max_message`, or an array longer than the specification allows.
    TooLarge,
    /// Not little- or big-endian, not version 1, serial 0, a header field of the wrong type,
    /// a field its type requires missing, descriptors announced, bytes after the body.
    BadHeader,
    OutOfMemory,
};

const Reader = struct {
    arena: Allocator,
    bytes: []const u8,
    pos: usize = 0,
    endian: Endian,
    depth: u8 = 0,

    fn pad(r: *Reader, n: usize) DecodeError!void {
        const to = std.mem.alignForward(usize, r.pos, n);
        if (to > r.bytes.len) return error.Truncated;
        for (r.bytes[r.pos..to]) |b| if (b != 0) return error.BadValue;
        r.pos = to;
    }

    fn take(r: *Reader, n: usize) DecodeError![]const u8 {
        if (r.bytes.len - r.pos < n) return error.Truncated;
        defer r.pos += n;
        return r.bytes[r.pos..][0..n];
    }

    fn int(r: *Reader, comptime T: type) DecodeError!T {
        const n = @sizeOf(T);
        try r.pad(n);
        return std.mem.readInt(T, (try r.take(n))[0..n], r.endian);
    }

    /// A string's bytes, after a length of type `L`, checked and NUL-ended.
    fn string(r: *Reader, comptime L: type) DecodeError![]const u8 {
        const len = try r.int(L);
        if (len > max_message) return error.TooLarge;
        const s = try r.take(len);
        if ((try r.take(1))[0] != 0) return error.BadValue;
        if (std.mem.indexOfScalar(u8, s, 0) != null or !std.unicode.utf8ValidateSlice(s)) return error.BadValue;
        return s;
    }

    fn enter(r: *Reader) DecodeError!void {
        if (r.depth >= max_depth) return error.TooDeepValue;
        r.depth += 1;
    }

    /// The value of the complete type `t` (already checked).
    fn value(r: *Reader, t: []const u8) DecodeError!Value {
        return switch (t[0]) {
            'y' => .{ .byte = (try r.take(1))[0] },
            'b' => switch (try r.int(u32)) {
                0 => .{ .boolean = false },
                1 => .{ .boolean = true },
                else => error.BadValue,
            },
            'n' => .{ .int16 = try r.int(i16) },
            'q' => .{ .uint16 = try r.int(u16) },
            'i' => .{ .int32 = try r.int(i32) },
            'u' => .{ .uint32 = try r.int(u32) },
            'x' => .{ .int64 = try r.int(i64) },
            't' => .{ .uint64 = try r.int(u64) },
            'd' => .{ .double = @bitCast(try r.int(u64)) },
            's' => .{ .string = try r.string(u32) },
            'o' => blk: {
                const p = try r.string(u32);
                if (!validPath(p)) return error.BadValue;
                break :blk .{ .object_path = p };
            },
            'g' => blk: {
                const s = try r.string(u8);
                checkSignature(s) catch return error.BadValue;
                break :blk .{ .signature = s };
            },
            // No descriptors are ever negotiated, so no index can be valid.
            'h' => error.BadValue,
            'v' => blk: {
                try r.enter();
                defer r.depth -= 1;
                const s = try r.string(u8);
                checkSingle(s) catch return error.BadValue;
                const inner = try r.arena.create(Value);
                inner.* = try r.value(s);
                break :blk .{ .variant = .{ .signature = s, .value = inner } };
            },
            'a' => blk: {
                try r.enter();
                defer r.depth -= 1;
                const len = try r.int(u32);
                if (len > max_array) return error.TooLarge;
                const elem = t[1..];
                try r.pad(alignmentOf(elem[0]));
                if (r.bytes.len - r.pos < len) return error.Truncated;
                const end = r.pos + len;
                if (elem[0] == 'y') break :blk .{ .bytes = try r.take(len) };
                var items: std.ArrayList(Value) = .empty;
                while (r.pos < end) try items.append(r.arena, try r.value(elem));
                if (r.pos != end) return error.BadValue;
                break :blk .{ .array = items.items };
            },
            '(' => blk: {
                try r.enter();
                defer r.depth -= 1;
                try r.pad(8);
                var fields: std.ArrayList(Value) = .empty;
                var types: Types = .{ .sig = t[1 .. t.len - 1] };
                while (types.next()) |f| try fields.append(r.arena, try r.value(f));
                break :blk .{ .structure = fields.items };
            },
            '{' => blk: {
                try r.enter();
                defer r.depth -= 1;
                try r.pad(8);
                const pair = try r.arena.create([2]Value);
                var types: Types = .{ .sig = t[1 .. t.len - 1] };
                pair[0] = try r.value(types.next().?);
                pair[1] = try r.value(types.next().?);
                break :blk .{ .entry = pair };
            },
            else => unreachable,
        };
    }
};

/// The values of `sig` in `bytes`, which they must fill exactly. `bytes` starts 8-aligned
/// in its message (as a body does). Strings point into `bytes`; the tree is in `arena`.
pub fn decodeValues(arena: Allocator, bytes: []const u8, endian: Endian, sig: []const u8) DecodeError![]const Value {
    try checkSignature(sig);
    var r: Reader = .{ .arena = arena, .bytes = bytes, .endian = endian };
    var out: std.ArrayList(Value) = .empty;
    var types: Types = .{ .sig = sig };
    while (types.next()) |t| try out.append(arena, try r.value(t));
    if (r.pos != bytes.len) return error.BadValue;
    return out.items;
}

/// A message from the bus.
pub const Message = struct {
    type: Type,
    flags: u8,
    serial: u32,
    path: ?[]const u8 = null,
    interface: ?[]const u8 = null,
    member: ?[]const u8 = null,
    error_name: ?[]const u8 = null,
    reply_serial: ?u32 = null,
    destination: ?[]const u8 = null,
    sender: ?[]const u8 = null,
    signature: []const u8 = "",
    body: []const Value = &.{},

    /// The body's first value, if it is a string (an error's message).
    pub fn firstString(m: *const Message) ?[]const u8 {
        if (m.body.len == 0) return null;
        return m.body[0].text();
    }
};

/// Fixed header plus the header fields' array length.
pub const head_size = 16;

fn endianOf(c: u8) DecodeError!Endian {
    return switch (c) {
        'l' => .little,
        'B' => .big,
        else => error.BadHeader,
    };
}

/// A whole message's length, from its first `head_size` bytes.
pub fn frameLength(head: *const [head_size]u8) DecodeError!usize {
    const endian = try endianOf(head[0]);
    if (head[3] != 1) return error.BadHeader;
    const body: usize = std.mem.readInt(u32, head[4..8], endian);
    const fields: usize = std.mem.readInt(u32, head[12..16], endian);
    if (body > max_message or fields > max_message) return error.TooLarge;
    const total = std.mem.alignForward(usize, head_size + fields, 8) + body;
    if (total > max_message) return error.TooLarge;
    return total;
}

/// One whole message (`bytes` exactly its length). Strings point into `bytes`.
pub fn decode(arena: Allocator, bytes: []const u8) DecodeError!Message {
    if (bytes.len < head_size) return error.Truncated;
    const total = try frameLength(bytes[0..head_size]);
    if (bytes.len < total) return error.Truncated;
    if (bytes.len > total) return error.BadHeader;
    const endian = try endianOf(bytes[0]);
    var m: Message = .{
        .type = @fromBackingInt(@intCast(bytes[1])),
        .flags = bytes[2],
        .serial = std.mem.readInt(u32, bytes[8..12], endian),
    };
    if (m.serial == 0) return error.BadHeader;
    const body_len: usize = std.mem.readInt(u32, bytes[4..8], endian);
    const body_at = total - body_len;
    var r: Reader = .{ .arena = arena, .bytes = bytes[0..body_at], .pos = 12, .endian = endian };
    const fields = try r.value("a(yv)");
    try r.pad(8);
    if (r.pos != body_at) return error.BadHeader;
    var fds: u32 = 0;
    for (fields.array) |f| {
        const code = f.structure[0].byte;
        const v = f.structure[1].variant;
        const want: []const u8 = switch (code) {
            1 => "o",
            2, 3, 4, 6, 7 => "s",
            5, 9 => "u",
            8 => "g",
            else => continue, // unknown fields are ignored
        };
        if (!std.mem.eql(u8, v.signature, want)) return error.BadHeader;
        switch (code) {
            1 => m.path = v.value.object_path,
            2 => m.interface = try name(v.value.string),
            3 => m.member = try name(v.value.string),
            4 => m.error_name = try name(v.value.string),
            5 => m.reply_serial = v.value.uint32,
            6 => m.destination = try name(v.value.string),
            7 => m.sender = try name(v.value.string),
            8 => m.signature = v.value.signature,
            9 => fds = v.value.uint32,
            else => unreachable,
        }
    }
    if (fds != 0) return error.BadHeader;
    const ok = switch (m.type) {
        .method_call => m.path != null and m.member != null,
        .method_return => m.reply_serial != null,
        .@"error" => m.error_name != null and m.reply_serial != null,
        .signal => m.path != null and m.interface != null and m.member != null,
        _ => true, // an unknown type is ignored by the connection
    };
    if (!ok) return error.BadHeader;
    if (m.signature.len == 0 and body_len != 0) return error.BadHeader;
    m.body = try decodeValues(arena, bytes[body_at..], endian, m.signature);
    return m;
}

fn name(s: []const u8) DecodeError![]const u8 {
    if (s.len == 0 or s.len > max_name) return error.BadHeader;
    return s;
}

// --- Writing ------------------------------------------------------------------------------

pub const EncodeError = SignatureError || error{
    /// A value that is not of its signature's type, a string with a NUL, a bad path.
    Mismatch,
    TooLarge,
    OutOfMemory,
};

fn pad(gpa: Allocator, out: *std.ArrayList(u8), n: usize) Allocator.Error!void {
    const to = std.mem.alignForward(usize, out.items.len, n);
    try out.appendNTimes(gpa, 0, to - out.items.len);
}

fn putInt(gpa: Allocator, out: *std.ArrayList(u8), comptime T: type, x: T) Allocator.Error!void {
    try pad(gpa, out, @sizeOf(T));
    var b: [@sizeOf(T)]u8 = undefined;
    std.mem.writeInt(T, &b, x, .little);
    try out.appendSlice(gpa, &b);
}

fn putString(gpa: Allocator, out: *std.ArrayList(u8), comptime L: type, s: []const u8) EncodeError!void {
    if (s.len > std.math.maxInt(L) or std.mem.indexOfScalar(u8, s, 0) != null) return error.Mismatch;
    try putInt(gpa, out, L, @intCast(s.len));
    try out.appendSlice(gpa, s);
    try out.append(gpa, 0);
}

/// Appends `v` as the complete type `t`, little-endian, aligned from the start of `out`.
pub fn encodeValue(gpa: Allocator, out: *std.ArrayList(u8), t: []const u8, v: Value) EncodeError!void {
    switch (t[0]) {
        'y' => try out.append(gpa, switch (v) {
            .byte => |x| x,
            else => return error.Mismatch,
        }),
        'b' => try putInt(gpa, out, u32, @intFromBool(switch (v) {
            .boolean => |x| x,
            else => return error.Mismatch,
        })),
        inline 'n', 'q', 'i', 'u', 'x', 't' => |c| {
            const tag = switch (c) {
                'n' => "int16",
                'q' => "uint16",
                'i' => "int32",
                'u' => "uint32",
                'x' => "int64",
                't' => "uint64",
                else => unreachable,
            };
            if (v != @field(std.meta.Tag(Value), tag)) return error.Mismatch;
            const x = @field(v, tag);
            try putInt(gpa, out, @TypeOf(x), x);
        },
        'd' => try putInt(gpa, out, u64, @bitCast(switch (v) {
            .double => |x| x,
            else => return error.Mismatch,
        })),
        's' => try putString(gpa, out, u32, switch (v) {
            .string => |x| x,
            else => return error.Mismatch,
        }),
        'o' => {
            const p = switch (v) {
                .object_path => |x| x,
                else => return error.Mismatch,
            };
            if (!validPath(p)) return error.Mismatch;
            try putString(gpa, out, u32, p);
        },
        'g' => {
            const s = switch (v) {
                .signature => |x| x,
                else => return error.Mismatch,
            };
            try checkSignature(s);
            try putString(gpa, out, u8, s);
        },
        'h' => return error.Mismatch,
        'v' => {
            const x = switch (v) {
                .variant => |x| x,
                else => return error.Mismatch,
            };
            try checkSingle(x.signature);
            try putString(gpa, out, u8, x.signature);
            try encodeValue(gpa, out, x.signature, x.value.*);
        },
        'a' => {
            const elem = t[1..];
            try pad(gpa, out, 4);
            const at = out.items.len;
            try out.appendNTimes(gpa, 0, 4);
            try pad(gpa, out, alignmentOf(elem[0]));
            const start = out.items.len;
            switch (v) {
                .bytes => |b| {
                    if (elem[0] != 'y') return error.Mismatch;
                    try out.appendSlice(gpa, b);
                },
                .array => |items| for (items) |item| try encodeValue(gpa, out, elem, item),
                else => return error.Mismatch,
            }
            const len = out.items.len - start;
            if (len > max_array) return error.TooLarge;
            std.mem.writeInt(u32, out.items[at..][0..4], @intCast(len), .little);
        },
        '(' => {
            const fields = switch (v) {
                .structure => |x| x,
                else => return error.Mismatch,
            };
            try pad(gpa, out, 8);
            var types: Types = .{ .sig = t[1 .. t.len - 1] };
            var n: usize = 0;
            while (types.next()) |f| : (n += 1) {
                if (n >= fields.len) return error.Mismatch;
                try encodeValue(gpa, out, f, fields[n]);
            }
            if (n != fields.len) return error.Mismatch;
        },
        '{' => {
            const pair = switch (v) {
                .entry => |x| x,
                else => return error.Mismatch,
            };
            try pad(gpa, out, 8);
            var types: Types = .{ .sig = t[1 .. t.len - 1] };
            try encodeValue(gpa, out, types.next().?, pair[0]);
            try encodeValue(gpa, out, types.next().?, pair[1]);
        },
        else => unreachable,
    }
}

/// Appends `values` as the signature `sig`.
pub fn encodeValues(gpa: Allocator, out: *std.ArrayList(u8), sig: []const u8, values: []const Value) EncodeError!void {
    try checkSignature(sig);
    var types: Types = .{ .sig = sig };
    var n: usize = 0;
    while (types.next()) |t| : (n += 1) {
        if (n >= values.len) return error.Mismatch;
        try encodeValue(gpa, out, t, values[n]);
    }
    if (n != values.len) return error.Mismatch;
}

/// A message to send.
pub const Outgoing = struct {
    type: Type = .method_call,
    flags: u8 = 0,
    serial: u32,
    path: ?[]const u8 = null,
    interface: ?[]const u8 = null,
    member: ?[]const u8 = null,
    error_name: ?[]const u8 = null,
    reply_serial: ?u32 = null,
    destination: ?[]const u8 = null,
    /// Set by the bus; a test's fake bus sets it by hand.
    sender: ?[]const u8 = null,
    signature: []const u8 = "",
    body: []const Value = &.{},
};

/// The message's bytes, little-endian; the caller frees them.
pub fn encode(gpa: Allocator, m: Outgoing) EncodeError![]u8 {
    var body: std.ArrayList(u8) = .empty;
    defer body.deinit(gpa);
    try encodeValues(gpa, &body, m.signature, m.body);

    var fields: [9]Value = undefined;
    var inner: [9]Value = undefined;
    var parts: [9][2]Value = undefined;
    var n: usize = 0;
    const Field = struct { code: u8, value: Value, sig: []const u8 };
    const all = [_]?Field{
        if (m.path) |p| .{ .code = 1, .value = .{ .object_path = p }, .sig = "o" } else null,
        if (m.interface) |s| .{ .code = 2, .value = .{ .string = s }, .sig = "s" } else null,
        if (m.member) |s| .{ .code = 3, .value = .{ .string = s }, .sig = "s" } else null,
        if (m.error_name) |s| .{ .code = 4, .value = .{ .string = s }, .sig = "s" } else null,
        if (m.reply_serial) |s| .{ .code = 5, .value = .{ .uint32 = s }, .sig = "u" } else null,
        if (m.destination) |s| .{ .code = 6, .value = .{ .string = s }, .sig = "s" } else null,
        if (m.sender) |s| .{ .code = 7, .value = .{ .string = s }, .sig = "s" } else null,
        if (m.signature.len > 0) .{ .code = 8, .value = .{ .signature = m.signature }, .sig = "g" } else null,
    };
    for (all) |f| if (f) |x| {
        inner[n] = x.value;
        parts[n] = .{ .{ .byte = x.code }, .{ .variant = .{ .signature = x.sig, .value = &inner[n] } } };
        fields[n] = .{ .structure = &parts[n] };
        n += 1;
    };

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, &.{ 'l', @backingInt(m.type), m.flags, 1 });
    try putInt(gpa, &out, u32, @intCast(@min(body.items.len, std.math.maxInt(u32))));
    try putInt(gpa, &out, u32, m.serial);
    try encodeValue(gpa, &out, "a(yv)", .{ .array = fields[0..n] });
    try pad(gpa, &out, 8);
    try out.appendSlice(gpa, body.items);
    if (out.items.len > max_message) return error.TooLarge;
    return out.toOwnedSlice(gpa);
}
