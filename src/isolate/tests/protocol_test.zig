//! Tests of the messages: round trips, the checks on receipt, and a fuzz target over replies
//! and their payloads.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const raw = @import("bz_raw");
const protocol = @import("../protocol.zig");
const wire = @import("../wire.zig");
const Request = protocol.Request;
const Reply = protocol.Reply;
const Header = protocol.Header;

const page = std.heap.page_size_min;

/// A small valid image with every table, over the caller's buffers.
const Sample = struct {
    pixels: [6 * 4]u16 = undefined,
    levels: [4]f32 = .{ 60, 61, 62, 63 },
    delta_h: [4]f32 = .{ 0.5, -0.5, 0, 1 },
    delta_v: [3]f32 = .{ 1, 2, 3 },
    shading: [2 * 2]f32 = .{ 1, 1.25, 1.5, 2.75 },

    fn image(s: *Sample) raw.SensorImage {
        for (&s.pixels, 0..) |*p, k| p.* = @intCast(100 + k);
        return .{
            .width = 6,
            .height = 4,
            .pixels = &s.pixels,
            .cfa = .bayer("GRBG"),
            .black = .{ .rows = 2, .columns = 2, .levels = &s.levels, .delta_h = &s.delta_h, .delta_v = &s.delta_v },
            .white = .{ 4095, 4000, 4095, 4000 },
            .active_area = .{ .x = 1, .y = 1, .width = 4, .height = 3 },
            .crop = .{ .x = 1, .y = 1, .width = 3, .height = 2 },
            .orientation = .rotate_270_cw,
            .lens = .{ .distortion = .{ -0.07, -0.006, 0.005, 1 }, .vignetting = .{ 1, 1.25, 1.5, 1.75, 2, 2.25, 2.5, 2.75, 3, 3.25, 3.5, 3.75, 4, 4.25, 4.5, 4.75 }, .centre = .{ 0.0625, -0.125 } },
            .shading = .{ .columns = 2, .rows = 2, .planes = 1, .gains = &s.shading },
            .color = .{
                .calibrations = .{
                    .{ .illuminant = .standard_a, .color_matrix = .{ 1, 0.1, 0, 0, 1, 0, 0, 0, 1 }, .forward_matrix = .{ 0.5, 0, 0, 0, 0.5, 0, 0, 0, 0.5 } },
                    .{ .illuminant = @fromBackingInt(300), .color_matrix = .{ 2, 0, 0, 0, 2, 0, 0, 0, 2 } },
                },
                .source = .file,
                .analog_balance = .{ 1, 1, 1.1 },
                .as_shot_neutral = .{ 0.4, 1, 0.6 },
                .baseline_exposure = -0.25,
            },
        };
    }
};

fn payloadOf(gpa: Allocator, s: raw.SensorImage) ![]align(page) u8 {
    const bytes = try gpa.alignedAlloc(u8, .fromByteUnits(page), Header.of(s).layout().?.size);
    protocol.writePayload(s, bytes);
    return bytes;
}

test "a request round trip" {
    const packet = Request.encode(.{ .id = 0xdeadbeef, .kind = .decode });
    try testing.expectEqualStrings("BZRQ", packet[0..4]);
    const r = try Request.decode(&packet);
    try testing.expectEqual(@as(u32, 0xdeadbeef), r.id);
    try testing.expectEqual(protocol.Kind.decode, r.kind);
}

test "a packet of the wrong size, magic or layout is refused" {
    var packet = Request.encode(.{ .id = 1, .kind = .decode });
    try testing.expectError(error.InvalidMessage, Request.decode(packet[0 .. packet.len - 1]));
    var longer: [Request.size + 1]u8 = @splat(0);
    @memcpy(longer[0..Request.size], &packet);
    try testing.expectError(error.InvalidMessage, Request.decode(&longer));
    // A reply is not a request, though the sizes could match one day.
    try testing.expectError(error.InvalidMessage, Reply.decode(&packet));
    packet[4] +%= 1;
    try testing.expectError(error.WrongVersion, Request.decode(&packet));
    packet[4] -%= 1;
    packet[8 + 4] = 9; // not a Kind
    try testing.expectError(error.InvalidMessage, Request.decode(&packet));
}

