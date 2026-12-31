//! Tests of `Isolation`: files read through each backend arrive as `raw.load` reads them;
//! failures keep their reason; a hostile helper's answers are refused without a leak.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const linux = core.linux;
const raw = @import("bz_raw");
const protocol = @import("../protocol.zig");
const helper = @import("../helper.zig");
const system = @import("../system.zig");
const Channel = system.Channel;
const SharedMemory = system.SharedMemory;
const Isolation = @import("../Isolation.zig");
const describe_ = @import("bz_describe");
const codec = @import("bz_codec");
const T = raw.Tiff.tag;
const Reply = protocol.Reply;

/// A file in a temporary directory, open for reading.
const TmpFile = struct {
    tmp: testing.TmpDir,
    file: std.Io.File,

    fn init(f: *TmpFile, bytes: []const u8) !void {
        f.tmp = testing.tmpDir(.{});
        errdefer f.tmp.cleanup();
        try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "f", .data = bytes });
        f.file = try f.tmp.dir.openFile(testing.io, "f", .{});
    }

    fn deinit(f: *TmpFile) void {
        f.file.close(testing.io);
        f.tmp.cleanup();
    }
};

fn orfFile(gpa: Allocator) ![]u8 {
    const px = try raw.testing.sensorPattern(gpa, 64, 48, 3);
    defer gpa.free(px);
    return raw.testing.compressedOrf(gpa, px, 64, 48);
}

/// A DNG with every black table and two calibrations.
fn dngFile(gpa: Allocator) ![]u8 {
    const w = 12;
    const h = 10;
    const v = try gpa.alloc(u16, w * h);
    defer gpa.free(v);
    for (v, 0..) |*x, k| x.* = @intCast(1000 + k * 7 % 3000);
    const cm1 = [9][2]i32{ .{ 9, 10 }, .{ -3, 10 }, .{ -1, 10 }, .{ -4, 10 }, .{ 12, 10 }, .{ 2, 10 }, .{ -1, 10 }, .{ 2, 10 }, .{ 6, 10 } };
    const cm2 = [9][2]i32{ .{ 8, 10 }, .{ -2, 10 }, .{ -1, 10 }, .{ -4, 10 }, .{ 13, 10 }, .{ 1, 10 }, .{ 0, 1 }, .{ 1, 10 }, .{ 7, 10 } };
    return raw.testing.dngFile(gpa, v, .{
        .width = w,
        .height = h,
        .bits = 14,
        .ifd0_extra = &.{
            .{ .tag = T.color_matrix1, .value = .{ .srationals = &cm1 } },
            .{ .tag = T.color_matrix2, .value = .{ .srationals = &cm2 } },
            .{ .tag = T.calibration_illuminant1, .value = .{ .shorts = &.{17} } },
            .{ .tag = T.calibration_illuminant2, .value = .{ .shorts = &.{21} } },
            .{ .tag = T.as_shot_neutral, .value = .{ .rationals = &.{ .{ 4, 10 }, .{ 1, 1 }, .{ 6, 10 } } } },
        },
        .extra = &.{
            .{ .tag = T.black_level_repeat_dim, .value = .{ .shorts = &.{ 2, 2 } } },
            .{ .tag = T.black_level, .value = .{ .shorts = &.{ 510, 512, 511, 513 } } },
            .{ .tag = T.black_level_delta_h, .value = .{ .srationals = &.{ .{ 1, 2 }, .{ -1, 2 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 3, 1 } } } },
            .{ .tag = T.black_level_delta_v, .value = .{ .srationals = &.{ .{ 1, 4 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ 0, 1 }, .{ -1, 4 } } } },
            .{ .tag = T.white_level, .value = .{ .shorts = &.{15000} } },
            .{ .tag = T.active_area, .value = .{ .longs = &.{ 1, 2, 9, 10 } } },
        },
    });
}

