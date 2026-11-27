const std = @import("std");
const core = @import("bz_core");
const release = @import("../release.zig");
const t = @import("../testing.zig");
const testing = std.testing;
const gpa = testing.allocator;

test "versions: strict X.Y.Z, compared part by part" {
    const v = try release.Version.parse("0.12.3");
    try testing.expectEqual(release.Version{ .major = 0, .minor = 12, .patch = 3 }, v);
    for ([_][]const u8{ "", "1", "1.2", "1.2.3.4", "01.2.3", "1.2.-3", "1.2.3 ", "1..3", "a.b.c", "1234567890.0.0", "+1.2.3" }) |bad| {
        try testing.expectError(error.Malformed, release.Version.parse(bad));
    }
    try testing.expectEqual(std.math.Order.lt, v.order(try .parse("0.13.0")));
    try testing.expectEqual(std.math.Order.gt, v.order(try .parse("0.12.2")));
    try testing.expectEqual(std.math.Order.gt, v.order(try .parse("0.9.9")));
    try testing.expectEqual(std.math.Order.eq, v.order(try .parse("0.12.3")));
    var buf: [32]u8 = undefined;
    try testing.expectEqualStrings("0.12.3", try std.fmt.bufPrint(&buf, "{f}", .{v}));
}

fn sumsOf(lines: []const [2][]const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    for (lines) |l| try t.sumLine(&out.writer, l[0], l[1]);
    return out.toOwnedSlice();
}

test "the latest archive is read only from a SHA256SUMS signed by the key" {
    const sk = t.key(testing.io);
    const text = try sumsOf(&.{
        .{ "bayerz-0.7.0-linux-x86_64-v3.tar.gz", "v3" },
        .{ "bayerz-0.7.0-linux-x86_64-v2.tar.gz", "v2" },
    });
    defer gpa.free(text);
    const sig = try t.sign(gpa, sk, text);
    defer gpa.free(sig);

    const a = try release.latest(text, sig, sk.publicKey(), "linux-x86_64-v2");
    try testing.expectEqualStrings("bayerz-0.7.0-linux-x86_64-v2.tar.gz", a.name);
    try testing.expectEqualStrings("bayerz-0.7.0-linux-x86_64-v2", a.root());
    try testing.expectEqual(release.Version{ .major = 0, .minor = 7, .patch = 0 }, a.version);
    var want: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash("v2", &want, .{});
    try testing.expectEqual(want, a.digest);

    // Another key, a changed file, a platform not listed.
    try testing.expectError(error.WrongKey, release.latest(text, sig, t.key(testing.io).publicKey(), "linux-x86_64-v2"));
    const changed = try gpa.dupe(u8, text);
    defer gpa.free(changed);
    changed[0] ^= 1;
    try testing.expectError(error.BadSignature, release.latest(changed, sig, sk.publicKey(), "linux-x86_64-v2"));
    try testing.expectError(error.NoArchive, release.latest(text, sig, sk.publicKey(), "linux-aarch64"));
    try testing.expectError(error.NoArchive, release.latest(text, sig, sk.publicKey(), "x86_64-v2"));
}

test "a signed SHA256SUMS with two archives for the platform, or a bad line, is refused" {
    const sk = t.key(testing.io);
    const two = try sumsOf(&.{
        .{ "bayerz-0.7.0-linux-x86_64-v3.tar.gz", "a" },
        .{ "bayerz-0.7.1-linux-x86_64-v3.tar.gz", "b" },
    });
    defer gpa.free(two);
    const sig_two = try t.sign(gpa, sk, two);
    defer gpa.free(sig_two);
    try testing.expectError(error.TwoArchives, release.latest(two, sig_two, sk.publicKey(), "linux-x86_64-v3"));

    const bad = "not a line\n";
    const sig_bad = try t.sign(gpa, sk, bad);
    defer gpa.free(sig_bad);
    try testing.expectError(error.SumsMalformed, release.latest(bad, sig_bad, sk.publicKey(), "linux-x86_64-v3"));

    // Names that only look like an archive for the platform.
    const odd = try sumsOf(&.{
        .{ "bayerz-0.7-linux-x86_64-v3.tar.gz", "a" },
        .{ "bayerz--linux-x86_64-v3.tar.gz", "a" },
        .{ "xbayerz-0.7.0-linux-x86_64-v3.tar.gz", "a" },
        .{ "bayerz-0.7.0-linux-x86_64-v3.tar", "a" },
        .{ "bayerz-0.7.0linux-x86_64-v3.tar.gz", "a" },
    });
    defer gpa.free(odd);
    const sig_odd = try t.sign(gpa, sk, odd);
    defer gpa.free(sig_odd);
    try testing.expectError(error.NoArchive, release.latest(odd, sig_odd, sk.publicKey(), "linux-x86_64-v3"));
}

test "an archive unpacks to its three programs" {
    const bytes = try t.releaseArchive(gpa, "bayerz-0.7.0-p", "BAYERZ", "DECODE");
    defer gpa.free(bytes);
    var p = try release.unpack(gpa, bytes, "bayerz-0.7.0-p");
    defer p.deinit(gpa);
    try testing.expectEqualStrings("BAYERZ", p.bayerz);
    try testing.expectEqualStrings("DECODE", p.decode);
    try testing.expectEqualStrings("AGPL-3.0-or-later\n", p.license);
    try testing.expectError(error.UnexpectedEntry, release.unpack(gpa, bytes, "bayerz-0.7.1-p"));
}

