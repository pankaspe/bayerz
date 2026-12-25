//! The tabs of the window, as data: the Library first and always there, then one tab per
//! photo (or an empty one, waiting for a file) and at most one for the settings, in order, one of them active; and the history
//! of the tabs seen, to go back and forward. Tabs are named by a key that stays the same while
//! the order changes; what a key holds is the program's business.

const std = @import("std");
const Allocator = std.mem.Allocator;

/// The Library's key: never closed, never in `items`.
pub const library: u64 = 0;

/// What a tab shows: a photo (or nothing yet), or the settings.
pub const Kind = enum { photo, settings };

pub const Tab = struct {
    key: u64,
    kind: Kind = .photo,
    /// The photo's name (owned), or null for an empty tab.
    name: ?[]u8,
    /// Its photo is being read: the tab shows a busy mark.
    busy: bool = false,
    /// What the camera made of the photo, shown on the tab ("HR", "Bkt 6/7").
    mark: Mark = .{},
};

/// A few characters on a tab and what they stand for, cut to fit (whole characters).
pub const Mark = struct {
    short_buf: [16]u8 = undefined,
    short_len: u8 = 0,
    long_buf: [128]u8 = undefined,
    long_len: u8 = 0,
    /// Made by the camera of several exposures: in its own colour.
    computed: bool = false,

    pub fn init(short_text: []const u8, long_text: []const u8) Mark {
        var m: Mark = .{};
        m.short_len = copyCut(&m.short_buf, short_text);
        m.long_len = copyCut(&m.long_buf, long_text);
        return m;
    }

    pub fn short(m: *const Mark) []const u8 {
        return m.short_buf[0..m.short_len];
    }

    pub fn long(m: *const Mark) []const u8 {
        return m.long_buf[0..m.long_len];
    }

    fn copyCut(buf: []u8, text: []const u8) u8 {
        var n = @min(buf.len, text.len);
        while (n > 0 and n < text.len and text[n] & 0xC0 == 0x80) n -= 1;
        @memcpy(buf[0..n], text[0..n]);
        return @intCast(n);
    }
};

/// The keys of tabs seen, the newest last; the oldest is forgotten when it is full.
pub const History = struct {
    keys: [capacity]u64 = undefined,
    len: usize = 0,

    pub const capacity = 64;

    fn push(h: *History, key: u64) void {
        if (h.len > 0 and h.keys[h.len - 1] == key) return;
        if (h.len == capacity) {
            std.mem.copyForwards(u64, h.keys[0 .. capacity - 1], h.keys[1..]);
            h.len -= 1;
        }
        h.keys[h.len] = key;
        h.len += 1;
    }

    fn pop(h: *History) ?u64 {
        if (h.len == 0) return null;
        h.len -= 1;
        return h.keys[h.len];
    }
};

