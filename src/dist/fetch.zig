//! Downloads, behind an interface tests can replace. The real one speaks HTTPS only, follows
//! a few redirects (each to HTTPS) by hand, stops at a size limit, and gives up on a server
//! that goes quiet.

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;

pub const Error = Allocator.Error || error{
    /// No connection, a failed TLS handshake, or a connection cut short.
    Network,
    /// The system's root certificates could not be read.
    Certificates,
    /// A link, or a redirect, to something other than `https://`.
    NotHttps,
    TooManyRedirects,
    /// The server has no such file (404).
    NotFound,
    /// Any other answer than the file.
    BadResponse,
    /// Longer than the limit asked.
    TooLarge,
    /// The server sent nothing for longer than the idle limit.
    TimedOut,
    /// `Meter.stop` was set.
    Stopped,
};

/// How far a download is, for another thread to look at, and to stop it.
pub const Meter = struct {
    received: std.atomic.Value(u64) = .init(0),
    /// The size the server gave; 0: none.
    expected: std.atomic.Value(u64) = .init(0),
    stop: std.atomic.Value(bool) = .init(false),
};

/// Something that gets the bytes at a URL.
pub const Fetcher = struct {
    context: *anyopaque,
    fetchFn: *const fn (context: *anyopaque, gpa: Allocator, url: []const u8, limit: usize) Error![]u8,

    /// The body at `url`, owned by the caller; at most `limit` bytes.
    pub fn fetch(f: Fetcher, gpa: Allocator, url: []const u8, limit: usize) Error![]u8 {
        return f.fetchFn(f.context, gpa, url, limit);
    }
};

/// The network, with `std.http` and the system's root certificates.
pub const Https = struct {
    client: std.http.Client,
    io: std.Io,
    /// How long the server may send nothing (connecting, answering, or in the body).
    idle: std.Io.Duration = .fromSeconds(30),
    /// What went wrong last, in std's words, for a diagnostic.
    detail: []const u8 = "",
    /// The HTTP status of the last answer that was not the file.
    status: u16 = 0,
    meter: ?*Meter = null,

    pub const max_redirects = 5;

    pub fn init(gpa: Allocator, io: std.Io) Https {
        return .{ .client = .{ .allocator = gpa, .io = io }, .io = io };
    }

    pub fn deinit(h: *Https) void {
        h.client.deinit();
    }

    pub fn fetcher(h: *Https) Fetcher {
        return .{ .context = h, .fetchFn = fetchOpaque };
    }

    fn fetchOpaque(context: *anyopaque, gpa: Allocator, url: []const u8, limit: usize) Error![]u8 {
        const h: *Https = @ptrCast(@alignCast(context));
        return h.watched(gpa, url, limit);
    }

    /// Bytes received, or steps passed, so far: what the watch looks at.
    const Progress = struct {
        count: std.atomic.Value(u64) = .init(0),
        done: std.atomic.Value(bool) = .init(false),

        fn tick(p: *Progress, n: u64) void {
            _ = p.count.fetchAdd(n, .monotonic);
        }
    };

    /// `get` in a task of its own, canceled when `idle` passes without progress.
    fn watched(h: *Https, gpa: Allocator, url: []const u8, limit: usize) Error![]u8 {
        var progress: Progress = .{};
        var future = h.io.concurrent(getThenDone, .{ h, gpa, url, limit, &progress }) catch
            return h.get(gpa, url, limit, &progress);
        const step: std.Io.Duration = .fromMilliseconds(50);
        var seen = progress.count.load(.monotonic);
        var quiet: i96 = 0;
        while (!progress.done.load(.acquire)) {
            h.io.sleep(step, .awake) catch break;
            if (h.meter) |m| if (m.stop.load(.acquire)) {
                if (future.cancel(h.io)) |bytes| gpa.free(bytes) else |_| {}
                return error.Stopped;
            };
            const now = progress.count.load(.monotonic);
            if (now != seen) {
                seen = now;
                quiet = 0;
                continue;
            }
            quiet += step.toNanoseconds();
            if (quiet >= h.idle.toNanoseconds()) {
                if (future.cancel(h.io)) |bytes| gpa.free(bytes) else |_| {}
                h.detail = "the server stopped answering";
                return error.TimedOut;
            }
        }
        return future.await(h.io);
    }

    fn getThenDone(h: *Https, gpa: Allocator, url: []const u8, limit: usize, progress: *Progress) Error![]u8 {
        defer progress.done.store(true, .release);
        return h.get(gpa, url, limit, progress);
    }

    fn get(h: *Https, gpa: Allocator, url: []const u8, limit: usize, progress: *Progress) Error![]u8 {
        // A redirect's location is copied out before its request is closed; two buffers so
        // the copy never overwrites the location it is read from.
        var bufs: [2][4096]u8 = undefined;
        var location = url;
        var redirects: usize = 0;
        while (true) {
            const uri = std.Uri.parse(location) catch return error.BadResponse;
            if (!std.ascii.eqlIgnoreCase(uri.scheme, "https")) return error.NotHttps;
            var req = h.client.request(.GET, uri, .{
                .redirect_behavior = .unhandled,
                .keep_alive = false,
                .headers = .{
                    .user_agent = .{ .override = "bayerz/" ++ core.version },
                    .accept_encoding = .{ .override = "identity" },
                },
            }) catch |e| {
                h.detail = @errorName(e);
                return switch (e) {
                    error.CertificateBundleLoadFailure => error.Certificates,
                    else => error.Network,
                };
            };
            defer req.deinit();
            progress.tick(1);
            req.sendBodiless() catch |e| {
                h.detail = @errorName(e);
                return error.Network;
            };
            var response = req.receiveHead(&.{}) catch |e| {
                h.detail = @errorName(e);
                return error.Network;
            };
            progress.tick(1);
            const status = response.head.status;
            if (status.class() == .redirect) {
                redirects += 1;
                if (redirects > max_redirects) return error.TooManyRedirects;
                const next = response.head.location orelse return error.BadResponse;
                const buf = &bufs[redirects % 2];
                if (next.len > buf.len) return error.BadResponse;
                @memcpy(buf[0..next.len], next);
                location = buf[0..next.len];
                continue;
            }
            if (status == .not_found) return error.NotFound;
            if (status != .ok) {
                h.status = @backingInt(status);
                return error.BadResponse;
            }
            if (response.head.content_length) |n| if (n > limit) return error.TooLarge;
            if (h.meter) |m| {
                m.received.store(0, .monotonic);
                m.expected.store(response.head.content_length orelse 0, .monotonic);
            }
            var transfer: [64]u8 = undefined;
            const body = response.reader(&transfer);
            var data: std.ArrayList(u8) = .empty;
            errdefer data.deinit(gpa);
            while (true) {
                // One byte past the limit tells a body that is too long.
                if (data.items.len > limit) return error.TooLarge;
                try data.ensureUnusedCapacity(gpa, @min(64 << 10, limit + 1 - data.items.len));
                const room = data.unusedCapacitySlice();
                const n = body.readSliceShort(room[0..@min(room.len, limit + 1 - data.items.len)]) catch {
                    h.detail = if (response.bodyErr()) |b| @errorName(b) else "ReadFailed";
                    return error.Network;
                };
                if (n == 0) break;
                data.items.len += n;
                progress.tick(n);
                if (h.meter) |m| m.received.store(data.items.len, .monotonic);
            }
            return data.toOwnedSlice(gpa);
        }
    }
};
