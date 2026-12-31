//! The portal's file dialog on a thread of its own, so the window keeps drawing while it is
//! open: `start`, then `take` once the platform's wait was woken, `finish` always (it closes
//! the bus connection if the dialog is still open, and waits for the thread).

const std = @import("std");
const linux = @import("bz_core").linux;
const Allocator = std.mem.Allocator;
const Platform = @import("../Platform.zig");
const Connection = @import("Connection.zig");
const address = @import("address.zig");
const portal = @import("portal.zig");

const Dialog = @This();

gpa: Allocator,
thread: std.Thread = undefined,
socket: address.Socket,
/// The options, copied: the thread reads them.
arena: std.heap.ArenaAllocator,
options: portal.Options = undefined,
wake: ?Platform,
done: std.atomic.Value(bool) = .init(false),
result: portal.Error!portal.Outcome = .cancelled,
taken: bool = false,
/// Guards `fd` and `cancelled` between the thread and `finish`.
lock: std.atomic.Mutex = .unlocked,
fd: ?linux.fd_t = null,
cancelled: bool = false,

/// Opens the dialog for the bus at `socket`; `wake` is woken when it closes.
pub fn start(gpa: Allocator, socket: address.Socket, options: portal.Options, wake: ?Platform) (Allocator.Error || std.Thread.SpawnError)!*Dialog {
    const d = try gpa.create(Dialog);
    errdefer gpa.destroy(d);
    d.* = .{ .gpa = gpa, .socket = socket, .arena = .init(gpa), .wake = wake };
    errdefer d.arena.deinit();
    d.options = try options.dupe(d.arena.allocator());
    // The default stack: with libc, a small one is refused when a GPU driver's thread-local
    // storage is loaded in the process (glibc counts it in the stack).
    d.thread = try std.Thread.spawn(.{}, run, .{d});
    return d;
}

fn hold(d: *Dialog) void {
    while (!d.lock.tryLock()) std.atomic.spinLoopHint();
}

fn run(d: *Dialog) void {
    d.result = d.work();
    d.done.store(true, .release);
    if (d.wake) |p| p.wake();
}

fn work(d: *Dialog) portal.Error!portal.Outcome {
    // `finish` is shown a copy of the socket before it connects (so a bus that never answers
    // cannot hold the window's close), and the copy is closed only once hidden again.
    const fd = try Connection.newSocket();
    const rc = linux.dup(fd);
    if (linux.errno(rc) != .SUCCESS) {
        _ = linux.close(fd);
        return error.SystemResources;
    }
    const watch: linux.fd_t = @intCast(rc);
    d.hold();
    d.fd = watch;
    const stop = d.cancelled;
    d.lock.unlock();
    defer {
        d.hold();
        d.fd = null;
        d.lock.unlock();
        _ = linux.close(watch);
    }
    if (stop) {
        _ = linux.close(fd);
        return .cancelled;
    }
    var c = Connection.dial(d.gpa, fd, d.socket, 10_000) catch |err| switch (err) {
        error.NoBus => return .no_portal,
        else => return if (d.isCancelled()) .cancelled else err,
    };
    defer c.deinit();
    return portal.openFile(d.gpa, &c, d.options, "bayerz_open");
}

fn isCancelled(d: *Dialog) bool {
    d.hold();
    defer d.lock.unlock();
    return d.cancelled;
}

/// The dialog's outcome once it closed, else null; once (the outcome is the caller's).
pub fn take(d: *Dialog) ?(portal.Error!portal.Outcome) {
    if (d.taken or !d.done.load(.acquire)) return null;
    d.taken = true;
    return d.result;
}

/// Closes the dialog's connection if it is still open, waits for the thread, frees all.
pub fn finish(d: *Dialog) void {
    d.hold();
    d.cancelled = true;
    if (d.fd) |fd| _ = linux.shutdown(fd, linux.SHUT.RDWR);
    d.lock.unlock();
    d.thread.join();
    if (!d.taken) if (d.result) |*o| o.deinit(d.gpa) else |_| {};
    d.arena.deinit();
    d.gpa.destroy(d);
}