/// Decodes `bytes` through `iso` and checks the image is what `raw.load` reads.
fn expectSameAsLoad(iso: *Isolation, bytes: []const u8) !void {
    const gpa = testing.allocator;
    var want = try raw.load(gpa, testing.io, .init(bytes), null);
    defer want.deinit(gpa);
    var f: TmpFile = undefined;
    try f.init(bytes);
    defer f.deinit();

    var got = try iso.decode(gpa, testing.io, f.file, null);
    defer got.deinit(gpa);
    const g = got.image;
    try testing.expectEqualSlices(u16, want.pixels, g.pixels);
    try testing.expectEqualSlices(f32, want.black.levels, g.black.levels);
    try testing.expectEqualSlices(f32, want.black.delta_h, g.black.delta_h);
    try testing.expectEqualSlices(f32, want.black.delta_v, g.black.delta_v);
    try testing.expectEqual(want.black.rows, g.black.rows);
    try testing.expectEqual(want.black.columns, g.black.columns);
    try testing.expectEqual(want.cfa, g.cfa);
    try testing.expectEqual(want.white, g.white);
    try testing.expectEqual(want.active_area, g.active_area);
    try testing.expectEqual(want.crop, g.crop);
    try testing.expectEqualDeep(want.color, g.color);
    // Writable, and the writes stay here.
    got.image.pixels[0] +%= 1;
}

test "in process: files arrive as raw.load reads them" {
    const gpa = testing.allocator;
    var iso: Isolation = .init(.in_process);
    const orf = try orfFile(gpa);
    defer gpa.free(orf);
    try expectSameAsLoad(&iso, orf);
    const dng = try dngFile(gpa);
    defer gpa.free(dng);
    try expectSameAsLoad(&iso, dng);
}

fn serveThread(channel: Channel) void {
    helper.serve(testing.allocator, testing.io, channel) catch |err| std.debug.panic("helper: {t}", .{err});
}

test "through a helper on a socket: requests in turn, shared memory, then a clean end" {
    if (!system.sandbox.supported) return error.SkipZigTest;
    const gpa = testing.allocator;
    const ends = try Channel.pair();
    const thread = try std.Thread.spawn(.{}, serveThread, .{ends[1]});
    {
        defer ends[0].close();
        var iso: Isolation = .init(.{ .helper = ends[0] });
        const orf = try orfFile(gpa);
        defer gpa.free(orf);
        const dng = try dngFile(gpa);
        defer gpa.free(dng);
        try expectSameAsLoad(&iso, orf);
        // Counted once both ends have done one request (thread pools start lazily).
        const before = try quiescentDescriptors();
        const before_list: Descriptors = .take();
        try expectSameAsLoad(&iso, dng);
        try expectSameAsLoad(&iso, orf);
        try expectDescriptorsSettle(before, &before_list);

        // A failure arrives with its reason.
        var f: TmpFile = undefined;
        try f.init("not a raw file at all");
        var report: Isolation.Report = .{};
        try testing.expectError(error.Unsupported, iso.decode(gpa, testing.io, f.file, &report));
        f.deinit();
        try testing.expect(report.diagnostic.reason.len != 0);
        try expectDescriptorsSettle(before, &before_list);
    }
    // Closing our end ends the helper's loop.
    thread.join();
    ends[1].close();
}

test "in process: failures keep their status and reason" {
    const gpa = testing.allocator;
    var iso: Isolation = .init(.in_process);
    const orf = try orfFile(gpa);
    defer gpa.free(orf);

    var want: core.Diagnostic = .{ .reason = "" };
    const truncated = orf[0 .. orf.len - 100];
    try testing.expectError(error.InvalidData, raw.load(gpa, testing.io, .init(truncated), &want));

    var f: TmpFile = undefined;
    try f.init(truncated);
    defer f.deinit();
    var report: Isolation.Report = .{};
    try testing.expectError(error.InvalidData, iso.decode(gpa, testing.io, f.file, &report));
    try testing.expectEqualStrings(want.reason, report.diagnostic.reason);
    try testing.expectEqual(want.offset, report.diagnostic.offset);
    // The text is a copy, not the helper's memory.
    try testing.expect(report.diagnostic.reason.ptr != want.reason.ptr);
}

