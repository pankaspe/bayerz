//! The Wayland wire format: messages of 32-bit words in the machine's byte order, a header
//! (object, opcode, size) and the arguments, file descriptors beside the bytes. Messages from
//! the compositor are untrusted: every length is checked against the message, every string
//! must end where it says, and a message must be consumed exactly.
//!
//! The arguments of a message are a Zig struct; each field's type gives its wire type:
//! `i32` int, `u32` uint, `Fixed`, `String` / `?String`, `Array`, `Id(I)` / `?Id(I)` object,
//! `NewId(I)` new_id, `UntypedNewId` (a bind), `Fd`.

const std = @import("std");
const builtin = @import("builtin");
const linux = @import("bz_core").linux;

const native = builtin.cpu.arch.endian();

pub const header_size = 8;
/// Longest message, header included (libwayland's limit too).
pub const max_message = 4096;
/// Most descriptors one send carries (libwayland's limit too).
pub const max_fds = 28;
/// Ids from here on are the compositor's to allocate.
pub const server_id_start: u32 = 0xff00_0000;

pub const Header = struct {
    object: u32,
    opcode: u16,
    /// Bytes of the whole message, header included.
    size: u16,

    pub fn read(bytes: *const [header_size]u8) Header {
        const word = std.mem.readInt(u32, bytes[4..8], native);
        return .{
            .object = std.mem.readInt(u32, bytes[0..4], native),
            .opcode = @truncate(word),
            .size = @truncate(word >> 16),
        };
    }

    pub fn write(h: Header, out: *[header_size]u8) void {
        std.mem.writeInt(u32, out[0..4], h.object, native);
        std.mem.writeInt(u32, out[4..8], @as(u32, h.size) << 16 | h.opcode, native);
    }

    /// Whether the size can be a message's: a header at least, whole words, within the limit.
    pub fn sizeValid(h: Header) bool {
        return h.size >= header_size and h.size % 4 == 0 and h.size <= max_message;
    }
};

/// A signed 24.8 fixed-point number.
pub const Fixed = enum(i32) {
    _,

    pub fn fromInt(i: i24) Fixed {
        return @fromBackingInt(@intCast(@as(i32, i) * 256));
    }

    pub fn fromFloat(f: f64) Fixed {
        const scaled = std.math.clamp(@round(f * 256.0), -2147483648.0, 2147483647.0);
        return @fromBackingInt(@intCast(@as(i32, @intFromFloat(scaled))));
    }

    pub fn toFloat(x: Fixed) f64 {
        return @as(f64, @floatFromInt(@backingInt(x))) / 256.0;
    }
};

/// Bytes ending in a NUL, the NUL not counted; not checked to be UTF-8 (text is sanitised
/// where it is used as text).
pub const String = [:0]const u8;

/// Bytes of an array argument.
pub const Array = []const u8;

/// A file descriptor. In an event it is the receiver's to close; in a request the caller
/// keeps theirs (the connection sends a copy).
pub const Fd = struct { raw: linux.fd_t };

/// An object of interface `I`.
pub fn Id(comptime I: type) type {
    return enum(u32) {
        _,

        pub const Interface = I;
        pub const wire_type = .object;

        pub fn raw(id: @This()) u32 {
            return @backingInt(id);
        }
    };
}

/// A new object of interface `I`, created by this message.
pub fn NewId(comptime I: type) type {
    return struct {
        id: Id(I),

        pub const Interface = I;
        pub const wire_type = .new_id;
    };
}

/// A new object whose interface the message names (`wl_registry.bind`).
pub const UntypedNewId = struct {
    interface: String,
    version: u32,
    id: u32,
};

pub const DecodeError = error{
    /// The message ends before its arguments do, or goes on after them.
    BadLength,
    /// A string without its NUL, with a NUL inside, or null where one is required.
    BadString,
    /// An object or new id of 0 where one is required.
    NullObject,
    /// A descriptor the message carries did not arrive.
    MissingFd,
};

