//! The darkroom's log on this computer, never sent anywhere: `bayerz.log` in Bayerz's state
//! folder (`$XDG_STATE_HOME/bayerz`, else `~/.local/state/bayerz`), and the one before it,
//! half a megabyte each. Errors, warnings, each session's start and end and a crash with its
//! addresses are always written; the detailed log (Settings) adds what the program did and how
//! long it took. The program's `std.log` goes through `logFn`, its crashes through `crashed`.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const posix = std.posix;

pub const file_name = "bayerz.log";
/// The log before it, replaced when `file_name` is full.
pub const old_name = "bayerz.1.log";
/// The most one file holds (a line more, when it fills).
pub const max_bytes = 512 << 10;
/// The longest message written; the rest is cut.
const max_text = 2048;
/// The names in one message, quoted.
const max_names = 4096;

/// What only the detailed log takes (and the terminal with `--timings`): times, what is used.
pub const detail = std.log.scoped(.detail);

const unix = builtin.os.tag != .windows;

pub const Log = struct {
    io: Io,
    dir: Io.Dir,
    file: Io.File,
    lock: Io.Mutex = .init,
    detailed: std.atomic.Value(bool) = .init(false),
    max: u64 = max_bytes,

    /// The log in `folder` (absolute), made when missing.
    pub fn open(io: Io, folder: []const u8) !Log {
        const cwd = Io.Dir.cwd();
        try cwd.createDirPath(io, folder);
        const dir = try cwd.openDir(io, folder, .{});
        errdefer dir.close(io);
        return .{ .io = io, .dir = dir, .file = try openFile(io, dir) };
    }

    pub fn close(l: *Log) void {
        l.file.close(l.io);
        l.dir.close(l.io);
    }

    /// For its owner alone: it names their photos.
    fn openFile(io: Io, dir: Io.Dir) !Io.File {
        const file = try dir.createFile(io, file_name, .{ .truncate = false, .permissions = if (unix) .fromMode(0o600) else .default_file });
        // Two windows write the same file: each line goes to its end, whole.
        if (unix) {
            const flags: posix.O = .{ .ACCMODE = .WRONLY, .APPEND = true };
            _ = posix.system.fcntl(file.handle, posix.F.SETFL, @as(usize, @as(u32, @bitCast(flags))));
        }
        return file;
    }

    fn append(l: *const Log, bytes: []const u8) !void {
        if (unix) return l.file.writeStreamingAll(l.io, bytes);
        try l.file.writePositionalAll(l.io, bytes, try l.file.length(l.io));
    }

    /// Writes one line. A log that cannot be written stops nothing.
    pub fn line(l: *Log, comptime level: std.log.Level, comptime format: []const u8, args: anytype) void {
        const io = l.io;
        const prev = io.swapCancelProtection(.blocked);
        defer _ = io.swapCancelProtection(prev);
        var buf: [max_text + 64]u8 = undefined;
        const bytes = compose(&buf, Io.Clock.real.now(io).toMilliseconds(), level, format, args);
        l.lock.lockUncancelable(io);
        defer l.lock.unlock(io);
        l.turn() catch {};
        l.append(bytes) catch {};
    }

    /// A line of a crash: no lock, no new file.
    fn crashLine(l: *const Log, comptime format: []const u8, args: anytype) void {
        var buf: [max_text + 64]u8 = undefined;
        l.append(compose(&buf, Io.Clock.real.now(l.io).toMilliseconds(), .err, format, args)) catch {};
    }

    /// A full file becomes the old one; the one another window started meanwhile is taken up.
    fn turn(l: *Log) !void {
        if (try l.file.length(l.io) < l.max) return;
        var next = try openFile(l.io, l.dir);
        if (try next.length(l.io) >= l.max) {
            const full = next;
            // Held until the new file is there; closing lets it go.
            defer full.close(l.io);
            full.lock(l.io, .exclusive) catch {};
            // Another window may have done it while this one waited.
            if ((try l.dir.statFile(l.io, file_name, .{})).inode == (try full.stat(l.io)).inode)
                try l.dir.rename(file_name, l.dir, old_name, l.io);
            next = try openFile(l.io, l.dir);
        }
        l.file.close(l.io);
        l.file = next;
    }
};