fn decodeInProcess(gpa: Allocator, bytes: []const u8) !void {
    var f: TmpFile = undefined;
    try f.init(bytes);
    defer f.deinit();
    var iso: Isolation = .init(.in_process);
    var d = try iso.decode(gpa, testing.io, f.file, null);
    d.deinit(gpa);
}

test "every allocation failure is clean, and reported as out of memory" {
    const gpa = testing.allocator;
    const dng = try dngFile(gpa);
    defer gpa.free(dng);
    try core.testing.expectAllocationFailureSafe(decodeInProcess, dng);
}

fn describeInProcess(gpa: Allocator, bytes: []const u8) !void {
    var f: TmpFile = undefined;
    try f.init(bytes);
    defer f.deinit();
    var iso: Isolation = .init(.in_process);
    for ([_]protocol.Describe{ .{}, .{ .json = true }, .{ .structure = true, .json = true } }) |o| {
        var doc = try iso.describe(gpa, testing.io, f.file, o, null);
        doc.deinit(gpa);
    }
}

test "every allocation failure while describing is clean" {
    const gpa = testing.allocator;
    const dng = try dngFile(gpa);
    defer gpa.free(dng);
    try core.testing.expectAllocationFailureSafe(describeInProcess, dng);
}

// --- A hostile helper: its answer is queued before the request is sent, so no thread is
// needed; what it sends is all that matters.

const Hostile = struct {
    ends: [2]Channel,
    iso: Isolation,
    file: TmpFile,

    fn init(h: *Hostile) !void {
        h.ends = try Channel.pair();
        h.iso = .init(.{ .helper = h.ends[0] });
        try h.file.init("x");
    }

    fn deinit(h: *Hostile) void {
        h.file.deinit();
        for (h.ends) |e| e.close();
    }

    /// Sends `reply` (and `fd`) from the helper's end, then decodes: must fail as the
    /// helper's fault with `reason`, and leave no descriptor open.
    fn expectRefused(h: *Hostile, reply: []const u8, fd: ?linux.fd_t, reason: []const u8) !void {
        return h.expectRefusedBy(.decode, reply, fd, reason);
    }

    const Ask = union(enum) { decode, describe: protocol.Describe, preview, small, picture };

    /// `expectRefused`, the request being `ask`.
    fn expectRefusedBy(h: *Hostile, ask: Ask, reply: []const u8, fd: ?linux.fd_t, reason: []const u8) !void {
        const before = openDescriptors();
        try h.ends[1].send(reply, fd);
        if (fd) |f| _ = linux.close(f);
        var report: Isolation.Report = .{};
        const gpa = testing.allocator;
        const io = testing.io;
        const f = h.file.file;
        switch (ask) {
            .decode => try testing.expectError(error.HelperFailed, h.iso.decode(gpa, io, f, &report)),
            .describe => |o| try testing.expectError(error.HelperFailed, h.iso.describe(gpa, io, f, o, &report)),
            .preview => try testing.expectError(error.HelperFailed, h.iso.preview(gpa, io, f, &report)),
            .small => try testing.expectError(error.HelperFailed, h.iso.small(gpa, io, f, &report)),
            .picture => try testing.expectError(error.HelperFailed, h.iso.picture(gpa, io, f, 0, &report)),
        }
        try testing.expectEqualStrings(reason, report.diagnostic.reason);
        // Drain the request it sent, closing the file descriptor that came with it.
        var buf: [protocol.Request.size + 1]u8 = undefined;
        const req = try h.ends[1].receive(&buf);
        _ = linux.close(req.fd.?);
        try testing.expectEqual(before - @intFromBool(fd != null), openDescriptors());
    }

    /// The id of the next request.
    fn id(h: *const Hostile) u32 {
        return h.iso.next_id;
    }
};

fn sealed(s: raw.SensorImage, size: usize) !linux.fd_t {
    var m: SharedMemory = try .create(size);
    errdefer m.deinit();
    if (size == protocol.Header.of(s).layout().?.size) protocol.writePayload(s, m.bytes);
    return m.seal();
}

