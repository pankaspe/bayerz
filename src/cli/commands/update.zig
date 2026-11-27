//! `bayerz update`: installs the latest release once its signature checks out, keeping the
//! version in use for `--rollback`.

const std = @import("std");
const core = @import("bz_core");
const dist = @import("bz_dist");
const cli = @import("../root.zig");
const release = dist.release;
const install = dist.install;

pub const command: cli.commands.Command = .{
    .name = "update",
    .summary = "install the latest release (--check only looks)",
    .usage = "[--check | --rollback]",
    .description =
    \\Looks for a newer release on GitHub, checks its signature against the key built into
    \\Bayerz and its checksum, then installs it: both programs change together, in one step,
    \\and the version in use stays for --rollback. Nothing changes unless every check passes.
    \\
    \\  --check     only say whether a newer release exists
    \\  --rollback  go back to the version kept by the last update
    \\
    \\Works on an install made by install.sh; a copy from a package manager is updated by that
    \\package manager. Bayerz never looks for updates on its own.
    ,
    .run = run,
};

/// Bounds on what the server may send.
const max_sums = 64 << 10;
const max_archive = 256 << 20;

const Mode = enum { install, check, rollback };

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var mode: Mode = .install;
    for (ctx.args) |a| {
        const m: Mode = if (std.mem.eql(u8, a, "--check")) .check else if (std.mem.eql(u8, a, "--rollback")) .rollback else return ctx.fail(.usage, "update: unknown argument '{s}' (bayerz help update)", .{a});
        if (mode != .install) return ctx.fail(.usage, "update: give --check or --rollback, not both", .{});
        mode = m;
    }
    const location: ?install.Location = if (ctx.update.exe) |e| install.locate(e) else null;
    if (mode == .rollback) return rollback(ctx, location);

    const key = ctx.update.key orelse return ctx.fail(.unsupported, "this build carries no release key, so it cannot check an update: update it the way it was built", .{});
    const platform = release.platform orelse return ctx.fail(.unsupported, "no release is published for this platform", .{});
    const is_managed = try managed(ctx, location);
    if (mode == .install and !is_managed) return notManaged(ctx);
    const current = release.Version.parse(core.version) catch return ctx.fail(.unsupported, "this build's version ({s}) is not a release version", .{core.version});

    var https: dist.fetch.Https = .init(ctx.gpa, ctx.io);
    defer https.deinit();
    const fetcher = ctx.update.fetcher orelse https.fetcher();

    var url_buf: [1024]u8 = undefined;
    const sums_url = std.fmt.bufPrint(&url_buf, "{s}/latest/download/SHA256SUMS", .{ctx.update.releases_url}) catch return ctx.fail(.failure, "the releases URL is too long", .{});
    const sums_text = fetcher.fetch(ctx.gpa, sums_url, max_sums) catch |e| return fetchFailed(ctx, e, &https, "SHA256SUMS");
    defer ctx.gpa.free(sums_text);
    const sig_url = std.fmt.bufPrint(&url_buf, "{s}/latest/download/SHA256SUMS.minisig", .{ctx.update.releases_url}) catch unreachable;
    const sig_text = fetcher.fetch(ctx.gpa, sig_url, dist.minisign.max_signature_file + 1) catch |e| return fetchFailed(ctx, e, &https, "SHA256SUMS.minisig");
    defer ctx.gpa.free(sig_text);

    const archive = release.latest(sums_text, sig_text, key, platform) catch |e| return switch (e) {
        error.NoArchive => ctx.fail(.unsupported, "the latest release has no archive for {s}", .{platform}),
        error.TwoArchives => ctx.fail(.invalid_input, "the latest release lists two archives for {s}: nothing was changed", .{platform}),
        error.SumsMalformed => ctx.fail(.invalid_input, "the latest release's SHA256SUMS is signed but not laid out as expected: nothing was changed", .{}),
        else => ctx.fail(.invalid_input, "the latest release's signature does not check out ({t}): nothing was changed", .{e}),
    };
    const order = archive.version.order(current);
    const newer = order == .gt;

    if (mode == .check or !newer) {
        if (ctx.json) {
            var latest_buf: [32]u8 = undefined;
            try std.json.Stringify.value(.{
                .current = core.version,
                .latest = std.fmt.bufPrint(&latest_buf, "{f}", .{archive.version}) catch unreachable,
                .available = newer,
                .older = order == .lt,
                .installable = is_managed,
            }, .{}, ctx.out);
            try ctx.out.writeByte('\n');
        } else if (order == .lt) {
            // A signed release that is older than this one: published later and withdrawn, or
            // an old answer served in place of the latest.
            try ctx.out.print("The latest release on GitHub is {f}, older than this one ({s}): nothing to install. If it stays so, the release page may be out of date: look at it.\n", .{ archive.version, core.version });
        } else if (!newer) {
            try ctx.out.print("Bayerz {s} is up to date (the latest release is {f}).\n", .{ core.version, archive.version });
        } else if (is_managed) {
            try ctx.out.print("Bayerz {f} is available (this is {s}): 'bayerz update' installs it.\n", .{ archive.version, core.version });
        } else {
            try ctx.out.print("Bayerz {f} is available (this is {s}). This copy was not installed by install.sh: update it the way it was installed.\n", .{ archive.version, core.version });
        }
        return .ok;
    }

    if (!ctx.json) {
        try ctx.out.print("Downloading {s}...\n", .{archive.name});
        try ctx.out.flush();
    }
    const archive_url = std.fmt.bufPrint(&url_buf, "{s}/download/v{f}/{s}", .{ ctx.update.releases_url, archive.version, archive.name }) catch return ctx.fail(.failure, "the releases URL is too long", .{});
    const bytes = fetcher.fetch(ctx.gpa, archive_url, max_archive) catch |e| return fetchFailed(ctx, e, &https, archive.name);
    defer ctx.gpa.free(bytes);
    var digest: dist.sums.Digest = undefined;
    std.crypto.hash.sha2.Sha256.hash(bytes, &digest, .{});
    if (!std.mem.eql(u8, &digest, &archive.digest)) return ctx.fail(.invalid_input, "{s} does not match its checksum: nothing was changed", .{archive.name});
    var programs = release.unpack(ctx.gpa, bytes, archive.root()) catch |e| return switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        else => ctx.fail(.invalid_input, "{s} is not laid out as a release ({t}): nothing was changed", .{ archive.name, e }),
    };
    defer programs.deinit(ctx.gpa);

    const loc = location.?;
    var root = std.Io.Dir.cwd().openDir(ctx.io, loc.root, .{}) catch |e| return ctx.fail(.failure, "cannot open {s}: {t}", .{ loc.root, e });
    defer root.close(ctx.io);
    const lock = install.lock(ctx.io, root) catch |e| return lockFailed(ctx, loc.root, e);
    defer install.unlock(ctx.io, lock);
    var name_buf: [32]u8 = undefined;
    const name = std.fmt.bufPrint(&name_buf, "{f}", .{archive.version}) catch unreachable;
    install.stage(ctx.io, root, name, &programs) catch |e| return switch (e) {
        error.AlreadyCurrent => ctx.fail(.failure, "{s} is already the current version in {s}", .{ name, loc.root }),
        error.NotManaged => notManaged(ctx),
        else => ctx.fail(.failure, "cannot write {s}/versions/{s}: {t}: nothing was changed", .{ loc.root, name, e }),
    };
    // The new program must run here, and be the version it claims, before it is switched to.
    if (!try runsAs(ctx, loc.root, name)) {
        install.unstage(ctx.io, root, name);
        return ctx.fail(.failure, "the new version does not run on this machine: nothing was changed", .{});
    }
    const activated = install.activate(ctx.io, root, name) catch |e| {
        install.unstage(ctx.io, root, name);
        return ctx.fail(.failure, "cannot switch to {s}: {t}: nothing was changed", .{ name, e });
    };
    if (activated.tidy) |e| if (!ctx.json) try ctx.err.print("bayerz: warning: older versions in {s}/versions could not be removed ({t}): they can be deleted by hand\n", .{ loc.root, e });
    if (ctx.json) {
        try std.json.Stringify.value(.{ .updated = .{ .from = core.version, .to = name, .old_versions_removed = activated.tidy == null } }, .{}, ctx.out);
        try ctx.out.writeByte('\n');
    } else {
        try ctx.out.print("Updated to {s}: signature and checksum verified. {s} stays for 'bayerz update --rollback'.\n", .{ name, core.version });
    }
    return .ok;
}

