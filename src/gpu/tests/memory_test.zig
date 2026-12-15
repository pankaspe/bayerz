const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const kernels = @import("bz_kernels");
const vk = @import("../vk.zig");
const Context = @import("../Context.zig");
const Buffer = @import("../Buffer.zig");
const Kernel = @import("../Kernel.zig");
const Image = @import("../Image.zig");
const Memory = @import("../Memory.zig");

fn openOrSkip() !Context {
    return Context.init(testing.allocator, .{ .validation = true }) catch |e| switch (e) {
        error.LoaderNotFound, error.NoDevice, error.IncompatibleDriver => return error.SkipZigTest,
        else => return e,
    };
}

test "device memory is shared, and given back" {
    var c = try openOrSkip();
    defer c.deinit();
    // What the device said it allows is known (zero would refuse every buffer).
    try testing.expect(c.max_buffer >= 1 << 27 and c.max_allocation >= 1 << 27);
    const usage: vk.BufferUsageFlags = .{ .storage_buffer = true };
    // Many small buffers: far fewer allocations than buffers.
    var small: [200]Buffer = undefined;
    for (&small) |*b| b.* = try Buffer.init(&c, 64 << 10, usage, .device);
    try testing.expectEqual(Memory.block_size, c.memory.reserved);
    // A big one gets a block to itself, and goes with it.
    const before = c.memory.reserved;
    var big = try Buffer.init(&c, Memory.dedicated_over + (1 << 20), usage, .device);
    try testing.expect(c.memory.reserved > before);
    big.deinit(&c);
    try testing.expectEqual(before, c.memory.reserved);
    for (&small) |*b| b.deinit(&c);
    // The last shared block is kept for the next request.
    try testing.expectEqual(Memory.block_size, c.memory.reserved);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "buffers on the device are not the host's, and a refused size is refused" {
    var c = try openOrSkip();
    defer c.deinit();
    var dev = try Buffer.init(&c, 1024, .{ .storage_buffer = true }, .device);
    defer dev.deinit(&c);
    try testing.expectEqual(@as(usize, 0), dev.bytes.len);
    try testing.expectError(error.EmptyBuffer, Buffer.init(&c, 0, .{ .storage_buffer = true }, .device));
    try testing.expectError(error.OutOfRange, c.upload(dev, 1000, &@as([100]u8, @splat(0))));
    var out: [8]u8 = undefined;
    try testing.expectError(error.OutOfRange, c.download(dev, 1020, &out));
}

test "data goes to the device and comes back, in pieces larger than the staging buffer" {
    var c = try openOrSkip();
    defer c.deinit();
    // Two staging buffers and a bit: the loop's last piece is short.
    const size: usize = 2 * Context.staging_size + 12345;
    const data = try testing.allocator.alloc(u8, size);
    defer testing.allocator.free(data);
    var prng: std.Random.DefaultPrng = .init(7);
    prng.random().bytes(data);
    var buffer = try Buffer.init(&c, size, .{ .storage_buffer = true }, .device);
    defer buffer.deinit(&c);
    try c.upload(buffer, 0, data);
    const back = try testing.allocator.alloc(u8, size);
    defer testing.allocator.free(back);
    try c.download(buffer, 0, back);
    try testing.expectEqualSlices(u8, data, back);
    // A part, from the middle.
    var part: [1000]u8 = undefined;
    try c.download(buffer, 54321, &part);
    try testing.expectEqualSlices(u8, data[54321..][0..1000], &part);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "a picture stays on the device through two runs of one kernel" {
    var c = try openOrSkip();
    defer c.deinit();
    const w = 211;
    const h = 97;
    var image = try core.Image.init(testing.allocator, w, h);
    defer image.deinit(testing.allocator);
    for (image.pixels, 0..) |*p, i| {
        const t: f32 = @floatFromInt(i);
        p.* = .{ t * 0.0001, 0.5 + t * 0.00003, 2.0 - t * 0.0002, 0.75 };
    }
    var expected = try core.Image.init(testing.allocator, w, h);
    defer expected.deinit(testing.allocator);
    @memcpy(expected.pixels, image.pixels);
    try kernels.exposure.apply(testing.io, expected, 1.25);

    var gpu = try Image.init(&c, w, h);
    defer gpu.deinit(&c);
    try gpu.upload(&c, image);

    // One kernel, two descriptor sets, both on the same picture: +1.25 EV, then -1.25 EV on
    // top of it, in one recording; the first alone is checked against the CPU below.
    var kernel = try Kernel.init(&c, kernels.spirv.exposure, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.exposure.Push), .sets = 2 });
    defer kernel.deinit(&c);
    try kernel.bind(&c, 0, &.{gpu.buffer});
    try kernel.bind(&c, 1, &.{gpu.buffer});
    const count: u32 = w * h;
    const up: kernels.exposure.Push = .{ .factor = kernels.exposure.gain(1.25), .count = count };
    const down: kernels.exposure.Push = .{ .factor = kernels.exposure.gain(-1.25), .count = count };
    const groups: [3]u32 = .{ (count + 63) / 64, 1, 1 };

    var once = try c.record();
    try once.dispatch(&kernel, 0, std.mem.asBytes(&up), groups);
    try once.submit();
    var result = try core.Image.init(testing.allocator, w, h);
    defer result.deinit(testing.allocator);
    try gpu.download(&c, result);
    try testing.expectEqualSlices(core.Pixel, expected.pixels, result.pixels);

    var round_trip = try c.record();
    try round_trip.dispatch(&kernel, 0, std.mem.asBytes(&down), groups);
    try round_trip.dispatch(&kernel, 1, std.mem.asBytes(&up), groups);
    try round_trip.dispatch(&kernel, 0, std.mem.asBytes(&down), groups);
    try round_trip.submit();
    try gpu.download(&c, result);
    // Up 1.25, down 1.25, up 1.25, down 1.25: back where it started, the factors being
    // reciprocal powers of two times the same constant, so within a rounding of the start.
    for (image.pixels, result.pixels) |a, b| {
        const d: @Vector(4, f32) = @abs(a - b);
        try testing.expect(@reduce(.Max, d) <= 1e-6);
    }
    try testing.expectError(error.NoSuchSet, round_trip_error(&c, &kernel, groups));
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
    try testing.expectEqual(@as(u32, 0), c.validationWarnings());
}