fn sampleImage(px: []u16) raw.SensorImage {
    return .{ .width = 4, .height = 2, .pixels = px, .cfa = .bayer("RGGB"), .active_area = .sized(4, 2), .crop = .sized(4, 2) };
}

test "a hostile helper: every malformed answer is refused, nothing leaks" {
    if (!system.sandbox.supported) return error.SkipZigTest;
    var h: Hostile = undefined;
    try h.init();
    defer h.deinit();
    var px: [8]u16 = @splat(9);
    const s = sampleImage(&px);
    const size = protocol.Header.of(s).layout().?.size;

    // The image is fine, the id is not.
    try h.expectRefused(&Reply.encode(.{ .id = h.id() + 1, .status = .ok, .diagnostic = .{}, .image = .of(s) }), try sealed(s, size), "helper answered another request");

    // Another protocol version.
    var other = Reply.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .image = .of(s) });
    other[5] ^= 1;
    try h.expectRefused(&other, try sealed(s, size), "helper speaks another protocol version");

    // Garbage of the right size.
    var garbage: [Reply.size]u8 = @splat(0xff);
    @memcpy(garbage[0..8], other[0..8]);
    garbage[5] ^= 1;
    try h.expectRefused(&garbage, null, "helper sent a malformed reply");

    // A packet that is not a reply's size.
    try h.expectRefused("short", null, "helper sent a malformed reply");

    // Success without a payload, failure with one.
    try h.expectRefused(&Reply.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .image = .of(s) }), null, "helper reply and payload do not match");
    try h.expectRefused(&Reply.encode(.{ .id = h.id(), .status = .unsupported, .diagnostic = .{}, .image = .{} }), try sealed(s, size), "helper reply and payload do not match");

    // A payload that could still change under us, or of the wrong size.
    const open: SharedMemory = try .create(size);
    protocol.writePayload(s, open.bytes);
    SharedMemory.unmap(open.bytes);
    try h.expectRefused(&Reply.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .image = .of(s) }), open.fd, "helper payload not a sealed region of its size");
    try h.expectRefused(&Reply.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .image = .of(s) }), try sealed(s, size + 2), "helper payload not a sealed region of its size");

    // A payload that is not memory at all: the file it was asked to read.
    const file_fd = linux.fcntl(h.file.file.handle, linux.F.DUPFD_CLOEXEC, 0);
    try h.expectRefused(&Reply.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .image = .of(s) }), @intCast(file_fd), "helper payload not a sealed region of its size");

    // Sizes no image has.
    var huge: protocol.Header = .of(s);
    huge.width = 70_000;
    try h.expectRefused(&Reply.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .image = huge }), try sealed(s, size), "helper reply out of limits");

    // An image that breaks a promise: a crop outside the sensor.
    var bad: protocol.Header = .of(s);
    bad.crop = .{ .x = 3, .y = 0, .width = 4, .height = 2 };
    try h.expectRefused(&Reply.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .image = bad }), try sealed(s, size), "helper sent an invalid image");

    // A reason with terminal control codes.
    var wd: protocol.WireDiagnostic = .from(.{ .reason = "ok" });
    wd.reason[0] = 0x1b;
    try h.expectRefused(&Reply.encode(.{ .id = h.id(), .status = .invalid_data, .diagnostic = wd, .image = .{} }), null, "helper sent a malformed diagnostic");

    // A helper that refuses what it was sent.
    try h.expectRefused(&Reply.encode(.{ .id = h.id(), .status = .bad_request, .diagnostic = .from(.{ .reason = "malformed request" }), .image = .{} }), null, "malformed request");
}

test "a helper that is gone" {
    if (!system.sandbox.supported) return error.SkipZigTest;
    const ends = try Channel.pair();
    defer ends[0].close();
    ends[1].close();
    var iso: Isolation = .init(.{ .helper = ends[0] });
    var f: TmpFile = undefined;
    try f.init("x");
    defer f.deinit();
    var report: Isolation.Report = .{};
    try testing.expectError(error.HelperGone, iso.decode(testing.allocator, testing.io, f.file, &report));
    try testing.expectEqualStrings("helper gone", report.diagnostic.reason);
}