/// Runs `ROOT/versions/NAME/bayerz version` and checks it answers `bayerz NAME`.
fn runsAs(ctx: *const cli.Context, root: []const u8, name: []const u8) cli.Error!bool {
    const exe = try std.fmt.allocPrint(ctx.gpa, "{s}/versions/{s}/bayerz", .{ root, name });
    defer ctx.gpa.free(exe);
    const result = std.process.run(ctx.gpa, ctx.io, .{
        .argv = &.{ exe, "version" },
        .stdout_limit = .limited(256),
        .stderr_limit = .limited(4096),
        .timeout = .{ .duration = .{ .raw = .fromSeconds(30), .clock = .awake } },
    }) catch return false;
    defer ctx.gpa.free(result.stdout);
    defer ctx.gpa.free(result.stderr);
    if (!result.term.success()) return false;
    var want_buf: [64]u8 = undefined;
    const want = std.fmt.bufPrint(&want_buf, "bayerz {s}\n", .{name}) catch return false;
    return std.mem.eql(u8, result.stdout, want);
}

fn rollback(ctx: *const cli.Context, location: ?install.Location) cli.Error!cli.ExitCode {
    const loc = location orelse return notManaged(ctx);
    var root = std.Io.Dir.cwd().openDir(ctx.io, loc.root, .{}) catch |e| return ctx.fail(.failure, "cannot open {s}: {t}", .{ loc.root, e });
    defer root.close(ctx.io);
    const lock = install.lock(ctx.io, root) catch |e| return lockFailed(ctx, loc.root, e);
    defer install.unlock(ctx.io, lock);
    const s = install.rollback(ctx.io, root) catch |e| return switch (e) {
        error.NoPrevious => ctx.fail(.failure, "no earlier version is kept in {s}: nothing to go back to", .{loc.root}),
        error.NotManaged => notManaged(ctx),
        else => ctx.fail(.failure, "cannot go back: {t}", .{e}),
    };
    if (ctx.json) {
        try std.json.Stringify.value(.{ .rolled_back = .{ .from = s.fromName(), .to = s.toName() } }, .{}, ctx.out);
        try ctx.out.writeByte('\n');
    } else {
        try ctx.out.print("Back to {s}; {s} is kept, and another --rollback returns to it.\n", .{ s.toName(), s.fromName() });
    }
    return .ok;
}