/// Descriptors received and not yet claimed by a message, in arrival order.
pub const FdQueue = struct {
    fds: [capacity]linux.fd_t = undefined,
    head: usize = 0,
    len: usize = 0,

    pub const capacity = 4 * max_fds;

    pub fn free(q: *const FdQueue) usize {
        return capacity - q.len;
    }

    /// Takes ownership of `fd`; the queue must have room.
    pub fn push(q: *FdQueue, fd: linux.fd_t) void {
        std.debug.assert(q.len < capacity);
        q.fds[(q.head + q.len) % capacity] = fd;
        q.len += 1;
    }

    fn peek(q: *const FdQueue, i: usize) ?linux.fd_t {
        if (i >= q.len) return null;
        return q.fds[(q.head + i) % capacity];
    }

    /// Hands the first `n` to the caller.
    fn drop(q: *FdQueue, n: usize) void {
        std.debug.assert(n <= q.len);
        q.head = (q.head + n) % capacity;
        q.len -= n;
    }

    pub fn closeAll(q: *FdQueue) void {
        while (q.peek(0)) |fd| {
            _ = linux.close(fd);
            q.drop(1);
        }
    }
};

const Reader = struct {
    bytes: []const u8,
    at: usize = 0,

    fn word(r: *Reader) DecodeError!u32 {
        if (r.bytes.len - r.at < 4) return error.BadLength;
        defer r.at += 4;
        return std.mem.readInt(u32, r.bytes[r.at..][0..4], native);
    }

    /// `len` bytes and their padding to a word.
    fn padded(r: *Reader, len: u32) DecodeError![]const u8 {
        const room = r.bytes.len - r.at;
        if (len > room or std.mem.alignForward(usize, len, 4) > room) return error.BadLength;
        defer r.at += std.mem.alignForward(usize, len, 4);
        return r.bytes[r.at..][0..len];
    }

    fn string(r: *Reader) DecodeError!?String {
        const len = try r.word();
        if (len == 0) return null;
        const bytes = try r.padded(len);
        if (bytes[len - 1] != 0) return error.BadString;
        const s = bytes[0 .. len - 1 :0];
        if (std.mem.indexOfScalar(u8, s, 0) != null) return error.BadString;
        return s;
    }
};

/// What kind of argument a field type is.
pub fn argKind(comptime T: type) enum { int, uint, fixed, string, opt_string, array, object, opt_object, new_id, untyped_new_id, fd } {
    if (T == i32) return .int;
    if (T == u32) return .uint;
    if (T == Fixed) return .fixed;
    if (T == String) return .string;
    if (T == ?String) return .opt_string;
    if (T == Array) return .array;
    if (T == Fd) return .fd;
    if (T == UntypedNewId) return .untyped_new_id;
    switch (@typeInfo(T)) {
        .optional => |o| if (@hasDecl(o.child, "wire_type") and o.child.wire_type == .object) return .opt_object,
        .@"enum", .@"struct" => if (@hasDecl(T, "wire_type")) return switch (T.wire_type) {
            .object => .object,
            .new_id => .new_id,
            else => unreachable,
        },
        else => {},
    }
    @compileError("not a wire argument type: " ++ @typeName(T));
}

/// Descriptors a message of `Args` carries.
pub fn fdCount(comptime Args: type) usize {
    comptime var n: usize = 0;
    inline for (@typeInfo(Args).@"struct".field_types) |f_type| {
        if (comptime argKind(f_type) == .fd) n += 1;
    }
    return n;
}

/// The arguments in `body` (the message without its header). Strings and arrays point into
/// `body`; descriptors are taken from `fds` only when the whole message is good.
pub fn decode(comptime Args: type, body: []const u8, fds: *FdQueue) DecodeError!Args {
    var r: Reader = .{ .bytes = body };
    var args: Args = undefined;
    var fd_at: usize = 0;
    inline for (@typeInfo(Args).@"struct".field_names, @typeInfo(Args).@"struct".field_types) |f_name, f_type| {
        const value: f_type = switch (comptime argKind(f_type)) {
            .int => @bitCast(try r.word()),
            .uint => try r.word(),
            .fixed => @fromBackingInt(@intCast(@as(i32, @bitCast(try r.word())))),
            .string => (try r.string()) orelse return error.BadString,
            .opt_string => try r.string(),
            .array => try r.padded(try r.word()),
            .object => blk: {
                const id = try r.word();
                if (id == 0) return error.NullObject;
                break :blk @fromBackingInt(@intCast(id));
            },
            .opt_object => blk: {
                const id = try r.word();
                break :blk if (id == 0) null else @fromBackingInt(@intCast(id));
            },
            .new_id => blk: {
                const id = try r.word();
                if (id == 0) return error.NullObject;
                break :blk .{ .id = @fromBackingInt(@intCast(id)) };
            },
            .untyped_new_id => blk: {
                const interface = (try r.string()) orelse return error.BadString;
                const version = try r.word();
                const id = try r.word();
                if (id == 0) return error.NullObject;
                break :blk .{ .interface = interface, .version = version, .id = id };
            },
            .fd => blk: {
                const fd = fds.peek(fd_at) orelse return error.MissingFd;
                fd_at += 1;
                break :blk .{ .raw = fd };
            },
        };
        @field(args, f_name) = value;
    }
    if (r.at != body.len) return error.BadLength;
    fds.drop(fd_at);
    return args;
}

