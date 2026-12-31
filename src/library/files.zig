//! What the user does to photos from the Library, each only when asked: rename, copy or move
//! to a folder, to the system's trash, deleted for good. A photo's sidecar (`NAME.bz`) always
//! goes with it; nothing ever overwrites a file already there. A copy is read back and
//! compared before it counts as made; a move between disks is such a copy, then the original
//! deleted.
//!
//! The trash is the desktop's (the freedesktop.org Trash specification): the home trash for a
//! file on the home's disk, else the disk's own (`.Trash/UID` when the disk has a usable
//! `.Trash`, else `.Trash-UID`), with a `.trashinfo` written for each file so the file manager
//! can put it back.
//!
//! Folders too: made, renamed, and put in the trash with all that is in them; never deleted for
//! good.

const std = @import("std");
const core = @import("bz_core");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const Dir = std.Io.Dir;
const File = std.Io.File;
const linux = @import("bz_core").linux;
const scan = @import("scan.zig");
const pairs = @import("pairs.zig");

/// Added to a photo's name for its sidecar (as the edits write it).
pub const sidecar_extension = ".bz";
/// The longest name a file system takes.
pub const max_name = 255;

/// A name a photo may be given: not empty, not hidden, one name (no '/'), valid UTF-8, no
/// control characters, at most `max_name` bytes with its sidecar's extension.
pub fn validName(name: []const u8) bool {
    if (name.len == 0 or name.len + sidecar_extension.len > max_name) return false;
    if (name[0] == '.' or name[0] == ' ' or name[name.len - 1] == ' ') return false;
    if (!std.unicode.utf8ValidateSlice(name)) return false;
    for (name) |c| if (c == '/' or c < 0x20 or c == 0x7f) return false;
    return true;
}

/// The name a photo called `old` gets when the user types `typed`: the typed name with the
/// photo's own extension (typed again or not, in any case). Null: not a name it may have.
pub fn renamed(buf: []u8, old: []const u8, typed_in: []const u8) ?[]const u8 {
    const ext = std.fs.path.extension(old);
    var typed = std.mem.trim(u8, typed_in, " ");
    if (ext.len > 0 and typed.len > ext.len and std.ascii.eqlIgnoreCase(typed[typed.len - ext.len ..], ext))
        typed = typed[0 .. typed.len - ext.len];
    typed = std.mem.trimEnd(u8, typed, " ");
    if (typed.len == 0 or typed.len + ext.len > buf.len) return null;
    @memcpy(buf[0..typed.len], typed);
    @memcpy(buf[typed.len..][0..ext.len], ext);
    const name = buf[0 .. typed.len + ext.len];
    return if (validName(name)) name else null;
}

/// `name`'s sidecar name in `buf`.
pub fn sidecarName(buf: *[max_name + sidecar_extension.len]u8, name: []const u8) []const u8 {
    std.debug.assert(name.len <= max_name);
    @memcpy(buf[0..name.len], name);
    @memcpy(buf[name.len..][0..sidecar_extension.len], sidecar_extension);
    return buf[0 .. name.len + sidecar_extension.len];
}

fn exists(dir: Dir, io: std.Io, name: []const u8) bool {
    _ = dir.statFile(io, name, .{ .follow_symlinks = false }) catch |err| return err != error.FileNotFound;
    return true;
}

/// Renames `from` in `from_dir` to `to` in `to_dir`, never over a file there
/// (`error.PathAlreadyExists`). Where the file system cannot refuse it itself, it is looked
/// at first.
fn renameKeeping(from_dir: Dir, from: []const u8, to_dir: Dir, to: []const u8, io: std.Io) !void {
    from_dir.renamePreserve(from, to_dir, to, io) catch |err| switch (err) {
        // Neither a rename that refuses nor a hard link: some network and FUSE file systems
        // say it is not permitted. A folder that cannot be written refuses the rename too.
        error.OperationUnsupported, error.PermissionDenied => {
            if (exists(to_dir, io, to)) return error.PathAlreadyExists;
            try from_dir.rename(from, to_dir, to, io);
        },
        else => return err,
    };
}

