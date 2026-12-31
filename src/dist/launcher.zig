//! Bayerz in the desktop's applications menu: a desktop entry and its icon in the person's own
//! data folder, for an install made by `install.sh`. The entry starts what `current` points to,
//! so an update leaves it as it is.
//!
//!   DATA/applications/bayerz.desktop
//!   DATA/icons/hicolor/scalable/apps/bayerz.svg
//!   ROOT/launcher   what was written in each, by its SHA-256
//!
//! Only files Bayerz wrote are changed or removed: one edited by hand stays, and one taken away
//! by hand is not put back by a start.

const std = @import("std");
const Io = std.Io;
const Dir = Io.Dir;
const Allocator = std.mem.Allocator;
const Sha256 = std.crypto.hash.sha2.Sha256;
const install = @import("install.zig");

pub const icon = @embedFile("logo_svg");

/// Where the files go.
pub const Place = struct {
    location: install.Location,
    /// `$XDG_DATA_HOME`, else `~/.local/share`; absolute.
    data_home: []const u8,
};

const Kind = enum { entry, icon };

const folders: std.EnumArray(Kind, []const u8) = .init(.{ .entry = "applications", .icon = "icons/hicolor/scalable/apps" });
const names: std.EnumArray(Kind, []const u8) = .init(.{ .entry = "bayerz.desktop", .icon = "bayerz.svg" });
const stamp_name = "launcher";

/// The RAW files Bayerz opens that desktops have a name for.
const types = [_][]const u8{
    "image/x-adobe-dng",     "image/x-canon-cr2",  "image/x-canon-cr3",   "image/x-fuji-raf",
    "image/x-nikon-nef",     "image/x-nikon-nrw",  "image/x-olympus-orf", "image/x-panasonic-rw",
    "image/x-panasonic-rw2", "image/x-pentax-pef", "image/x-sony-arw",    "image/x-sony-sr2",
};

pub const Error = error{
    /// The install's path cannot be written in a desktop entry.
    BadPath,
    /// The program is not the install's current version.
    NotCurrent,
} || Allocator.Error;

/// The desktop entry of the install at `root` (owned).
pub fn entryText(gpa: Allocator, root: []const u8) Error![]u8 {
    for (root) |c| if (c < 0x20 or c == 0x7f) return error.BadPath;
    if (!std.unicode.utf8ValidateSlice(root)) return error.BadPath;
    var out: Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    write(&out.writer, root) catch return error.OutOfMemory;
    return out.toOwnedSlice();
}

fn write(w: *Io.Writer, root: []const u8) Io.Writer.Error!void {
    try w.writeAll(
        \\[Desktop Entry]
        \\Type=Application
        \\Version=1.0
        \\Name=Bayerz
        \\GenericName=RAW Photo Editor
        \\GenericName[it]=Editor di foto RAW
        \\Comment=Browse and develop your RAW photos
        \\Comment[it]=Sfoglia e sviluppa le tue foto RAW
        \\Keywords=photo;photography;raw;develop;darkroom;library;
        \\Keywords[it]=foto;fotografia;raw;sviluppo;camera oscura;libreria;
        \\Categories=Graphics;Photography;
        \\Icon=bayerz
        \\Terminal=false
        \\StartupNotify=false
        \\StartupWMClass=bayerz
        \\
    );
    // Gone with the install, the entry shows no more, even when it was left behind.
    try w.writeAll("TryExec=");
    for (root) |c| try w.writeAll(if (c == '\\') "\\\\" else &.{c});
    try w.writeAll("/current/bayerz\nExec=\"");
    // Quoted for the command line, then its backslashes doubled again as any value's.
    for (root) |c| switch (c) {
        '\\' => try w.writeAll("\\\\\\\\"),
        '"', '`', '$' => try w.print("\\\\{c}", .{c}),
        '%' => try w.writeAll("%%"),
        else => try w.writeByte(c),
    };
    try w.writeAll("/current/bayerz\" darkroom %F\nMimeType=");
    for (types) |t| try w.print("{s};", .{t});
    try w.writeByte('\n');
}

const Digest = [Sha256.digest_length]u8;

fn digestOf(bytes: []const u8) Digest {
    var d: Digest = undefined;
    Sha256.hash(bytes, &d, .{});
    return d;
}

/// What Bayerz last wrote in each file.
const Stamp = std.EnumArray(Kind, ?Digest);

fn readStamp(io: Io, root: Dir) Stamp {
    var s: Stamp = .initFill(null);
    var buf: [512]u8 = undefined;
    const text = root.readFile(io, stamp_name, &buf) catch return s;
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const at = std.mem.indexOfScalar(u8, line, ' ') orelse continue;
        const kind = std.meta.stringToEnum(Kind, line[0..at]) orelse continue;
        var d: Digest = undefined;
        if (line.len - at - 1 != 2 * d.len) continue;
        _ = std.fmt.hexToBytes(&d, line[at + 1 ..]) catch continue;
        s.set(kind, d);
    }
    return s;
}