/// `location` is an install whose `current` links to a version: checked before downloading.
fn managed(ctx: *const cli.Context, location: ?install.Location) cli.Error!bool {
    const loc = location orelse return false;
    var root = std.Io.Dir.cwd().openDir(ctx.io, loc.root, .{}) catch return false;
    defer root.close(ctx.io);
    var buf: install.NameBuffer = undefined;
    const current = install.read(ctx.io, root, .current, &buf) catch return false;
    return current != null;
}

fn notManaged(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    return ctx.fail(.unsupported, "this copy of Bayerz ({s}) was not installed by install.sh: update it the way it was installed (a package manager, or by hand)", .{ctx.update.exe orelse "unknown path"});
}

fn lockFailed(ctx: *const cli.Context, root: []const u8, e: anyerror) cli.Error!cli.ExitCode {
    if (e == error.Busy) return ctx.fail(.failure, "another 'bayerz update' is changing {s}: try again when it is done", .{root});
    return ctx.fail(.failure, "cannot lock {s}/.lock: {t}", .{ root, e });
}

fn fetchFailed(ctx: *const cli.Context, e: dist.fetch.Error, https: *const dist.fetch.Https, what: []const u8) cli.Error!cli.ExitCode {
    return switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        error.Network => ctx.fail(.failure, "cannot download {s}: no connection to GitHub ({s})", .{ what, https.detail }),
        error.Certificates => ctx.fail(.failure, "cannot read the system's root certificates, needed for HTTPS (is ca-certificates installed?)", .{}),
        error.NotFound => ctx.fail(.failure, "{s} is not on GitHub: no release is published yet", .{what}),
        error.BadResponse => ctx.fail(.failure, "cannot download {s}: GitHub answered with status {d}", .{ what, https.status }),
        error.TimedOut => ctx.fail(.failure, "cannot download {s}: GitHub stopped answering", .{what}),
        error.NotHttps, error.TooManyRedirects, error.TooLarge => ctx.fail(.failure, "cannot download {s}: {t}", .{ what, e }),
    };
}

// --- Tests ---------------------------------------------------------------------------------

const testing = std.testing;
const t = dist.testing;
const cli_testing = @import("../testing.zig");

