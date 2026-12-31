//! A client's connection to a Wayland compositor over its Unix socket, without libwayland:
//! requests encoded and buffered until `flush`, events read without blocking and decoded one
//! at a time, file descriptors passed both ways. What the compositor sends is untrusted; any
//! message that is not one it may send ends the connection, as libwayland would.

const std = @import("std");
const Allocator = std.mem.Allocator;
const linux = @import("bz_core").linux;
const wire = @import("wire.zig");
const protocol = @import("protocol.zig");
const objects = @import("objects.zig");

/// Where the compositor listens: `WAYLAND_DISPLAY` (default `wayland-0`), under
/// `XDG_RUNTIME_DIR` unless it is an absolute path.
pub const Env = struct {
    wayland_display: ?[]const u8 = null,
    xdg_runtime_dir: ?[]const u8 = null,
};

pub const PathError = error{
    /// The display is a relative name and `XDG_RUNTIME_DIR` is unset or not absolute.
    NoRuntimeDir,
    /// Longer than a Unix socket address holds, or with a NUL inside.
    BadSocketPath,
};

const max_path = @typeInfo(@FieldType(linux.sockaddr.un, "path")).array.len - 1;

/// The socket's path, written into `buf`.
pub fn socketPath(env: Env, buf: *[max_path]u8) PathError![]const u8 {
    const display = if (env.wayland_display) |d| (if (d.len == 0) "wayland-0" else d) else "wayland-0";
    var w: std.Io.Writer = .fixed(buf);
    if (display[0] == '/') {
        w.writeAll(display) catch return error.BadSocketPath;
    } else {
        const dir = env.xdg_runtime_dir orelse return error.NoRuntimeDir;
        if (dir.len == 0 or dir[0] != '/') return error.NoRuntimeDir;
        w.print("{s}/{s}", .{ std.mem.trimEnd(u8, dir, "/"), display }) catch return error.BadSocketPath;
    }
    const path = w.buffered();
    if (std.mem.indexOfScalar(u8, path, 0) != null) return error.BadSocketPath;
    return path;
}

pub const ConnectError = PathError || error{
    /// Nothing listens there.
    NoCompositor,
    SystemResources,
    OutOfMemory,
};

pub const SendError = wire.EncodeError || error{ Disconnected, SystemResources };

pub const ReceiveError = wire.DecodeError || objects.Error || error{
    /// A header whose size no message has.
    BadHeader,
    /// An opcode the object's interface has no event for.
    UnknownOpcode,
    /// An object argument of another interface than the event says.
    WrongInterface,
    /// More descriptors than any message claimed, or more in one read than fit.
    TooManyFds,
    /// Control data other than descriptors.
    BadControl,
    /// The compositor reported a fatal error (`Connection.failure` says which).
    ProtocolError,
    Disconnected,
    SystemResources,
};

/// The compositor's `wl_display.error`, kept for the report.
pub const Failure = struct {
    object: u32,
    code: u32,
    len: u8 = 0,
    bytes: [max_text]u8 = undefined,

    const max_text = 200;

    /// The message, printable ASCII only (other bytes shown as `?`).
    pub fn message(f: *const Failure) []const u8 {
        return f.bytes[0..f.len];
    }
};

