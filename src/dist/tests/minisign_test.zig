const std = @import("std");
const core = @import("bz_core");
const minisign = @import("../minisign.zig");
const sums = @import("../sums.zig");
const testing = std.testing;

// Written by minisign 0.12 (`-G`, password "test password"; `-S -t ...` on `message`).
const public_file =
    \\untrusted comment: minisign public key BBA3B4E08F4CB0E8
    \\RWTosEyP4LSjuxf9hTx6j5Ug8tya6duPrF4JCmnzZb9bdP0L9/ls/Dgo
    \\
;
const secret_file =
    \\untrusted comment: minisign encrypted secret key
    \\RWRTY0IySy5hFfb/GRG2TOJY21Vo/4hhdFIuanh+K4zQgZVCcbAAAAACAAAAAAAAAEAAAAAAn9Z+rq5L2R/KWCJ6FltG3Xh6IjapNE8AiRqytAj0Cn06Ke++zcHmUCNaMSnd6ywZlnz3l+UEmYqpcR6bMEbdUIiRU3SwUARHsaZmCJ2Y2jIN9PGOy4hSX2uFi0D9DCt2rZXvP9GXK+U=
    \\
;
const signature_file = "untrusted comment: signature from minisign secret key\n" ++
    "RUTosEyP4LSju89oyAIFv7H8DED9DnCIOlPm9ILchLpDLEm4VPR1+kVdwmOh3D+QlA4QtdQ/OXo+MSSmFLwcO0n1HSuQS+g1+A4=\n" ++
    "trusted comment: timestamp:1700000000\tfile:msg.txt\n" ++
    "p18Ycuy/JuUbyd7AQcksrYfhYS8+M6HTXD32vo9PdSqw8aFwIPW1BgEg4wXLodzlD2mWMsHovnn8vJKdwxPIBg==\n";
const message = "hello bayerz\n";

test "minisign's own signature checks out, and nothing else does" {
    const key = try minisign.PublicKey.fromFile(public_file);
    const sig = try minisign.Signature.fromFile(signature_file);
    try sig.verify(key, message);
    try std.testing.expectEqualStrings("timestamp:1700000000\tfile:msg.txt", sig.trusted_comment);
    try std.testing.expectError(error.BadSignature, sig.verify(key, "hello bayerz!\n"));

    // A changed trusted comment breaks the global signature.
    var tampered = sig;
    tampered.trusted_comment = "timestamp:1700000000\tfile:other.txt";
    try std.testing.expectError(error.BadSignature, tampered.verify(key, message));

    var other = key;
    other.id[0] ^= 1;
    try std.testing.expectError(error.WrongKey, sig.verify(other, message));
    other = key;
    other.key[5] ^= 1;
    try std.testing.expectError(error.BadSignature, sig.verify(other, message));
}

test "a public key reads from its file or its one line, and writes back the same" {
    const key = try minisign.PublicKey.fromFile(public_file);
    try std.testing.expectEqual(key, try minisign.PublicKey.fromBase64("RWTosEyP4LSjuxf9hTx6j5Ug8tya6duPrF4JCmnzZb9bdP0L9/ls/Dgo"));
    var buf: [256]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try key.writeFile(&w);
    try std.testing.expectEqualStrings(public_file, w.buffered());
}

test "signature files out of shape are refused" {
    const bad = [_][]const u8{
        "",
        signature_file[0 .. signature_file.len - 10],
        "untrusted comment: x\nRUTo\ntrusted comment: t\nAAAA\n",
        signature_file ++ "extra\n",
        // Legacy, not prehashed.
        "untrusted comment: s\nRWTosEyP4LSju89oyAIFv7H8DED9DnCIOlPm9ILchLpDLEm4VPR1+kVdwmOh3D+QlA4QtdQ/OXo+MSSmFLwcO0n1HSuQS+g1+A4=\n" ++
            "trusted comment: t\np18Ycuy/JuUbyd7AQcksrYfhYS8+M6HTXD32vo9PdSqw8aFwIPW1BgEg4wXLodzlD2mWMsHovnn8vJKdwxPIBg==\n",
    };
    for (bad) |text| {
        if (minisign.Signature.fromFile(text)) |_| return error.TestUnexpectedResult else |_| {}
    }
    // Windows line ends are fine.
    var crlf: [512]u8 = undefined;
    var w: std.Io.Writer = .fixed(&crlf);
    var it = std.mem.splitScalar(u8, signature_file[0 .. signature_file.len - 1], '\n');
    while (it.next()) |line| try w.print("{s}\r\n", .{line});
    try (try minisign.Signature.fromFile(w.buffered())).verify(try minisign.PublicKey.fromFile(public_file), message);
}