/// `2026-12-22 21:05:09.120Z error: ...` and a line end, in `buf`; the control characters of
/// a name become spaces, so that one message is one line.
fn compose(buf: *[max_text + 64]u8, ms: i64, comptime level: std.log.Level, comptime format: []const u8, args: anytype) []const u8 {
    var w: Io.Writer = .fixed(buf[0 .. buf.len - 1]);
    writeTime(&w, ms) catch unreachable;
    w.print(" {s}: ", .{level.asText()}) catch unreachable;
    var names: [max_names]u8 = undefined;
    var fixed: std.heap.FixedBufferAllocator = .init(&names);
    w.print(format, quoted(fixed.allocator(), args)) catch {};
    // A cut never leaves half a character.
    const full = w.end == w.buffer.len;
    while (full and w.end > 0 and !std.unicode.utf8ValidateSlice(tail(w.buffered()))) w.end -= 1;
    for (buf[0..w.end]) |*c| if (std.ascii.isControl(c.*)) {
        c.* = ' ';
    };
    buf[w.end] = '\n';
    return buf[0 .. w.end + 1];
}

/// The last character of `bytes`, whole or not.
fn tail(bytes: []const u8) []const u8 {
    var i = bytes.len;
    while (i > 0 and bytes.len - i < 4) {
        i -= 1;
        if (bytes[i] & 0xc0 != 0x80) break;
    }
    return bytes[i..];
}

/// UTC, to the millisecond.
pub fn writeTime(w: *Io.Writer, ms: i64) Io.Writer.Error!void {
    const t: u64 = @intCast(@max(ms, 0));
    const s: std.time.epoch.EpochSeconds = .{ .secs = t / 1000 };
    const day = s.getEpochDay().calculateYearDay();
    const month = day.calculateMonthDay();
    const clock = s.getDaySeconds();
    try w.print("{d:0>4}-{d:0>2}-{d:0>2} {d:0>2}:{d:0>2}:{d:0>2}.{d:0>3}Z", .{ day.year, month.month.numeric(), @as(u32, month.day_index) + 1, clock.getHoursIntoDay(), clock.getMinutesIntoHour(), clock.getSecondsIntoMinute(), t % 1000 });
}

/// `args` with every path and file name between quotes, so that where it ends is known when
/// a copy leaves them out.
fn quoted(a: Allocator, args: anytype) @TypeOf(args) {
    const info = @typeInfo(@TypeOf(args)).@"struct";
    var out = args;
    inline for (info.field_types, info.field_attrs, 0..) |F, attrs, i| {
        if (!attrs.@"comptime") switch (F) {
            []const u8, []u8 => out[i] = quote(a, args[i]),
            [:0]const u8, [:0]u8 => out[i] = quote(a, args[i]),
            else => {},
        };
    }
    return out;
}

fn quote(a: Allocator, s: anytype) @TypeOf(s) {
    if (!isName(s)) return s;
    // Too long for a line: left out, never written without its quotes.
    const empty = struct {
        var bytes = [_:0]u8{ '"', '?', '"' };
    };
    const out = a.allocSentinel(u8, s.len + 2, 0) catch return &empty.bytes;
    out[0] = '"';
    for (out[1..][0..s.len], s) |*to, c| to.* = if (c == '"') '\'' else c;
    out[s.len + 1] = '"';
    return out;
}

/// Whether `s` is a path or a file's name.
pub fn isName(s: []const u8) bool {
    if (s.len == 0) return false;
    if (s[0] == '/' or s[0] == '~' or std.mem.startsWith(u8, s, "./") or std.mem.startsWith(u8, s, "../")) return true;
    if (std.mem.startsWith(u8, s, "file:")) return true;
    return extension(s).len > 0;
}

