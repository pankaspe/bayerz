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

const Mode = enum { install, check, rollback };

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var mode: Mode = .install;
    for (ctx.args) |a| {
        const m: Mode = if (std.mem.eql(u8, a, "--check")) .check else if (std.mem.eql(u8, a, "--rollback")) .rollback else return ctx.fail(.usage, "update: unknown argument '{s}' (bayerz help update)", .{a});
        if (mode != .install) return ctx.fail(.usage, "update: give --check or --rollback, not both", .{});
        mode = m;
    }
    const location = ctx.update.location();
    if (mode == .rollback) return rollback(ctx, location);

    if (ctx.update.key == null) return checkFailed(ctx, error.NoKey, null);
    if (release.platform == null) return checkFailed(ctx, error.NoPlatform, null);
    const installed = dist.update.Installed.read(ctx.io, location);
    const is_managed = installed != null;
    if (mode == .install and !is_managed) return notManaged(ctx);

    var session: dist.update.Session = .init(ctx.gpa, ctx.io, ctx.update);
    defer session.deinit();
    var latest = session.latest() catch |e| return checkFailed(ctx, e, &session);
    defer latest.deinit(ctx.gpa);
    const archive = latest.archive;
    const order = latest.order;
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
    var programs = session.programs(&latest) catch |e| return switch (e) {
        error.WrongChecksum => ctx.fail(.invalid_input, "{s} does not match its checksum: nothing was changed", .{archive.name}),
        error.BadArchive => ctx.fail(.invalid_input, "{s} is not laid out as a release: nothing was changed", .{archive.name}),
        error.UrlTooLong => ctx.fail(.failure, "the releases URL is too long", .{}),
        else => |x| fetchFailed(ctx, x, &session),
    };
    defer programs.deinit(ctx.gpa);

    const loc = location.?;
    var name_buf: [32]u8 = undefined;
    const name = std.fmt.bufPrint(&name_buf, "{f}", .{archive.version}) catch unreachable;
    var why: ?anyerror = null;
    const activated = dist.update.apply(ctx.gpa, ctx.io, loc, &installed.?, archive.version, &programs, &why) catch |e| return switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        error.NotManaged => notManaged(ctx),
        error.Busy, error.CannotLock, error.CannotOpen => |x| holdFailed(ctx, loc.root, x, why),
        error.Changed => ctx.fail(.failure, "another version was installed in {s} meanwhile: nothing was changed", .{loc.root}),
        error.AlreadyCurrent => ctx.fail(.failure, "{s} is already the current version in {s}", .{ name, loc.root }),
        error.CannotWrite => ctx.fail(.failure, "cannot write {s}/versions/{s}: {s}: nothing was changed", .{ loc.root, name, reason(why) }),
        error.DoesNotRun => ctx.fail(.failure, "the new version does not run on this machine: nothing was changed", .{}),
        error.CannotSwitch => ctx.fail(.failure, "cannot switch to {s}: {s}: nothing was changed", .{ name, reason(why) }),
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

fn rollback(ctx: *const cli.Context, location: ?install.Location) cli.Error!cli.ExitCode {
    const loc = location orelse return notManaged(ctx);
    var why: ?anyerror = null;
    const s = dist.update.back(ctx.io, loc, null, &why) catch |e| return switch (e) {
        error.Changed => unreachable, // only of versions shown before
        error.NoPrevious => ctx.fail(.failure, "no earlier version is kept in {s}: nothing to go back to", .{loc.root}),
        error.NotManaged => notManaged(ctx),
        error.Busy, error.CannotLock, error.CannotOpen => |x| holdFailed(ctx, loc.root, x, why),
        error.CannotSwitch => ctx.fail(.failure, "cannot go back: {s}", .{reason(why)}),
    };
    if (ctx.json) {
        try std.json.Stringify.value(.{ .rolled_back = .{ .from = s.fromName(), .to = s.toName() } }, .{}, ctx.out);
        try ctx.out.writeByte('\n');
    } else {
        try ctx.out.print("Back to {s}; {s} is kept, and another --rollback returns to it.\n", .{ s.toName(), s.fromName() });
    }
    return .ok;
}