test "minisign's encrypted secret key opens with its password and signs what minisign checks" {
    // scrypt at minisign's cost: a gigabyte for a second.
    const gpa = std.testing.allocator;
    try std.testing.expectError(error.WrongPassword, minisign.SecretKey.fromFile(gpa, secret_file, "wrong"));
    const sk = try minisign.SecretKey.fromFile(gpa, secret_file, "test password");
    const key = try minisign.PublicKey.fromFile(public_file);
    try std.testing.expectEqual(key, sk.publicKey());
    var buf: [1024]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try sk.sign("another file", "signature from bayerz", "file:x", &w);
    try (try minisign.Signature.fromFile(w.buffered())).verify(key, "another file");
}

test "a key written and read back is the same key; the password is needed" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    const sk = minisign.SecretKey.generate(io);
    var buf: [512]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try sk.writeFile(gpa, io, "pw", .cheap, &w);
    const back = try minisign.SecretKey.fromFile(gpa, w.buffered(), "pw");
    try std.testing.expectEqual(sk.id, back.id);
    try std.testing.expectEqual(sk.pair.secret_key.toBytes(), back.pair.secret_key.toBytes());
    try std.testing.expectError(error.WrongPassword, minisign.SecretKey.fromFile(gpa, w.buffered(), "pW"));
    // Comments with a line break would forge lines.
    var sig_buf: [1024]u8 = undefined;
    var sw: std.Io.Writer = .fixed(&sig_buf);
    try std.testing.expectError(error.Malformed, sk.sign("m", "a\ntrusted comment: x", "t", &sw));
}

test "a secret key file asking for more scrypt than minisign's is refused before any work" {
    // The same key with its memory limit raised to 2 GiB.
    var raw: [158]u8 = undefined;
    try std.base64.standard.Decoder.decode(&raw, "RWRTY0IySy5hFfb/GRG2TOJY21Vo/4hhdFIuanh+K4zQgZVCcbAAAAACAAAAAAAAAEAAAAAAn9Z+rq5L2R/KWCJ6FltG3Xh6IjapNE8AiRqytAj0Cn06Ke++zcHmUCNaMSnd6ywZlnz3l+UEmYqpcR6bMEbdUIiRU3SwUARHsaZmCJ2Y2jIN9PGOy4hSX2uFi0D9DCt2rZXvP9GXK+U=");
    std.mem.writeInt(u64, raw[46..54], 2 << 30, .little);
    var line: [212]u8 = undefined;
    const encoded = std.base64.standard.Encoder.encode(&line, &raw);
    var file_buf: [256]u8 = undefined;
    const f = try std.fmt.bufPrint(&file_buf, "untrusted comment: k\n{s}\n", .{encoded});
    try std.testing.expectError(error.Unsupported, minisign.SecretKey.fromFile(std.testing.allocator, f, "test password"));
}

fn parseAll(_: std.mem.Allocator, bytes: []const u8) !void {
    if (minisign.Signature.fromFile(bytes)) |sig| {
        sig.verify(try minisign.PublicKey.fromFile(public_file), bytes) catch {};
    } else |_| {}
    _ = minisign.PublicKey.fromFile(bytes) catch {};
    _ = sums.find(bytes, "a") catch {};
}

test "fuzz: signature, public key and sums readers" {
    try core.testing.fuzzParser(parseAll, &.{ signature_file, public_file, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  a\n" });
}

/// Checks that every block comes back zeroed.
const ExpectWiped = struct {
    frees: usize = 0,
    dirty: usize = 0,

    fn allocator(e: *ExpectWiped) std.mem.Allocator {
        return .{ .ptr = e, .vtable = &.{ .alloc = alloc, .resize = std.mem.Allocator.noResize, .remap = std.mem.Allocator.noRemap, .free = free } };
    }

    fn alloc(_: *anyopaque, len: usize, a: std.mem.Alignment, ra: usize) ?[*]u8 {
        return testing.allocator.rawAlloc(len, a, ra);
    }

    fn free(ctx: *anyopaque, memory: []u8, a: std.mem.Alignment, ra: usize) void {
        const e: *ExpectWiped = @ptrCast(@alignCast(ctx));
        e.frees += 1;
        if (std.mem.indexOfNone(u8, memory, &.{0}) != null) e.dirty += 1;
        testing.allocator.rawFree(memory, a, ra);
    }
};

test "what scrypt frees is wiped first" {
    var check: ExpectWiped = .{};
    var wiping: minisign.Wiping = .{ .parent = check.allocator() };
    const a = wiping.allocator();
    const buf = try a.alloc(u8, 64);
    @memset(buf, 0xAA);
    try testing.expect(!a.resize(buf, 16)); // a shrink would hand back the tail unwiped
    a.free(buf);
    // A real derivation, at a small cost.
    var out: [32]u8 = undefined;
    try std.crypto.pwhash.scrypt.kdf(a, &out, "password", "salt", .{ .ln = 4, .r = 8, .p = 1 });
    try testing.expect(check.frees >= 2);
    try testing.expectEqual(@as(usize, 0), check.dirty);
}