pub fn Connection(comptime P: type) type {
    return struct {
        const Self = @This();
        const Objects = objects.Objects(P.Kind);
        const display_kind = P.kindOf(protocol.wl_display);

        gpa: Allocator,
        fd: linux.fd_t,
        objects: Objects = .{},
        /// After an error the connection is unusable (as with libwayland).
        broken: bool = false,
        failure: ?Failure = null,

        in: [in_capacity]u8 = undefined,
        in_start: usize = 0,
        in_end: usize = 0,
        in_fds: wire.FdQueue = .{},

        out: [out_capacity]u8 = undefined,
        out_len: usize = 0,
        /// Copies of the descriptors to send, closed once sent.
        out_fds: [wire.max_fds]linux.fd_t = undefined,
        out_fds_len: usize = 0,

        const in_capacity = 4 * wire.max_message;
        const out_capacity = 2 * wire.max_message;

        pub const display: wire.Id(protocol.wl_display) = @fromBackingInt(@intCast(1));

        /// An event, its object's id and its arguments. Strings and arrays in it stay valid
        /// until the next `read`; descriptors in it are the caller's to close.
        pub const Message = struct {
            object: u32,
            event: P.Event,
        };

        /// Connects to the compositor `env` names.
        pub fn connect(gpa: Allocator, env: Env) ConnectError!Self {
            // `fromFd` closes the socket itself on error.
            return fromFd(gpa, try connectSocket(env));
        }

        fn connectSocket(env: Env) ConnectError!linux.fd_t {
            var buf: [max_path]u8 = undefined;
            const path = try socketPath(env, &buf);
            const rc = linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0);
            if (linux.errno(rc) != .SUCCESS) return error.SystemResources;
            const fd: linux.fd_t = @intCast(rc);
            errdefer _ = linux.close(fd);
            var addr: linux.sockaddr.un = .{ .path = @splat(0) };
            @memcpy(addr.path[0..path.len], path);
            const len: linux.socklen_t = @intCast(@offsetOf(linux.sockaddr.un, "path") + path.len + 1);
            while (true) {
                switch (linux.errno(linux.connect(fd, &addr, len))) {
                    .SUCCESS => break,
                    .INTR => continue,
                    .NOENT, .CONNREFUSED, .NOTDIR, .ACCES => return error.NoCompositor,
                    else => return error.SystemResources,
                }
            }
            return fd;
        }

        /// Takes `fd`, a connected stream socket, always (closed on error).
        pub fn fromFd(gpa: Allocator, fd: linux.fd_t) error{OutOfMemory}!Self {
            var c: Self = .{ .gpa = gpa, .fd = fd };
            errdefer _ = linux.close(fd);
            errdefer c.objects.deinit(gpa);
            const id = c.objects.create(gpa, display_kind, 1) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => unreachable, // the first of an empty table
            };
            std.debug.assert(id == 1);
            return c;
        }

        pub fn deinit(c: *Self) void {
            _ = linux.close(c.fd);
            c.in_fds.closeAll();
            for (c.out_fds[0..c.out_fds_len]) |fd| _ = linux.close(fd);
            c.objects.deinit(c.gpa);
            c.* = undefined;
        }

        /// A new object of ours, for a request's new_id; children take their parent's version.
        pub fn create(c: *Self, comptime I: type, version: u32) objects.Error!wire.NewId(I) {
            std.debug.assert(version >= 1 and version <= I.version);
            const id = try c.objects.create(c.gpa, P.kindOf(I), version);
            return .{ .id = @fromBackingInt(@intCast(id)) };
        }

        /// The version an object was created with.
        pub fn versionOf(c: *const Self, id: anytype) u32 {
            return c.objects.get(id.raw()).?.version;
        }

        /// Binds the global `name` the registry announced at `advertised`, at the highest
        /// version both sides know.
        pub fn bind(c: *Self, registry: wire.Id(protocol.wl_registry), comptime I: type, name: u32, advertised: u32) (SendError || objects.Error)!wire.Id(I) {
            const v = @min(@max(advertised, 1), I.version);
            const new = try c.create(I, v);
            try c.request(registry, .bind, .{ .name = name, .id = .{ .interface = I.name, .version = v, .id = new.id.raw() } });
            return new.id;
        }

        /// Queues a request on the live object `id`; sent at the next `flush` (or sooner,
        /// when the buffer fills). Descriptors in `args` stay the caller's.
        pub fn request(
            c: *Self,
            id: anytype,
            comptime tag: std.meta.Tag(@TypeOf(id).Interface.Request),
            args: @FieldType(@TypeOf(id).Interface.Request, @tagName(tag)),
        ) SendError!void {
            const I = @TypeOf(id).Interface;
            const Args = @TypeOf(args);
            if (c.broken) return error.Disconnected;
            const entry = c.objects.get(id.raw()).?;
            std.debug.assert(entry.kind == P.kindOf(I) and !entry.zombie);

            const size = try wire.encodedSize(Args, args);
            const n_fds = comptime wire.fdCount(Args);
            if (out_capacity - c.out_len < size or wire.max_fds - c.out_fds_len < n_fds) try c.flush();
            var fds: [n_fds]linux.fd_t = undefined;
            try wire.encode(Args, c.out[c.out_len..][0..size], id.raw(), @backingInt(tag), args, &fds);
            var copies: [n_fds]linux.fd_t = undefined;
            for (fds, 0..) |fd, i| {
                const rc = linux.fcntl(fd, linux.F.DUPFD_CLOEXEC, 0);
                if (linux.errno(rc) != .SUCCESS) {
                    for (copies[0..i]) |f| _ = linux.close(f);
                    return error.SystemResources;
                }
                copies[i] = @intCast(rc);
            }
            c.out_len += size;
            @memcpy(c.out_fds[c.out_fds_len..][0..n_fds], &copies);
            c.out_fds_len += n_fds;
            if (comptime P.isDestructor(I, tag)) c.objects.destroy(id.raw());
        }

        /// Sends every queued request.
        pub fn flush(c: *Self) SendError!void {
            if (c.broken) return error.Disconnected;
            errdefer c.broken = true;
            var sent: usize = 0;
            while (sent < c.out_len) {
                var control: Control = .{};
                const iov = [1]std.posix.iovec_const{.{ .base = c.out[sent..].ptr, .len = c.out_len - sent }};
                var msg: linux.msghdr_const = .{ .name = null, .namelen = 0, .iov = &iov, .iovlen = 1, .control = null, .controllen = 0, .flags = 0 };
                if (c.out_fds_len > 0) {
                    control.header = .{ .len = Control.lengthFor(c.out_fds_len), .level = linux.SOL.SOCKET, .type = linux.SCM.RIGHTS };
                    @memcpy(control.fds[0..c.out_fds_len], c.out_fds[0..c.out_fds_len]);
                    msg.control = &control;
                    msg.controllen = Control.spaceFor(c.out_fds_len);
                }
                const rc = linux.sendmsg(c.fd, &msg, linux.MSG.NOSIGNAL);
                switch (linux.errno(rc)) {
                    .SUCCESS => {},
                    .INTR => continue,
                    .PIPE, .CONNRESET => return error.Disconnected,
                    else => return error.SystemResources,
                }
                // The descriptors went with the first bytes.
                for (c.out_fds[0..c.out_fds_len]) |fd| _ = linux.close(fd);
                c.out_fds_len = 0;
                sent += rc;
            }
            c.out_len = 0;
        }

        /// Waits until the compositor sent something, at most `timeout_ms` (null: forever).
        /// False when the time ran out.
        pub fn wait(c: *Self, timeout_ms: ?u32) error{SystemResources}!bool {
            var ts: linux.timespec = undefined;
            if (timeout_ms) |ms| ts = .{ .sec = @intCast(ms / 1000), .nsec = @intCast(@as(u64, ms % 1000) * std.time.ns_per_ms) };
            var fds = [1]linux.pollfd{.{ .fd = c.fd, .events = linux.POLL.IN, .revents = 0 }};
            while (true) {
                const rc = linux.ppoll(&fds, 1, if (timeout_ms != null) &ts else null, null);
                switch (linux.errno(rc)) {
                    .SUCCESS => return rc != 0,
                    .INTR => continue,
                    else => return error.SystemResources,
                }
            }
        }

        /// Reads what the compositor sent, without blocking: false when nothing was ready.
        /// Call `next` until it returns null first.
        pub fn read(c: *Self) ReceiveError!bool {
            if (c.broken) return error.Disconnected;
            errdefer c.broken = true;
            // An incomplete message is less than `max_message`, so this leaves room.
            if (c.in_start > 0) {
                const left = c.in_end - c.in_start;
                std.mem.copyForwards(u8, c.in[0..left], c.in[c.in_start..c.in_end]);
                c.in_start = 0;
                c.in_end = left;
            }
            if (c.in_fds.free() < wire.max_fds) return error.TooManyFds;
            var control: Control = .{};
            var iov = [1]std.posix.iovec{.{ .base = c.in[c.in_end..].ptr, .len = in_capacity - c.in_end }};
            var msg: linux.msghdr = .{ .name = null, .namelen = 0, .iov = &iov, .iovlen = 1, .control = &control, .controllen = @sizeOf(Control), .flags = 0 };
            const rc = while (true) {
                const rc = linux.recvmsg(c.fd, &msg, linux.MSG.DONTWAIT | linux.MSG.CMSG_CLOEXEC);
                switch (linux.errno(rc)) {
                    .SUCCESS => break rc,
                    .INTR => continue,
                    .AGAIN => return false,
                    .CONNRESET => return error.Disconnected,
                    else => return error.SystemResources,
                }
            };
            try control.take(msg.controllen, &c.in_fds);
            if (msg.flags & linux.MSG.CTRUNC != 0) return error.TooManyFds;
            if (rc == 0) return error.Disconnected;
            c.in_end += rc;
            return true;
        }

        /// The next event read, or null when no whole message is buffered. `wl_display`'s
        /// own events are handled here: `delete_id` frees an id, `error` ends the connection.
        pub fn next(c: *Self) ReceiveError!?Message {
            if (c.broken) return error.Disconnected;
            errdefer c.broken = true;
            while (true) {
                const avail = c.in[c.in_start..c.in_end];
                if (avail.len < wire.header_size) return null;
                const h = wire.Header.read(avail[0..wire.header_size]);
                if (!h.sizeValid()) return error.BadHeader;
                if (avail.len < h.size) return null;
                const entry = c.objects.get(h.object) orelse return error.UnknownObject;
                const event = try decodeEvent(entry.kind, h.opcode, avail[wire.header_size..h.size], &c.in_fds);
                c.in_start += h.size;
                c.checkObjects(event, entry.version) catch |err| {
                    closeEventFds(event);
                    return err;
                };
                if (entry.zombie) {
                    closeEventFds(event);
                    continue;
                }
                if (event == display_kind) {
                    try c.handleDisplay(event);
                    continue;
                }
                c.afterEvent(entry.kind, event, h.object);
                return .{ .object = h.object, .event = event };
            }
        }

        /// The next event, waiting for it (flushing first).
        pub fn nextWait(c: *Self) (ReceiveError || SendError)!Message {
            try c.flush();
            while (true) {
                if (try c.next()) |m| return m;
                if (!try c.read()) _ = try c.wait(null);
            }
        }

        fn decodeEvent(kind: P.Kind, opcode: u16, body: []const u8, fds: *wire.FdQueue) ReceiveError!P.Event {
            switch (kind) {
                inline else => |k| {
                    const E = P.Interface(k).Event;
                    inline for (@typeInfo(E).@"union".field_names, @typeInfo(E).@"union".field_types, 0..) |f_name, f_type, i| {
                        if (opcode == i) {
                            const args = try wire.decode(f_type, body, fds);
                            return @unionInit(P.Event, @tagName(k), @unionInit(E, f_name, args));
                        }
                    }
                    return error.UnknownOpcode;
                },
            }
        }

        /// Closes the descriptors an event carries (one the caller does not use).
        pub fn closeEventFds(event: P.Event) void {
            switch (event) {
                inline else => |e| switch (e) {
                    inline else => |args| wire.closeFds(args),
                },
            }
        }

        /// Object arguments name objects of their interface; new ids become objects.
        fn checkObjects(c: *Self, event: P.Event, parent_version: u32) ReceiveError!void {
            switch (event) {
                inline else => |e| switch (e) {
                    inline else => |args| inline for (@typeInfo(@TypeOf(args)).@"struct".field_names, @typeInfo(@TypeOf(args)).@"struct".field_types) |f_name, f_type| {
                        const v = @field(args, f_name);
                        switch (comptime wire.argKind(f_type)) {
                            .object => try c.expectKind(v.raw(), P.kindOf(f_type.Interface)),
                            .opt_object => if (v) |id| try c.expectKind(id.raw(), P.kindOf(@TypeOf(id).Interface)),
                            .new_id => try c.objects.insertServer(c.gpa, v.id.raw(), P.kindOf(f_type.Interface), parent_version),
                            else => {},
                        }
                    },
                },
            }
        }

        fn expectKind(c: *Self, id: u32, kind: P.Kind) ReceiveError!void {
            const entry = c.objects.get(id) orelse return error.UnknownObject;
            if (entry.kind != kind) return error.WrongInterface;
        }

        /// An event after which the compositor destroys its object (`wl_callback.done`): a
        /// zombie, so the `delete_id` that follows frees it.
        fn afterEvent(c: *Self, kind: P.Kind, event: P.Event, id: u32) void {
            switch (kind) {
                inline else => |k| {
                    const I = P.Interface(k);
                    if (@hasDecl(I, "event_destructors")) {
                        const e = @field(event, @tagName(k));
                        inline for (I.event_destructors) |d| if (e == d) c.objects.destroy(id);
                    }
                },
            }
        }

        fn handleDisplay(c: *Self, event: P.Event) ReceiveError!void {
            switch (@field(event, @tagName(display_kind))) {
                .@"error" => |e| {
                    var f: Failure = .{ .object = e.object_id, .code = e.code };
                    for (e.message[0..@min(e.message.len, Failure.max_text)]) |b| {
                        f.bytes[f.len] = if (b >= 0x20 and b < 0x7f) b else '?';
                        f.len += 1;
                    }
                    c.failure = f;
                    return error.ProtocolError;
                },
                .delete_id => |d| try c.objects.deleteId(d.id),
            }
        }
    };
}