/// Renames the photo `old` in `folder` (absolute) to `new`, its sidecar with it. Nothing is
/// done when either new name is taken (`error.PathAlreadyExists`); a sidecar that cannot
/// follow puts the photo back.
pub fn rename(io: std.Io, folder: []const u8, old: []const u8, new: []const u8) !void {
    if (!validName(new) or old.len > max_name) return error.InvalidName;
    if (std.mem.eql(u8, old, new)) return;
    var dir = try Dir.openDirAbsolute(io, folder, .{});
    defer dir.close(io);
    var old_buf: [max_name + sidecar_extension.len]u8 = undefined;
    var new_buf: [max_name + sidecar_extension.len]u8 = undefined;
    const old_side = sidecarName(&old_buf, old);
    const new_side = sidecarName(&new_buf, new);
    const has_side = exists(dir, io, old_side);
    // A sidecar left by another photo of that name would become this one's edit.
    if (exists(dir, io, new_side) and !sameName(old, new)) return error.PathAlreadyExists;
    try renameKeeping(dir, old, dir, new, io);
    if (!has_side) return;
    renameKeeping(dir, old_side, dir, new_side, io) catch |err| {
        dir.rename(new, dir, old, io) catch {};
        return err;
    };
}

/// `rename` of a RAW and its JPEG `jpeg`, which takes the new name with its own extension: both
/// or neither.
pub fn renamePair(io: std.Io, folder: []const u8, old: []const u8, new: []const u8, jpeg: []const u8) !void {
    if (std.mem.eql(u8, old, new)) return;
    const stem = new[0 .. new.len - std.fs.path.extension(new).len];
    const ext = std.fs.path.extension(jpeg);
    var buf: [max_name]u8 = undefined;
    if (stem.len + ext.len > buf.len) return error.InvalidName;
    @memcpy(buf[0..stem.len], stem);
    @memcpy(buf[stem.len..][0..ext.len], ext);
    const jpeg_new = buf[0 .. stem.len + ext.len];
    // The JPEG first: a name taken by either leaves both.
    try rename(io, folder, jpeg, jpeg_new);
    rename(io, folder, old, new) catch |err| {
        rename(io, folder, jpeg_new, jpeg) catch |back| std.log.warn("{s}: renamed without its RAW ({t})", .{ jpeg_new, back });
        return err;
    };
}

/// Makes the folder `name` in `parent` (absolute); `error.PathAlreadyExists` when the name is
/// taken.
pub fn makeFolder(io: std.Io, parent: []const u8, name: []const u8) !void {
    if (!validName(name)) return error.InvalidName;
    var dir = try Dir.openDirAbsolute(io, parent, .{});
    defer dir.close(io);
    try dir.createDir(io, name, .default_dir);
}

/// Renames the folder `old` in `parent` (absolute) to `new`, never over anything there
/// (`error.PathAlreadyExists`).
pub fn renameFolder(io: std.Io, parent: []const u8, old: []const u8, new: []const u8) !void {
    if (!validName(new)) return error.InvalidName;
    if (std.mem.eql(u8, old, new)) return;
    var dir = try Dir.openDirAbsolute(io, parent, .{});
    defer dir.close(io);
    try renameKeeping(dir, old, dir, new, io);
}

/// What a folder holds, in it and below.
pub const Inside = struct {
    photos: u32 = 0,
    /// Every other file but the photos' sidecars, hidden ones too.
    others: u32 = 0,
    folders: u32 = 0,
    /// There is more: the count stopped, or a folder could not be read.
    more: bool = false,

    pub fn empty(n: Inside) bool {
        return n.photos == 0 and n.others == 0 and n.folders == 0 and !n.more;
    }
};

