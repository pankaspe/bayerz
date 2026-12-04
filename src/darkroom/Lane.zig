//! One task at a time on a thread of its own, so the window keeps answering while it runs: a
//! picture developing, a photo being read. `give` hands a task to an idle lane, `take` returns
//! it once done, and the window is woken then. `Task` has `fn run(*Task) void`, which may touch
//! nothing the window changes meanwhile.

const std = @import("std");
const platform = @import("bz_platform");

pub fn Lane(comptime Task: type) type {
    return struct {
        io: std.Io,
        /// Woken when a task is done.
        wake: ?platform.Platform = null,
        mutex: std.Io.Mutex = .init,
        changed: std.Io.Condition = .init,
        state: State = .idle,
        stopping: bool = false,
        task: Task = undefined,
        future: ?std.Io.Future(void) = null,

        const L = @This();

        pub const State = enum { idle, given, running, done };

        /// Starts the lane's thread.
        pub fn start(l: *L) std.Io.ConcurrentError!void {
            std.debug.assert(l.future == null);
            l.future = try l.io.concurrent(loop, .{l});
        }

        /// Waits for the task running, if any, and ends the thread. Returns the task given and
        /// not run, or done and not taken: the caller's to free.
        pub fn stop(l: *L) ?Task {
            var f = l.future orelse return l.leftover();
            l.mutex.lockUncancelable(l.io);
            l.stopping = true;
            l.mutex.unlock(l.io);
            l.changed.broadcast(l.io);
            f.await(l.io);
            l.future = null;
            return l.leftover();
        }

        fn leftover(l: *L) ?Task {
            const left = l.state == .given or l.state == .done;
            l.state = .idle;
            return if (left) l.task else null;
        }

        /// The window to wake when a task is done, from now on.
        pub fn setWake(l: *L, p: ?platform.Platform) void {
            l.mutex.lockUncancelable(l.io);
            defer l.mutex.unlock(l.io);
            l.wake = p;
        }

        /// Takes no new task: one is given, running or done and not taken.
        pub fn busy(l: *L) bool {
            l.mutex.lockUncancelable(l.io);
            defer l.mutex.unlock(l.io);
            return l.state != .idle;
        }

        /// The task given, running, or done and not yet taken (to look at, not to change).
        pub fn current(l: *L) ?*const Task {
            l.mutex.lockUncancelable(l.io);
            defer l.mutex.unlock(l.io);
            return if (l.state == .given or l.state == .running or l.state == .done) &l.task else null;
        }

        /// Hands `task` to the lane, which must be idle.
        pub fn give(l: *L, task: Task) void {
            {
                l.mutex.lockUncancelable(l.io);
                defer l.mutex.unlock(l.io);
                std.debug.assert(l.state == .idle and !l.stopping);
                l.task = task;
                l.state = .given;
            }
            l.changed.broadcast(l.io);
        }

        /// The task once done, once; the lane is idle again.
        pub fn take(l: *L) ?Task {
            l.mutex.lockUncancelable(l.io);
            defer l.mutex.unlock(l.io);
            if (l.state != .done) return null;
            l.state = .idle;
            return l.task;
        }

        fn loop(l: *L) void {
            l.mutex.lockUncancelable(l.io);
            defer l.mutex.unlock(l.io);
            while (true) {
                while (l.state != .given and !l.stopping) l.changed.waitUncancelable(l.io, &l.mutex);
                if (l.stopping) return;
                l.state = .running;
                l.mutex.unlock(l.io);
                l.task.run();
                l.mutex.lockUncancelable(l.io);
                l.state = .done;
                if (l.wake) |p| p.wake();
            }
        }
    };
}