pub const Tabs = struct {
    /// Holds the list and the names.
    gpa: Allocator,
    /// The photos' tabs, left to right (the Library is before them).
    items: std.ArrayList(Tab) = .empty,
    active: u64 = library,
    next_key: u64 = library + 1,
    back: History = .{},
    forward: History = .{},

    pub fn init(gpa: Allocator) Tabs {
        return .{ .gpa = gpa };
    }

    pub fn deinit(t: *Tabs) void {
        for (t.items.items) |tab| if (tab.name) |n| t.gpa.free(n);
        t.items.deinit(t.gpa);
        t.* = undefined;
    }

    /// The tabs there are, the Library counted.
    pub fn count(t: *const Tabs) usize {
        return t.items.items.len + 1;
    }

    /// Where `key` is among the photos' tabs.
    pub fn indexOf(t: *const Tabs, key: u64) ?usize {
        for (t.items.items, 0..) |tab, i| if (tab.key == key) return i;
        return null;
    }

    pub fn isOpen(t: *const Tabs, key: u64) bool {
        return key == library or t.indexOf(key) != null;
    }

    /// The open tab showing `name`, if any.
    pub fn find(t: *const Tabs, name: []const u8) ?u64 {
        for (t.items.items) |tab| if (tab.name) |n| if (std.mem.eql(u8, n, name)) return tab.key;
        return null;
    }

    pub fn nameOf(t: *const Tabs, key: u64) ?[]const u8 {
        const i = t.indexOf(key) orelse return null;
        return t.items.items[i].name;
    }

    /// A new tab right after the active one, made active. `name` is copied; null makes an
    /// empty tab.
    pub fn add(t: *Tabs, name: ?[]const u8) Allocator.Error!u64 {
        const owned = if (name) |n| try t.gpa.dupe(u8, n) else null;
        errdefer if (owned) |o| t.gpa.free(o);
        const at = if (t.indexOf(t.active)) |i| i + 1 else t.items.items.len;
        const key = t.next_key;
        try t.items.insert(t.gpa, at, .{ .key = key, .name = owned });
        t.next_key += 1;
        t.activate(key);
        return key;
    }

    /// The settings' tab shown: the one open, else a new one right after the active tab.
    pub fn openSettings(t: *Tabs) Allocator.Error!void {
        for (t.items.items) |tab| if (tab.kind == .settings) return t.activate(tab.key);
        const key = try t.add(null);
        t.items.items[t.indexOf(key).?].kind = .settings;
    }

    pub fn isSettings(t: *const Tabs, key: u64) bool {
        const i = t.indexOf(key) orelse return false;
        return t.items.items[i].kind == .settings;
    }

    /// Names (or empties, with null) the tab `key`: the file an empty tab opened.
    pub fn rename(t: *Tabs, key: u64, name: ?[]const u8) Allocator.Error!void {
        const i = t.indexOf(key) orelse return;
        const owned = if (name) |n| try t.gpa.dupe(u8, n) else null;
        const tab = &t.items.items[i];
        if (tab.name) |old| t.gpa.free(old);
        tab.name = owned;
        tab.mark = .{};
    }

    /// Marks the tab `key` (`.{}` clears it); nothing if it is not open.
    pub fn setMark(t: *Tabs, key: u64, mark: Mark) void {
        const i = t.indexOf(key) orelse return;
        t.items.items[i].mark = mark;
    }

    /// Shows `key`; the tab left goes in the history, the forward history is dropped.
    /// Marks `key`'s tab busy or not (its photo being read); nothing if it is not open.
    pub fn setBusy(t: *Tabs, key: u64, busy: bool) void {
        const i = t.indexOf(key) orelse return;
        t.items.items[i].busy = busy;
    }

    pub fn isBusy(t: *const Tabs, key: u64) bool {
        const i = t.indexOf(key) orelse return false;
        return t.items.items[i].busy;
    }

    pub fn activate(t: *Tabs, key: u64) void {
        if (key == t.active or !t.isOpen(key)) return;
        t.back.push(t.active);
        t.forward.len = 0;
        t.active = key;
    }

    /// Closes `key` (the Library stays). The active tab closed: the last one seen still open
    /// takes its place, else its right neighbour, else its left one, else the Library.
    pub fn close(t: *Tabs, key: u64) bool {
        const i = t.indexOf(key) orelse return false;
        const tab = t.items.orderedRemove(i);
        if (tab.name) |n| t.gpa.free(n);
        if (t.active == key) {
            t.active = while (t.back.pop()) |k| {
                if (t.isOpen(k)) break k;
            } else if (i < t.items.items.len)
                t.items.items[i].key
            else if (i > 0)
                t.items.items[i - 1].key
            else
                library;
        }
        return true;
    }

    /// Back to the last tab seen that is still open.
    pub fn goBack(t: *Tabs) bool {
        return t.go(&t.back, &t.forward);
    }

    pub fn goForward(t: *Tabs) bool {
        return t.go(&t.forward, &t.back);
    }

    fn go(t: *Tabs, from: *History, to: *History) bool {
        while (from.pop()) |k| {
            if (k == t.active or !t.isOpen(k)) continue;
            to.push(t.active);
            t.active = k;
            return true;
        }
        return false;
    }

    pub fn canGoBack(t: *const Tabs) bool {
        return t.reachable(&t.back);
    }

    pub fn canGoForward(t: *const Tabs) bool {
        return t.reachable(&t.forward);
    }

    fn reachable(t: *const Tabs, h: *const History) bool {
        for (h.keys[0..h.len]) |k| if (k != t.active and t.isOpen(k)) return true;
        return false;
    }

    /// The tab at `at` (0 = the Library), if there is one.
    pub fn keyAt(t: *const Tabs, at: usize) ?u64 {
        if (at == 0) return library;
        if (at - 1 >= t.items.items.len) return null;
        return t.items.items[at - 1].key;
    }

    /// The active tab's position (0 = the Library).
    pub fn position(t: *const Tabs) usize {
        return if (t.indexOf(t.active)) |i| i + 1 else 0;
    }

    /// The next tab to the right (`step` 1) or left (−1), round the ends.
    pub fn cycle(t: *Tabs, step: i2) void {
        const n = t.count();
        const p = t.position();
        const next = if (step > 0) (p + 1) % n else (p + n - 1) % n;
        t.activate(t.keyAt(next).?);
    }
};
