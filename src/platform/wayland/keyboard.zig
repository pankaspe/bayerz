//! The keyboard of a seat: its keymap, the modifier state the compositor reports, and the
//! repeat of a held key, which the client makes itself on Wayland.

const std = @import("std");
const Allocator = std.mem.Allocator;
const linux = @import("bz_core").linux;
const xkb = @import("../xkb.zig");
const keysym = @import("../keysym.zig");
const event = @import("../event.zig");
const text = @import("../text.zig");

pub const Keyboard = struct {
    keymap: ?xkb.Keymap = null,
    /// Why the last keymap was not read: keys are then named as on a US keyboard and type
    /// nothing.
    keymap_error: ?anyerror = null,
    depressed: u32 = 0,
    latched: u32 = 0,
    locked: u32 = 0,
    group: u32 = 0,
    /// Keys a second; 0: no repeat. Version 4 sends the user's; until then, common values.
    rate: u32 = 25,
    delay: u64 = 600 * std.time.ns_per_ms,
    held: ?Held = null,

    pub const Held = struct { code: u32, next: u64 };

    /// Most keys a second taken from the compositor.
    pub const max_rate = 1000;
    pub const max_delay_ms = 10_000;

    pub fn deinit(k: *Keyboard, gpa: Allocator) void {
        if (k.keymap) |*m| m.deinit(gpa);
        k.* = undefined;
    }

    /// A new keymap: `format` 1 is XKB text in `fd`, `size` bytes. The descriptor stays the
    /// caller's. A keymap that cannot be read, memory short included, leaves the keyboard
    /// without one (`keymap_error` says why).
    pub fn setKeymap(k: *Keyboard, gpa: Allocator, format: u32, fd: linux.fd_t, size: u32) void {
        if (k.keymap) |*m| m.deinit(gpa);
        k.keymap = null;
        k.keymap_error = null;
        k.held = null;
        if (format != 1) {
            if (format != 0) k.keymap_error = error.UnknownKeymapFormat;
            return;
        }
        if (size == 0 or size > xkb.max_bytes) {
            k.keymap_error = error.TooLarge;
            return;
        }
        const bytes = gpa.alloc(u8, size) catch |err| {
            k.keymap_error = err;
            return;
        };
        defer gpa.free(bytes);
        // Read, not mapped: a file shrunk under a mapping would end the program (SIGBUS).
        var got: usize = 0;
        while (got < size) {
            const rc = linux.pread(fd, bytes[got..].ptr, size - got, @intCast(got));
            switch (linux.errno(rc)) {
                .SUCCESS => {},
                .INTR => continue,
                else => {
                    k.keymap_error = error.KeymapUnreadable;
                    return;
                },
            }
            if (rc == 0) {
                k.keymap_error = error.KeymapUnreadable;
                return;
            }
            got += rc;
        }
        k.keymap = xkb.parse(gpa, bytes) catch |err| {
            k.keymap_error = err;
            return;
        };
    }

    pub fn setModifiers(k: *Keyboard, depressed: u32, latched: u32, locked: u32, group: u32) void {
        k.depressed = depressed;
        k.latched = latched;
        k.locked = locked;
        k.group = group;
    }

    /// The user's repeat; out-of-range values are clamped.
    pub fn setRepeat(k: *Keyboard, rate: i32, delay_ms: i32) void {
        k.rate = @intCast(std.math.clamp(rate, 0, max_rate));
        k.delay = @as(u64, @intCast(std.math.clamp(delay_ms, 0, max_delay_ms))) * std.time.ns_per_ms;
        if (k.rate == 0) k.held = null;
    }

    fn mods(k: *const Keyboard) u32 {
        return k.depressed | k.latched | k.locked;
    }

    pub fn modifiers(k: *const Keyboard) event.Modifiers {
        const m = k.keymap orelse return .{};
        return m.modifiers(k.mods());
    }

    /// What a key (a Linux input code) is and types now.
    pub const Translation = struct {
        key: event.Key,
        text: ?text.Piece,
        repeats: bool,
    };

    pub fn translate(k: *const Keyboard, code: u32) Translation {
        const m = k.keymap orelse return .{ .key = keysym.evdevKey(code), .text = null, .repeats = true };
        const l = m.lookup(code +| 8, k.mods(), k.group) orelse return .{ .key = .unknown, .text = null, .repeats = true };
        const mo = m.modifiers(k.mods());
        // Shortcuts type nothing; AltGr is not Alt.
        const typing = !(mo.ctrl or mo.alt or mo.super);
        var piece: ?text.Piece = null;
        if (typing) if (keysym.toCodepoint(l.sym)) |cp| {
            var p: text.Piece = .{};
            p.len = std.unicode.utf8Encode(cp, &p.bytes) catch 0;
            if (p.len > 0 and p.valid()) piece = p;
        };
        return .{ .key = keysym.toKey(l.base), .text = piece, .repeats = l.repeats };
    }

    /// A key went down at `now`: it repeats from then on, if it does. One that does not (a
    /// modifier) leaves the held key repeating.
    pub fn press(k: *Keyboard, code: u32, repeats: bool, now: u64) void {
        if (repeats and k.rate > 0) k.held = .{ .code = code, .next = now +| k.delay };
    }

    pub fn release(k: *Keyboard, code: u32) void {
        if (k.held) |h| if (h.code == code) {
            k.held = null;
        };
    }

    /// When the held key repeats next, if one is held.
    pub fn nextRepeat(k: *const Keyboard) ?u64 {
        return if (k.held) |h| h.next else null;
    }

    /// The held key's code when its repeat is due at `now`, the next one scheduled; a late
    /// wake makes one repeat, not a burst.
    pub fn due(k: *Keyboard, now: u64) ?u32 {
        if (k.held == null) return null;
        const h = &k.held.?;
        if (now < h.next) return null;
        const interval = std.time.ns_per_s / @as(u64, @max(k.rate, 1));
        h.next +|= interval;
        if (h.next <= now) h.next = now +| interval;
        return h.code;
    }
};
