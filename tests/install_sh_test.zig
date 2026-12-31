//! `install.sh` run for real, in a scratch home folder, on releases made on the spot and
//! signed with a test key: what it installs is what `bayerz update` recognises, and a bad
//! signature, a wrong checksum, an odd archive or a program that does not run installs
//! nothing. The shell is dash when present (strict POSIX), else sh; the tools it may use are
//! the ones linked into its PATH, so a new dependency shows up here.

const std = @import("std");
const builtin = @import("builtin");
const dist = @import("bz_dist");
const options = @import("options");
const testing = std.testing;
const gpa = testing.allocator;
const io = testing.io;
const Dir = std.Io.Dir;

const script = @embedFile("install_sh");

/// Everything the script calls besides shell built-ins.
const tools = [_][]const u8{ "id", "uname", "grep", "tar", "gzip", "sha256sum", "mktemp", "cp", "sed", "sort", "cut", "wc", "mkdir", "rm", "mv", "chmod", "ln", "readlink", "cat" };

/// Answers `version`; `launcher` leaves a mark (with `no-menu` at home: refuses, as older versions do).
const fake_program = "#!/bin/sh\nif [ \"$1\" = launcher ]; then [ ! -e \"$HOME/no-menu\" ] || exit 2; echo menu >\"$HOME/menu\"; exit; fi\necho 'bayerz {s}'\n";