/// Counts what is in the folder `path` (absolute), looking at `most` entries at most; links are
/// counted, not followed.
pub fn countInside(gpa: Allocator, io: std.Io, path: []const u8, most: u32) Allocator.Error!Inside {
    var n: Inside = .{};
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var left: std.ArrayList([]const u8) = .empty;
    try left.append(a, path);
    var seen: u32 = 0;
    while (left.pop()) |at| {
        var dir = Dir.openDirAbsolute(io, at, .{ .iterate = true }) catch {
            n.more = true;
            continue;
        };
        defer dir.close(io);
        // A RAW and its JPEG are one photo.
        var names: std.ArrayList(pairs.File) = .empty;
        defer names.deinit(gpa);
        var stopped = false;
        var it = dir.iterate();
        while (it.next(io) catch blk: {
            n.more = true;
            break :blk null;
        }) |e| {
            if (seen == most) {
                n.more = true;
                stopped = true;
                break;
            }
            seen += 1;
            const kind = if (e.kind != .unknown) e.kind else if (dir.statFile(io, e.name, .{ .follow_symlinks = false })) |st| st.kind else |_| .unknown;
            if (kind == .directory) {
                n.folders += 1;
                try left.append(a, try std.fs.path.join(a, &.{ at, e.name }));
            } else if (scan.isPhoto(e.name)) {
                n.photos += 1;
                try names.append(gpa, .{ .path = try a.dupe(u8, e.name) });
            } else if (!sidecarOfPhoto(e.name)) n.others += 1;
        }
        const jpeg = try gpa.alloc(?u32, names.items.len);
        defer gpa.free(jpeg);
        // Only counted, all going together: the names are enough.
        try pairs.byName(gpa, names.items, jpeg);
        for (jpeg) |j| n.photos -= @intFromBool(j != null);
        if (stopped) break;
    }
    return n;
}

fn sidecarOfPhoto(name: []const u8) bool {
    return std.mem.endsWith(u8, name, sidecar_extension) and scan.isPhoto(name[0 .. name.len - sidecar_extension.len]);
}

/// Names that differ in case only: on a file system that ignores case, the same file.
fn sameName(a: []const u8, b: []const u8) bool {
    return std.ascii.eqlIgnoreCase(a, b);
}

pub const Mode = enum { copy, move };

pub const Outcome = enum {
    done,
    /// A file of that name is already in the folder: nothing was done.
    exists,
};

/// Copies or moves the photo `path` (absolute) into `folder` (absolute), its sidecar with it.
/// A copy is read back and compared (`error.NotVerified` and nothing left when it differs);
/// a move on one disk renames, between disks copies then deletes the original. A sidecar left
/// in `folder` by another photo of that name would become this one's edit: `.exists`.
pub fn transfer(io: std.Io, path: []const u8, folder: []const u8, mode: Mode) !Outcome {
    const from_folder = std.fs.path.dirname(path) orelse return error.InvalidName;
    const name = std.fs.path.basename(path);
    if (!validName(name)) return error.InvalidName;
    if (std.mem.eql(u8, from_folder, folder)) return error.SameFolder;
    var src = try Dir.openDirAbsolute(io, from_folder, .{});
    defer src.close(io);
    var dst = try Dir.openDirAbsolute(io, folder, .{});
    defer dst.close(io);
    var side_buf: [max_name + sidecar_extension.len]u8 = undefined;
    const side = sidecarName(&side_buf, name);
    if (exists(dst, io, name) or exists(dst, io, side)) return .exists;

    if (mode == .move) moved: {
        renameKeeping(src, name, dst, name, io) catch |err| switch (err) {
            error.CrossDevice, error.OperationUnsupported => break :moved,
            error.PathAlreadyExists => return .exists,
            else => return err,
        };
        renameKeeping(src, side, dst, side, io) catch |err| {
            if (err == error.FileNotFound) return .done;
            dst.rename(name, src, name, io) catch {};
            return if (err == error.PathAlreadyExists) .exists else err;
        };
        return .done;
    }

    copyVerified(io, src, name, dst) catch |err| return if (err == error.PathAlreadyExists) .exists else err;
    var copied = copySidecar(io, src, side, dst) catch |err| {
        dst.deleteFile(io, name) catch {};
        return if (err == error.PathAlreadyExists) .exists else err;
    };
    if (mode == .copy) return .done;
    // Written since it was copied (a rating, an edit): copied again before the original goes.
    var tries: u8 = 0;
    while (!std.meta.eql(copied, sidecarStamp(src, io, side)) and tries < 3) : (tries += 1) {
        if (copied != null) try dst.deleteFile(io, side);
        copied = copySidecar(io, src, side, dst) catch |err| {
            dst.deleteFile(io, name) catch {};
            return err;
        };
    }
    src.deleteFile(io, name) catch |err| {
        // The original cannot go: no second photo left behind.
        dst.deleteFile(io, name) catch {};
        if (copied != null) dst.deleteFile(io, side) catch {};
        return err;
    };
    if (copied != null) src.deleteFile(io, side) catch |err| std.log.info("{s}: the sidecar moved stays there too ({t})", .{ side, err });
    return .done;
}