/// Closes every descriptor in `args` (a message dropped after decoding).
pub fn closeFds(args: anytype) void {
    inline for (@typeInfo(@TypeOf(args)).@"struct".field_names, @typeInfo(@TypeOf(args)).@"struct".field_types) |f_name, f_type| {
        if (comptime argKind(f_type) == .fd) _ = linux.close(@field(args, f_name).raw);
    }
}

pub const EncodeError = error{
    /// Longer than `max_message`.
    MessageTooLarge,
    /// A string with a NUL inside.
    BadString,
};

/// Bytes of the message `args` make, header included.
pub fn encodedSize(comptime Args: type, args: Args) EncodeError!usize {
    var n: usize = header_size;
    inline for (@typeInfo(Args).@"struct".field_names, @typeInfo(Args).@"struct".field_types) |f_name, f_type| {
        const v = @field(args, f_name);
        n += switch (comptime argKind(f_type)) {
            .int, .uint, .fixed, .object, .opt_object, .new_id => 4,
            .string => stringSize(v),
            .opt_string => if (v) |s| stringSize(s) else 4,
            .array => 4 + std.mem.alignForward(usize, v.len, 4),
            .untyped_new_id => stringSize(v.interface) + 8,
            .fd => 0,
        };
    }
    if (n > max_message) return error.MessageTooLarge;
    return n;
}

fn stringSize(s: []const u8) usize {
    return 4 + std.mem.alignForward(usize, s.len + 1, 4);
}

/// Writes the message into `out` (exactly `encodedSize` bytes) and the descriptors it
/// carries into `fds_out` (`fdCount` of them), not copied.
pub fn encode(comptime Args: type, out: []u8, object: u32, opcode: u16, args: Args, fds_out: []linux.fd_t) EncodeError!void {
    const size = try encodedSize(Args, args);
    std.debug.assert(out.len == size and fds_out.len == fdCount(Args));
    Header.write(.{ .object = object, .opcode = opcode, .size = @intCast(size) }, out[0..header_size]);
    var w: Writer = .{ .out = out, .at = header_size };
    var fd_at: usize = 0;
    inline for (@typeInfo(Args).@"struct".field_names, @typeInfo(Args).@"struct".field_types) |f_name, f_type| {
        const v = @field(args, f_name);
        switch (comptime argKind(f_type)) {
            .int => w.word(@bitCast(v)),
            .uint => w.word(v),
            .fixed => w.word(@bitCast(@backingInt(v))),
            .string => try w.string(v),
            .opt_string => if (v) |s| try w.string(s) else w.word(0),
            .array => {
                w.word(@intCast(v.len));
                w.padded(v);
            },
            .object => w.word(@backingInt(v)),
            .opt_object => w.word(if (v) |id| @backingInt(id) else 0),
            .new_id => w.word(@backingInt(v.id)),
            .untyped_new_id => {
                try w.string(v.interface);
                w.word(v.version);
                w.word(v.id);
            },
            .fd => {
                fds_out[fd_at] = v.raw;
                fd_at += 1;
            },
        }
    }
    std.debug.assert(w.at == size);
}

const Writer = struct {
    out: []u8,
    at: usize,

    fn word(w: *Writer, v: u32) void {
        std.mem.writeInt(u32, w.out[w.at..][0..4], v, native);
        w.at += 4;
    }

    fn padded(w: *Writer, bytes: []const u8) void {
        const n = std.mem.alignForward(usize, bytes.len, 4);
        @memcpy(w.out[w.at..][0..bytes.len], bytes);
        @memset(w.out[w.at + bytes.len .. w.at + n], 0);
        w.at += n;
    }

    fn string(w: *Writer, s: []const u8) EncodeError!void {
        if (std.mem.indexOfScalar(u8, s, 0) != null) return error.BadString;
        w.word(@intCast(s.len + 1));
        const n = std.mem.alignForward(usize, s.len + 1, 4);
        @memcpy(w.out[w.at..][0..s.len], s);
        @memset(w.out[w.at + s.len .. w.at + n], 0);
        w.at += n;
    }
};