fn writeStamp(io: Io, root: Dir, s: *const Stamp) !void {
    var buf: [512]u8 = undefined;
    var w: Io.Writer = .fixed(&buf);
    for (std.enums.values(Kind)) |k| if (s.get(k)) |d| w.print("{t} {x}\n", .{ k, &d }) catch unreachable;
    try replace(io, root, stamp_name, w.buffered());
}

fn replace(io: Io, dir: Dir, name: []const u8, bytes: []const u8) !void {
    var atomic = try dir.createFileAtomic(io, name, .{ .replace = true, .permissions = .fromMode(0o644) });
    defer atomic.deinit(io);
    var fw = atomic.file.writer(io, &.{});
    fw.interface.writeAll(bytes) catch return fw.err orelse error.WriteFailed;
    try atomic.replace(io);
}

const Found = union(enum) { missing, ours, other };

/// What is at `kind`'s place: nothing, what the stamp says Bayerz wrote, or anything else.
fn look(io: Io, data: Dir, kind: Kind, stamp: ?Digest) !Found {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const sub = std.fmt.bufPrint(&buf, "{s}/{s}", .{ folders.get(kind), names.get(kind) }) catch unreachable;
    const st = data.statFile(io, sub, .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return .missing,
        else => return err,
    };
    if (st.kind != .file) return .other;
    var bytes: [32 << 10]u8 = undefined;
    const got = data.readFile(io, sub, &bytes) catch return .other;
    const d = digestOf(got);
    return if (stamp != null and std.mem.eql(u8, &stamp.?, &d)) .ours else .other;
}

pub const How = enum {
    /// The window starting: what the person took away stays away.
    start,
    /// Asked for: put back too.
    asked,
};

pub const Put = struct {
    /// A file was written.
    written: bool = false,
    /// A file Bayerz did not write, or changed since, was left as it is.
    kept: bool = false,
};

/// Puts Bayerz in the menu, or brings what it wrote there up to date.
pub fn put(gpa: Allocator, io: Io, place: Place, how: How) !Put {
    var root = try Dir.cwd().openDir(io, place.location.root, .{});
    defer root.close(io);
    // An older version still running would write its own again.
    var buf: install.NameBuffer = undefined;
    const current = try install.read(io, root, .current, &buf) orelse return error.NotCurrent;
    if (!std.mem.eql(u8, current, place.location.version)) return error.NotCurrent;
    const entry = try entryText(gpa, place.location.root);
    defer gpa.free(entry);
    var data = try Dir.cwd().createDirPathOpen(io, place.data_home, .{});
    defer data.close(io);
    var stamp = readStamp(io, root);
    var out: Put = .{};
    // The icon first: the entry names it.
    for ([_]Kind{ .icon, .entry }) |kind| {
        const bytes: []const u8 = if (kind == .entry) entry else icon;
        const want = digestOf(bytes);
        switch (try look(io, data, kind, stamp.get(kind))) {
            .other => {
                out.kept = true;
                continue;
            },
            .missing => if (how == .start and stamp.get(kind) != null) continue,
            .ours => if (std.mem.eql(u8, &stamp.get(kind).?, &want)) continue,
        }
        // Said before it is written: a file Bayerz wrote is never taken for the person's.
        const before = stamp.get(kind);
        stamp.set(kind, want);
        try writeStamp(io, root, &stamp);
        errdefer {
            stamp.set(kind, before);
            writeStamp(io, root, &stamp) catch {};
        }
        var folder = try data.createDirPathOpen(io, folders.get(kind), .{});
        defer folder.close(io);
        try replace(io, folder, names.get(kind), bytes);
        out.written = true;
    }
    return out;
}

/// Takes Bayerz out of the menu; `written`: something was removed. The next start does not put
/// it back.
pub fn remove(io: Io, place: Place) !Put {
    var root = try Dir.cwd().openDir(io, place.location.root, .{});
    defer root.close(io);
    var out: Put = .{};
    var data = Dir.cwd().openDir(io, place.data_home, .{}) catch |err| switch (err) {
        error.FileNotFound => return out,
        else => return err,
    };
    defer data.close(io);
    const stamp = readStamp(io, root);
    for ([_]Kind{ .entry, .icon }) |kind| switch (try look(io, data, kind, stamp.get(kind))) {
        .missing => {},
        .other => out.kept = true,
        .ours => {
            var folder = try data.openDir(io, folders.get(kind), .{});
            defer folder.close(io);
            try folder.deleteFile(io, names.get(kind));
            out.written = true;
        },
    };
    return out;
}

/// Tells the desktop the entries changed: "Open with" reads a list the desktop's own tool makes.
/// Without the tool, the desktops that need no list go on as they are.
pub fn refresh(gpa: Allocator, io: Io, place: Place) void {
    const folder = std.fs.path.join(gpa, &.{ place.data_home, "applications" }) catch return;
    defer gpa.free(folder);
    const r = std.process.run(gpa, io, .{
        .argv = &.{ "update-desktop-database", "-q", folder },
        .stdout_limit = .limited(4096),
        .stderr_limit = .limited(4096),
        .timeout = .{ .duration = .{ .raw = .fromSeconds(10), .clock = .awake } },
    }) catch return;
    gpa.free(r.stdout);
    gpa.free(r.stderr);
}

test {
    _ = @import("tests/launcher_test.zig");
}
