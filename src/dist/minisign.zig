//! minisign's formats: public keys, signatures and secret keys, so that anyone can check a
//! release with the standard tool, and Bayerz can check what it downloads. Only prehashed
//! signatures ("ED": Ed25519 over the file's BLAKE2b-512) are made and accepted.

const std = @import("std");
const Ed25519 = std.crypto.sign.Ed25519;
const Blake2b512 = std.crypto.hash.blake2.Blake2b512;
const Blake2b256 = std.crypto.hash.blake2.Blake2b256;
const base64 = std.base64.standard;

pub const Error = error{
    /// Not laid out as minisign writes it.
    Malformed,
    /// A signature algorithm other than prehashed Ed25519, or a key or checksum kind not known.
    Unsupported,
    /// Made by another key than the one given.
    WrongKey,
    /// The signature, or the one over its trusted comment, does not check out.
    BadSignature,
};

/// The longest comment minisign writes or reads.
pub const max_comment = 1024;
/// A signature file can be no longer than its four lines at their longest.
pub const max_signature_file = 2 * (max_comment + 32) + 2 * 128;

const untrusted_prefix = "untrusted comment: ";
const trusted_prefix = "trusted comment: ";

pub const KeyId = [8]u8;

pub const PublicKey = struct {
    id: KeyId,
    key: [32]u8,

    const encoded_len = 2 + 8 + 32;

    /// The key as one line of base64, as `minisign -P` takes it.
    pub fn fromBase64(text: []const u8) Error!PublicKey {
        var raw: [encoded_len]u8 = undefined;
        try decodeExact(&raw, std.mem.trim(u8, text, " \t\r\n"));
        if (!std.mem.eql(u8, raw[0..2], "Ed")) return error.Unsupported;
        return .{ .id = raw[2..10].*, .key = raw[10..42].* };
    }

    /// A public key file: an untrusted comment, then the key.
    pub fn fromFile(text: []const u8) Error!PublicKey {
        var lines = Lines.init(text);
        _ = try lines.prefixed(untrusted_prefix);
        const key = try fromBase64(try lines.next());
        try lines.end();
        return key;
    }

    pub fn toBase64(pk: PublicKey) [base64.Encoder.calcSize(encoded_len)]u8 {
        var out: [base64.Encoder.calcSize(encoded_len)]u8 = undefined;
        _ = base64.Encoder.encode(&out, &(("Ed".* ++ pk.id) ++ pk.key));
        return out;
    }

    pub fn writeFile(pk: PublicKey, out: *std.Io.Writer) std.Io.Writer.Error!void {
        try out.print(untrusted_prefix ++ "minisign public key {X}\n{s}\n", .{ std.mem.readInt(u64, &pk.id, .little), &pk.toBase64() });
    }
};

pub const Signature = struct {
    id: KeyId,
    signature: [64]u8,
    /// Points into the text it was read from.
    trusted_comment: []const u8,
    global_signature: [64]u8,

    /// A `.minisig` file: untrusted comment, signature, trusted comment, global signature.
    pub fn fromFile(text: []const u8) Error!Signature {
        if (text.len > max_signature_file) return error.Malformed;
        var lines = Lines.init(text);
        if ((try lines.prefixed(untrusted_prefix)).len > max_comment) return error.Malformed;
        var raw: [2 + 8 + 64]u8 = undefined;
        try decodeExact(&raw, try lines.next());
        if (!std.mem.eql(u8, raw[0..2], "ED")) return error.Unsupported;
        const trusted = try lines.prefixed(trusted_prefix);
        if (trusted.len > max_comment) return error.Malformed;
        var global: [64]u8 = undefined;
        try decodeExact(&global, try lines.next());
        try lines.end();
        return .{ .id = raw[2..10].*, .signature = raw[10..74].*, .trusted_comment = trusted, .global_signature = global };
    }

    /// Checks `message` and the trusted comment against `key`: both signatures must hold.
    pub fn verify(sig: Signature, key: PublicKey, message: []const u8) Error!void {
        if (!std.mem.eql(u8, &sig.id, &key.id)) return error.WrongKey;
        const pk = Ed25519.PublicKey.fromBytes(key.key) catch return error.BadSignature;
        var digest: [Blake2b512.digest_length]u8 = undefined;
        Blake2b512.hash(message, &digest, .{});
        Ed25519.Signature.fromBytes(sig.signature).verify(&digest, pk) catch return error.BadSignature;
        var v = Ed25519.Signature.fromBytes(sig.global_signature).verifier(pk) catch return error.BadSignature;
        v.update(&sig.signature);
        v.update(sig.trusted_comment);
        v.verify() catch return error.BadSignature;
    }
};