test "a helper sent a malformed request answers so, and keeps serving" {
    if (!system.sandbox.supported) return error.SkipZigTest;
    const gpa = testing.allocator;
    const ends = try Channel.pair();
    const thread = try std.Thread.spawn(.{}, serveThread, .{ends[1]});
    defer {
        ends[0].close();
        thread.join();
        ends[1].close();
    }
    var buf: [Reply.size + 1]u8 = undefined;
    for ([_][]const u8{ "nonsense", &protocol.Request.encode(.{ .id = 5, .kind = .decode }) }) |packet| {
        try ends[0].send(packet, null);
        const r = try ends[0].receive(&buf);
        try testing.expectEqual(null, r.fd);
        const reply = try Reply.decode(r.bytes);
        try testing.expectEqual(protocol.Status.bad_request, reply.status);
    }
    // Still serving.
    var iso: Isolation = .init(.{ .helper = ends[0] });
    const orf = try orfFile(gpa);
    defer gpa.free(orf);
    try expectSameAsLoad(&iso, orf);
}

/// How many descriptors this process has open.
fn openDescriptors() usize {
    var n: usize = 0;
    var fd: linux.fd_t = 0;
    while (fd < 1024) : (fd += 1) {
        if (linux.errno(linux.fcntl(fd, linux.F.GETFD, 0)) == .SUCCESS) n += 1;
    }
    return n;
}

/// The number of open descriptors once it stops changing (20 ms without a change, at most 2 s):
/// the baseline to compare with, taken when the helper has closed what it was done with.
fn quiescentDescriptors() !usize {
    var last = openDescriptors();
    var steady: usize = 0;
    for (0..1000) |_| {
        try std.Io.sleep(testing.io, .fromMilliseconds(2), .awake);
        const now = openDescriptors();
        steady = if (now == last) steady + 1 else 0;
        last = now;
        if (steady == 10) break;
    }
    return last;
}

/// The helper of a test may be a thread of this process: it closes its copies of the file and
/// of the payload after it has sent its reply, so the count of open descriptors settles a
/// moment after the reply arrives. Waits (up to 2 s) for it to be `before`; a leak does not
/// settle, and is reported with what is open.
fn expectDescriptorsSettle(before: usize, before_list: *const Descriptors) !void {
    for (0..400) |_| {
        if (before == openDescriptors()) return;
        try std.Io.sleep(testing.io, .fromMilliseconds(5), .awake);
    }
    const now: Descriptors = .take();
    before_list.report(&now);
    return error.DescriptorsLeaked;
}

/// What each open descriptor points to (as /proc says), for a report when the count moved.
const Descriptors = struct {
    target: [64][96]u8 = undefined,
    len: [64]usize = @splat(0),
    fds: [64]linux.fd_t = undefined,
    count: usize = 0,

    fn take() Descriptors {
        var d: Descriptors = .{};
        var fd: linux.fd_t = 0;
        while (fd < 1024 and d.count < d.fds.len) : (fd += 1) {
            if (linux.errno(linux.fcntl(fd, linux.F.GETFD, 0)) != .SUCCESS) continue;
            var buf: [32]u8 = undefined;
            const text = std.fmt.bufPrint(&buf, "/proc/self/fd/{d}", .{fd}) catch unreachable;
            buf[text.len] = 0;
            const path: [*:0]const u8 = @ptrCast(&buf);
            const n = linux.readlink(path, &d.target[d.count], d.target[d.count].len);
            d.len[d.count] = if (linux.errno(n) == .SUCCESS) n else 0;
            d.fds[d.count] = fd;
            d.count += 1;
        }
        return d;
    }

    fn name(d: *const Descriptors, i: usize) []const u8 {
        return d.target[i][0..d.len[i]];
    }

    /// Prints what is open in `now` and was not (or pointed elsewhere) in `before`, and the reverse.
    fn report(before: *const Descriptors, now: *const Descriptors) void {
        std.debug.print("open descriptors changed: {d} then {d}\n", .{ before.count, now.count });
        for ([2]struct { *const Descriptors, *const Descriptors, []const u8 }{ .{ now, before, "new" }, .{ before, now, "gone" } }) |pair| {
            for (0..pair[0].count) |i| {
                const same = for (0..pair[1].count) |j| {
                    if (pair[1].fds[j] == pair[0].fds[i] and std.mem.eql(u8, pair[1].name(j), pair[0].name(i))) break true;
                } else false;
                if (!same) std.debug.print("  {s}: fd {d} -> {s}\n", .{ pair[2], pair[0].fds[i], pair[0].name(i) });
            }
        }
    }
};

