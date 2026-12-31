//! Helpers for tests: release archives and signed `SHA256SUMS` made on the spot. Only
//! referenced from tests.

const std = @import("std");
const core = @import("bz_core");
const minisign = @import("minisign.zig");
const release = @import("release.zig");
const install = @import("install.zig");
const fetch = @import("fetch.zig");
const update = @import("update.zig");

pub const Entry = struct {
    name: []const u8,
    data: []const u8 = "",
    kind: enum { file, directory, symlink } = .file,
};

/// A gzip-compressed tar holding `entries`, names as given.
pub fn archive(gpa: std.mem.Allocator, entries: []const Entry) ![]u8 {
    var tar_bytes: std.Io.Writer.Allocating = .init(gpa);
    defer tar_bytes.deinit();
    var tar: std.tar.Writer = .{ .underlying_writer = &tar_bytes.writer };
    for (entries) |e| switch (e.kind) {
        .file => try tar.writeFileBytes(e.name, e.data, .{ .mode = 0o755 }),
        .directory => try tar.writeDir(e.name, .{ .mode = 0o755 }),
        .symlink => try tar.writeLink(e.name, e.data, .{ .mode = 0o777 }),
    };
    try tar.finishPedantically();
    return gzip(gpa, tar_bytes.written());
}

/// `bytes` gzip-compressed.
pub fn gzip(gpa: std.mem.Allocator, bytes: []const u8) ![]u8 {
    var gz: std.Io.Writer.Allocating = try .initCapacity(gpa, 64 << 10);
    errdefer gz.deinit();
    const window = try gpa.alloc(u8, std.compress.flate.max_window_len);
    defer gpa.free(window);
    var compress: std.compress.flate.Compress = try .init(&gz.writer, window, .gzip, .level_1);
    try compress.writer.writeAll(bytes);
    try compress.finish();
    return gz.toOwnedSlice();
}

/// A release archive as `tools/release.zig` lays it out: one folder, three files.
pub fn releaseArchive(gpa: std.mem.Allocator, root: []const u8, bayerz: []const u8, decode: []const u8) ![]u8 {
    var names: [4][128]u8 = undefined;
    return archive(gpa, &.{
        .{ .name = try std.fmt.bufPrint(&names[0], "{s}", .{root}), .kind = .directory },
        .{ .name = try std.fmt.bufPrint(&names[1], "{s}/bayerz", .{root}), .data = bayerz },
        .{ .name = try std.fmt.bufPrint(&names[2], "{s}/bayerz-decode", .{root}), .data = decode },
        .{ .name = try std.fmt.bufPrint(&names[3], "{s}/LICENSE", .{root}), .data = "AGPL-3.0-or-later\n" },
    });
}

/// A key made for one test.
pub fn key(io: std.Io) minisign.SecretKey {
    return .generate(io);
}

/// The `.minisig` of `message` by `sk`.
pub fn sign(gpa: std.mem.Allocator, sk: minisign.SecretKey, message: []const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    try sk.sign(message, "signature from a test key", "timestamp:0\tfile:SHA256SUMS\tprehashed", &out.writer);
    return out.toOwnedSlice();
}

/// One `sha256sum` line for `data` named `name`.
pub fn sumLine(out: *std.Io.Writer, name: []const u8, data: []const u8) !void {
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(data, &digest, .{});
    try out.print("{x}  {s}\n", .{ &digest, name });
}

/// Downloads from a table: URL → bytes; anything else is not found.
pub const FakeServer = struct {
    files: []const struct { []const u8, []const u8 },
    asked: usize = 0,

    pub fn fetcher(s: *FakeServer) fetch.Fetcher {
        return .{ .context = s, .fetchFn = get };
    }

    fn get(context: *anyopaque, gpa: std.mem.Allocator, url: []const u8, limit: usize) fetch.Error![]u8 {
        const s: *FakeServer = @ptrCast(@alignCast(context));
        s.asked += 1;
        for (s.files) |f| if (std.mem.eql(u8, f[0], url)) {
            if (f[1].len > limit) return error.TooLarge;
            return gpa.dupe(u8, f[1]);
        };
        return error.NotFound;
    }
};

