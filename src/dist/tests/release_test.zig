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
    try testing.expectError(error.NoArchive, release.latest(two, sig_two, sk.publicKey(), "linux-x86_64-v3"));

    const bad = "not a line\n";
    const sig_bad = try t.sign(gpa, sk, bad);
    defer gpa.free(sig_bad);
    try testing.expectError(error.Malformed, release.latest(bad, sig_bad, sk.publicKey(), "linux-x86_64-v3"));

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
