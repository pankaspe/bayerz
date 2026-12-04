//! Which open photos keep their decoded RAW in memory. The photo shown is active (its RAW, and
//! on the GPU its samples and views); the last few seen are warm (their RAW only, so going back
//! is a develop, not a read); the rest are cold: their path, their edit (in the sidecar) and a
//! thumbnail of their last preview, read again when shown. Least recently seen go first.

const std = @import("std");

/// What is known of one open photo.
pub const Entry = struct {
    /// When it was last shown, as the program counts (0: never).
    seen: u64 = 0,
    /// What its decoded RAW takes; 0 when it holds none (cold).
    bytes: u64 = 0,
    /// The photo shown.
    active: bool = false,
    /// In use elsewhere (a develop running): kept this time whatever its rank.
    pinned: bool = false,
};

pub const Limits = struct {
    /// Photos kept warm beside the active one.
    warm: u32 = 3,
    /// The most the decoded RAWs may take together, the active one included.
    budget: u64 = 1 << 30,
};

/// Marks in `cold` (one per entry) the photos whose decoded RAW goes now: the active one and
/// the pinned ones stay, then the most recently seen while `limits` allow.
pub fn demote(entries: []const Entry, limits: Limits, cold: []bool) void {
    std.debug.assert(cold.len == entries.len);
    var used: u64 = 0;
    var warm: u32 = 0;
    for (entries, cold) |e, *c| {
        c.* = false;
        if (e.bytes > 0 and (e.active or e.pinned)) {
            used +|= e.bytes;
            if (!e.active) warm += 1;
        }
    }
    // The others holding a RAW, the most recently seen first.
    var placed: [max_entries]bool = @splat(false);
    for (entries, 0..) |e, i| if (e.bytes == 0 or e.active or e.pinned or i >= max_entries) {
        if (i < max_entries) placed[i] = true;
    };
    while (true) {
        var best: ?usize = null;
        for (entries[0..@min(entries.len, max_entries)], 0..) |e, i| {
            if (placed[i]) continue;
            if (best == null or e.seen > entries[best.?].seen) best = i;
        }
        const i = best orelse break;
        placed[i] = true;
        const e = entries[i];
        if (warm < limits.warm and used +| e.bytes <= limits.budget) {
            used += e.bytes;
            warm += 1;
        } else cold[i] = true;
    }
    // Past what is ranked: cold, unless kept.
    if (entries.len > max_entries) for (entries[max_entries..], cold[max_entries..]) |e, *c| {
        c.* = e.bytes > 0 and !e.active and !e.pinned;
    };
}

/// Entries ranked at once; any further are cold.
pub const max_entries = 256;
