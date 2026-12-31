//! The command table: every `bayerz` command is listed here once. Help, JSON description and
//! dispatch all read this table.

const std = @import("std");
const cli = @import("root.zig");

/// One `bayerz` command.
pub const Command = struct {
    /// What the user types: `bayerz <name>`.
    name: []const u8,
    /// One line, lowercase, no final period: shown in the command list.
    summary: []const u8,
    /// Arguments after the command name, in usage notation ("FILE [-o OUT]"); empty for none.
    usage: []const u8,
    /// Longer text for `bayerz help <command>`; may be empty.
    description: []const u8,
    /// Runs the command; returns its exit code.
    run: *const fn (ctx: *const cli.Context) cli.Error!cli.ExitCode,
};

/// Every command, in help order.
pub const list = [_]Command{
    @import("commands/darkroom.zig").command,
    @import("commands/info.zig").command,
    @import("commands/dump.zig").command,
    @import("commands/render.zig").command,
    @import("commands/preview.zig").command,
    @import("commands/variant.zig").command,
    @import("commands/snapshot.zig").command,
    @import("commands/rate.zig").command,
    @import("commands/tag.zig").command,
    @import("commands/preset.zig").command,
    @import("commands/edit.zig").command,
    @import("commands/get.zig").command,
    @import("commands/modules.zig").command,
    @import("commands/analyze.zig").command,
    @import("commands/compare.zig").command,
    @import("commands/mcp.zig").command,
    @import("commands/update.zig").command,
    @import("commands/launcher.zig").command,
    @import("commands/help.zig").command,
    @import("commands/version.zig").command,
};

comptime {
    for (list, 0..) |a, i| {
        for (list[i + 1 ..]) |b| {
            if (std.mem.eql(u8, a.name, b.name)) @compileError("duplicate command: " ++ a.name);
        }
    }
}

/// The command called `name`, if any.
pub fn byName(name: []const u8) ?Command {
    for (list) |c| {
        if (std.mem.eql(u8, c.name, name)) return c;
    }
    return null;
}

/// The command whose name is closest to `name` (at most 2 edits away), for "did you mean".
pub fn closest(name: []const u8) ?Command {
    var best: ?Command = null;
    var best_distance: usize = 3;
    for (list) |c| {
        const d = editDistance(name, c.name, best_distance);
        if (d < best_distance) {
            best = c;
            best_distance = d;
        }
    }
    return best;
}

/// Optimal string alignment distance (Levenshtein plus adjacent transpositions), capped:
/// any value >= `cap` means "too far". Names longer than 32 bytes are always too far.
fn editDistance(a: []const u8, b: []const u8, cap: usize) usize {
    const max = 32;
    if (a.len > max or b.len > max) return cap;
    if (@max(a.len, b.len) - @min(a.len, b.len) >= cap) return cap;
    var rows: [3][max + 1]usize = undefined; // rows i-2, i-1, i
    for (0..b.len + 1) |j| rows[1][j] = j;
    for (a, 1..) |ca, i| {
        const cur = &rows[(i + 1) % 3];
        const prev = &rows[i % 3];
        const prev2 = &rows[(i + 2) % 3];
        cur[0] = i;
        for (b, 1..) |cb, j| {
            const cost: usize = @intFromBool(ca != cb);
            cur[j] = @min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost);
            if (i > 1 and j > 1 and ca == b[j - 2] and a[i - 2] == cb) {
                cur[j] = @min(cur[j], prev2[j - 2] + 1);
            }
        }
    }
    return @min(rows[(a.len + 1) % 3][b.len], cap);
}

test editDistance {
    try std.testing.expectEqual(@as(usize, 0), editDistance("version", "version", 9));
    try std.testing.expectEqual(@as(usize, 1), editDistance("verison", "version", 9)); // transposition
    try std.testing.expectEqual(@as(usize, 1), editDistance("hepl", "help", 9));
    try std.testing.expectEqual(@as(usize, 2), editDistance("vrsio", "version", 9));
    try std.testing.expectEqual(@as(usize, 3), editDistance("abc", "xyz", 3)); // capped
    try std.testing.expectEqual(@as(usize, 7), editDistance("", "version", 9));
}

test closest {
    try std.testing.expectEqualStrings("help", closest("hlep").?.name);
    try std.testing.expect(closest("develop") == null);
}