/// Downloads from a table: URL → bytes; anything else is not found.
const FakeServer = struct {
    files: []const struct { []const u8, []const u8 },
    asked: usize = 0,

    fn fetcher(s: *FakeServer) dist.fetch.Fetcher {
        return .{ .context = s, .fetchFn = get };
    }

    fn get(context: *anyopaque, gpa: std.mem.Allocator, url: []const u8, limit: usize) dist.fetch.Error![]u8 {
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
const World = struct {
    tmp: testing.TmpDir,
    root: [:0]u8,
    exe: []u8,
    sk: dist.minisign.SecretKey,
    sums: []u8 = &.{},
    sig: []u8 = &.{},
    archive: []u8 = &.{},
    urls: [3][128]u8 = undefined,
    files: [3]struct { []const u8, []const u8 } = undefined,
    server: FakeServer = .{ .files = &.{} },

    fn init(w: *World, next: []const u8, new_program_says: []const u8) !void {
        w.tmp = testing.tmpDir(.{});
        errdefer w.tmp.cleanup();
        const io = testing.io;
        var buf: [256]u8 = undefined;
        try w.tmp.dir.createDirPath(io, "versions/" ++ core.version);
        try w.tmp.dir.writeFile(io, .{ .sub_path = "versions/" ++ core.version ++ "/bayerz", .data = try script(&buf, core.version), .flags = .{ .permissions = .fromMode(0o755) } });
        try w.tmp.dir.symLink(io, "versions/" ++ core.version, "current", .{ .is_directory = true });
        w.root = try w.tmp.dir.realPathFileAlloc(io, ".", testing.allocator);
        errdefer testing.allocator.free(w.root);
        w.exe = try std.fmt.allocPrint(testing.allocator, "{s}/versions/{s}/bayerz", .{ w.root, core.version });
        errdefer testing.allocator.free(w.exe);
        w.sk = t.key(io);

        const plat = release.platform.?;
        var name_buf: [128]u8 = undefined;
        const root_name = try std.fmt.bufPrint(&name_buf, "bayerz-{s}-{s}", .{ next, plat });
        w.archive = try t.releaseArchive(testing.allocator, root_name, try script(&buf, new_program_says), "decode");
        var sums: std.Io.Writer.Allocating = .init(testing.allocator);
        defer sums.deinit();
        var archive_name_buf: [140]u8 = undefined;
        const archive_name = try std.fmt.bufPrint(&archive_name_buf, "{s}.tar.gz", .{root_name});
        try t.sumLine(&sums.writer, archive_name, w.archive);
        w.sums = try sums.toOwnedSlice();
        w.sig = try t.sign(testing.allocator, w.sk, w.sums);
        w.files = .{
            .{ try std.fmt.bufPrint(&w.urls[0], "https://example.org/r/latest/download/SHA256SUMS", .{}), w.sums },
            .{ try std.fmt.bufPrint(&w.urls[1], "https://example.org/r/latest/download/SHA256SUMS.minisig", .{}), w.sig },
            .{ try std.fmt.bufPrint(&w.urls[2], "https://example.org/r/download/v{s}/{s}", .{ next, archive_name }), w.archive },
        };
        w.server = .{ .files = &w.files };
    }

    fn deinit(w: *World) void {
        testing.allocator.free(w.root);
        for ([_][]u8{ w.exe, w.sums, w.sig, w.archive }) |s| testing.allocator.free(s);
        w.tmp.cleanup();
    }

    fn setup(w: *World) cli.Setup {
        return .{ .decoder = .in_process, .update = .{
            .exe = w.exe,
            .key = w.sk.publicKey(),
            .fetcher = w.server.fetcher(),
            .releases_url = "https://example.org/r",
        } };
    }

    fn current(w: *World, buf: *install.NameBuffer) !?[]const u8 {
        return install.read(testing.io, w.tmp.dir, .current, buf);
    }
};

/// A version after this one.
fn nextVersion(buf: []u8) ![]const u8 {
    const v = try release.Version.parse(core.version);
    return std.fmt.bufPrint(buf, "{d}.{d}.{d}", .{ v.major, v.minor, v.patch + 1 });
}

test "update installs a newer signed release, and rollback goes back" {
    if (release.platform == null) return error.SkipZigTest;
    var vbuf: [32]u8 = undefined;
    const next = try nextVersion(&vbuf);
    var w: World = undefined;
    try w.init(next, next);
    defer w.deinit();
    var buf: install.NameBuffer = undefined;

    var check = try cli_testing.runWith(w.setup(), &.{ "update", "--check" });
    defer check.deinit();
    try testing.expectEqual(cli.ExitCode.ok, check.code);
    try cli_testing.expectContains(check.out.written(), "is available");
    try testing.expectEqualStrings(core.version, (try w.current(&buf)).?);

    var r = try cli_testing.runWith(w.setup(), &.{"update"});
    defer r.deinit();
    try testing.expectEqual(cli.ExitCode.ok, r.code);
    try cli_testing.expectContains(r.out.written(), "Updated to");
    try testing.expectEqualStrings(next, (try w.current(&buf)).?);
    try testing.expectEqualStrings(core.version, (try install.read(testing.io, w.tmp.dir, .previous, &buf)).?);

    var back = try cli_testing.runWith(w.setup(), &.{ "update", "--rollback", "--json" });
    defer back.deinit();
    try testing.expectEqual(cli.ExitCode.ok, back.code);
    try cli_testing.expectContains(back.out.written(), "\"rolled_back\"");
    try testing.expectEqualStrings(core.version, (try w.current(&buf)).?);
}

test "update changes nothing when a check fails" {
    if (release.platform == null) return error.SkipZigTest;
    var vbuf: [32]u8 = undefined;
    const next = try nextVersion(&vbuf);
    var buf: install.NameBuffer = undefined;

    // Another key signed the release.
    {
        var w: World = undefined;
        try w.init(next, next);
        defer w.deinit();
        var setup = w.setup();
        setup.update.key = t.key(testing.io).publicKey();
        var r = try cli_testing.runWith(setup, &.{"update"});
        defer r.deinit();
        try testing.expectEqual(cli.ExitCode.invalid_input, r.code);
        try cli_testing.expectContains(r.err.written(), "signature");
        try testing.expectEqualStrings(core.version, (try w.current(&buf)).?);
        try testing.expectEqual(@as(usize, 2), w.server.asked); // the archive is never asked for
    }
    // The archive is not the one signed for.
    {
        var w: World = undefined;
        try w.init(next, next);
        defer w.deinit();
        w.archive[w.archive.len / 2] ^= 1;
        var r = try cli_testing.runWith(w.setup(), &.{"update"});
        defer r.deinit();
        try testing.expectEqual(cli.ExitCode.invalid_input, r.code);
        try cli_testing.expectContains(r.err.written(), "checksum");
        try testing.expectEqualStrings(core.version, (try w.current(&buf)).?);
    }
    // The new program does not say it is the version it was published as.
    {
        var w: World = undefined;
        try w.init(next, "9.9.9");
        defer w.deinit();
        var r = try cli_testing.runWith(w.setup(), &.{"update"});
        defer r.deinit();
        try testing.expectEqual(cli.ExitCode.failure, r.code);
        try cli_testing.expectContains(r.err.written(), "does not run");
        try testing.expectEqualStrings(core.version, (try w.current(&buf)).?);
        try testing.expectError(error.FileNotFound, w.tmp.dir.access(testing.io, try std.fmt.bufPrint(&vbuf, "versions/{s}", .{next}), .{}));
    }
}

test "update leaves alone what install.sh did not lay out, and older releases" {
    if (release.platform == null) return error.SkipZigTest;
    // The latest release is this one.
    {
        var w: World = undefined;
        try w.init(core.version, core.version);
        defer w.deinit();
        var r = try cli_testing.runWith(w.setup(), &.{ "update", "--json" });
        defer r.deinit();
        try testing.expectEqual(cli.ExitCode.ok, r.code);
        try cli_testing.expectContains(r.out.written(), "\"available\":false");
    }
    var vbuf: [32]u8 = undefined;
    const next = try nextVersion(&vbuf);
    var w: World = undefined;
    try w.init(next, next);
    defer w.deinit();
    for ([_][]const u8{ "/usr/bin/bayerz", "/opt/bayerz/bayerz" }) |exe| {
        var setup = w.setup();
        setup.update.exe = exe;
        var r = try cli_testing.runWith(setup, &.{"update"});
        defer r.deinit();
        try testing.expectEqual(cli.ExitCode.unsupported, r.code);
        try cli_testing.expectContains(r.err.written(), "not installed by install.sh");
        var rb = try cli_testing.runWith(setup, &.{ "update", "--rollback" });
        defer rb.deinit();
        try testing.expectEqual(cli.ExitCode.unsupported, rb.code);
        // Looking is fine anywhere.
        var c = try cli_testing.runWith(setup, &.{ "update", "--check" });
        defer c.deinit();
        try testing.expectEqual(cli.ExitCode.ok, c.code);
    }
    // The path looks right but `current` is not a link: nothing is downloaded either.
    try w.tmp.dir.deleteFile(testing.io, "current");
    try w.tmp.dir.createDirPath(testing.io, "current");
    var plain = try cli_testing.runWith(w.setup(), &.{"update"});
    defer plain.deinit();
    try testing.expectEqual(cli.ExitCode.unsupported, plain.code);
    try w.tmp.dir.deleteDir(testing.io, "current");
    try w.tmp.dir.symLink(testing.io, "versions/" ++ core.version, "current", .{ .is_directory = true });
    // Only the two --check runs downloaded anything: two files each.
    try testing.expectEqual(@as(usize, 4), w.server.asked);
    // No key built in.
    var setup = w.setup();
    setup.update.key = null;
    var r = try cli_testing.runWith(setup, &.{"update"});
    defer r.deinit();
    try testing.expectEqual(cli.ExitCode.unsupported, r.code);
    // No earlier version to go back to.
    var rb = try cli_testing.runWith(w.setup(), &.{ "update", "--rollback" });
    defer rb.deinit();
    try testing.expectEqual(cli.ExitCode.failure, rb.code);
    // Arguments.
    for ([_][]const []const u8{ &.{ "update", "--check", "--rollback" }, &.{ "update", "now" } }) |args| {
        var u = try cli_testing.runWith(w.setup(), args);
        defer u.deinit();
        try testing.expectEqual(cli.ExitCode.usage, u.code);
    }
}

test "update keeps the new version when old ones cannot be removed, and runs one at a time" {
    if (release.platform == null) return error.SkipZigTest;
    if (std.os.linux.geteuid() == 0) return error.SkipZigTest; // root removes it all the same
    var vbuf: [32]u8 = undefined;
    const next = try nextVersion(&vbuf);
    var w: World = undefined;
    try w.init(next, next);
    defer w.deinit();
    var buf: install.NameBuffer = undefined;
    const io = testing.io;

    // Another update holds the install.
    {
        const held = try install.lock(io, w.tmp.dir);
        defer install.unlock(io, held);
        var busy = try cli_testing.runWith(w.setup(), &.{"update"});
        defer busy.deinit();
        try testing.expectEqual(cli.ExitCode.failure, busy.code);
        try cli_testing.expectContains(busy.err.written(), "another 'bayerz update'");
        try testing.expectEqualStrings(core.version, (try w.current(&buf)).?);
        var rb = try cli_testing.runWith(w.setup(), &.{ "update", "--rollback" });
        defer rb.deinit();
        try cli_testing.expectContains(rb.err.written(), "another 'bayerz update'");
    }

    try w.tmp.dir.createDirPath(io, "versions/0.0.1/inner");
    try w.tmp.dir.setFilePermissions(io, "versions/0.0.1", .fromMode(0o500), .{});
    defer w.tmp.dir.setFilePermissions(io, "versions/0.0.1", .fromMode(0o755), .{}) catch {};
    var r = try cli_testing.runWith(w.setup(), &.{"update"});
    defer r.deinit();
    try testing.expectEqual(cli.ExitCode.ok, r.code);
    try cli_testing.expectContains(r.err.written(), "could not be removed");
    try testing.expectEqualStrings(next, (try w.current(&buf)).?);
    try w.tmp.dir.access(io, "current/bayerz", .{});
}

test "update says so when the latest release is older than this one" {
    if (release.platform == null) return error.SkipZigTest;
    const v = try release.Version.parse(core.version);
    if (v.patch == 0) return error.SkipZigTest;
    var vbuf: [32]u8 = undefined;
    const older = try std.fmt.bufPrint(&vbuf, "{d}.{d}.{d}", .{ v.major, v.minor, v.patch - 1 });
    var w: World = undefined;
    try w.init(older, older);
    defer w.deinit();
    var r = try cli_testing.runWith(w.setup(), &.{"update"});
    defer r.deinit();
    try testing.expectEqual(cli.ExitCode.ok, r.code);
    try cli_testing.expectContains(r.out.written(), "older than this one");
    var j = try cli_testing.runWith(w.setup(), &.{ "update", "--check", "--json" });
    defer j.deinit();
    try cli_testing.expectContains(j.out.written(), "\"older\":true");
    try cli_testing.expectContains(j.out.written(), "\"installable\":true");
    var buf: install.NameBuffer = undefined;
    try testing.expectEqualStrings(core.version, (try w.current(&buf)).?);
}
