//! Deflate data read a piece at a time. What a damaged or shortened stream holds before its
//! damage is still given.

const std = @import("std");
const Allocator = std.mem.Allocator;
const flate = std.compress.flate;
const Inflate = @This();

input: std.Io.Reader,
d: flate.Decompress,
failed: bool,
window: [4 * flate.history_len]u8,

/// On the heap: it points into itself.
pub fn create(gpa: Allocator) Allocator.Error!*Inflate {
    return gpa.create(Inflate);
}

pub fn destroy(s: *Inflate, gpa: Allocator) void {
    gpa.destroy(s);
}

/// Starts on `bytes`, a zlib stream.
pub fn start(s: *Inflate, bytes: []const u8) void {
    s.input = .fixed(bytes);
    s.d = .init(&s.input, .zlib, &s.window);
    s.failed = false;
}

/// The next bytes into `out`; how many there were.
pub fn read(s: *Inflate, out: []u8) usize {
    var n: usize = 0;
    while (n < out.len) {
        const have = s.d.reader.buffered();
        if (have.len == 0) {
            if (s.failed) break;
            // Bytes made before the damage are in the buffer all the same.
            s.d.reader.fillMore() catch {
                s.failed = true;
            };
            continue;
        }
        const take = @min(have.len, out.len - n);
        @memcpy(out[n..][0..take], have[0..take]);
        s.d.reader.toss(take);
        n += take;
    }
    return n;
}

/// All of `bytes` inflated, at most `most`: owned by the caller; null when damaged or longer.
pub fn whole(gpa: Allocator, bytes: []const u8, most: usize) Allocator.Error!?[]u8 {
    const s = try create(gpa);
    defer s.destroy(gpa);
    s.start(bytes);
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    while (true) {
        const part = try out.addManyAsSlice(gpa, 16 << 10);
        const n = s.read(part);
        out.shrinkRetainingCapacity(out.items.len - part.len + n);
        if (out.items.len > most) return null;
        if (n < part.len) break;
    }
    if (s.d.err != null or out.items.len == 0) return null;
    return try out.toOwnedSlice(gpa);
}
