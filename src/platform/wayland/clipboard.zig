//! The clipboard through `wl_data_device`: the compositor's offers of what another program
//! copied, read through a pipe, and our own text offered to others, written to them in the
//! background of `wait`. Drags and drops are not taken.

const std = @import("std");
const Allocator = std.mem.Allocator;
const linux = @import("bz_core").linux;
const wire = @import("wire.zig");
const protocol = @import("protocol.zig");
const connection = @import("connection.zig");
const text = @import("../text.zig");
const C = connection.Core;
const Id = wire.Id;

pub const Clipboard = struct {
    device: ?Id(protocol.wl_data_device) = null,
    offers: [max_offers]?Offer = @splat(null),
    /// The offer the clipboard holds (null: empty, or one we could not keep).
    selection: ?Id(protocol.wl_data_offer) = null,
    /// The offer of a drag over the window, never accepted.
    drag: ?Id(protocol.wl_data_offer) = null,
    /// Ours, while it is the clipboard: its text is read from here, never through a pipe
    /// (we would write and read it on one thread).
    source: ?Id(protocol.wl_data_source) = null,
    owned: ?[]u8 = null,
    writes: [max_writes]?Write = @splat(null),

    /// Offers kept at once; more are destroyed as they come.
    pub const max_offers = 4;
    /// Programs written to at once; more are refused (their pipe closed).
    pub const max_writes = 4;
    /// How long a read of another program's text may take.
    pub const read_patience = 2 * std.time.ns_per_s;

    const Offer = struct { id: Id(protocol.wl_data_offer), mime: ?Mime = null };

    /// The text types, worst first.
    const Mime = enum(u2) {
        plain,
        utf8_string,
        utf8,

        const names = [_][:0]const u8{ "text/plain", "UTF8_STRING", "text/plain;charset=utf-8" };

        fn of(s: []const u8) ?Mime {
            for (names, 0..) |n, i| if (std.mem.eql(u8, n, s)) return @fromBackingInt(@as(u2, @intCast(i)));
            return null;
        }

        fn name(m: Mime) [:0]const u8 {
            return names[@backingInt(m)];
        }
    };

    const Write = struct { fd: linux.fd_t, bytes: []u8, at: usize = 0 };

    pub fn deinit(cb: *Clipboard, gpa: Allocator) void {
        if (cb.owned) |o| gpa.free(o);
        for (&cb.writes) |*slot| if (slot.*) |wr| finish(gpa, slot, wr);
        cb.* = undefined;
    }

    /// Queues the end of every object (the connection closes next).
    pub fn release(cb: *Clipboard, c: *C) void {
        for (&cb.offers) |*slot| if (slot.*) |o| {
            c.request(o.id, .destroy, .{}) catch {};
            slot.* = null;
        };
        if (cb.source) |s| c.request(s, .destroy, .{}) catch {};
        cb.source = null;
        if (cb.device) |d| if (c.versionOf(d) >= 2) c.request(d, .release, .{}) catch {};
        cb.device = null;
    }

    fn find(cb: *Clipboard, id: u32) ?*?Offer {
        for (&cb.offers) |*slot| if (slot.*) |o| if (o.id.raw() == id) return slot;
        return null;
    }

    fn drop(cb: *Clipboard, c: *C, id: Id(protocol.wl_data_offer)) connection.SendError!void {
        const slot = cb.find(id.raw()) orelse return;
        slot.* = null;
        try c.request(id, .destroy, .{});
    }

    pub fn onDevice(cb: *Clipboard, c: *C, e: protocol.wl_data_device.Event) connection.SendError!void {
        switch (e) {
            .data_offer => |a| {
                for (&cb.offers) |*slot| if (slot.* == null) {
                    slot.* = .{ .id = a.id.id };
                    return;
                };
                try c.request(a.id.id, .destroy, .{});
            },
            .enter => |a| cb.drag = if (a.id) |id| if (cb.find(id.raw()) != null) id else null else null,
            .leave, .drop => if (cb.drag) |d| {
                cb.drag = null;
                if (cb.selection != d) try cb.drop(c, d);
            },
            .motion => {},
            .selection => |a| {
                const new: ?Id(protocol.wl_data_offer) = if (a.id) |id| if (cb.find(id.raw()) != null) id else null else null;
                cb.selection = new;
                // Every offer that is neither the clipboard nor a drag is done with.
                for (&cb.offers) |*slot| if (slot.*) |o| {
                    if (o.id == new or o.id == cb.drag) continue;
                    slot.* = null;
                    try c.request(o.id, .destroy, .{});
                };
            },
        }
    }

    pub fn onOffer(cb: *Clipboard, object: u32, e: protocol.wl_data_offer.Event) void {
        const slot = cb.find(object) orelse return;
        switch (e) {
            .offer => |a| if (Mime.of(a.mime_type)) |m| {
                const o = &slot.*.?;
                if (o.mime == null or @backingInt(m) > @backingInt(o.mime.?)) o.mime = m;
            },
            .source_actions, .action => {},
        }
    }

    pub fn onSource(cb: *Clipboard, gpa: Allocator, c: *C, object: u32, e: protocol.wl_data_source.Event) connection.SendError!void {
        const ours = if (cb.source) |s| s.raw() == object else false;
        switch (e) {
            .send => |a| {
                const bytes = if (ours) cb.owned else null;
                cb.startWrite(gpa, a.fd.raw, bytes);
            },
            .cancelled => if (ours) {
                // Another program holds the clipboard now.
                try c.request(cb.source.?, .destroy, .{});
                cb.source = null;
                if (cb.owned) |o| gpa.free(o);
                cb.owned = null;
            },
            .target, .dnd_drop_performed, .dnd_finished, .action => {},
        }
    }

    /// Writes `bytes` to `fd` (taken) as the pipe takes them; none (or no memory for a
    /// copy, or no room): it is closed at once, an empty paste.
    fn startWrite(cb: *Clipboard, gpa: Allocator, fd: linux.fd_t, bytes: ?[]const u8) void {
        const b = bytes orelse {
            _ = linux.close(fd);
            return;
        };
        for (&cb.writes) |*slot| if (slot.* == null) {
            const copy = gpa.dupe(u8, b) catch {
                _ = linux.close(fd);
                return;
            };
            const flags = linux.fcntl(fd, linux.F.GETFL, 0);
            const nonblock: u32 = @bitCast(linux.O{ .NONBLOCK = true });
            if (linux.errno(flags) == .SUCCESS) _ = linux.fcntl(fd, linux.F.SETFL, flags | nonblock);
            slot.* = .{ .fd = fd, .bytes = copy };
            return;
        };
        _ = linux.close(fd);
    }

    /// The descriptors still to write to, for a poll.
    pub fn pollFds(cb: *const Clipboard, out: []linux.pollfd) usize {
        var n: usize = 0;
        for (cb.writes) |slot| if (slot) |wr| {
            out[n] = .{ .fd = wr.fd, .events = linux.POLL.OUT, .revents = 0 };
            n += 1;
        };
        return n;
    }

    /// Writes what the poll found room for (`fds` from `pollFds`, in its order).
    pub fn write(cb: *Clipboard, gpa: Allocator, fds: []const linux.pollfd) void {
        var i: usize = 0;
        for (&cb.writes) |*slot| if (slot.*) |*wr| {
            const ready = fds[i].revents;
            i += 1;
            if (ready == 0) continue;
            while (wr.at < wr.bytes.len) {
                const rc = writeQuietly(wr.fd, wr.bytes[wr.at..]);
                switch (linux.errno(rc)) {
                    .SUCCESS => wr.at += rc,
                    .INTR => continue,
                    .AGAIN => break,
                    // The reader is gone, or the pipe is no pipe: done either way.
                    else => wr.at = wr.bytes.len,
                }
            }
            if (wr.at >= wr.bytes.len) finish(gpa, slot, wr.*);
        };
    }

    fn finish(gpa: Allocator, slot: *?Write, wr: Write) void {
        _ = linux.close(wr.fd);
        gpa.free(wr.bytes);
        slot.* = null;
    }

    /// Offers `bytes` (valid UTF-8) as the clipboard, against the input event `serial`.
    pub fn offer(cb: *Clipboard, gpa: Allocator, c: *C, manager: Id(protocol.wl_data_device_manager), bytes: []const u8, serial: u32) (connection.SendError || error{ OutOfMemory, TooManyObjects, UnknownObject, BadNewId })!void {
        try cb.replace(gpa, c, manager, bytes, serial);
        // Outside `replace`: the copy is ours to free from here on, whatever the flush says.
        try c.flush();
    }

    fn replace(cb: *Clipboard, gpa: Allocator, c: *C, manager: Id(protocol.wl_data_device_manager), bytes: []const u8, serial: u32) (connection.SendError || error{ OutOfMemory, TooManyObjects, UnknownObject, BadNewId })!void {
        const copy = try gpa.dupe(u8, bytes);
        errdefer gpa.free(copy);
        const s = try c.create(protocol.wl_data_source, c.versionOf(manager));
        try c.request(manager, .create_data_source, .{ .id = s });
        inline for (Mime.names) |n| try c.request(s.id, .offer, .{ .mime_type = n });
        try c.request(cb.device.?, .set_selection, .{ .source = s.id, .serial = serial });
        if (cb.source) |old| {
            cb.source = null;
            if (cb.owned) |o| gpa.free(o);
            cb.owned = null;
            try c.request(old, .destroy, .{});
        }
        cb.source = s.id;
        cb.owned = copy;
    }

    /// The clipboard's text, sanitised; null when it holds none, or none could be read in
    /// time. Caller owns it.
    pub fn read(cb: *Clipboard, gpa: Allocator, c: *C) (connection.SendError || text.Error)!?[]u8 {
        if (cb.owned) |o| return try text.sanitizeAlloc(gpa, o);
        const sel = cb.selection orelse return null;
        const o = (cb.find(sel.raw()) orelse return null).*.?;
        const mime = o.mime orelse return null;
        var fds: [2]linux.fd_t = undefined;
        if (linux.errno(linux.pipe2(&fds, .{ .CLOEXEC = true, .NONBLOCK = true })) != .SUCCESS) return null;
        defer _ = linux.close(fds[0]);
        c.request(sel, .receive, .{ .mime_type = mime.name(), .fd = .{ .raw = fds[1] } }) catch |err| {
            _ = linux.close(fds[1]);
            return err;
        };
        // Our end of the writing side closes once sent: the pipe ends when the source's does.
        const flushed = c.flush();
        _ = linux.close(fds[1]);
        try flushed;

        var got: std.ArrayList(u8) = .empty;
        defer got.deinit(gpa);
        var ts: linux.timespec = undefined;
        _ = linux.clock_gettime(.MONOTONIC, &ts);
        const start = @as(u64, @intCast(ts.sec)) * std.time.ns_per_s + @as(u64, @intCast(ts.nsec));
        while (true) {
            _ = linux.clock_gettime(.MONOTONIC, &ts);
            const t = @as(u64, @intCast(ts.sec)) * std.time.ns_per_s + @as(u64, @intCast(ts.nsec));
            const left = read_patience -| (t - start);
            if (left == 0) return null;
            var pfd = [1]linux.pollfd{.{ .fd = fds[0], .events = linux.POLL.IN, .revents = 0 }};
            var wait_ts: linux.timespec = .{ .sec = @intCast(left / std.time.ns_per_s), .nsec = @intCast(left % std.time.ns_per_s) };
            _ = linux.ppoll(&pfd, 1, &wait_ts, null);
            var buf: [16 * 1024]u8 = undefined;
            const rc = linux.read(fds[0], &buf, buf.len);
            switch (linux.errno(rc)) {
                .SUCCESS => {},
                .INTR, .AGAIN => continue,
                else => return null,
            }
            if (rc == 0) break;
            if (got.items.len + rc > text.max_clipboard) return error.TooLarge;
            try got.appendSlice(gpa, buf[0..rc]);
        }
        return try text.sanitizeAlloc(gpa, got.items);
    }
};

/// A write that cannot end the program: a pipe whose reader left raises SIGPIPE, held back
/// here and taken.
fn writeQuietly(fd: linux.fd_t, bytes: []const u8) usize {
    var set = linux.sigemptyset();
    linux.sigaddset(&set, .PIPE);
    var old: linux.sigset_t = undefined;
    _ = linux.sigprocmask(linux.SIG.BLOCK, &set, &old);
    const rc = linux.write(fd, bytes.ptr, bytes.len);
    if (linux.errno(rc) == .PIPE) {
        var zero: linux.timespec = .{ .sec = 0, .nsec = 0 };
        _ = linux.syscall4(.rt_sigtimedwait, @intFromPtr(&set), 0, @intFromPtr(&zero), linux.NSIG / 8);
    }
    _ = linux.sigprocmask(linux.SIG.SETMASK, &old, null);
    return rc;
}
