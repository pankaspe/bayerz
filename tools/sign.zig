//! Signs releases in minisign's format, so `minisign -V` checks them; the secret key never
//! leaves the machine it is kept on. Linux only: the password is read from the terminal.
//!
//! Usage:
//!   bayerz-sign keygen SECRET.key PUBLIC.pub
//!   bayerz-sign sign SECRET.key FILE [TRUSTED-COMMENT]   (writes FILE.minisig)
//!   bayerz-sign verify PUBLIC.pub FILE                   (reads FILE.minisig)

const std = @import("std");
const dist = @import("bz_dist");
const minisign = dist.minisign;

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    var err_buf: [512]u8 = undefined;
    var err_file: std.Io.File.Writer = .init(.stderr(), io, &err_buf);
    const err = &err_file.interface;
    defer err.flush() catch {};
    const cwd = std.Io.Dir.cwd();
    if (args.len < 2) return usage(err);
    const command = args[1];

    if (std.mem.eql(u8, command, "keygen") and args.len == 4) {
        // Never over an existing key: losing one cannot be undone.
        for (args[2..4]) |path| {
            if (cwd.access(io, path, .{})) |_| {
                try err.print("bayerz-sign: {s} exists; not overwritten\n", .{path});
                return 1;
            } else |_| {}
        }
        var pw: Password = .{};
        defer pw.clear();
        const password = try pw.read(io, err, "Password for the new key: ");
        var again: Password = .{};
        defer again.clear();
        if (!std.mem.eql(u8, password, try again.read(io, err, "Again: "))) {
            try err.writeAll("bayerz-sign: the passwords differ\n");
            return 1;
        }
        if (password.len == 0) {
            try err.writeAll("bayerz-sign: an empty password is refused\n");
            return 1;
        }
        try err.writeAll("Deriving the key from the password (1 GiB, a few seconds)...\n");
        try err.flush();
        var sk = minisign.SecretKey.generate(io);
        defer std.crypto.secureZero(u8, std.mem.asBytes(&sk));
        var secret: std.Io.Writer.Allocating = .init(gpa);
        defer {
            std.crypto.secureZero(u8, secret.writer.buffer);
            secret.deinit();
        }
        try sk.writeFile(gpa, io, password, .minisign, &secret.writer);
        try writeNew(io, args[2], secret.written(), 0o600);
        var public: std.Io.Writer.Allocating = .init(gpa);
        defer public.deinit();
        try sk.publicKey().writeFile(&public.writer);
        try writeNew(io, args[3], public.written(), 0o644);
        try err.print("Secret key: {s} (keep it offline)\nPublic key: {s}\n{s}\n", .{ args[2], args[3], &sk.publicKey().toBase64() });
        return 0;
    }

    if (std.mem.eql(u8, command, "sign") and (args.len == 4 or args.len == 5)) {
        const key_text = try cwd.readFileAlloc(io, args[2], gpa, .limited(4096));
        defer {
            std.crypto.secureZero(u8, key_text);
            gpa.free(key_text);
        }
        const message = try cwd.readFileAlloc(io, args[3], gpa, .limited64(1 << 30));
        defer gpa.free(message);
        var pw: Password = .{};
        defer pw.clear();
        const password = try pw.read(io, err, "Password: ");
        var sk = minisign.SecretKey.fromFile(gpa, key_text, password) catch |e| {
            try err.print("bayerz-sign: cannot open the key: {s}\n", .{@errorName(e)});
            return 1;
        };
        defer std.crypto.secureZero(u8, std.mem.asBytes(&sk));
        const base = std.Io.Dir.path.basename(args[3]);
        const now = std.Io.Clock.real.now(io).toSeconds();
        const trusted = if (args.len == 5) args[4] else try std.fmt.allocPrint(arena, "timestamp:{d}\tfile:{s}\tprehashed", .{ now, base });
        var sig: std.Io.Writer.Allocating = .init(gpa);
        defer sig.deinit();
        sk.sign(message, "signature from bayerz-sign secret key", trusted, &sig.writer) catch |e| {
            try err.print("bayerz-sign: {s}\n", .{@errorName(e)});
            return 1;
        };
        // Checked before it is written: a signature that does not verify is never published.
        try (try minisign.Signature.fromFile(sig.written())).verify(sk.publicKey(), message);
        const sig_path = try std.fmt.allocPrint(arena, "{s}.minisig", .{args[3]});
        try cwd.writeFile(io, .{ .sub_path = sig_path, .data = sig.written() });
        try err.print("Signed: {s}\n", .{sig_path});
        return 0;
    }

    if (std.mem.eql(u8, command, "verify") and args.len == 4) {
        const key_text = try cwd.readFileAlloc(io, args[2], gpa, .limited(4096));
        defer gpa.free(key_text);
        const message = try cwd.readFileAlloc(io, args[3], gpa, .limited64(1 << 30));
        defer gpa.free(message);
        const sig_path = try std.fmt.allocPrint(arena, "{s}.minisig", .{args[3]});
        const sig_text = try cwd.readFileAlloc(io, sig_path, gpa, .limited(minisign.max_signature_file + 1));
        defer gpa.free(sig_text);
        const key = try minisign.PublicKey.fromFile(key_text);
        const sig = try minisign.Signature.fromFile(sig_text);
        sig.verify(key, message) catch |e| {
            try err.print("bayerz-sign: {s}: {s}\n", .{ args[3], @errorName(e) });
            return 1;
        };
        try err.print("Signature and comment verified\nTrusted comment: {s}\n", .{sig.trusted_comment});
        return 0;
    }
    return usage(err);
}

