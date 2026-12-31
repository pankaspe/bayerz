//! The steps of an update, the same for `bayerz update` and the window: the latest release
//! looked at, what changed in it, its programs downloaded and checked, installed, and the
//! version before gone back to. Each step says what went wrong as an error; the words are the
//! caller's.

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const minisign = @import("minisign.zig");
const release = @import("release.zig");
const install = @import("install.zig");
const sums = @import("sums.zig");
const fetch = @import("fetch.zig");
const root = @import("root.zig");

/// What an update needs from outside.
pub const Source = struct {
    /// The real path of the running `bayerz`; null: not known.
    exe: ?[]const u8 = null,
    /// The key releases must be signed with; null: none built in.
    key: ?minisign.PublicKey = root.release_key,
    /// Downloads; null: the network, over HTTPS.
    fetcher: ?fetch.Fetcher = null,
    /// Where releases are published (`/latest/download/FILE`, `/download/vX.Y.Z/FILE`).
    releases_url: []const u8 = root.releases_url,
    /// Where the menu's entry goes (`$XDG_DATA_HOME`, else `~/.local/share`); null: nowhere.
    data_home: ?[]const u8 = null,
    /// The desktop is told when the entry changes (not in tests).
    refresh_menu: bool = true,

    pub fn location(s: *const Source) ?install.Location {
        return install.locate(s.exe orelse return null);
    }
};

/// Bounds on what the server may send.
const max_sums = 64 << 10;
const max_archive = 256 << 20;
const max_changes = 4 << 20;

/// The list of changes published beside the archives, signed as they are.
pub const changes_file = "CHANGELOG.md";

pub const CheckError = fetch.Error || release.Error || error{
    /// This build carries no release key.
    NoKey,
    /// No release is published for this platform.
    NoPlatform,
    /// This build's version is not a release's.
    NotARelease,
    UrlTooLong,
};

pub const DownloadError = fetch.Error || error{
    UrlTooLong,
    /// A file is not the one signed for.
    WrongChecksum,
    /// The archive is not laid out as a release.
    BadArchive,
};

/// The latest release, its signature checked.
pub const Latest = struct {
    /// The signed `SHA256SUMS` (owned): `archive` points into it.
    sums_text: []u8,
    archive: release.Archive,
    /// Its version against the running one.
    order: std.math.Order,

    pub fn deinit(l: *Latest, gpa: Allocator) void {
        gpa.free(l.sums_text);
        l.* = undefined;
    }
};

/// The downloads of one update. Not to be moved once used.
pub const Session = struct {
    gpa: Allocator,
    source: Source,
    https: fetch.Https,
    /// The file asked for last, for a diagnostic.
    file: []const u8 = "",

    pub fn init(gpa: Allocator, io: Io, source: Source) Session {
        return .{ .gpa = gpa, .source = source, .https = .init(gpa, io) };
    }

    pub fn deinit(s: *Session) void {
        s.https.deinit();
    }

    fn get(s: *Session, comptime fmt: []const u8, args: anytype, file: []const u8, limit: usize) (fetch.Error || error{UrlTooLong})![]u8 {
        var buf: [1024]u8 = undefined;
        const url = std.fmt.bufPrint(&buf, "{s}/" ++ fmt, .{s.source.releases_url} ++ args) catch return error.UrlTooLong;
        s.file = file;
        const fetcher = s.source.fetcher orelse s.https.fetcher();
        return fetcher.fetch(s.gpa, url, limit);
    }

    /// The latest release for this platform.
    pub fn latest(s: *Session) CheckError!Latest {
        const key = s.source.key orelse return error.NoKey;
        const platform = release.platform orelse return error.NoPlatform;
        const current = release.Version.parse(core.version) catch return error.NotARelease;
        const text = try s.get("latest/download/SHA256SUMS", .{}, "SHA256SUMS", max_sums);
        errdefer s.gpa.free(text);
        const sig = try s.get("latest/download/SHA256SUMS.minisig", .{}, "SHA256SUMS.minisig", minisign.max_signature_file + 1);
        defer s.gpa.free(sig);
        const archive = try release.latest(text, sig, key, platform);
        return .{ .sums_text = text, .archive = archive, .order = archive.version.order(current) };
    }

    /// `l`'s list of changes (owned), checked; null when it was published without one.
    pub fn changes(s: *Session, l: *const Latest) DownloadError!?[]u8 {
        const want = sums.find(l.sums_text, changes_file) catch return null;
        const text = try s.get("download/v{f}/{s}", .{ l.archive.version, changes_file }, changes_file, max_changes);
        errdefer s.gpa.free(text);
        if (!matches(text, &want)) return error.WrongChecksum;
        return text;
    }

    /// `l`'s programs (owned), checked.
    pub fn programs(s: *Session, l: *const Latest) DownloadError!release.Programs {
        const bytes = try s.get("download/v{f}/{s}", .{ l.archive.version, l.archive.name }, l.archive.name, max_archive);
        defer s.gpa.free(bytes);
        if (!matches(bytes, &l.archive.digest)) return error.WrongChecksum;
        return release.unpack(s.gpa, bytes, l.archive.root()) catch |e| switch (e) {
            error.OutOfMemory => error.OutOfMemory,
            else => error.BadArchive,
        };
    }
};

fn matches(bytes: []const u8, want: *const sums.Digest) bool {
    var digest: sums.Digest = undefined;
    std.crypto.hash.sha2.Sha256.hash(bytes, &digest, .{});
    return std.mem.eql(u8, &digest, want);
}

