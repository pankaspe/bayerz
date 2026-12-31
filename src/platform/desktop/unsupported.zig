//! A system whose window is not written yet: the command line works, the darkroom says it cannot
//! open.

const std = @import("std");
const Allocator = std.mem.Allocator;
const root = @import("root.zig");
const chooser = @import("../chooser.zig");
const Platform = @import("../Platform.zig");

pub const Window = struct {
    /// No window was ever opened.
    pub fn platform(_: *Window) Platform {
        unreachable;
    }

    pub fn deinit(_: *Window) void {}
};

pub fn open(_: Allocator, _: root.Env, _: root.Options) !*Window {
    return error.NoWindowOnThisSystemYet;
}

pub const Dialog = struct {
    pub fn start(_: Allocator, _: root.Env, _: chooser.Options, _: ?Platform) !Dialog {
        return error.NoFileDialog;
    }

    pub fn take(_: Dialog) ?(error{NoFileDialog}!chooser.Outcome) {
        return null;
    }

    pub fn finish(_: Dialog) void {}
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