fn notManaged(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    return ctx.fail(.unsupported, "this copy of Bayerz ({s}) was not installed by install.sh: update it the way it was installed (a package manager, or by hand)", .{ctx.update.exe orelse "unknown path"});
}

fn reason(why: ?anyerror) []const u8 {
    return if (why) |e| @errorName(e) else "unknown";
}

fn holdFailed(ctx: *const cli.Context, root: []const u8, e: error{ Busy, CannotLock, CannotOpen }, why: ?anyerror) cli.Error!cli.ExitCode {
    return switch (e) {
        error.Busy => ctx.fail(.failure, "another 'bayerz update' is changing {s}: try again when it is done", .{root}),
        error.CannotLock => ctx.fail(.failure, "cannot lock {s}/.lock: {s}", .{ root, reason(why) }),
        error.CannotOpen => ctx.fail(.failure, "cannot open {s}: {s}", .{ root, reason(why) }),
    };
}

/// `session`: null before anything was asked for.
fn checkFailed(ctx: *const cli.Context, e: dist.update.CheckError, session: ?*const dist.update.Session) cli.Error!cli.ExitCode {
    const platform = release.platform orelse "";
    return switch (e) {
        error.NoKey => ctx.fail(.unsupported, "this build carries no release key, so it cannot check an update: update it the way it was built", .{}),
        error.NoPlatform => ctx.fail(.unsupported, "no release is published for this platform", .{}),
        error.NotARelease => ctx.fail(.unsupported, "this build's version ({s}) is not a release version", .{core.version}),
        error.UrlTooLong => ctx.fail(.failure, "the releases URL is too long", .{}),
        error.NoArchive => ctx.fail(.unsupported, "the latest release has no archive for {s}", .{platform}),
        error.TwoArchives => ctx.fail(.invalid_input, "the latest release lists two archives for {s}: nothing was changed", .{platform}),
        error.SumsMalformed => ctx.fail(.invalid_input, "the latest release's SHA256SUMS is signed but not laid out as expected: nothing was changed", .{}),
        error.OutOfMemory, error.Network, error.Certificates, error.NotFound, error.BadResponse, error.TimedOut, error.Stopped, error.NotHttps, error.TooManyRedirects, error.TooLarge => |x| fetchFailed(ctx, x, session.?),
        else => |x| ctx.fail(.invalid_input, "the latest release's signature does not check out ({t}): nothing was changed", .{x}),
    };
}

fn fetchFailed(ctx: *const cli.Context, e: dist.fetch.Error, session: *const dist.update.Session) cli.Error!cli.ExitCode {
    const what = session.file;
    return switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        error.Network => ctx.fail(.failure, "cannot download {s}: no connection to GitHub ({s})", .{ what, session.https.detail }),
        error.Certificates => ctx.fail(.failure, "cannot read the system's root certificates, needed for HTTPS (is ca-certificates installed?)", .{}),
        error.NotFound => ctx.fail(.failure, "{s} is not on GitHub: no release is published yet", .{what}),
        error.BadResponse => ctx.fail(.failure, "cannot download {s}: GitHub answered with status {d}", .{ what, session.https.status }),
        error.TimedOut => ctx.fail(.failure, "cannot download {s}: GitHub stopped answering", .{what}),
        error.Stopped, error.NotHttps, error.TooManyRedirects, error.TooLarge => ctx.fail(.failure, "cannot download {s}: {t}", .{ what, e }),
    };
}

// --- Tests ---------------------------------------------------------------------------------

const testing = std.testing;
const t = dist.testing;
const cli_testing = @import("../testing.zig");

const World = t.World;
const nextVersion = t.nextVersion;

fn setupOf(w: *World) cli.Setup {
    return .{ .decoder = .in_process, .update = w.source() };
}