/// `transfer` of a RAW and its JPEG `jpeg` (its name, in the same folder): both or neither. A
/// file already in `folder` under either name leaves both.
pub fn transferPair(io: std.Io, path: []const u8, jpeg: []const u8, folder: []const u8, mode: Mode) !Outcome {
    const from = std.fs.path.dirname(path) orelse return error.InvalidName;
    var jpeg_buf: [Dir.max_path_bytes]u8 = undefined;
    var there_buf: [Dir.max_path_bytes]u8 = undefined;
    const jpeg_path = std.fmt.bufPrint(&jpeg_buf, "{s}/{s}", .{ from, jpeg }) catch return error.NameTooLong;
    const jpeg_there = std.fmt.bufPrint(&there_buf, "{s}/{s}", .{ folder, jpeg }) catch return error.NameTooLong;
    // The smaller file first: a name taken, or a folder that takes nothing, is known at once.
    if (try transfer(io, jpeg_path, folder, mode) == .exists) return .exists;
    const raw_done = transfer(io, path, folder, mode) catch |err| {
        undoJpeg(io, jpeg_there, from, mode);
        return err;
    };
    if (raw_done == .exists) undoJpeg(io, jpeg_there, from, mode);
    return raw_done;
}

/// The JPEG just copied or moved to `there` taken back: its RAW did not follow.
fn undoJpeg(io: std.Io, there: []const u8, from: []const u8, mode: Mode) void {
    switch (mode) {
        .copy => deleteForever(io, there) catch |err| std.log.warn("{s}: copied without its RAW ({t})", .{ there, err }),
        .move => {
            const back = transfer(io, there, from, .move) catch |err| {
                return std.log.warn("{s}: moved without its RAW ({t})", .{ there, err });
            };
            if (back == .exists) std.log.warn("{s}: moved without its RAW", .{there});
        },
    }
}

/// What tells one writing of a sidecar from the next.
const Stamp = struct { inode: std.Io.File.INode, size: u64, mtime: i96 };

fn sidecarStamp(dir: Dir, io: std.Io, side: []const u8) ?Stamp {
    const st = dir.statFile(io, side, .{}) catch return null;
    return .{ .inode = st.inode, .size = st.size, .mtime = st.mtime.toNanoseconds() };
}

/// Copies the sidecar `side`, if there is one: what it was when copied.
fn copySidecar(io: std.Io, src: Dir, side: []const u8, dst: Dir) !?Stamp {
    const was = sidecarStamp(src, io, side) orelse return null;
    try copyVerified(io, src, side, dst);
    return was;
}

/// Copies `name` from `src` to `dst` under the same name, made new (never over a file),
/// written to the disk, its modification time kept, then read back and compared. Anything
/// short of that leaves no copy.
fn copyVerified(io: std.Io, src: Dir, name: []const u8, dst: Dir) !void {
    var in = try src.openFile(io, name, .{});
    defer in.close(io);
    const st = try in.stat(io);
    var out = try dst.createFile(io, name, .{ .exclusive = true, .read = true, .permissions = st.permissions });
    var made = true;
    defer if (made) dst.deleteFile(io, name) catch {};
    {
        defer out.close(io);
        var reader = in.reader(io, &.{});
        var buf: [64 << 10]u8 = undefined;
        var writer = out.writer(io, &buf);
        _ = writer.interface.sendFileAll(&reader, .unlimited) catch |err| switch (err) {
            error.ReadFailed => return reader.err.?,
            error.WriteFailed => return writer.err.?,
        };
        writer.interface.flush() catch return writer.err.?;
        try out.setTimestamps(io, .{ .modify_timestamp = .{ .new = st.mtime } });
        try out.sync(io);
        // Read back from the disk, not from what the kernel kept of the writing.
        if (builtin.os.tag == .linux) _ = linux.fadvise(out.handle, 0, 0, linux.POSIX_FADV.DONTNEED);
    }
    if (!try sameBytes(io, src, name, dst, name, st.size)) return error.NotVerified;
    made = false;
}