const Scratch = struct {
    tmp: testing.TmpDir,
    path: []u8,
    shell: []const u8,
    key: dist.minisign.SecretKey,

    fn init() !Scratch {
        if (builtin.os.tag != .linux) return error.SkipZigTest;
        var tmp = testing.tmpDir(.{});
        errdefer tmp.cleanup();
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const path = try gpa.dupe(u8, buf[0..try tmp.dir.realPath(io, &buf)]);
        errdefer gpa.free(path);
        try tmp.dir.createDirPath(io, "home");
        try tmp.dir.createDirPath(io, "sys");
        try tmp.dir.createDirPath(io, "fake");
        for (tools) |t| {
            var found: [std.fs.max_path_bytes]u8 = undefined;
            try tmp.dir.symLink(io, try which(t, &found) orelse return error.SkipZigTest, try join(&buf, "sys/{s}", .{t}), .{});
        }
        const fake = try Dir.cwd().realPathFileAlloc(io, options.fake_minisign, gpa);
        defer gpa.free(fake);
        try tmp.dir.symLink(io, fake, "fake/minisign", .{});
        var shell_buf: [std.fs.max_path_bytes]u8 = undefined;
        const shell = try gpa.dupe(u8, (try which("dash", &shell_buf)) orelse (try which("sh", &shell_buf)) orelse return error.SkipZigTest);
        return .{ .tmp = tmp, .path = path, .shell = shell, .key = dist.testing.key(io) };
    }

    fn deinit(s: *Scratch) void {
        gpa.free(s.shell);
        gpa.free(s.path);
        s.tmp.cleanup();
    }

    /// The script with the test key in place of the release key (`key` false: with none).
    fn writeScript(s: *Scratch, name: []const u8, key: bool) !void {
        const marker = "\nPUBKEY='";
        const at = std.mem.indexOf(u8, script, marker).? + marker.len;
        const end = at + std.mem.indexOfScalar(u8, script[at..], '\'').?;
        const base64 = s.key.publicKey().toBase64();
        const with_key = try std.mem.concat(gpa, u8, &.{ script[0..at], if (key) &base64 else "", script[end..] });
        defer gpa.free(with_key);
        try s.tmp.dir.writeFile(io, .{ .sub_path = name, .data = with_key });
    }

    /// A release in folder `name`: both platforms' archives holding a `bayerz` that answers
    /// `answer` to `version`, SHA256SUMS and its signature by `signer`.
    fn release(s: *Scratch, name: []const u8, version: []const u8, opt: struct {
        answer: ?[]const u8 = null,
        signer: ?dist.minisign.SecretKey = null,
        extra: bool = false,
        damaged: bool = false,
    }) !void {
        try s.tmp.dir.createDirPath(io, name);
        var dir = try s.tmp.dir.openDir(io, name, .{});
        defer dir.close(io);
        var sums: std.Io.Writer.Allocating = .init(gpa);
        defer sums.deinit();
        var buf: [256]u8 = undefined;
        var body_buf: [256]u8 = undefined;
        const body = try std.fmt.bufPrint(&body_buf, fake_program, .{opt.answer orelse version});
        for ([_][]const u8{ "linux-x86_64-v3", "linux-x86_64-v2" }) |platform| {
            var root_buf: [128]u8 = undefined;
            const root = try join(&root_buf, "bayerz-{s}-{s}", .{ version, platform });
            const bytes = if (opt.extra) blk: {
                var names: [5][160]u8 = undefined;
                break :blk try dist.testing.archive(gpa, &.{
                    .{ .name = root, .kind = .directory },
                    .{ .name = try join(&names[1], "{s}/bayerz", .{root}), .data = body },
                    .{ .name = try join(&names[2], "{s}/bayerz-decode", .{root}), .data = "decode" },
                    .{ .name = try join(&names[3], "{s}/LICENSE", .{root}), .data = "license" },
                    .{ .name = try join(&names[4], "{s}/extra", .{root}), .data = "extra" },
                });
            } else try dist.testing.releaseArchive(gpa, root, body, "decode");
            defer gpa.free(bytes);
            const file = try join(&buf, "{s}.tar.gz", .{root});
            try dist.testing.sumLine(&sums.writer, file, bytes);
            if (opt.damaged) bytes[bytes.len / 2] ^= 1;
            try dir.writeFile(io, .{ .sub_path = file, .data = bytes });
        }
        try dir.writeFile(io, .{ .sub_path = "SHA256SUMS", .data = sums.written() });
        const sig = try dist.testing.sign(gpa, opt.signer orelse s.key, sums.written());
        defer gpa.free(sig);
        try dir.writeFile(io, .{ .sub_path = "SHA256SUMS.minisig", .data = sig });
    }

    const Result = struct {
        code: u8,
        out: []u8,
        err: []u8,

        fn deinit(r: Result) void {
            gpa.free(r.out);
            gpa.free(r.err);
        }

        fn expect(r: Result, code: u8, needle: []const u8) !void {
            errdefer std.debug.print("exit {d}\n{s}\n{s}\n", .{ r.code, r.out, r.err });
            try testing.expectEqual(code, r.code);
            try testing.expect(std.mem.indexOf(u8, r.out, needle) != null or std.mem.indexOf(u8, r.err, needle) != null);
        }
    };

    /// `SHELL script --from rel [args]` with HOME in the scratch folder.
    fn run(s: *Scratch, name: []const u8, rel: []const u8, args: []const []const u8, with_minisign: bool) !Result {
        var env: std.process.Environ.Map = .init(gpa);
        defer env.deinit();
        var b1: [std.fs.max_path_bytes]u8 = undefined;
        var b2: [std.fs.max_path_bytes]u8 = undefined;
        try env.put("HOME", try join(&b1, "{s}/home", .{s.path}));
        try env.put("PATH", if (with_minisign) try join(&b2, "{s}/fake:{s}/sys", .{ s.path, s.path }) else try join(&b2, "{s}/sys", .{s.path}));
        try env.put("NO_COLOR", "1");
        var argv: std.ArrayList([]const u8) = .empty;
        defer argv.deinit(gpa);
        var b3: [std.fs.max_path_bytes]u8 = undefined;
        var b4: [std.fs.max_path_bytes]u8 = undefined;
        try argv.appendSlice(gpa, &.{ s.shell, try join(&b3, "{s}/{s}", .{ s.path, name }), "--from", try join(&b4, "{s}/{s}", .{ s.path, rel }) });
        try argv.appendSlice(gpa, args);
        const r = try std.process.run(gpa, io, .{ .argv = argv.items, .environ_map = &env });
        return .{ .code = switch (r.term) {
            .exited => |c| c,
            else => 255,
        }, .out = r.stdout, .err = r.stderr };
    }

    fn expectLink(s: *Scratch, link: dist.install.Link, want: ?[]const u8) !void {
        var root = try s.tmp.dir.openDir(io, "home/.local/share/bayerz", .{});
        defer root.close(io);
        var buf: dist.install.NameBuffer = undefined;
        const got = try dist.install.read(io, root, link, &buf);
        if (want) |w| try testing.expectEqualStrings(w, got.?) else try testing.expectEqual(@as(?[]const u8, null), got);
    }
};

fn join(buf: []u8, comptime fmt: []const u8, args: anytype) ![]const u8 {
    return std.fmt.bufPrint(buf, fmt, args);
}

/// `name` on the PATH this test runs with, or null.
fn which(name: []const u8, buf: []u8) !?[]const u8 {
    const path = testing.environ.getPosix("PATH") orelse return null;
    var it = std.mem.tokenizeScalar(u8, path, ':');
    while (it.next()) |dir| {
        const p = try join(buf, "{s}/{s}", .{ dir, name });
        Dir.cwd().access(io, p, .{ .execute = true }) catch continue;
        return p;
    }
    return null;
}