/// `.ORF` of `_1010001.ORF`: letters and digits, a letter at least; else empty.
pub fn extension(s: []const u8) []const u8 {
    const dot = std.mem.lastIndexOfScalar(u8, s, '.') orelse return "";
    const ext = s[dot + 1 ..];
    if (dot == 0 or ext.len == 0 or ext.len > 8) return "";
    // Words before a dot are no file, unless what follows is one Bayerz reads or writes.
    if (s[dot - 1] == ' ') {
        for ([_][]const u8{ "orf", "ori", "rw2", "raw", "arw", "cr2", "cr3", "nef", "nrw", "pef", "srw", "rwl", "raf", "dng", "jpg", "jpeg", "tif", "tiff", "png", "webp", "icc", "icm", "cube", "bz" }) |known| {
            if (std.ascii.eqlIgnoreCase(ext, known)) return s[dot..];
        }
        return "";
    }
    var letter = false;
    for (ext) |c| {
        if (!std.ascii.isAlphanumeric(c)) return "";
        if (std.ascii.isAlphabetic(c)) letter = true;
    }
    return if (letter) s[dot..] else "";
}

// ---------------------------------------------------------------------------------------------
// The program's own log.

var kept: Log = undefined;
/// `kept` is open.
var on: std.atomic.Value(bool) = .init(false);
/// `--timings`: `detail` on the terminal too.
var terminal_detail: std.atomic.Value(bool) = .init(false);

/// The program's log, while a session runs.
pub fn current() ?*Log {
    return if (on.load(.acquire)) &kept else null;
}

/// Opens the program's log in `folder` and writes the session's start; once.
pub fn begin(io: Io, folder: []const u8) void {
    if (current() != null) return;
    kept = Log.open(io, folder) catch |err| {
        std.log.warn("{s}: no log is kept ({t})", .{ folder, err });
        return;
    };
    on.store(true, .release);
    say("session started: Bayerz " ++ core.version ++ " ({t}, {s}), process {d}", .{ builtin.mode, builtin.cpu.model.name, processId() });
    var buf: [128]u8 = undefined;
    say("system: {s}, {d} processors", .{ system(io, &buf), std.Thread.getCpuCount() catch 0 });
}

/// The session's end, with why; the log is closed.
pub fn end(comptime format: []const u8, args: anytype) void {
    if (current() == null) return;
    say("session ended: " ++ format, args);
    on.store(false, .release);
    kept.close();
}

/// A line always written, to the log alone.
pub fn say(comptime format: []const u8, args: anytype) void {
    if (current()) |l| l.line(.info, format, args);
}

pub fn setDetailed(yes: bool) void {
    const l = current() orelse return;
    if (l.detailed.swap(yes, .acq_rel) != yes) say("detailed log {s}", .{if (yes) "on" else "off"});
}

pub fn showDetail(yes: bool) void {
    terminal_detail.store(yes, .release);
}

/// `std.options.logFn`: the terminal as ever, and the log.
pub fn logFn(comptime level: std.log.Level, comptime scope: @EnumLiteral(), comptime format: []const u8, args: anytype) void {
    const detailed = scope == .detail;
    if (!detailed or terminal_detail.load(.acquire)) std.log.defaultLog(level, if (detailed) .default else scope, format, args);
    const l = current() orelse return;
    const always = level == .err or level == .warn;
    if (always or l.detailed.load(.acquire)) l.line(level, if (scope == .default or detailed) format else "(" ++ @tagName(scope) ++ ") " ++ format, args);
}

pub fn processId() i64 {
    return if (builtin.os.tag == .linux) std.os.linux.getpid() else 0;
}