fn round_trip_error(c: *Context, kernel: *const Kernel, groups: [3]u32) !void {
    var r = try c.record();
    defer r.deinit();
    const push: kernels.exposure.Push = .{ .factor = 1, .count = 1 };
    try r.dispatch(kernel, 2, std.mem.asBytes(&push), groups);
}

test "fill and copy between device buffers" {
    var c = try openOrSkip();
    defer c.deinit();
    var a = try Buffer.init(&c, 4096, .{ .storage_buffer = true }, .device);
    defer a.deinit(&c);
    var b = try Buffer.init(&c, 4096, .{ .storage_buffer = true }, .device);
    defer b.deinit(&c);
    var r = try c.record();
    try r.fill(a, 0, 4096, 0xDEADBEEF);
    try r.fill(b, 0, 4096, 0);
    try r.copy(a, 1024, b, 8, 100);
    try r.submit();
    var out: [4096]u8 = undefined;
    try c.download(b, 0, &out);
    const word = std.mem.toBytes(@as(u32, 0xDEADBEEF));
    try testing.expectEqual(@as(u8, 0), out[7]);
    try testing.expectEqual(word[0], out[8]);
    try testing.expectEqual(word[3], out[8 + 99]);
    try testing.expectEqual(@as(u8, 0), out[8 + 100]);
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "an empty shared block is kept when the only other block is a dedicated one" {
    var c = try openOrSkip();
    defer c.deinit();
    const usage: vk.BufferUsageFlags = .{ .storage_buffer = true };
    var small = try Buffer.init(&c, 64 << 10, usage, .device);
    var big = try Buffer.init(&c, Memory.dedicated_over + (1 << 20), usage, .device);
    defer big.deinit(&c);
    const both = c.memory.reserved;
    small.deinit(&c);
    // The shared block is empty, and not given back: a dedicated one cannot serve the next small request.
    try testing.expectEqual(both, c.memory.reserved);
    var again = try Buffer.init(&c, 64 << 10, usage, .device);
    defer again.deinit(&c);
    try testing.expectEqual(both, c.memory.reserved);
}

test "buffers over what the device or the kernels address are refused, not made" {
    var c = try openOrSkip();
    defer c.deinit();
    const usage: vk.BufferUsageFlags = .{ .storage_buffer = true };
    try testing.expectError(error.TooLarge, Buffer.init(&c, c.max_buffer + 4, usage, .device));
    try testing.expectError(error.TooLarge, Buffer.init(&c, c.max_allocation + 4, .{ .transfer_src = true }, .host));
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}

test "a recording given back twice, or after submit, is given back once" {
    var c = try openOrSkip();
    defer c.deinit();
    var r = try c.record();
    r.deinit();
    r.deinit();
    var s = try c.record();
    try s.submit();
    s.deinit(); // the errdefer next to a submit
    // The pool still serves, and the layer saw no handle freed twice.
    var t = try c.record();
    try t.submit();
    try testing.expectEqual(@as(u32, 0), c.validationErrors());
}