pub const SecretKey = struct {
    id: KeyId,
    pair: Ed25519.KeyPair,

    /// What scrypt costs to open a key (libsodium's limits).
    pub const Cost = struct {
        ops: u64,
        mem: u64,

        /// minisign's own: 2^20 rounds, 1 GiB.
        pub const minisign: Cost = .{ .ops = 33554432, .mem = 1073741824 };
        /// For tests only.
        pub const cheap: Cost = .{ .ops = 32768, .mem = 1 << 20 };
    };

    const encoded_len = 2 + 2 + 2 + 32 + 8 + 8 + 104;
    const Kdf = enum { none, scrypt };

    pub fn generate(io: std.Io) SecretKey {
        var id: KeyId = undefined;
        io.random(&id);
        return .{ .id = id, .pair = .generate(io) };
    }

    pub fn publicKey(sk: SecretKey) PublicKey {
        return .{ .id = sk.id, .key = sk.pair.public_key.toBytes() };
    }

    /// A secret key file, opened with `password` (ignored for a key minisign wrote unencrypted).
    /// scrypt takes a gigabyte from `gpa` for a moment.
    pub fn fromFile(gpa: std.mem.Allocator, text: []const u8, password: []const u8) (Error || error{ OutOfMemory, WrongPassword })!SecretKey {
        var lines = Lines.init(text);
        _ = try lines.prefixed(untrusted_prefix);
        var raw: [encoded_len]u8 = undefined;
        defer std.crypto.secureZero(u8, &raw);
        try decodeExact(&raw, try lines.next());
        try lines.end();
        if (!std.mem.eql(u8, raw[0..2], "Ed") or !std.mem.eql(u8, raw[4..6], "B2")) return error.Unsupported;
        const kdf: Kdf = if (std.mem.eql(u8, raw[2..4], "Sc")) .scrypt else if (std.mem.eql(u8, raw[2..4], "\x00\x00")) .none else return error.Unsupported;
        const salt = raw[6..38];
        const ops = std.mem.readInt(u64, raw[38..46], .little);
        const mem = std.mem.readInt(u64, raw[46..54], .little);
        const secret = raw[54..158];
        if (kdf == .scrypt) {
            // A file cannot make us spend more than minisign's own cost.
            if (ops > Cost.minisign.ops or mem > Cost.minisign.mem) return error.Unsupported;
            var stream: [104]u8 = undefined;
            defer std.crypto.secureZero(u8, &stream);
            try derive(gpa, &stream, password, salt, ops, mem);
            for (secret, stream) |*s, k| s.* ^= k;
        }
        const id = secret[0..8].*;
        var check: [32]u8 = undefined;
        checksum(&check, raw[0..2], &id, secret[8..72]);
        if (!std.crypto.timing_safe.eql([32]u8, check, secret[72..104].*)) return if (kdf == .scrypt) error.WrongPassword else error.Malformed;
        const key = Ed25519.SecretKey.fromBytes(secret[8..72].*) catch return error.Malformed;
        const pair = Ed25519.KeyPair.fromSecretKey(key) catch return error.Malformed;
        return .{ .id = id, .pair = pair };
    }

    /// Writes the key encrypted with `password`, as `minisign -G` does (`cost` `.minisign`).
    pub fn writeFile(sk: SecretKey, gpa: std.mem.Allocator, io: std.Io, password: []const u8, cost: Cost, out: *std.Io.Writer) (std.Io.Writer.Error || error{ OutOfMemory, Unsupported })!void {
        var raw: [encoded_len]u8 = undefined;
        defer std.crypto.secureZero(u8, &raw);
        raw[0..6].* = "EdScB2".*;
        io.random(raw[6..38]);
        std.mem.writeInt(u64, raw[38..46], cost.ops, .little);
        std.mem.writeInt(u64, raw[46..54], cost.mem, .little);
        const secret = raw[54..158];
        secret[0..8].* = sk.id;
        secret[8..72].* = sk.pair.secret_key.toBytes();
        checksum(secret[72..104], raw[0..2], &sk.id, secret[8..72]);
        var stream: [104]u8 = undefined;
        defer std.crypto.secureZero(u8, &stream);
        try derive(gpa, &stream, password, raw[6..38], cost.ops, cost.mem);
        for (secret, stream) |*s, k| s.* ^= k;
        var text: [base64.Encoder.calcSize(encoded_len)]u8 = undefined;
        defer std.crypto.secureZero(u8, &text);
        try out.print(untrusted_prefix ++ "minisign encrypted secret key\n{s}\n", .{base64.Encoder.encode(&text, &raw)});
    }

    /// Writes the `.minisig` of `message`. The comments must hold no line break.
    pub fn sign(sk: SecretKey, message: []const u8, untrusted_comment: []const u8, trusted_comment: []const u8, out: *std.Io.Writer) (std.Io.Writer.Error || error{Malformed})!void {
        for ([_][]const u8{ untrusted_comment, trusted_comment }) |c| {
            if (c.len > max_comment or std.mem.indexOfAny(u8, c, "\r\n") != null) return error.Malformed;
        }
        var digest: [Blake2b512.digest_length]u8 = undefined;
        Blake2b512.hash(message, &digest, .{});
        const signature = (sk.pair.sign(&digest, null) catch return error.Malformed).toBytes();
        var signed: [64 + max_comment]u8 = undefined;
        signed[0..64].* = signature;
        @memcpy(signed[64..][0..trusted_comment.len], trusted_comment);
        const global = (sk.pair.sign(signed[0 .. 64 + trusted_comment.len], null) catch return error.Malformed).toBytes();
        var line: [base64.Encoder.calcSize(74)]u8 = undefined;
        var global_line: [base64.Encoder.calcSize(64)]u8 = undefined;
        try out.print(untrusted_prefix ++ "{s}\n{s}\n" ++ trusted_prefix ++ "{s}\n{s}\n", .{
            untrusted_comment,
            base64.Encoder.encode(&line, &(("ED".* ++ sk.id) ++ signature)),
            trusted_comment,
            base64.Encoder.encode(&global_line, &global),
        });
    }
};

