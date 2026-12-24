//! The folder shown in the Library as a path of links: from the folder of Folders that holds
//! it (named as it is there), else from the file system's root with the start left out past
//! a few parts.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Crumb = struct {
    /// Shown; empty for the parts left out (shown as an ellipsis, a link to the last of them).
    name: []const u8,
    /// The folder it goes to.
    path: []const u8,
};

/// At most this many parts shown after an ellipsis, outside Folders.
pub const most = 4;

/// The parts of the absolute `folder`; `root`: the folder of Folders holding it (its start, or
/// itself). Slices of `folder`.
pub fn of(a: Allocator, folder: []const u8, root: ?[]const u8) Allocator.Error![]Crumb {
    var out: std.ArrayList(Crumb) = .empty;
    var it = std.fs.path.componentIterator(folder);
    const start = if (root) |r| (if (r.len <= folder.len and std.mem.startsWith(u8, folder, r)) r.len else 0) else 0;
    while (it.next()) |c| {
        // Within Folders: from the root on, the root itself the first part.
        if (start > 0 and c.path.len < start) continue;
        try out.append(a, .{ .name = c.name, .path = c.path });
    }
    if (start > 0 or out.items.len <= most) return out.items;
    const cut = out.items.len - most;
    const items = out.items[cut - 1 ..];
    items[0] = .{ .name = "", .path = out.items[cut - 1].path };
    return items;
}

/// The parts of `all` that fit `room`, the first ones giving way to an ellipsis (a link to the
/// last of them); the last always stays. `widths`: each part's as drawn, `ellipsis` the
/// ellipsis', `between` what lies between two. Changes `all`.
pub fn fit(all: []Crumb, widths: []const f32, ellipsis: f32, between: f32, room: f32) []Crumb {
    var total: f32 = 0;
    for (widths, 0..) |v, i| total += v + if (i > 0) between else 0;
    var from: usize = 0;
    while (from + 1 < all.len and total + (if (from > 0) ellipsis + between else 0) > room) : (from += 1) {
        total -= widths[from] + between;
    }
    if (from == 0) return all;
    all[from - 1].name = "";
    return all[from - 1 ..];
}

test {
    _ = @import("tests/crumbs_test.zig");
}