/// Whether `a` in `a_dir` and `b` in `b_dir` hold the same `size` bytes.
fn sameBytes(io: std.Io, a_dir: Dir, a: []const u8, b_dir: Dir, b: []const u8, size: u64) !bool {
    var fa = try a_dir.openFile(io, a, .{});
    defer fa.close(io);
    var fb = try b_dir.openFile(io, b, .{});
    defer fb.close(io);
    if ((try fb.stat(io)).size != size) return false;
    var ba: [64 << 10]u8 = undefined;
    var bb: [64 << 10]u8 = undefined;
    var at: u64 = 0;
    while (at < size) {
        const want: usize = @intCast(@min(size - at, ba.len));
        const na = try fa.readPositionalAll(io, ba[0..want], at);
        const nb = try fb.readPositionalAll(io, bb[0..want], at);
        if (na != want or nb != want or !std.mem.eql(u8, ba[0..want], bb[0..want])) return false;
        at += want;
    }
    return true;
}

/// Deletes the photo `path` (absolute) and its sidecar for good.
pub fn deleteForever(io: std.Io, path: []const u8) !void {
    const folder = std.fs.path.dirname(path) orelse return error.InvalidName;
    const name = std.fs.path.basename(path);
    if (name.len > max_name) return error.InvalidName;
    var dir = try Dir.openDirAbsolute(io, folder, .{});
    defer dir.close(io);
    try dir.deleteFile(io, name);
    var side_buf: [max_name + sidecar_extension.len]u8 = undefined;
    // The photo is gone: a sidecar that stays is no failure of it.
    dir.deleteFile(io, sidecarName(&side_buf, name)) catch |err| switch (err) {
        error.FileNotFound => {},
        else => std.log.info("{s}: its sidecar stays ({t})", .{ path, err }),
    };
}

// --- The trash.

/// When a file was trashed, by the local clock (`DeletionDate`).
pub const Date = struct { year: u16, month: u8, day: u8, hour: u8, minute: u8, second: u8 };

/// Where the trashes are: the home trash (`$XDG_DATA_HOME/Trash`, absolute) and the user's id
/// (the disks' trashes are named after it).
pub const Trash = struct {
    home: []const u8,
    uid: u32,

    /// The home trash from the environment, as `store.dataDir` finds the data folder.
    pub fn homeOf(arena: Allocator, xdg_data_home: ?[]const u8, home: ?[]const u8) Allocator.Error!?[]const u8 {
        if (xdg_data_home) |x| if (x.len > 0 and x[0] == '/') return try std.fs.path.join(arena, &.{ x, "Trash" });
        if (home) |h| if (h.len > 0 and h[0] == '/') return try std.fs.path.join(arena, &.{ h, ".local", "share", "Trash" });
        return null;
    }
};

/// A `.trashinfo` file's text for the file at `path` (absolute for the home trash, else from
/// the disk's top folder), trashed at `date`.
pub fn trashInfo(w: *std.Io.Writer, path: []const u8, date: Date) std.Io.Writer.Error!void {
    try w.writeAll("[Trash Info]\nPath=");
    try percentEncode(w, path);
    try w.print("\nDeletionDate={d:0>4}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:{d:0>2}\n", .{ date.year, date.month, date.day, date.hour, date.minute, date.second });
}

/// `path` as a URL writes it: bytes other than letters, digits, `-._~` and '/' as `%XX`.
pub fn percentEncode(w: *std.Io.Writer, path: []const u8) std.Io.Writer.Error!void {
    for (path) |c| {
        if (std.ascii.isAlphanumeric(c) or c == '/' or c == '-' or c == '.' or c == '_' or c == '~') {
            try w.writeByte(c);
        } else try w.print("%{X:0>2}", .{c});
    }
}