/// A program that answers `version` as Bayerz `v` would.
fn script(buf: []u8, v: []const u8) ![]const u8 {
    return std.fmt.bufPrint(buf, "#!/bin/sh\necho \"bayerz {s}\"\n", .{v});
}

/// An install in a temporary folder, running `core.version`, and a release `next` signed by `sk`.
pub const World = struct {
    pub const changelog = "# Changelog\n\n## [999.0.0] - 2030-01-01\n\n- Later.\n";

    tmp: std.testing.TmpDir,
    root: [:0]u8,
    exe: []u8,
    sk: minisign.SecretKey,
    sums: []u8 = &.{},
    sig: []u8 = &.{},
    archive: []u8 = &.{},
    urls: [4][128]u8 = undefined,
    files: [4]struct { []const u8, []const u8 } = undefined,
    server: FakeServer = .{ .files = &.{} },

    pub fn init(w: *World, next: []const u8, new_program_says: []const u8) !void {
        w.tmp = std.testing.tmpDir(.{});
        errdefer w.tmp.cleanup();
        const io = std.testing.io;
        var buf: [256]u8 = undefined;
        try w.tmp.dir.createDirPath(io, "versions/" ++ core.version);
        try w.tmp.dir.writeFile(io, .{ .sub_path = "versions/" ++ core.version ++ "/bayerz", .data = try script(&buf, core.version), .flags = .{ .permissions = core.permissions(0o755) } });
        try w.tmp.dir.symLink(io, "versions/" ++ core.version, "current", .{ .is_directory = true });
        w.root = try w.tmp.dir.realPathFileAlloc(io, ".", std.testing.allocator);
        errdefer std.testing.allocator.free(w.root);
        w.exe = try std.fmt.allocPrint(std.testing.allocator, "{s}/versions/{s}/bayerz", .{ w.root, core.version });
        errdefer std.testing.allocator.free(w.exe);
        w.sk = key(io);

        const plat = release.platform.?;
        var name_buf: [128]u8 = undefined;
        const root_name = try std.fmt.bufPrint(&name_buf, "bayerz-{s}-{s}", .{ next, plat });
        w.archive = try releaseArchive(std.testing.allocator, root_name, try script(&buf, new_program_says), "decode");
        var sums: std.Io.Writer.Allocating = .init(std.testing.allocator);
        defer sums.deinit();
        var archive_name_buf: [140]u8 = undefined;
        const archive_name = try std.fmt.bufPrint(&archive_name_buf, "{s}.tar.gz", .{root_name});
        try sumLine(&sums.writer, archive_name, w.archive);
        try sumLine(&sums.writer, update.changes_file, changelog);
        w.sums = try sums.toOwnedSlice();
        w.sig = try sign(std.testing.allocator, w.sk, w.sums);
        w.files = .{
            .{ try std.fmt.bufPrint(&w.urls[0], "https://example.org/r/latest/download/SHA256SUMS", .{}), w.sums },
            .{ try std.fmt.bufPrint(&w.urls[1], "https://example.org/r/latest/download/SHA256SUMS.minisig", .{}), w.sig },
            .{ try std.fmt.bufPrint(&w.urls[2], "https://example.org/r/download/v{s}/{s}", .{ next, archive_name }), w.archive },
            .{ try std.fmt.bufPrint(&w.urls[3], "https://example.org/r/download/v{s}/{s}", .{ next, update.changes_file }), changelog },
        };
        w.server = .{ .files = &w.files };
    }

    pub fn deinit(w: *World) void {
        std.testing.allocator.free(w.root);
        for ([_][]u8{ w.exe, w.sums, w.sig, w.archive }) |s| std.testing.allocator.free(s);
        w.tmp.cleanup();
    }

    pub fn source(w: *World) update.Source {
        return .{
            .exe = w.exe,
            .key = w.sk.publicKey(),
            .fetcher = w.server.fetcher(),
            .releases_url = "https://example.org/r",
        };
    }

    pub fn current(w: *World, buf: *install.NameBuffer) !?[]const u8 {
        return install.read(std.testing.io, w.tmp.dir, .current, buf);
    }
};

/// A version after this one.
pub fn nextVersion(buf: []u8) ![]const u8 {
    const v = try release.Version.parse(core.version);
    return std.fmt.bufPrint(buf, "{d}.{d}.{d}", .{ v.major, v.minor, v.patch + 1 });
}