test "update installs a newer signed release, and rollback goes back" {
    if (release.platform == null) return error.SkipZigTest;
    var vbuf: [32]u8 = undefined;
    const next = try nextVersion(&vbuf);
    var w: World = undefined;
    try w.init(next, next);
    defer w.deinit();
    var buf: install.NameBuffer = undefined;

    var check = try cli_testing.runWith(setupOf(&w), &.{ "update", "--check" });
    defer check.deinit();
    try testing.expectEqual(cli.ExitCode.ok, check.code);
    try cli_testing.expectContains(check.out.written(), "is available");
    try testing.expectEqualStrings(core.version, (try w.current(&buf)).?);

    var r = try cli_testing.runWith(setupOf(&w), &.{"update"});
    defer r.deinit();
    try testing.expectEqual(cli.ExitCode.ok, r.code);
    try cli_testing.expectContains(r.out.written(), "Updated to");
    try testing.expectEqualStrings(next, (try w.current(&buf)).?);
    try testing.expectEqualStrings(core.version, (try install.read(testing.io, w.tmp.dir, .previous, &buf)).?);

    var back = try cli_testing.runWith(setupOf(&w), &.{ "update", "--rollback", "--json" });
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
        var setup = setupOf(&w);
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
        var r = try cli_testing.runWith(setupOf(&w), &.{"update"});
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
        var r = try cli_testing.runWith(setupOf(&w), &.{"update"});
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
        var r = try cli_testing.runWith(setupOf(&w), &.{ "update", "--json" });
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
        var setup = setupOf(&w);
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
    var plain = try cli_testing.runWith(setupOf(&w), &.{"update"});
    defer plain.deinit();
    try testing.expectEqual(cli.ExitCode.unsupported, plain.code);
    try w.tmp.dir.deleteDir(testing.io, "current");
    try w.tmp.dir.symLink(testing.io, "versions/" ++ core.version, "current", .{ .is_directory = true });
    // Only the two --check runs downloaded anything: two files each.
    try testing.expectEqual(@as(usize, 4), w.server.asked);
    // No key built in.
    var setup = setupOf(&w);
    setup.update.key = null;
    var r = try cli_testing.runWith(setup, &.{"update"});
    defer r.deinit();
    try testing.expectEqual(cli.ExitCode.unsupported, r.code);
    // No earlier version to go back to.
    var rb = try cli_testing.runWith(setupOf(&w), &.{ "update", "--rollback" });
    defer rb.deinit();
    try testing.expectEqual(cli.ExitCode.failure, rb.code);
    // Arguments.
    for ([_][]const []const u8{ &.{ "update", "--check", "--rollback" }, &.{ "update", "now" } }) |args| {
        var u = try cli_testing.runWith(setupOf(&w), args);
        defer u.deinit();
        try testing.expectEqual(cli.ExitCode.usage, u.code);
    }
}

test "update keeps the new version when old ones cannot be removed, and runs one at a time" {
    if (release.platform == null) return error.SkipZigTest;
    if (core.testing.isRoot()) return error.SkipZigTest; // root removes it all the same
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
        var busy = try cli_testing.runWith(setupOf(&w), &.{"update"});
        defer busy.deinit();
        try testing.expectEqual(cli.ExitCode.failure, busy.code);
        try cli_testing.expectContains(busy.err.written(), "another 'bayerz update'");
        try testing.expectEqualStrings(core.version, (try w.current(&buf)).?);
        var rb = try cli_testing.runWith(setupOf(&w), &.{ "update", "--rollback" });
        defer rb.deinit();
        try cli_testing.expectContains(rb.err.written(), "another 'bayerz update'");
    }

    try w.tmp.dir.createDirPath(io, "versions/0.0.1/inner");
    try w.tmp.dir.setFilePermissions(io, "versions/0.0.1", core.permissions(0o500), .{});
    defer w.tmp.dir.setFilePermissions(io, "versions/0.0.1", core.permissions(0o755), .{}) catch {};
    var r = try cli_testing.runWith(setupOf(&w), &.{"update"});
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
    var r = try cli_testing.runWith(setupOf(&w), &.{"update"});
    defer r.deinit();
    try testing.expectEqual(cli.ExitCode.ok, r.code);
    try cli_testing.expectContains(r.out.written(), "older than this one");
    var j = try cli_testing.runWith(setupOf(&w), &.{ "update", "--check", "--json" });
    defer j.deinit();
    try cli_testing.expectContains(j.out.written(), "\"older\":true");
    try cli_testing.expectContains(j.out.written(), "\"installable\":true");
    var buf: install.NameBuffer = undefined;
    try testing.expectEqualStrings(core.version, (try w.current(&buf)).?);
}
