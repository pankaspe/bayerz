//! Downloads, behind an interface tests can replace. The real one speaks HTTPS only, follows
//! a few redirects (each to HTTPS) by hand, and stops at a size limit.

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
    /// What went wrong last, in std's words, for a diagnostic.
    detail: []const u8 = "",
    /// The HTTP status of the last answer that was not the file.
    status: u16 = 0,

    pub const max_redirects = 5;

    pub fn init(gpa: Allocator, io: std.Io) Https {
        return .{ .client = .{ .allocator = gpa, .io = io } };
    }

    pub fn deinit(h: *Https) void {
        h.client.deinit();
    }

    pub fn fetcher(h: *Https) Fetcher {
        return .{ .context = h, .fetchFn = fetchOpaque };
    }

    fn fetchOpaque(context: *anyopaque, gpa: Allocator, url: []const u8, limit: usize) Error![]u8 {
        const h: *Https = @ptrCast(@alignCast(context));
        return h.get(gpa, url, limit);
    }

    fn get(h: *Https, gpa: Allocator, url: []const u8, limit: usize) Error![]u8 {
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
            req.sendBodiless() catch |e| {
                h.detail = @errorName(e);
                return error.Network;
            };
            var response = req.receiveHead(&.{}) catch |e| {
                h.detail = @errorName(e);
                return error.Network;
            };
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
            var transfer: [64]u8 = undefined;
            const body = response.reader(&transfer);
            return body.allocRemaining(gpa, .limited(limit)) catch |e| switch (e) {
                error.OutOfMemory => error.OutOfMemory,
                error.StreamTooLong => error.TooLarge,
                error.ReadFailed => {
                    h.detail = if (response.bodyErr()) |b| @errorName(b) else "ReadFailed";
                    return error.Network;
                },
            };
        }
    }
};
