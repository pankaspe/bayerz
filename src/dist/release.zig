//! What a published release says about itself: its signed `SHA256SUMS`, the archive meant for
//! this platform, and the programs inside that archive.

const std = @import("std");
const builtin = @import("builtin");
const minisign = @import("minisign.zig");
const sums = @import("sums.zig");

pub const Version = struct {
    major: u32,
    minor: u32,
    patch: u32,

    /// "X.Y.Z": decimal, no sign, no leading zero, at most 9 digits each.
    pub fn parse(text: []const u8) error{Malformed}!Version {
        var parts = std.mem.splitScalar(u8, text, '.');
        var out: [3]u32 = undefined;
        for (&out) |*n| n.* = try number(parts.next() orelse return error.Malformed);
        if (parts.next() != null) return error.Malformed;
        return .{ .major = out[0], .minor = out[1], .patch = out[2] };
    }

    fn number(text: []const u8) error{Malformed}!u32 {
        if (text.len == 0 or text.len > 9 or (text.len > 1 and text[0] == '0')) return error.Malformed;
        for (text) |c| if (!std.ascii.isDigit(c)) return error.Malformed;
        return std.fmt.parseInt(u32, text, 10) catch error.Malformed;
    }

    pub fn order(a: Version, b: Version) std.math.Order {
        inline for (.{ "major", "minor", "patch" }) |f| {
            const o = std.math.order(@field(a, f), @field(b, f));
            if (o != .eq) return o;
        }
        return .eq;
    }

    pub fn format(v: Version, w: *std.Io.Writer) std.Io.Writer.Error!void {
        try w.print("{d}.{d}.{d}", .{ v.major, v.minor, v.patch });
    }
};

/// The release archive this build comes from, as `tools/release.zig` names it; null where
/// none is published.
pub const platform: ?[]const u8 = if (builtin.os.tag == .linux and builtin.cpu.arch == .x86_64)
    (if (builtin.cpu.has(.x86, .avx2)) "linux-x86_64-v3" else "linux-x86_64-v2")
else
    null;

pub const Error = minisign.Error || error{
    /// `SHA256SUMS` lists no archive for the platform.
    NoArchive,
    /// `SHA256SUMS` lists two archives for the platform.
    TwoArchives,
    /// A line of the signed `SHA256SUMS` is not a `sha256sum` line.
    SumsMalformed,
};

/// The archive a release offers for one platform.
pub const Archive = struct {
    version: Version,
    /// `bayerz-X.Y.Z-PLATFORM.tar.gz`; points into the `SHA256SUMS` text.
    name: []const u8,
    digest: sums.Digest,

    /// The folder the archive holds: its name without `.tar.gz`.
    pub fn root(a: Archive) []const u8 {
        return a.name[0 .. a.name.len - ".tar.gz".len];
    }
};

/// The archive for `plat` that `sums_text` lists, once `signature` proves `sums_text` was
/// signed by `key`. Nothing in the text is looked at before the signature holds.
pub fn latest(sums_text: []const u8, signature: []const u8, key: minisign.PublicKey, plat: []const u8) Error!Archive {
    const sig = try minisign.Signature.fromFile(signature);
    try sig.verify(key, sums_text);
    var found: ?Archive = null;
    var it = sums.iterate(sums_text);
    while (it.next() catch return error.SumsMalformed) |e| {
        const version = archiveVersion(e.name, plat) orelse continue;
        if (found != null) return error.TwoArchives;
        found = .{ .version = version, .name = e.name, .digest = e.digest };
    }
    return found orelse error.NoArchive;
}

/// The version in `bayerz-X.Y.Z-PLAT.tar.gz`, if `name` is that.
fn archiveVersion(name: []const u8, plat: []const u8) ?Version {
    const prefix = "bayerz-";
    const suffix = ".tar.gz";
    if (!std.mem.startsWith(u8, name, prefix) or !std.mem.endsWith(u8, name, suffix)) return null;
    const middle = name[prefix.len .. name.len - suffix.len];
    if (middle.len <= plat.len + 1 or !std.mem.endsWith(u8, middle, plat) or middle[middle.len - plat.len - 1] != '-') return null;
    return Version.parse(middle[0 .. middle.len - plat.len - 1]) catch null;
}

/// The files of a release, as unpacked from its archive.
pub const Programs = struct {
    bayerz: []u8,
    decode: []u8,
    license: []u8,

    pub const names = [_][]const u8{ "bayerz", "bayerz-decode", "LICENSE" };

    pub fn deinit(p: *Programs, gpa: std.mem.Allocator) void {
        for (p.slices()) |s| gpa.free(s.*);
        p.* = undefined;
    }

    pub fn slices(p: *Programs) [3]*[]u8 {
        return .{ &p.bayerz, &p.decode, &p.license };
    }
};

/// The largest file an archive may hold.
pub const max_file = 256 << 20;

pub const UnpackError = std.mem.Allocator.Error || error{
    /// Not a gzip-compressed tar, or cut short.
    Malformed,
    /// An entry other than the folder `root` and the three files in it, or one of them twice
    /// or missing.
    UnexpectedEntry,
};

/// The three files of a release archive whose one folder is `root`. Anything else in the
/// archive (another path, a link, a file twice) refuses it whole.
pub fn unpack(gpa: std.mem.Allocator, archive: []const u8, root: []const u8) UnpackError!Programs {
    var input: std.Io.Reader = .fixed(archive);
    const window = try gpa.alloc(u8, std.compress.flate.max_window_len);
    defer gpa.free(window);
    var gz: std.compress.flate.Decompress = .init(&input, .gzip, window);
    var name_buf: [256]u8 = undefined;
    var link_buf: [256]u8 = undefined;
    var it: std.tar.Iterator = .init(&gz.reader, .{ .file_name_buffer = &name_buf, .link_name_buffer = &link_buf });

    var got: [3]?[]u8 = @splat(null);
    errdefer for (got) |g| if (g) |s| gpa.free(s);
    var seen_root = false;
    while (it.next() catch return error.Malformed) |entry| {
        const name = std.mem.trimEnd(u8, entry.name, "/");
        switch (entry.kind) {
            .directory => {
                if (seen_root or !std.mem.eql(u8, name, root)) return error.UnexpectedEntry;
                seen_root = true;
            },
            .file => {
                if (!std.mem.startsWith(u8, name, root) or name.len <= root.len + 1 or name[root.len] != '/') return error.UnexpectedEntry;
                const i = for (Programs.names, 0..) |n, i| {
                    if (std.mem.eql(u8, name[root.len + 1 ..], n)) break i;
                } else return error.UnexpectedEntry;
                if (got[i] != null or entry.size > max_file) return error.UnexpectedEntry;
                // Grown as the bytes come, not from the size the header claims.
                var data: std.Io.Writer.Allocating = .init(gpa);
                defer data.deinit();
                it.streamRemaining(entry, &data.writer) catch |e| return switch (e) {
                    error.WriteFailed => error.OutOfMemory, // the only way an allocating writer fails
                    error.ReadFailed, error.EndOfStream => error.Malformed,
                };
                if (data.written().len != entry.size) return error.Malformed;
                got[i] = try data.toOwnedSlice();
            },
            else => return error.UnexpectedEntry,
        }
    }
    // To the end of the gzip stream. std does not check gzip's CRC: the archive's SHA-256 was.
    _ = gz.reader.discardRemaining() catch return error.Malformed;
    for (got) |g| if (g == null) return error.UnexpectedEntry;
    return .{ .bayerz = got[0].?, .decode = got[1].?, .license = got[2].? };
}