/// The install at `location`: the versions its links name.
pub const Installed = struct {
    current_buf: install.NameBuffer = undefined,
    current_len: usize = 0,
    previous_buf: install.NameBuffer = undefined,
    previous_len: usize = 0,

    /// Null when `location` is no install of `install.sh`'s.
    pub fn read(io: Io, location: ?install.Location) ?Installed {
        const loc = location orelse return null;
        var dir = Io.Dir.cwd().openDir(io, loc.root, .{}) catch return null;
        defer dir.close(io);
        var out: Installed = .{};
        var buf: install.NameBuffer = undefined;
        const c = (install.read(io, dir, .current, &buf) catch return null) orelse return null;
        @memcpy(out.current_buf[0..c.len], c);
        out.current_len = c.len;
        if (install.read(io, dir, .previous, &buf) catch null) |p| {
            @memcpy(out.previous_buf[0..p.len], p);
            out.previous_len = p.len;
        }
        return out;
    }

    pub fn eql(a: *const Installed, b: *const Installed) bool {
        return std.mem.eql(u8, a.current(), b.current()) and std.mem.eql(u8, a.previous() orelse "", b.previous() orelse "");
    }

    /// What starts next.
    pub fn current(i: *const Installed) []const u8 {
        return i.current_buf[0..i.current_len];
    }

    /// What going back returns to, if anything.
    pub fn previous(i: *const Installed) ?[]const u8 {
        return if (i.previous_len == 0) null else i.previous_buf[0..i.previous_len];
    }
};

pub const ApplyError = error{
    OutOfMemory,
    NotManaged,
    /// Another update or rollback holds the install.
    Busy,
    CannotOpen,
    CannotLock,
    AlreadyCurrent,
    CannotWrite,
    /// The new program does not run here, or is not the version it was published as.
    DoesNotRun,
    CannotSwitch,
    /// Another version was installed, or gone back to, since the links were read.
    Changed,
};

/// Installs `programs` as `version` and makes it what starts next. On an error nothing has
/// changed; `why` gets the system's reason, when there is one. `was`: the install as it stood when
/// the version was offered; any other current version by now, or a later one, is left alone.
pub fn apply(gpa: Allocator, io: Io, loc: install.Location, was: *const Installed, version: release.Version, programs: *release.Programs, why: *?anyerror) ApplyError!install.Activated {
    var dir = try openRoot(io, loc, why);
    defer dir.close(io);
    const held = try hold(io, dir, why);
    defer install.unlock(io, held);
    var name_buf: [32]u8 = undefined;
    const name = std.fmt.bufPrint(&name_buf, "{f}", .{version}) catch unreachable;
    const now = Installed.read(io, loc) orelse return error.NotManaged;
    if (std.mem.eql(u8, now.current(), name)) return error.AlreadyCurrent;
    if (!std.mem.eql(u8, now.current(), was.current())) return error.Changed;
    if (release.Version.parse(now.current())) |v| {
        if (v.order(version) == .gt) return error.Changed;
    } else |_| {}
    install.stage(io, dir, name, programs) catch |e| switch (e) {
        error.AlreadyCurrent => return error.AlreadyCurrent,
        error.NotManaged => return error.NotManaged,
        else => {
            why.* = e;
            return error.CannotWrite;
        },
    };
    errdefer install.unstage(io, dir, name);
    // It must run here, and be the version it claims, before it is switched to.
    if (!try runsAs(gpa, io, loc.root, name)) return error.DoesNotRun;
    return install.activate(io, dir, name) catch |e| {
        why.* = e;
        return error.CannotSwitch;
    };
}

pub const BackError = error{ NotManaged, Busy, CannotOpen, CannotLock, NoPrevious, CannotSwitch, Changed };

/// Swaps the version in use and the one before; `was`: both as the person was shown them, null
/// when they were not.
pub fn back(io: Io, loc: install.Location, was: ?*const Installed, why: *?anyerror) BackError!install.Switch {
    var dir = try openRoot(io, loc, why);
    defer dir.close(io);
    const held = try hold(io, dir, why);
    defer install.unlock(io, held);
    if (was) |x| {
        const now = Installed.read(io, loc) orelse return error.NotManaged;
        if (!now.eql(x)) return error.Changed;
    }
    return install.rollback(io, dir) catch |e| switch (e) {
        error.NoPrevious => error.NoPrevious,
        error.NotManaged => error.NotManaged,
        else => {
            why.* = e;
            return error.CannotSwitch;
        },
    };
}

fn openRoot(io: Io, loc: install.Location, why: *?anyerror) error{CannotOpen}!Io.Dir {
    return Io.Dir.cwd().openDir(io, loc.root, .{}) catch |e| {
        why.* = e;
        return error.CannotOpen;
    };
}

fn hold(io: Io, dir: Io.Dir, why: *?anyerror) error{ Busy, CannotLock }!Io.File {
    return install.lock(io, dir) catch |e| {
        if (e == error.Busy) return error.Busy;
        why.* = e;
        return error.CannotLock;
    };
}

/// Runs `ROOT/versions/NAME/bayerz version` and checks it answers `bayerz NAME`.
fn runsAs(gpa: Allocator, io: Io, folder: []const u8, name: []const u8) Allocator.Error!bool {
    const exe = try std.fmt.allocPrint(gpa, "{s}/versions/{s}/bayerz", .{ folder, name });
    defer gpa.free(exe);
    const result = std.process.run(gpa, io, .{
        .argv = &.{ exe, "version" },
        .stdout_limit = .limited(256),
        .stderr_limit = .limited(4096),
        .timeout = .{ .duration = .{ .raw = .fromSeconds(30), .clock = .awake } },
    }) catch return false;
    defer gpa.free(result.stdout);
    defer gpa.free(result.stderr);
    if (!result.term.success()) return false;
    var want_buf: [64]u8 = undefined;
    const want = std.fmt.bufPrint(&want_buf, "bayerz {s}\n", .{name}) catch return false;
    return std.mem.eql(u8, result.stdout, want);
}