test "an image travels whole: header, payload and back" {
    const gpa = testing.allocator;
    var sample: Sample = .{};
    const s = sample.image();
    try s.validate(null);

    const packet = Reply.encode(.{ .id = 7, .status = .ok, .diagnostic = .{}, .image = .of(s) });
    const reply = try Reply.decode(&packet);
    try testing.expectEqual(protocol.Status.ok, reply.status);
    const payload = try payloadOf(gpa, s);
    defer gpa.free(payload);

    var back = try protocol.readImage(gpa, reply.image, payload, null);
    defer protocol.freeTables(gpa, &back);
    try testing.expectEqualSlices(u16, s.pixels, back.pixels);
    try testing.expectEqualSlices(f32, s.black.levels, back.black.levels);
    try testing.expectEqualSlices(f32, s.black.delta_h, back.black.delta_h);
    try testing.expectEqualSlices(f32, s.black.delta_v, back.black.delta_v);
    try testing.expectEqual(s.black.rows, back.black.rows);
    try testing.expectEqual(s.cfa, back.cfa);
    try testing.expectEqual(s.white, back.white);
    try testing.expectEqual(s.active_area, back.active_area);
    try testing.expectEqual(s.crop, back.crop);
    try testing.expectEqual(core.Orientation.rotate_270_cw, back.orientation);
    // The lens data comes back, its gains in steps of 1/8192 (these are whole steps).
    try testing.expectEqual(s.lens, back.lens);
    try testing.expectEqual(s.shading.columns, back.shading.columns);
    try testing.expectEqual(s.shading.rows, back.shading.rows);
    try testing.expectEqual(s.shading.planes, back.shading.planes);
    try testing.expectEqualSlices(f32, s.shading.gains, back.shading.gains);
    try testing.expectEqualDeep(s.color, back.color);
    // The samples are the payload's, not a copy.
    try testing.expectEqual(@intFromPtr(payload.ptr), @intFromPtr(back.pixels.ptr));
}

test "the payload must be exactly what the header says" {
    const gpa = testing.allocator;
    var sample: Sample = .{};
    const s = sample.image();
    const h: Header = .of(s);
    const payload = try payloadOf(gpa, s);
    defer gpa.free(payload);
    try testing.expectError(error.InvalidMessage, protocol.readImage(gpa, h, payload[0 .. payload.len - 4], null));

    // An image that breaks a promise of SensorImage is refused, with the reason.
    var bad = h;
    bad.crop.width = 9;
    var diag: core.Diagnostic = .{ .reason = "" };
    try testing.expectError(error.InvalidMessage, protocol.readImage(gpa, bad, payload, &diag));
    try testing.expectEqualStrings("crop outside the active area", diag.reason);

    // Table lengths that do not match the image.
    bad = h;
    bad.black_levels = 3;
    const shorter = try gpa.alignedAlloc(u8, .fromByteUnits(page), bad.layout().?.size);
    defer gpa.free(shorter);
    @memset(shorter, 0);
    try testing.expectError(error.InvalidMessage, protocol.readImage(gpa, bad, shorter, null));

    // Sizes beyond any image never reach the arithmetic.
    bad = h;
    bad.width = std.math.maxInt(u32);
    bad.height = std.math.maxInt(u32);
    bad.channels = 255;
    try testing.expectEqual(null, bad.layout());
    bad = h;
    bad.black_delta_v = std.math.maxInt(u32);
    try testing.expectEqual(null, bad.layout());
    bad = h;
    bad.shading_columns = 255;
    bad.shading_rows = 255;
    try testing.expectEqual(null, bad.layout());

    // A shading map of a size the image refuses.
    bad = h;
    bad.shading_planes = 2;
    bad.shading_rows = 1; // 2 · 1 · 2 = 4 gains, as many as the payload holds
    var reason: core.Diagnostic = .{ .reason = "" };
    try testing.expectError(error.InvalidMessage, protocol.readImage(gpa, bad, payload, &reason));
    try testing.expectEqualStrings("shading map out of range", reason.reason);
}

test "the padding after the samples is zero" {
    const gpa = testing.allocator;
    var px: [3]u16 = .{ 1, 2, 3 };
    const s: raw.SensorImage = .{ .width = 3, .height = 1, .pixels = &px, .active_area = .sized(3, 1), .crop = .sized(3, 1) };
    var levels: [1]f32 = .{5};
    var with_levels = s;
    with_levels.black.levels = &levels;
    const payload = try payloadOf(gpa, with_levels);
    defer gpa.free(payload);
    try testing.expectEqual(@as(usize, 6 + 2 + 4), payload.len);
    var back = try protocol.readImage(gpa, .of(with_levels), payload, null);
    protocol.freeTables(gpa, &back);
    payload[7] = 1;
    try testing.expectError(error.InvalidMessage, protocol.readImage(gpa, .of(with_levels), payload, null));
}