test "dump --preview: a read failure while looking is an error, not a smaller preview" {
    const gpa = testing.allocator;
    // IFD0 in the first block with a small JPEG; IFD1, after 70 KB, with the large one.
    const small = "\xff\xd8\xff\xc0\x00\x11\x08\x00\x10\x00\x10\x03\x01\x22\x00\x02\x11\x01\x03\x11\x01\xff\xd9";
    const large = raw.testing.om1.preview;
    var b: raw.testing.TiffBuilder = try .init(gpa, .little, false);
    defer b.deinit();
    const small_at = try b.blob(small);
    const ifd0 = try b.ifd(&.{
        .{ .tag = raw.Tiff.tag.jpeg_interchange_format, .value = .{ .longs = &.{@intCast(small_at)} } },
        .{ .tag = raw.Tiff.tag.jpeg_interchange_format_length, .value = .{ .longs = &.{small.len} } },
    });
    _ = try b.blob(&(@as([70_000]u8, @splat(0))));
    const large_at = try b.blob(large);
    const ifd1 = try b.ifd(&.{
        .{ .tag = raw.Tiff.tag.jpeg_interchange_format, .value = .{ .longs = &.{@intCast(large_at)} } },
        .{ .tag = raw.Tiff.tag.jpeg_interchange_format_length, .value = .{ .longs = &.{large.len} } },
    });
    b.setNext(ifd0, ifd1);
    b.setFirstIfd(ifd0);
    const bytes = try b.finish();
    defer gpa.free(bytes);

    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "f.tif", .data = bytes });
    for ([_]bool{ false, true }) |truncate| {
        const file = try tmp.dir.openFile(testing.io, "f.tif", .{ .mode = .read_write });
        defer file.close(testing.io);
        var paged: raw.PagedFile = try .init(gpa, testing.io, file);
        defer paged.deinit(gpa);
        const m = try raw.Metadata.read(paged.source(), null);
        if (truncate) {
            try file.setLength(testing.io, raw.PagedFile.block_size);
            try testing.expectError(error.ReadFailed, helper.largestPreview(m, &paged));
        } else {
            try testing.expectEqual(3200, (try helper.largestPreview(m, &paged)).?.width);
        }
    }
}

/// A sealed memfd holding `bytes`.
fn sealedBytes(bytes: []const u8) !linux.fd_t {
    var m: SharedMemory = try .create(bytes.len);
    errdefer m.deinit();
    @memcpy(m.bytes, bytes);
    return m.seal();
}