/// The name a file takes in a trash after `n` others of its name (`n` = 0: its own):
/// "P1010001.2.RW2".
pub fn trashedName(buf: []u8, name: []const u8, n: u32) ?[]const u8 {
    if (n == 0) return if (name.len <= buf.len) blk: {
        @memcpy(buf[0..name.len], name);
        break :blk buf[0..name.len];
    } else null;
    // A sidecar keeps its photo's own extension before ".bz" ("P1.2.RW2.bz" would not be
    // found as P1.2.RW2's): the number goes before the first dot past the start.
    const dot = std.mem.indexOfScalarPos(u8, name, 1, '.') orelse name.len;
    return std.fmt.bufPrint(buf, "{s}.{d}{s}", .{ name[0..dot], n + 1, name[dot..] }) catch null;
}

/// Names tried in a trash at most before giving up.
const max_tries = 10_000;

pub const TrashError = error{
    /// No trash on the file's disk can be used (none made, or a foreign one).
    NoTrash,
    /// Not on this system.
    Unsupported,
};

/// The user running this, as a trash names its owner; 0 where there is no such trash.
pub fn userId() u32 {
    return if (builtin.os.tag == .linux) linux.getuid() else 0;
}

/// Moves the photo `path` (absolute) and its sidecar to the trash, trashed at `date`.
pub fn toTrash(gpa: Allocator, io: std.Io, t: Trash, path: []const u8, date: Date) !void {
    if (builtin.os.tag != .linux) return error.Unsupported else return toTrashOn(gpa, io, t, path, date, true);
}

/// Moves the folder `path` (absolute) and all that is in it to the trash, trashed at `date`.
pub fn folderToTrash(gpa: Allocator, io: std.Io, t: Trash, path: []const u8, date: Date) !void {
    if (builtin.os.tag != .linux) return error.Unsupported else return toTrashOn(gpa, io, t, path, date, false);
}

fn toTrashOn(gpa: Allocator, io: std.Io, t: Trash, given: []const u8, date: Date, sidecar: bool) !void {
    const given_folder = std.fs.path.dirname(given) orelse return error.InvalidName;
    const name = std.fs.path.basename(given);
    if (name.len > max_name) return error.InvalidName;
    var side_buf: [max_name + sidecar_extension.len]u8 = undefined;
    const side = sidecarName(&side_buf, name);
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    // The folder itself, not a link to it: the disk's top is above the real one.
    const folder = try Dir.cwd().realPathFileAlloc(io, given_folder, arena);
    const path = try std.fs.path.join(arena, &.{ folder, name });
    var dir = try Dir.openDirAbsolute(io, folder, .{});
    defer dir.close(io);
    const has_side = sidecar and exists(dir, io, side);

    const at = try trashFor(arena, io, t, path);
    var trash = try Dir.cwd().createDirPathOpen(io, at.dir, .{});
    defer trash.close(io);
    try trash.createDirPath(io, "files");
    try trash.createDirPath(io, "info");
    try trashOne(arena, io, trash, dir, name, try arena.dupe(u8, at.shown(path)), date);
    if (has_side) {
        const side_path = try std.fs.path.join(arena, &.{ folder, side });
        // The photo is in the trash: put back, it finds its sidecar where it was.
        trashOne(arena, io, trash, dir, side, try arena.dupe(u8, at.shown(side_path)), date) catch |err|
            std.log.info("{s}: its sidecar stays ({t})", .{ path, err });
    }
}

const Place = struct {
    /// The trash folder (absolute).
    dir: []const u8,
    /// The top folder of the file's disk, whose trash it is; null: the home trash.
    top: ?[]const u8,

    /// A path as the trash's `.trashinfo` writes it.
    fn shown(p: Place, path: []const u8) []const u8 {
        const top = p.top orelse return path;
        if (std.mem.eql(u8, top, "/")) return path[1..];
        return path[top.len + 1 ..];
    }
};

