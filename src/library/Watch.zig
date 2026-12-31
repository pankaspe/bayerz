//! The places' folders watched while Bayerz is open (inotify): which places changed since the
//! last look, so only they are scanned again. A watch lost (the kernel's limit, an event
//! queue overflowing) makes every place count as changed. `changed` may wait on one thread
//! while another adds and drops watches.

const std = @import("std");
const Allocator = std.mem.Allocator;
const linux = @import("bz_core").linux;
const Watch = @This();

gpa: Allocator,
io: std.Io,
fd: linux.fd_t,
mutex: std.Io.Mutex = .init,
/// The place each watch is on, by watch descriptor.
places: std.AutoHashMapUnmanaged(i32, u16) = .empty,

/// Watches kept at most (the kernel's own default limit is often 8192 for every program).
pub const max_watches = 4096;

const events = linux.IN.CREATE | linux.IN.DELETE | linux.IN.MOVED_FROM | linux.IN.MOVED_TO |
    linux.IN.CLOSE_WRITE | linux.IN.DELETE_SELF | linux.IN.MOVE_SELF | linux.IN.ONLYDIR;

pub const InitError = error{Unavailable};

pub fn init(gpa: Allocator, io: std.Io) InitError!Watch {
    const rc = linux.inotify_init1(linux.IN.NONBLOCK | linux.IN.CLOEXEC);
    if (linux.errno(rc) != .SUCCESS) return error.Unavailable;
    return .{ .gpa = gpa, .io = io, .fd = @intCast(rc) };
}

pub fn deinit(w: *Watch) void {
    _ = linux.close(w.fd);
    w.places.deinit(w.gpa);
    w.* = undefined;
}

/// Watches the folder `path` (absolute) for `place`; one gone or not to be read is left out.
/// False when no more folders can be watched.
pub fn add(w: *Watch, path: []const u8, place: u16) Allocator.Error!bool {
    w.mutex.lockUncancelable(w.io);
    defer w.mutex.unlock(w.io);
    if (w.places.count() >= max_watches) return false;
    var buf: [std.Io.Dir.max_path_bytes + 1]u8 = undefined;
    if (path.len >= buf.len) return true;
    @memcpy(buf[0..path.len], path);
    buf[path.len] = 0;
    const rc = linux.inotify_add_watch(w.fd, buf[0..path.len :0], events);
    switch (linux.errno(rc)) {
        .SUCCESS => {},
        .NOSPC, .NOMEM => return false,
        else => return true,
    }
    try w.places.put(w.gpa, @intCast(rc), place);
    return true;
}

/// Stops watching `place`'s folders; null: every place's (their numbers about to change).
pub fn drop(w: *Watch, place: ?u16) void {
    w.mutex.lockUncancelable(w.io);
    defer w.mutex.unlock(w.io);
    var it = w.places.iterator();
    while (it.next()) |e| if (place == null or e.value_ptr.* == place.?) {
        _ = linux.inotify_rm_watch(w.fd, e.key_ptr.*);
        // The map's entry goes now: the kernel's IN_IGNORED for it is then nobody's.
        w.places.removeByPtr(e.key_ptr);
        it = w.places.iterator();
    };
}

/// Quiet waited for after a change, so that a file being written (made, filled, renamed into
/// place) is one change and not three.
const settle_ms = 60;
/// Looks at most: a folder that never rests is told all the same.
const settle_looks = 8;

/// Places changed since the last call, as one bit each in `out` (cleared first); waits up to
/// `timeout_ms` for a first event, then until they pause. True when anything happened.
pub fn changed(w: *Watch, out: *std.StaticBitSet(256), timeout_ms: i32) bool {
    out.* = .empty;
    var pfd = [1]linux.pollfd{.{ .fd = w.fd, .events = linux.POLL.IN, .revents = 0 }};
    var any = false;
    for (0..settle_looks) |i| {
        const rc = linux.poll(&pfd, 1, if (i == 0) timeout_ms else settle_ms);
        if (linux.errno(rc) != .SUCCESS or rc == 0) break;
        if (w.drain(out)) any = true;
    }
    return any;
}

/// Reads the events waiting; true when there were any.
fn drain(w: *Watch, out: *std.StaticBitSet(256)) bool {
    w.mutex.lockUncancelable(w.io);
    defer w.mutex.unlock(w.io);
    var any = false;
    var buf: [16 * 1024]u8 align(@alignOf(linux.inotify_event)) = undefined;
    while (true) {
        const n = linux.read(w.fd, &buf, buf.len);
        if (linux.errno(n) != .SUCCESS or n == 0) break;
        var at: usize = 0;
        while (at + @sizeOf(linux.inotify_event) <= n) {
            const e: *const linux.inotify_event = @ptrCast(@alignCast(&buf[at]));
            at += @sizeOf(linux.inotify_event) + e.len;
            any = true;
            if (e.mask & linux.IN.Q_OVERFLOW != 0) {
                out.* = .full;
                continue;
            }
            if (e.mask & linux.IN.IGNORED != 0) {
                // The folder itself gone: its place is looked at again.
                if (w.places.fetchRemove(e.wd)) |kv| out.set(kv.value);
                continue;
            }
            if (w.places.get(e.wd)) |p| out.set(p);
        }
    }
    return any;
}

test {
    _ = @import("tests/watch_test.zig");
}
