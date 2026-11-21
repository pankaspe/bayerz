//! Data parallelism on top of `std.Io` (design_doc/architecture.md §7, CPU backend).
//! There is no thread pool of our own: the `Io` implementation owns the threads (with
//! `std.Io.Threaded`, one per CPU), and work is handed to it as tasks of a `Group`.

const std = @import("std");
const Io = std.Io;

/// Calls `func(context, begin, end)` for consecutive ranges covering [0, `len`), each at most
/// `grain` items long, concurrently when the `Io` allows it. Returns when every range is done.
/// `func` must be safe to run on several ranges at once; ranges never overlap.
/// Choose `grain` so a range is worth a task (for pixels: a band of rows, not one pixel).
pub fn forRange(
    io: Io,
    len: usize,
    grain: usize,
    context: anytype,
    comptime func: fn (@TypeOf(context), usize, usize) void,
) Io.Cancelable!void {
    std.debug.assert(grain > 0);
    if (len == 0) return;
    if (len <= grain) return func(context, 0, len);

    var group: Io.Group = .init;
    var begin: usize = 0;
    while (begin < len) {
        const end = @min(begin + grain, len);
        group.async(io, func, .{ context, begin, end });
        begin = end;
    }
    try group.await(io);
}

/// A grain that splits `len` items into about four ranges per CPU, at least `min_grain` each:
/// enough ranges to balance uneven work, few enough that task overhead stays small.
pub fn suggestGrain(len: usize, min_grain: usize) usize {
    const cpus = std.Thread.getCpuCount() catch 1;
    return @max(min_grain, std.math.divCeil(usize, len, cpus * 4) catch unreachable);
}

const testing = std.testing;

test "forRange covers every item exactly once" {
    const Ctx = struct {
        hits: []std.atomic.Value(u32),
        fn run(ctx: *const @This(), begin: usize, end: usize) void {
            for (ctx.hits[begin..end]) |*h| _ = h.fetchAdd(1, .monotonic);
        }
    };
    for ([_]usize{ 0, 1, 7, 1000, 1001 }) |len| {
        const hits = try testing.allocator.alloc(std.atomic.Value(u32), len);
        defer testing.allocator.free(hits);
        @memset(hits, .init(0));
        const ctx: Ctx = .{ .hits = hits };
        try forRange(testing.io, len, 64, &ctx, Ctx.run);
        for (hits) |h| try testing.expectEqual(@as(u32, 1), h.load(.monotonic));
    }
}

test "forRange matches the serial result" {
    const n = 100_000;
    const data = try testing.allocator.alloc(f32, n);
    defer testing.allocator.free(data);
    for (data, 0..) |*d, i| d.* = @floatFromInt(i);

    const Ctx = struct {
        data: []f32,
        fn run(ctx: *const @This(), begin: usize, end: usize) void {
            for (ctx.data[begin..end]) |*d| d.* = d.* * 2 + 1;
        }
    };
    const ctx: Ctx = .{ .data = data };
    try forRange(testing.io, n, suggestGrain(n, 1024), &ctx, Ctx.run);
    for (data, 0..) |d, i| try testing.expectEqual(@as(f32, @floatFromInt(i)) * 2 + 1, d);
}

test suggestGrain {
    try testing.expect(suggestGrain(10, 64) == 64);
    try testing.expect(suggestGrain(1 << 30, 1) >= 1);
}