/// The distribution and its kernel, or the system's name.
fn system(io: Io, buf: []u8) []const u8 {
    if (builtin.os.tag != .linux) return @tagName(builtin.os.tag);
    var file: [4096]u8 = undefined;
    const release = Io.Dir.cwd().readFile(io, "/etc/os-release", &file) catch "";
    const uts = posix.uname();
    return std.fmt.bufPrint(buf, "{s}, Linux {s}", .{ prettyName(release), std.mem.sliceTo(&uts.release, 0) }) catch "Linux";
}

/// `PRETTY_NAME` of an `os-release`.
pub fn prettyName(bytes: []const u8) []const u8 {
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    while (lines.next()) |l| if (std.mem.startsWith(u8, l, "PRETTY_NAME=")) {
        const v = std.mem.trim(u8, l["PRETTY_NAME=".len..], " \r\"'");
        if (v.len > 0 and v.len <= 64) return v;
    };
    return "unknown distribution";
}

// ---------------------------------------------------------------------------------------------
// A crash.

/// The thread writing a crash; 0: none.
var crashing: std.atomic.Value(u64) = .init(0);
var crash_written: std.atomic.Value(bool) = .init(false);

pub const Where = struct {
    /// The address that could not be read or written.
    fault: ?usize = null,
    /// The panic's return address: the trace starts there.
    first: ?usize = null,
    /// The registers at the signal.
    context: ?std.debug.CpuContextPtr = null,
};

/// Writes a crash to the log, on the way down: no lock is taken (the thread may hold it) and
/// each line is written alone, so that what follows cannot lose it. A crash while writing one
/// writes nothing more.
pub fn crashed(what: []const u8, where: Where) void {
    const l = current() orelse return;
    const me: u64 = @intCast(std.Thread.getCurrentId());
    if (crashing.cmpxchgStrong(0, me, .acq_rel, .acquire)) |other| {
        // Another thread's: a moment for it to finish, as the program ends after this one.
        if (other != me) for (0..200) |_| {
            if (crash_written.load(.acquire)) break;
            Io.sleep(l.io, .fromMilliseconds(10), .awake) catch break;
        };
        return;
    }
    defer crash_written.store(true, .release);
    if (where.fault) |a| l.crashLine("crash: {s} at 0x{x}", .{ what, a }) else l.crashLine("crash: {s}", .{what});
    l.crashLine("crash: Bayerz " ++ core.version ++ " ({t}, {s}), process {d}, thread {d}", .{ builtin.mode, builtin.cpu.model.name, processId(), me });
    var addresses: [48]usize = undefined;
    const trace = std.debug.captureCurrentStackTrace(.{ .first_address = where.first, .context = where.context }, &addresses);
    for (trace.return_addresses) |ret| {
        // The call, not the instruction after it.
        const a = ret -| 1;
        const m = moduleOf(a);
        if (m.name.len == 0) l.crashLine("crash:   bayerz 0x{x}", .{a - m.base}) else l.crashLine("crash:   {s}+0x{x}", .{ m.name, a - m.base });
    }
    if (trace.return_addresses.len == 0) l.crashLine("crash:   no trace", .{});
}

const Module = struct { name: []const u8 = "", base: usize = 0 };

/// The library `address` is in, and where it was loaded; the program itself: no name.
fn moduleOf(address: usize) Module {
    if (builtin.object_format != .elf) return .{};
    const Search = struct {
        address: usize,
        found: Module = .{},

        fn visit(info: *posix.dl_phdr_info, _: usize, s: *@This()) error{Found}!void {
            for (info.phdr[0..info.phnum]) |p| {
                if (p.type != .LOAD) continue;
                const start = info.addr + p.vaddr;
                if (s.address < start or s.address >= start + p.memsz) continue;
                const path = if (info.name) |n| std.mem.sliceTo(n, 0) else "";
                s.found = .{ .name = std.fs.path.basename(path), .base = info.addr };
                return error.Found;
            }
        }
    };
    var s: Search = .{ .address = address };
    posix.dl_iterate_phdr(&s, error{Found}, Search.visit) catch {};
    return s.found;
}
