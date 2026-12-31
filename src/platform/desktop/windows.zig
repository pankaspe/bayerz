//! Windows: a Win32 window and Windows' own file dialog. The file manager and the browser are
//! not asked yet.

const std = @import("std");
const Allocator = std.mem.Allocator;
const root = @import("root.zig");
const win32 = @import("../win32/root.zig");
const chooser = @import("../chooser.zig");
const Platform = @import("../Platform.zig");

pub const Window = win32.Window;

pub fn open(gpa: Allocator, _: root.Env, o: root.Options) !*Window {
    return .open(gpa, .{ .title = o.title, .width = o.width, .height = o.height });
}

/// The dialog runs its own message loop until the user closes it, so on a thread of its own.
/// `finish` waits for that: nothing here closes a dialog the user left open.
pub const Dialog = struct {
    state: *State,

    const State = struct {
        gpa: Allocator,
        arena: std.heap.ArenaAllocator,
        options: chooser.Options,
        wake: ?Platform,
        thread: std.Thread,
        done: std.atomic.Value(bool),
        taken: bool,
        result: win32.dialog.Error!chooser.Outcome,

        fn run(s: *State) void {
            s.result = win32.dialog.openFile(s.gpa, null, s.options);
            s.done.store(true, .release);
            if (s.wake) |p| p.wake();
        }
    };

    pub fn start(gpa: Allocator, _: root.Env, options: chooser.Options, wake: ?Platform) !Dialog {
        const s = try gpa.create(State);
        errdefer gpa.destroy(s);
        s.* = .{ .gpa = gpa, .arena = .init(gpa), .options = undefined, .wake = wake, .thread = undefined, .done = .init(false), .taken = false, .result = .cancelled };
        errdefer s.arena.deinit();
        s.options = try options.dupe(s.arena.allocator());
        s.thread = try std.Thread.spawn(.{}, State.run, .{s});
        return .{ .state = s };
    }

    pub fn take(d: Dialog) ?(win32.dialog.Error!chooser.Outcome) {
        const s = d.state;
        if (s.taken or !s.done.load(.acquire)) return null;
        s.taken = true;
        return s.result;
    }

    pub fn finish(d: Dialog) void {
        const s = d.state;
        s.thread.join();
        if (!s.taken) if (s.result) |*o| o.deinit(s.gpa) else |_| {};
        s.arena.deinit();
        s.gpa.destroy(s);
    }
};

pub fn showFiles(_: Allocator, _: root.Env, _: []const []const u8) !bool {
    return false;
}

pub const Browsing = struct {
    pub fn deinit(_: *Browsing) void {}
};

pub fn browse(_: Allocator, _: root.Env, _: []const u8) !?Browsing {
    return null;
}