test "install.sh installs in the layout bayerz update changes, then installs over it" {
    var s: Scratch = try .init();
    defer s.deinit();
    try s.writeScript("install.sh", true);
    try s.release("r1", "9.9.9", .{});
    try s.release("r2", "9.9.10", .{});

    const first = try s.run("install.sh", "r1", &.{}, true);
    defer first.deinit();
    try first.expect(0, "Bayerz 9.9.9 is installed");
    try first.expect(0, "Signature");
    try first.expect(0, "is not on your PATH");
    try first.expect(0, "Bayerz is in the applications menu");
    try s.tmp.dir.access(io, "home/menu", .{});
    try s.expectLink(.current, "9.9.9");
    try s.expectLink(.previous, null);

    // What `bayerz update` sees when it runs from the PATH.
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const real = try s.tmp.dir.realPathFileAlloc(io, "home/.local/bin/bayerz", gpa);
    defer gpa.free(real);
    const loc = dist.install.locate(real).?;
    try testing.expectEqualStrings("9.9.9", loc.version);
    try testing.expectEqualStrings(try join(&buf, "{s}/home/.local/share/bayerz", .{s.path}), loc.root);
    const decode = try s.tmp.dir.readFileAlloc(io, "home/.local/share/bayerz/versions/9.9.9/bayerz-decode", gpa, .limited(64));
    defer gpa.free(decode);
    try testing.expectEqualStrings("decode", decode);

    // A link left by a stopped run is not followed.
    try s.tmp.dir.symLink(io, "versions/9.9.9", "home/.local/share/bayerz/.current.new", .{ .is_directory = true });
    const second = try s.run("install.sh", "r2", &.{}, true);
    defer second.deinit();
    try second.expect(0, "previous: 9.9.9");
    try s.expectLink(.current, "9.9.10");
    try s.expectLink(.previous, "9.9.9");

    const again = try s.run("install.sh", "r2", &.{}, true);
    defer again.deinit();
    try again.expect(0, "already the current version");
    try s.expectLink(.current, "9.9.10");
    try s.expectLink(.previous, "9.9.9");

    const wrong = try s.run("install.sh", "r2", &.{ "--version", "9.9.11" }, true);
    defer wrong.deinit();
    try wrong.expect(1, "asked for 9.9.11, the release holds 9.9.10");

    // An older release is installed only when asked for by name.
    const older = try s.run("install.sh", "r1", &.{}, true);
    defer older.deinit();
    try older.expect(1, "older than the installed one (9.9.10)");
    try s.expectLink(.current, "9.9.10");
    const asked = try s.run("install.sh", "r1", &.{ "--version", "9.9.9" }, true);
    defer asked.deinit();
    try asked.expect(0, "Bayerz 9.9.9 is installed");
    // A version without the command: installed all the same.
    try s.tmp.dir.writeFile(io, .{ .sub_path = "home/no-menu", .data = "" });
    const before = try s.run("install.sh", "r2", &.{}, true);
    defer before.deinit();
    try before.expect(0, "no entry in the applications menu");
    try before.expect(0, "Bayerz 9.9.10 is installed");
    const back = try s.run("install.sh", "r1", &.{ "--version", "9.9.9" }, true);
    defer back.deinit();
    try s.expectLink(.current, "9.9.9");
    try s.expectLink(.previous, "9.9.10");
}

test "install.sh installs nothing from a bad signature, a wrong checksum or an odd archive" {
    var s: Scratch = try .init();
    defer s.deinit();
    try s.writeScript("install.sh", true);
    try s.release("forged", "9.9.9", .{ .signer = dist.testing.key(io) });
    try s.release("damaged", "9.9.9", .{ .damaged = true });
    try s.release("extra", "9.9.9", .{ .extra = true });
    try s.release("broken", "9.9.9", .{ .answer = "something else" });

    const forged = try s.run("install.sh", "forged", &.{}, true);
    defer forged.deinit();
    try forged.expect(3, "signature of SHA256SUMS does not hold");
    const damaged = try s.run("install.sh", "damaged", &.{}, true);
    defer damaged.deinit();
    try damaged.expect(3, "does not match its SHA-256");
    try damaged.expect(3, "Download the release files again");
    try testing.expect(std.mem.indexOf(u8, damaged.err, "Try again later") == null);
    try testing.expect(std.mem.indexOf(u8, damaged.out, "Try again later") == null);
    const extra = try s.run("install.sh", "extra", &.{}, true);
    defer extra.deinit();
    try extra.expect(1, "holds other files");
    const broken = try s.run("install.sh", "broken", &.{}, true);
    defer broken.deinit();
    try broken.expect(1, "does not run on this computer");

    // Nothing left behind: no link, no version folder, nothing on the PATH.
    try testing.expectError(error.FileNotFound, s.tmp.dir.access(io, "home/.local/bin/bayerz", .{}));
    var versions = try s.tmp.dir.openDir(io, "home/.local/share/bayerz/versions", .{ .iterate = true });
    defer versions.close(io);
    var it = versions.iterate();
    try testing.expectEqual(@as(?Dir.Entry, null), try it.next(io));
    var root = try s.tmp.dir.openDir(io, "home/.local/share/bayerz", .{});
    defer root.close(io);
    try testing.expectError(error.FileNotFound, root.access(io, "current", .{}));
}