fn checksum(out: *[32]u8, alg: *const [2]u8, id: *const KeyId, secret: *const [64]u8) void {
    var h = Blake2b256.init(.{});
    h.update(alg);
    h.update(id);
    h.update(secret);
    h.final(out);
}

fn derive(gpa: std.mem.Allocator, out: []u8, password: []const u8, salt: []const u8, ops: u64, mem: u64) error{ OutOfMemory, Unsupported }!void {
    const params = std.crypto.pwhash.scrypt.Params.fromLimits(ops, @intCast(mem));
    var wiping: Wiping = .{ .parent = gpa };
    std.crypto.pwhash.scrypt.kdf(wiping.allocator(), out, password, salt, params) catch |e| return switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        else => error.Unsupported,
    };
}

/// Wipes what it frees: scrypt's work memory holds what the password derives.
pub const Wiping = struct {
    parent: std.mem.Allocator,

    pub fn allocator(w: *Wiping) std.mem.Allocator {
        return .{ .ptr = w, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }

    fn alloc(ctx: *anyopaque, len: usize, a: std.mem.Alignment, ra: usize) ?[*]u8 {
        const w: *Wiping = @ptrCast(@alignCast(ctx));
        return w.parent.rawAlloc(len, a, ra);
    }

    /// Only grows in place: a shrunk tail would go back unwiped.
    fn resize(ctx: *anyopaque, memory: []u8, a: std.mem.Alignment, new_len: usize, ra: usize) bool {
        const w: *Wiping = @ptrCast(@alignCast(ctx));
        return new_len >= memory.len and w.parent.rawResize(memory, a, new_len, ra);
    }

    fn remap(_: *anyopaque, _: []u8, _: std.mem.Alignment, _: usize, _: usize) ?[*]u8 {
        return null;
    }

    fn free(ctx: *anyopaque, memory: []u8, a: std.mem.Alignment, ra: usize) void {
        const w: *Wiping = @ptrCast(@alignCast(ctx));
        std.crypto.secureZero(u8, memory);
        w.parent.rawFree(memory, a, ra);
    }
};

/// Decodes `text` into exactly `out.len` bytes.
fn decodeExact(out: []u8, text: []const u8) Error!void {
    const len = base64.Decoder.calcSizeForSlice(text) catch return error.Malformed;
    if (len != out.len) return error.Malformed;
    base64.Decoder.decode(out, text) catch return error.Malformed;
}

/// Lines of a small text file; a final line break is optional, `\r\n` is taken as `\n`.
const Lines = struct {
    it: std.mem.SplitIterator(u8, .scalar),

    fn init(text: []const u8) Lines {
        const body = if (std.mem.endsWith(u8, text, "\n")) text[0 .. text.len - 1] else text;
        return .{ .it = std.mem.splitScalar(u8, body, '\n') };
    }

    fn next(l: *Lines) Error![]const u8 {
        const line = l.it.next() orelse return error.Malformed;
        return if (std.mem.endsWith(u8, line, "\r")) line[0 .. line.len - 1] else line;
    }

    /// The rest of the next line, which must start with `prefix`.
    fn prefixed(l: *Lines, prefix: []const u8) Error![]const u8 {
        const line = try l.next();
        if (!std.mem.startsWith(u8, line, prefix)) return error.Malformed;
        return line[prefix.len..];
    }

    fn end(l: *Lines) Error!void {
        if (l.it.next() != null) return error.Malformed;
    }
};