/// Room for one control message of up to `wire.max_fds` descriptors.
const Control = extern struct {
    header: linux.cmsghdr = .{ .len = 0, .level = 0, .type = 0 },
    fds: [wire.max_fds]linux.fd_t = @splat(-1),

    comptime {
        // The descriptors start right after the header, as CMSG_DATA places them.
        std.debug.assert(@offsetOf(Control, "fds") == std.mem.alignForward(usize, @sizeOf(linux.cmsghdr), linux.cmsg_align));
    }

    fn lengthFor(n: usize) usize {
        return @offsetOf(Control, "fds") + n * @sizeOf(linux.fd_t);
    }

    fn spaceFor(n: usize) usize {
        return std.mem.alignForward(usize, lengthFor(n), linux.cmsg_align);
    }

    /// Moves the received descriptors into `queue`. Only one message of descriptors fits
    /// the buffer; anything else is refused (its descriptors queued, to be closed).
    fn take(ctl: *const Control, controllen: usize, queue: *wire.FdQueue) error{BadControl}!void {
        if (controllen == 0) return;
        if (controllen < @sizeOf(linux.cmsghdr)) return error.BadControl;
        const h = ctl.header;
        if (h.len < lengthFor(0) or h.len > @min(controllen, @sizeOf(Control))) return error.BadControl;
        if (h.level != linux.SOL.SOCKET or h.type != linux.SCM.RIGHTS) return error.BadControl;
        const n = (h.len - lengthFor(0)) / @sizeOf(linux.fd_t);
        for (ctl.fds[0..n]) |fd| queue.push(fd);
    }
};

/// A connection speaking `protocol.core`.
pub const Core = Connection(protocol.core);
