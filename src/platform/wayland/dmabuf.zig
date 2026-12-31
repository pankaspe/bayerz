//! What the compositor says about dma-buf buffers (linux-dmabuf feedback, version 4 on): on
//! which devices it takes linear ARGB8888, the one layout Bayerz hands it. Everything here is
//! the compositor's bytes (the format table, `dev_t` arrays, indices): anything wrong leaves
//! dma-buf unusable, never the connection, and shared memory goes on.

const std = @import("std");
const linux = @import("bz_core").linux;
const native = @import("builtin").cpu.arch.endian();

/// DRM's fourcc of ARGB8888, 'AR24'.
pub const argb8888: u32 = 0x34325241;
pub const modifier_linear: u64 = 0;
/// Indices are 16-bit: a larger table cannot be used whole.
pub const max_table_bytes = 65536 * entry_bytes;
pub const entry_bytes = 16;
/// Table entries kept that name linear ARGB8888 (compositors may repeat a pair).
pub const max_matches = 8;
/// Devices kept that take it.
pub const max_devices = 8;

pub const Error = error{
    /// A format table that is not whole entries, or over `max_table_bytes`.
    BadTable,
    /// A format table shorter than the compositor said.
    TableUnreadable,
    /// A `dev_t` array that is not 8 bytes.
    BadDevice,
    /// An index array of odd length, or an index past the table.
    BadIndex,
    /// Formats before any table.
    NoTable,
};

pub const Feedback = struct {
    /// Entries of the latest table, and those of linear ARGB8888 among them.
    entries: u32 = 0,
    matches: [max_matches]u16 = undefined,
    match_count: u8 = 0,
    have_table: bool = false,
    /// The tranche being received.
    tranche_device: ?u64 = null,
    tranche_takes: bool = false,
    /// Devices of the batch being received that take it.
    pending: [max_devices]u64 = undefined,
    pending_count: u8 = 0,
    /// The first error of the batch being received.
    pending_error: ?Error = null,
    /// The last complete batch: devices that take it, or why none.
    devices: [max_devices]u64 = undefined,
    device_count: u8 = 0,
    /// A complete batch was received.
    done: bool = false,
    last_error: ?Error = null,

    /// Whether linear ARGB8888 made on one of `nodes` (`dev_t`s of one GPU) is taken.
    pub fn takes(f: *const Feedback, nodes: [2]?u64) bool {
        for (f.devices[0..f.device_count]) |d| {
            for (nodes) |n| if (n == d) return true;
        }
        return false;
    }

    fn fail(f: *Feedback, err: Error) void {
        if (f.pending_error == null) f.pending_error = err;
    }

    /// A new table in `fd`, `size` bytes, read (not mapped: a file shrunk under a mapping
    /// would end the program). The descriptor stays the caller's.
    pub fn onTableFd(f: *Feedback, fd: linux.fd_t, size: u32) void {
        f.have_table = false;
        if (size % entry_bytes != 0 or size > max_table_bytes) return f.fail(error.BadTable);
        var scan: TableScan = .{};
        var chunk: [256 * entry_bytes]u8 = undefined;
        var got: u32 = 0;
        while (got < size) {
            const want = @min(chunk.len, size - got);
            const rc = linux.pread(fd, &chunk, want, @intCast(got));
            switch (linux.errno(rc)) {
                .SUCCESS => {},
                .INTR => continue,
                else => return f.fail(error.TableUnreadable),
            }
            // Whole entries only: a short read is read again from where it stopped.
            const n: u32 = @intCast(rc - rc % entry_bytes);
            if (n == 0) return f.fail(error.TableUnreadable);
            scan.add(chunk[0..n]);
            got += n;
        }
        f.setTable(scan);
    }

    /// A table already in memory (the fuzz target's way in).
    pub fn onTableBytes(f: *Feedback, bytes: []const u8) void {
        f.have_table = false;
        if (bytes.len % entry_bytes != 0 or bytes.len > max_table_bytes) return f.fail(error.BadTable);
        var scan: TableScan = .{};
        scan.add(bytes);
        f.setTable(scan);
    }

    fn setTable(f: *Feedback, scan: TableScan) void {
        f.entries = scan.entries;
        f.matches = scan.matches;
        f.match_count = scan.match_count;
        f.have_table = true;
    }

    pub fn onMainDevice(f: *Feedback, array: []const u8) void {
        // Every tranche names its own device; the main one has one of them.
        _ = device(array) catch |e| f.fail(e);
    }

    pub fn onTrancheDevice(f: *Feedback, array: []const u8) void {
        f.tranche_device = device(array) catch |e| {
            f.fail(e);
            f.tranche_device = null;
            return;
        };
    }

    pub fn onTrancheFormats(f: *Feedback, array: []const u8) void {
        if (array.len % 2 != 0) return f.fail(error.BadIndex);
        if (!f.have_table) return f.fail(error.NoTable);
        var i: usize = 0;
        while (i < array.len) : (i += 2) {
            const index = std.mem.readInt(u16, array[i..][0..2], native);
            if (index >= f.entries) return f.fail(error.BadIndex);
            for (f.matches[0..f.match_count]) |m| {
                if (m == index) f.tranche_takes = true;
            }
        }
    }

    pub fn onTrancheDone(f: *Feedback) void {
        if (f.tranche_takes) if (f.tranche_device) |d| {
            const known = for (f.pending[0..f.pending_count]) |p| {
                if (p == d) break true;
            } else false;
            if (!known and f.pending_count < max_devices) {
                f.pending[f.pending_count] = d;
                f.pending_count += 1;
            }
        };
        f.tranche_device = null;
        f.tranche_takes = false;
    }

    /// The batch is whole: it replaces the last one (with no device if it had an error).
    pub fn onDone(f: *Feedback) void {
        f.last_error = f.pending_error;
        f.device_count = if (f.pending_error == null) f.pending_count else 0;
        @memcpy(f.devices[0..f.device_count], f.pending[0..f.device_count]);
        f.done = true;
        f.pending_count = 0;
        f.pending_error = null;
        f.tranche_device = null;
        f.tranche_takes = false;
    }
};

const TableScan = struct {
    entries: u32 = 0,
    matches: [max_matches]u16 = undefined,
    match_count: u8 = 0,

    fn add(s: *TableScan, bytes: []const u8) void {
        var i: usize = 0;
        while (i + entry_bytes <= bytes.len) : (i += entry_bytes) {
            const format = std.mem.readInt(u32, bytes[i..][0..4], native);
            const modifier = std.mem.readInt(u64, bytes[i + 8 ..][0..8], native);
            if (format == argb8888 and modifier == modifier_linear and s.match_count < max_matches) {
                s.matches[s.match_count] = @intCast(s.entries);
                s.match_count += 1;
            }
            s.entries += 1;
        }
    }
};

/// A `dev_t` sent as an array of its bytes.
pub fn device(array: []const u8) Error!u64 {
    if (array.len != 8) return error.BadDevice;
    return std.mem.readInt(u64, array[0..8], native);
}