test "an archive with anything but the folder and its three files is refused" {
    const r = "r";
    const cases = [_][]const t.Entry{
        // Missing LICENSE.
        &.{ .{ .name = r, .kind = .directory }, .{ .name = "r/bayerz" }, .{ .name = "r/bayerz-decode" } },
        // A fourth file.
        &.{ .{ .name = "r/bayerz" }, .{ .name = "r/bayerz-decode" }, .{ .name = "r/LICENSE" }, .{ .name = "r/extra" } },
        // A file twice.
        &.{ .{ .name = "r/bayerz" }, .{ .name = "r/bayerz" }, .{ .name = "r/bayerz-decode" }, .{ .name = "r/LICENSE" } },
        // A link in place of a program.
        &.{ .{ .name = "r/bayerz", .kind = .symlink, .data = "/bin/sh" }, .{ .name = "r/bayerz-decode" }, .{ .name = "r/LICENSE" } },
        // Out of the folder.
        &.{ .{ .name = "r/../bayerz" }, .{ .name = "r/bayerz-decode" }, .{ .name = "r/LICENSE" } },
        &.{ .{ .name = "bayerz" }, .{ .name = "r/bayerz-decode" }, .{ .name = "r/LICENSE" } },
        &.{ .{ .name = "rr/bayerz" }, .{ .name = "r/bayerz-decode" }, .{ .name = "r/LICENSE" } },
        // Another folder.
        &.{ .{ .name = "r/sub", .kind = .directory }, .{ .name = "r/bayerz" }, .{ .name = "r/bayerz-decode" }, .{ .name = "r/LICENSE" } },
    };
    for (cases) |entries| {
        const bytes = try t.archive(gpa, entries);
        defer gpa.free(bytes);
        try testing.expectError(error.UnexpectedEntry, release.unpack(gpa, bytes, r));
    }
    // Without the folder entry the files alone are enough.
    const plain = try t.archive(gpa, &.{ .{ .name = "r/bayerz" }, .{ .name = "r/bayerz-decode" }, .{ .name = "r/LICENSE" } });
    defer gpa.free(plain);
    var p = try release.unpack(gpa, plain, r);
    p.deinit(gpa);
}

test "damaged archives are refused" {
    const bytes = try t.releaseArchive(gpa, "r", "BAYERZ", "DECODE");
    defer gpa.free(bytes);
    try testing.expectError(error.Malformed, release.unpack(gpa, "", "r"));
    try testing.expectError(error.Malformed, release.unpack(gpa, "not gzip at all", "r"));
    try testing.expectError(error.Malformed, release.unpack(gpa, bytes[0 .. bytes.len - 12], "r"));
    try testing.expectError(error.Malformed, release.unpack(gpa, bytes[0 .. bytes.len / 2], "r"));
}

/// Counts the most bytes held at once.
const Peak = struct {
    now: usize = 0,
    most: usize = 0,

    fn allocator(p: *Peak) std.mem.Allocator {
        return .{ .ptr = p, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = std.mem.Allocator.noRemap, .free = free } };
    }

    fn alloc(ctx: *anyopaque, len: usize, a: std.mem.Alignment, ra: usize) ?[*]u8 {
        const p: *Peak = @ptrCast(@alignCast(ctx));
        const m = gpa.rawAlloc(len, a, ra) orelse return null;
        p.now += len;
        p.most = @max(p.most, p.now);
        return m;
    }

    fn resize(ctx: *anyopaque, memory: []u8, a: std.mem.Alignment, new_len: usize, ra: usize) bool {
        const p: *Peak = @ptrCast(@alignCast(ctx));
        if (!gpa.rawResize(memory, a, new_len, ra)) return false;
        p.now = p.now - memory.len + new_len;
        p.most = @max(p.most, p.now);
        return true;
    }

    fn free(ctx: *anyopaque, memory: []u8, a: std.mem.Alignment, ra: usize) void {
        const p: *Peak = @ptrCast(@alignCast(ctx));
        p.now -= memory.len;
        gpa.rawFree(memory, a, ra);
    }
};

test "a header that claims a large file does not make room for it before the bytes come" {
    var tar_bytes: std.Io.Writer.Allocating = .init(gpa);
    defer tar_bytes.deinit();
    var tar: std.tar.Writer = .{ .underlying_writer = &tar_bytes.writer };
    try tar.writeFileBytes("r/bayerz", "0123456789", .{ .mode = 0o755 });
    try tar.finishPedantically();
    // The size field says 200 MiB; the checksum is made again so the header is accepted.
    const h = tar_bytes.written()[0..512];
    _ = try std.fmt.bufPrint(h[124..136], "{o:0>11}\x00", .{200 << 20});
    @memset(h[148..156], ' ');
    var sum: u32 = 0;
    for (h) |c| sum += c;
    _ = try std.fmt.bufPrint(h[148..156], "{o:0>6}\x00 ", .{sum});
    const bytes = try t.gzip(gpa, tar_bytes.written());
    defer gpa.free(bytes);

    var peak: Peak = .{};
    try testing.expectError(error.Malformed, release.unpack(peak.allocator(), bytes, "r"));
    try testing.expect(peak.most < 4 << 20);
}

fn unpackAny(a: std.mem.Allocator, bytes: []const u8) !void {
    var p = try release.unpack(a, bytes, "r");
    p.deinit(a);
}

test "unpacking survives every allocation failure" {
    const bytes = try t.releaseArchive(gpa, "r", "BAYERZ", "DECODE");
    defer gpa.free(bytes);
    try core.testing.expectAllocationFailureSafe(unpackAny, bytes);
}

test "fuzz: release archives" {
    const bytes = try t.releaseArchive(gpa, "r", "BAYERZ", "DECODE");
    defer gpa.free(bytes);
    try core.testing.fuzzParser(unpackAny, &.{bytes});
}