test "a hostile helper: documents and previews it makes up are refused" {
    if (!system.sandbox.supported) return error.SkipZigTest;
    var h: Hostile = undefined;
    try h.init();
    defer h.deinit();
    const D = protocol.DescribeReply;
    const V = protocol.PreviewReply;
    const text: Hostile.Ask = .{ .describe = .{} };
    const json: Hostile.Ask = .{ .describe = .{ .json = true } };

    // A terminal escape in the text.
    const evil = "Camera  \x1b]0;owned\x07\n";
    try h.expectRefusedBy(text, &D.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .len = evil.len }), try sealedBytes(evil), "helper sent an invalid document");
    // JSON that is not, or that hides a control character in an escape.
    const broken = "{\"a\":";
    try h.expectRefusedBy(json, &D.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .len = broken.len }), try sealedBytes(broken), "helper sent an invalid document");
    const escaped = "{\"a\":\"\\u001b[2J\"}";
    try h.expectRefusedBy(json, &D.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .len = escaped.len }), try sealedBytes(escaped), "helper sent an invalid document");
    // Lengths that do not hold.
    try h.expectRefusedBy(text, &D.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .len = 0 }), try sealedBytes("x"), "helper document out of limits");
    try h.expectRefusedBy(text, &D.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .len = 1 << 30 }), try sealedBytes("x"), "helper document out of limits");
    try h.expectRefusedBy(text, &D.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .len = 3 }), try sealedBytes("x\n"), "helper payload not a sealed region of its size");
    try h.expectRefusedBy(text, &D.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .len = 2 }), null, "helper reply and payload do not match");
    // A reply of another kind: longer than this kind's, or of its size but another magic.
    try h.expectRefusedBy(text, &Reply.encode(.{ .id = h.id(), .status = .unsupported, .diagnostic = .{}, .image = .{} }), null, "helper sent a malformed packet");
    var other = D.encode(.{ .id = h.id(), .status = .unsupported, .diagnostic = .{}, .len = 0 });
    other[3] = 'X';
    try h.expectRefusedBy(text, &other, null, "helper sent a malformed reply");

    // A preview past the end of the file ("x": one byte), or with a payload it never has.
    try h.expectRefusedBy(.preview, &V.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .preview = .{ .offset = 0, .length = 1 << 20, .width = 1, .height = 1 } }), null, "helper preview outside the file");
    try h.expectRefusedBy(.preview, &V.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .preview = .{ .offset = std.math.maxInt(u64), .length = 4, .width = 1, .height = 1 } }), null, "helper preview outside the file");
    try h.expectRefusedBy(.preview, &V.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .preview = null }), try sealedBytes("x"), "helper reply and payload do not match");
}

test "in process: a description and a preview are what the code writes and finds" {
    const gpa = testing.allocator;
    const orf = try raw.testing.omSystemOrf(gpa);
    defer gpa.free(orf);
    var f: TmpFile = undefined;
    try f.init(orf);
    defer f.deinit();
    var iso: Isolation = .init(.in_process);
    const m = try raw.Metadata.read(.init(orf), null);
    for ([_]protocol.Describe{ .{}, .{ .json = true }, .{ .structure = true }, .{ .structure = true, .json = true } }) |o| {
        var want: std.Io.Writer.Allocating = .init(gpa);
        defer want.deinit();
        try describe_.write(&want.writer, .{ .structure = o.structure, .json = o.json }, orf.len, m);
        var doc = try iso.describe(gpa, testing.io, f.file, o, null);
        defer doc.deinit(gpa);
        try testing.expectEqualStrings(want.written(), doc.bytes);
    }
    const p = (try iso.preview(gpa, testing.io, f.file, null)).?;
    try testing.expectEqual(raw.previews.find(m).largest().?, p);
    try testing.expectEqualSlices(u8, raw.testing.om1.preview, orf[@intCast(p.offset)..][0..@intCast(p.length)]);

    // A file that is no RAW keeps its reason.
    var other: TmpFile = undefined;
    try other.init("plain text");
    defer other.deinit();
    var report: Isolation.Report = .{};
    try testing.expectError(error.Unsupported, iso.describe(gpa, testing.io, other.file, .{}, &report));
    try testing.expect(report.diagnostic.reason.len != 0);
    try testing.expectError(error.Unsupported, iso.preview(gpa, testing.io, other.file, &report));
}

