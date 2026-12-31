//! What a file dialog is asked and what it answers, the same on every OS (the portal on
//! Linux, `IFileOpenDialog` on Windows).

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Filter = struct {
    name: []const u8,
    /// Shell globs, as `*.orf`.
    globs: []const []const u8,
};

pub const Options = struct {
    title: []const u8,
    accept_label: ?[]const u8 = null,
    multiple: bool = false,
    /// A folder is chosen, not files (the filters are then left out).
    directory: bool = false,
    /// The first is chosen when the dialog opens.
    filters: []const Filter = &.{},
    /// The folder the dialog opens in (absolute).
    folder: ?[]const u8 = null,
    /// The window the dialog belongs to, as the portal names it (`wayland:HANDLE`), or none.
    parent: []const u8 = "",

    /// A copy with every text in `a`, an arena: for the thread the dialog runs on.
    pub fn dupe(o: Options, a: Allocator) Allocator.Error!Options {
        var out = o;
        out.title = try a.dupe(u8, o.title);
        out.parent = try a.dupe(u8, o.parent);
        if (o.accept_label) |l| out.accept_label = try a.dupe(u8, l);
        if (o.folder) |f| out.folder = try a.dupe(u8, f);
        const filters = try a.alloc(Filter, o.filters.len);
        for (filters, o.filters) |*to, from| {
            const globs = try a.alloc([]const u8, from.globs.len);
            for (globs, from.globs) |*g, s| g.* = try a.dupe(u8, s);
            to.* = .{ .name = try a.dupe(u8, from.name), .globs = globs };
        }
        out.filters = filters;
        return out;
    }
};

/// What the user did.
pub const Outcome = union(enum) {
    /// Absolute paths, owned (`deinit`).
    chosen: []const []const u8,
    cancelled,
    /// The desktop has no file dialog to offer (no portal, or none with a file chooser).
    no_portal,

    pub fn deinit(o: *Outcome, gpa: Allocator) void {
        switch (o.*) {
            .chosen => |paths| freePaths(gpa, paths),
            else => {},
        }
        o.* = undefined;
    }
};

pub fn freePaths(gpa: Allocator, paths: []const []const u8) void {
    for (paths) |p| gpa.free(p);
    gpa.free(paths);
}
