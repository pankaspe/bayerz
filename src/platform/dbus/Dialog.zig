//! The portal's file dialog on a thread of its own, so the window keeps drawing while it is
//! open: `start`, then `take` once the platform's wait was woken, `finish` always (it closes
//! the bus connection if the dialog is still open, and waits for the thread).

const std = @import("std");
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
fd: ?std.os.linux.fd_t = null,
cancelled: bool = false,

/// Opens the dialog for the bus at `socket`; `wake` is woken when it closes.
pub fn start(gpa: Allocator, socket: address.Socket, options: portal.Options, wake: ?Platform) (Allocator.Error || std.Thread.SpawnError)!*Dialog {
    const d = try gpa.create(Dialog);
    errdefer gpa.destroy(d);
    d.* = .{ .gpa = gpa, .socket = socket, .arena = .init(gpa), .wake = wake };
    errdefer d.arena.deinit();
    d.options = try copy(d.arena.allocator(), options);
    // The default stack: with libc, a small one is refused when a GPU driver's thread-local
    // storage is loaded in the process (glibc counts it in the stack).
    d.thread = try std.Thread.spawn(.{}, run, .{d});
    return d;
}

fn copy(a: Allocator, o: portal.Options) Allocator.Error!portal.Options {
    var out = o;
    out.title = try a.dupe(u8, o.title);
    out.parent = try a.dupe(u8, o.parent);
    if (o.accept_label) |l| out.accept_label = try a.dupe(u8, l);
    if (o.folder) |f| out.folder = try a.dupe(u8, f);
    const filters = try a.alloc(portal.Filter, o.filters.len);
    for (filters, o.filters) |*to, from| {
        const globs = try a.alloc([]const u8, from.globs.len);
        for (globs, from.globs) |*g, s| g.* = try a.dupe(u8, s);
        to.* = .{ .name = try a.dupe(u8, from.name), .globs = globs };
    }
    out.filters = filters;
    return out;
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
    const rc = std.os.linux.dup(fd);
    if (std.os.linux.errno(rc) != .SUCCESS) {
        _ = std.os.linux.close(fd);
        return error.SystemResources;
    }
    const watch: std.os.linux.fd_t = @intCast(rc);
    d.hold();
    d.fd = watch;
    const stop = d.cancelled;
    d.lock.unlock();
    defer {
        d.hold();
        d.fd = null;
        d.lock.unlock();
        _ = std.os.linux.close(watch);
    }
    if (stop) {
        _ = std.os.linux.close(fd);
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
    if (d.fd) |fd| _ = std.os.linux.shutdown(fd, std.os.linux.SHUT.RDWR);
    d.lock.unlock();
    d.thread.join();
    if (!d.taken) if (d.result) |*o| o.deinit(d.gpa) else |_| {};
    d.arena.deinit();
    d.gpa.destroy(d);
}