/// Which trash takes the file at `path`: the home trash when it is on the same disk, else the
/// trash at the top of the file's own disk.
fn trashFor(arena: Allocator, io: std.Io, t: Trash, path: []const u8) !Place {
    const dev = deviceOf(arena, path, true) orelse return error.FileNotFound;
    // The home trash's disk: its folder made first when missing.
    Dir.cwd().createDirPath(io, t.home) catch {};
    if (deviceOf(arena, t.home, false)) |home_dev| if (home_dev == dev) return .{ .dir = t.home, .top = null };

    // The disk's top folder: up while the folder above is still on it.
    var top = std.fs.path.dirname(path) orelse return error.NoTrash;
    while (std.fs.path.dirname(top)) |up| {
        if ((deviceOf(arena, up, false) orelse break) != dev) break;
        top = up;
    }
    const uid = try std.fmt.allocPrint(arena, "{d}", .{t.uid});
    // `.Trash` made by the administrator: a real folder with the sticky bit, never a link.
    const shared = try std.fs.path.join(arena, &.{ top, ".Trash" });
    if (statOf(arena, shared, false)) |st| if (st.mode & linux.S.IFMT == linux.S.IFDIR and st.mode & linux.S.ISVTX != 0) {
        const own = try std.fs.path.join(arena, &.{ shared, uid });
        if (ownFolder(arena, io, own, t.uid)) return .{ .dir = own, .top = top };
    };
    const own = try std.fs.path.join(arena, &.{ top, try std.fmt.allocPrint(arena, ".Trash-{d}", .{t.uid}) });
    if (ownFolder(arena, io, own, t.uid)) return .{ .dir = own, .top = top };
    return error.NoTrash;
}

/// Whether `path` is (or is now made as) a folder of the user's, not a link.
fn ownFolder(arena: Allocator, io: std.Io, path: []const u8, uid: u32) bool {
    Dir.cwd().createDir(io, path, core.permissions(0o700)) catch |err| switch (err) {
        error.PathAlreadyExists => {},
        else => return false,
    };
    const st = statOf(arena, path, false) orelse return false;
    return st.mode & linux.S.IFMT == linux.S.IFDIR and st.uid == uid;
}

fn statOf(arena: Allocator, path: []const u8, follow: bool) ?linux.Statx {
    const z = arena.dupeSentinel(u8, path, 0) catch return null;
    var st: linux.Statx = undefined;
    const flags: u32 = if (follow) 0 else linux.AT.SYMLINK_NOFOLLOW;
    const rc = linux.statx(linux.AT.FDCWD, z, flags, .{ .TYPE = true, .MODE = true, .UID = true }, &st);
    if (linux.errno(rc) != .SUCCESS) return null;
    return st;
}

fn deviceOf(arena: Allocator, path: []const u8, link_itself: bool) ?u64 {
    const st = statOf(arena, path, !link_itself) orelse return null;
    return @as(u64, st.dev_major) << 32 | st.dev_minor;
}

/// `name` in `dir` into the trash `trash` under a name of its own there, its `.trashinfo`
/// (naming it `shown`) written first, as the specification asks.
fn trashOne(arena: Allocator, io: std.Io, trash: Dir, dir: Dir, name: []const u8, shown: []const u8, date: Date) !void {
    var info: std.Io.Writer.Allocating = .init(arena);
    trashInfo(&info.writer, shown, date) catch return error.OutOfMemory;
    var buf: [max_name]u8 = undefined;
    var info_buf: [max_name + 16]u8 = undefined;
    var n: u32 = 0;
    while (n < max_tries) : (n += 1) {
        const as = trashedName(&buf, name, n) orelse return error.NameTooLong;
        const info_name = std.fmt.bufPrint(&info_buf, "info/{s}.trashinfo", .{as}) catch return error.NameTooLong;
        var f = trash.createFile(io, info_name, .{ .exclusive = true, .permissions = core.permissions(0o600) }) catch |err| switch (err) {
            error.PathAlreadyExists => continue,
            else => return err,
        };
        {
            defer f.close(io);
            var fw = f.writer(io, &.{});
            fw.interface.writeAll(info.written()) catch {
                trash.deleteFile(io, info_name) catch {};
                return fw.err orelse error.WriteFailed;
            };
        }
        var files_buf: [max_name + 8]u8 = undefined;
        const to = std.fmt.bufPrint(&files_buf, "files/{s}", .{as}) catch unreachable;
        renameKeeping(dir, name, trash, to, io) catch |err| {
            trash.deleteFile(io, info_name) catch {};
            if (err == error.PathAlreadyExists) continue;
            return err;
        };
        return;
    }
    return error.NoTrash;
}

test {
    _ = @import("tests/files_test.zig");
}
