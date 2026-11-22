//! Data parallelism on top of `std.Io` (CPU backend). There is no thread pool of our own: the `Io` implementation owns the threads (with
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

/// Runs `func(context, worker)` once for each `worker` in [0, `workers`), concurrently when
/// the `Io` allows it. For work that pulls its own pieces from a shared counter and keeps
/// per-worker scratch memory: the caller allocates `workers` scratch areas first, so the tasks
/// themselves never allocate.
pub fn forWorkers(
    io: Io,
    workers: usize,
    context: anytype,
    comptime func: fn (@TypeOf(context), usize) void,
) Io.Cancelable!void {
    if (workers == 0) return;
    if (workers == 1) return func(context, 0);
    var group: Io.Group = .init;
    for (1..workers) |w| group.async(io, func, .{ context, w });
    func(context, 0);
    try group.await(io);
}

/// A grain that splits `len` items into about four ranges per CPU, at least `min_grain`
/// (and at least 1) each: enough ranges to balance uneven work, few enough that task
/// overhead stays small. `cpus` is the parallelism available; see `cpuCount`.
pub fn suggestGrain(cpus: usize, len: usize, min_grain: usize) usize {
    const ranges = @max(cpus, 1) * 4;
    return @max(1, min_grain, std.math.divCeil(usize, len, ranges) catch unreachable);
}

/// Number of CPUs to plan work for (1 if unknown). A system call: call it once and keep it.
pub fn cpuCount() usize {
    return std.Thread.getCpuCount() catch 1;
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

test "forWorkers runs every worker once" {
    const Ctx = struct {
        hits: []std.atomic.Value(u32),
        fn run(ctx: *const @This(), worker: usize) void {
            _ = ctx.hits[worker].fetchAdd(1, .monotonic);
        }
    };
    for ([_]usize{ 0, 1, 2, 9 }) |workers| {
        var hits: [9]std.atomic.Value(u32) = @splat(.init(0));
        const ctx: Ctx = .{ .hits = hits[0..] };
        try forWorkers(testing.io, workers, &ctx, Ctx.run);
        for (hits, 0..) |h, w| try testing.expectEqual(@as(u32, @intFromBool(w < workers)), h.load(.monotonic));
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
    try forRange(testing.io, n, suggestGrain(cpuCount(), n, 1024), &ctx, Ctx.run);
    for (data, 0..) |d, i| try testing.expectEqual(@as(f32, @floatFromInt(i)) * 2 + 1, d);
}

test suggestGrain {
    try testing.expectEqual(@as(usize, 64), suggestGrain(8, 10, 64));
    try testing.expectEqual(@as(usize, 1), suggestGrain(8, 0, 0)); // never 0
    try testing.expectEqual(@as(usize, 1), suggestGrain(0, 0, 0));
    try testing.expectEqual(@as(usize, 32), suggestGrain(8, 1024, 1));
}