test "a diagnostic as text: printable, cut, and checked on receipt" {
    var buf: [protocol.WireDiagnostic.max_reason]u8 = undefined;
    const w: protocol.WireDiagnostic = .from(.{ .reason = "bad\x1b[2Jtag", .offset = 12, .expected = 3 });
    const d = (try w.toDiagnostic(&buf)).?;
    try testing.expectEqualStrings("bad?[2Jtag", d.reason);
    try testing.expectEqual(@as(?u64, 12), d.offset);
    try testing.expectEqual(@as(?u64, null), d.value);
    try testing.expectEqual(@as(?u64, 3), d.expected);

    const long: [200]u8 = @splat('x');
    try testing.expectEqual(@as(usize, protocol.WireDiagnostic.max_reason), (try protocol.WireDiagnostic.from(.{ .reason = &long }).toDiagnostic(&buf)).?.reason.len);
    try testing.expectEqual(null, try (protocol.WireDiagnostic{}).toDiagnostic(&buf));

    // What `from` never writes.
    var bad = w;
    bad.reason[3] = 0x1b;
    try testing.expectError(error.InvalidMessage, bad.toDiagnostic(&buf));
    bad = w;
    bad.reason[100] = 'x'; // beyond the length
    try testing.expectError(error.InvalidMessage, bad.toDiagnostic(&buf));
    bad = w;
    bad.reason_len = protocol.WireDiagnostic.max_reason + 1;
    try testing.expectError(error.InvalidMessage, bad.toDiagnostic(&buf));

    // Values without a reason are what `from` writes for an empty reason: they round-trip.
    const bare = (try protocol.WireDiagnostic.from(.{ .reason = "", .offset = 5, .value = 1 }).toDiagnostic(&buf)).?;
    try testing.expectEqualStrings("", bare.reason);
    try testing.expectEqual(@as(?u64, 5), bare.offset);
    try testing.expectEqual(@as(?u64, 1), bare.value);
}

/// A reply packet followed by a payload, as one input: what a hostile helper controls.
fn parseReply(gpa: Allocator, bytes: []const u8) !void {
    var packet: [Reply.size]u8 = @splat(0);
    const n = @min(bytes.len, Reply.size);
    @memcpy(packet[0..n], bytes[0..n]);
    // The fuzzer cannot guess the layout hash: the header is always right, the body is not.
    const valid_head = Reply.encode(.{ .id = 0, .status = .ok, .diagnostic = .{}, .image = .{} });
    @memcpy(packet[0..8], valid_head[0..8]);
    const reply = try Reply.decode(&packet);
    var buf: [protocol.WireDiagnostic.max_reason]u8 = undefined;
    _ = try reply.diagnostic.toDiagnostic(&buf);
    if (reply.status != .ok) return;
    const rest = bytes[n..];
    const payload = try gpa.alignedAlloc(u8, .fromByteUnits(page), rest.len);
    defer gpa.free(payload);
    @memcpy(payload, rest);
    var image = try protocol.readImage(gpa, reply.image, payload, null);
    defer protocol.freeTables(gpa, &image);
    // What passed is usable: every promise holds.
    _ = image.fingerprint();
    _ = image.black.at(image.active_area.width - 1, image.active_area.height - 1, image.channels - 1, image.channels);
}

fn sampleReply(gpa: Allocator) ![]u8 {
    var sample: Sample = .{};
    const s = sample.image();
    const packet = Reply.encode(.{ .id = 1, .status = .ok, .diagnostic = .{}, .image = .of(s) });
    const payload = try payloadOf(gpa, s);
    defer gpa.free(payload);
    return std.mem.concat(gpa, u8, &.{ &packet, payload });
}

test "a valid reply parses, and every allocation failure is clean" {
    const gpa = testing.allocator;
    const bytes = try sampleReply(gpa);
    defer gpa.free(bytes);
    try parseReply(gpa, bytes);
    try core.testing.expectAllocationFailureSafe(parseReply, bytes);
}

test "fuzz replies" {
    const gpa = testing.allocator;
    const bytes = try sampleReply(gpa);
    defer gpa.free(bytes);
    const failed = Reply.encode(.{ .id = 1, .status = .invalid_data, .diagnostic = .from(.{ .reason = "truncated", .offset = 9 }), .image = .{} });
    try core.testing.fuzzParser(parseReply, &.{ bytes, &failed });
}

test "the reply fits a fuzz input with a small payload" {
    try testing.expect(Reply.size + 6 * 4 * 2 + (11 + 4) * 4 <= core.testing.max_fuzz_input);
    _ = wire;
}

test "an orientation outside 1 to 8 in a reply is refused" {
    var sample: Sample = .{};
    const s = sample.image();
    var packet = Reply.encode(.{ .id = 7, .status = .ok, .diagnostic = .{}, .image = .of(s) });
    // The orientation is a byte of the image header: the one with the value 8.
    const at = std.mem.lastIndexOfScalar(u8, &packet, 8) orelse return error.TestUnexpectedResult;
    for ([_]u8{ 0, 9, 255 }) |bad| {
        packet[at] = bad;
        try testing.expectError(error.InvalidMessage, Reply.decode(&packet));
    }
}