test "install.sh without minisign or without a key installs nothing, unless told to" {
    var s: Scratch = try .init();
    defer s.deinit();
    try s.writeScript("install.sh", true);
    try s.writeScript("keyless.sh", false);
    try s.release("r1", "9.9.9", .{});
    try s.release("damaged", "9.9.9", .{ .damaged = true });

    const keyless = try s.run("keyless.sh", "r1", &.{}, true);
    defer keyless.deinit();
    try keyless.expect(3, "carries no release key");
    const no_minisign = try s.run("install.sh", "r1", &.{}, false);
    defer no_minisign.deinit();
    try no_minisign.expect(3, "minisign is not installed");
    try no_minisign.expect(3, "--no-signature");
    try testing.expectError(error.FileNotFound, s.tmp.dir.access(io, "home/.local/share/bayerz/current", .{}));

    // Told to: a warning, and the SHA-256 is checked still.
    const damaged = try s.run("install.sh", "damaged", &.{"--no-signature"}, false);
    defer damaged.deinit();
    try damaged.expect(3, "does not match its SHA-256");
    const told = try s.run("keyless.sh", "r1", &.{"--no-signature"}, true);
    defer told.deinit();
    try told.expect(0, "not who made it");
    try told.expect(0, "Bayerz 9.9.9 is installed");
    try s.expectLink(.current, "9.9.9");
}

test "install.sh keeps the previous version when its new copy does not run" {
    var s: Scratch = try .init();
    defer s.deinit();
    try s.writeScript("install.sh", true);
    try s.release("r1", "9.9.9", .{});
    try s.release("r2", "9.9.10", .{});
    try s.release("broken", "9.9.9", .{ .answer = "something else" });
    const first = try s.run("install.sh", "r1", &.{}, true);
    defer first.deinit();
    const second = try s.run("install.sh", "r2", &.{}, true);
    defer second.deinit();
    try s.expectLink(.previous, "9.9.9");

    const broken = try s.run("install.sh", "broken", &.{ "--version", "9.9.9" }, true);
    defer broken.deinit();
    try broken.expect(1, "does not run on this computer");
    try s.expectLink(.current, "9.9.10");
    try s.expectLink(.previous, "9.9.9");
    const kept = try s.tmp.dir.readFileAlloc(io, "home/.local/share/bayerz/previous/bayerz", gpa, .limited(512));
    defer gpa.free(kept);
    try testing.expectEqualStrings(std.fmt.comptimePrint(fake_program, .{"9.9.9"}), kept);
    try testing.expectError(error.FileNotFound, s.tmp.dir.access(io, "home/.local/share/bayerz/versions/.9.9.9.old", .{}));
}

test "install.sh leaves a bayerz on the PATH that is not its own" {
    var s: Scratch = try .init();
    defer s.deinit();
    try s.writeScript("install.sh", true);
    try s.release("r1", "9.9.9", .{});
    try s.tmp.dir.createDirPath(io, "home/.local/bin");
    try s.tmp.dir.writeFile(io, .{ .sub_path = "home/.local/bin/bayerz", .data = "mine" });

    const r = try s.run("install.sh", "r1", &.{}, true);
    defer r.deinit();
    try r.expect(1, "exists and is not this install's");
    const mine = try s.tmp.dir.readFileAlloc(io, "home/.local/bin/bayerz", gpa, .limited(64));
    defer gpa.free(mine);
    try testing.expectEqualStrings("mine", mine);
}

test "install.sh carries the release key the program is built with" {
    const at = std.mem.indexOf(u8, script, "\nPUBKEY='").? + "\nPUBKEY='".len;
    const key = script[at .. at + std.mem.indexOfScalar(u8, script[at..], '\'').?];
    if (dist.release_key) |k| {
        try testing.expectEqualStrings(&k.toBase64(), key);
    } else {
        try testing.expectEqualStrings("", key);
    }
}