fn usage(err: *std.Io.Writer) !u8 {
    try err.writeAll(
        \\Usage:
        \\  bayerz-sign keygen SECRET.key PUBLIC.pub
        \\  bayerz-sign sign SECRET.key FILE [TRUSTED-COMMENT]
        \\  bayerz-sign verify PUBLIC.pub FILE
        \\
    );
    return 2;
}

fn writeNew(io: std.Io, path: []const u8, data: []const u8, mode: std.posix.mode_t) !void {
    var file = try std.Io.Dir.cwd().createFile(io, path, .{ .exclusive = true, .permissions = .fromMode(mode) });
    defer file.close(io);
    try file.writeStreamingAll(io, data);
}

/// A password typed at the terminal with echo off; wiped after use.
const Password = struct {
    buf: [256]u8 = undefined,
    len: usize = 0,

    fn read(p: *Password, io: std.Io, err: *std.Io.Writer, prompt: []const u8) ![]const u8 {
        var tty = try std.Io.Dir.cwd().openFile(io, "/dev/tty", .{ .mode = .read_write });
        defer tty.close(io);
        try err.writeAll(prompt);
        try err.flush();
        const old = try std.posix.tcgetattr(tty.handle);
        var quiet = old;
        quiet.lflag.ECHO = false;
        // Key by key, Ctrl-C as a byte: the echo is always turned back on.
        quiet.lflag.ISIG = false;
        quiet.lflag.ICANON = false;
        quiet.cc[@backingInt(std.posix.V.MIN)] = 1;
        quiet.cc[@backingInt(std.posix.V.TIME)] = 0;
        try std.posix.tcsetattr(tty.handle, .FLUSH, quiet);
        defer std.posix.tcsetattr(tty.handle, .FLUSH, old) catch {};
        var reader_buf: [1]u8 = undefined;
        var reader = tty.readerStreaming(io, &reader_buf);
        p.len = 0;
        while (true) {
            const c = reader.interface.takeByte() catch break;
            if (c == '\n' or c == '\r') break;
            if (c == 0x03 or c == 0x04) {
                try err.writeAll("\n");
                return error.Interrupted;
            }
            if (c == 0x7f or c == 0x08) { // backspace, which the terminal no longer handles
                p.len -|= 1;
                continue;
            }
            if (c == 0x15) { // Ctrl-U: the line again
                p.len = 0;
                continue;
            }
            if (p.len == p.buf.len) return error.PasswordTooLong;
            p.buf[p.len] = c;
            p.len += 1;
        }
        try err.writeAll("\n");
        return p.buf[0..p.len];
    }

    fn clear(p: *Password) void {
        std.crypto.secureZero(u8, &p.buf);
    }
};