test "in process: a JPEG read small, from its file or from a RAW" {
    const gpa = testing.allocator;
    const w = 50;
    const h = 36;
    const px = try gpa.alloc(u8, w * h * 3);
    defer gpa.free(px);
    // Flat 8 × 8 tiles: each block's mean is its tile's colour.
    for (0..h) |y| for (0..w) |x| for (0..3) |c| {
        px[(y * w + x) * 3 + c] = @intCast(30 + ((y / 8) * 53 + (x / 8) * 29 + c * 71) % 190);
    };
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try codec.jpeg.encode(gpa, testing.io, &out.writer, .{ .width = w, .height = h, .channels = .rgb, .samples = .{ .@"8" = px } }, .{ .quality = 95, .band_pixels = 1024 });
    var f: TmpFile = undefined;
    try f.init(out.written());
    defer f.deinit();
    var iso: Isolation = .init(.in_process);
    var s = try iso.small(gpa, testing.io, f.file, null);
    defer s.deinit(gpa);
    try testing.expectEqual(@as(u32, 7), s.width);
    try testing.expectEqual(@as(u32, 5), s.height);
    for (0..s.height) |y| for (0..s.width) |x| for (0..3) |c| {
        const want: i32 = px[(y * 8 * w + x * 8) * 3 + c];
        try testing.expect(@abs(want - s.pixels[(y * s.width + x) * 3 + c]) <= 4);
    };

    // A RAW whose preview is a header without a scan; a file that is neither.
    const orf = try raw.testing.omSystemOrf(gpa);
    defer gpa.free(orf);
    var r: TmpFile = undefined;
    try r.init(orf);
    defer r.deinit();
    var report: Isolation.Report = .{};
    try testing.expectError(error.InvalidData, iso.small(gpa, testing.io, r.file, &report));
    try testing.expectEqualStrings("damaged JPEG", report.diagnostic.reason);
    var other: TmpFile = undefined;
    try other.init("plain text");
    defer other.deinit();
    try testing.expectError(error.Unsupported, iso.small(gpa, testing.io, other.file, &report));
    const bare = try dngFile(gpa);
    defer gpa.free(bare);
    var b: TmpFile = undefined;
    try b.init(bare);
    defer b.deinit();
    try testing.expectError(error.Unsupported, iso.small(gpa, testing.io, b.file, &report));
    try testing.expectEqualStrings("no JPEG embedded in the file", report.diagnostic.reason);
}

test "a hostile helper: small pictures it makes up are refused" {
    if (!system.sandbox.supported) return error.SkipZigTest;
    var h: Hostile = undefined;
    try h.init();
    defer h.deinit();
    const S = protocol.SmallReply;
    try h.expectRefusedBy(.small, &S.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .width = 0, .height = 4 }), try sealedBytes("x"), "helper picture out of limits");
    try h.expectRefusedBy(.small, &S.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .width = 1 << 20, .height = 1 << 20 }), try sealedBytes("x"), "helper picture out of limits");
    try h.expectRefusedBy(.small, &S.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .width = 2, .height = 2 }), try sealedBytes("abcdefghijk"), "helper payload not a sealed region of its size");
    try h.expectRefusedBy(.small, &S.encode(.{ .id = h.id(), .status = .ok, .diagnostic = .{}, .width = 2, .height = 2 }), null, "helper reply and payload do not match");
    try h.expectRefusedBy(.small, &S.encode(.{ .id = h.id(), .status = .unsupported, .diagnostic = .{}, .width = 2, .height = 2 }), null, "helper sent a malformed reply");
}

test "a hostile helper: pictures it makes up are refused" {
    if (!system.sandbox.supported) return error.SkipZigTest;
    var h: Hostile = undefined;
    try h.init();
    defer h.deinit();
    const P = protocol.PictureReply;
    const ok: P.Fields = .{ .id = 0, .status = .ok, .diagnostic = .{}, .width = 2, .height = 2, .full_width = 4, .full_height = 4 };
    const Case = struct { width: u32 = 2, full: u32 = 4, status: protocol.Status = .ok, bytes: ?[]const u8 = "x", why: []const u8 };
    for ([_]Case{
        .{ .width = 0, .why = "helper picture out of limits" },
        .{ .width = 5, .why = "helper picture out of limits" },
        .{ .full = 1 << 30, .why = "helper picture out of limits" },
        .{ .bytes = "abcdefghijk", .why = "helper payload not a sealed region of its size" },
        .{ .bytes = null, .why = "helper reply and payload do not match" },
        .{ .status = .unsupported, .bytes = null, .why = "helper sent a malformed reply" },
    }) |c| {
        var r = ok;
        r.id = h.id();
        r.width = c.width;
        r.full_width = c.full;
        r.status = c.status;
        try h.expectRefusedBy(.picture, &P.encode(r), if (c.bytes) |b| try sealedBytes(b) else null, c.why);
    }
}
