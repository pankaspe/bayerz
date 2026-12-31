//! bz_dist: what a release is made of and how it is checked and installed: minisign
//! signatures, `SHA256SUMS`, release archives, the layout `bayerz update` changes, downloads.

const std = @import("std");
const options = @import("dist_options");

pub const minisign = @import("minisign.zig");
pub const sums = @import("sums.zig");
pub const release = @import("release.zig");
pub const install = @import("install.zig");
pub const launcher = @import("launcher.zig");
pub const fetch = @import("fetch.zig");
pub const update = @import("update.zig");
pub const changes = @import("changes.zig");
/// Only for tests.
pub const testing = @import("testing.zig");

/// The key releases are signed with, from `src/dist/bayerz.pub`; null in a build without it.
pub const release_key: ?minisign.PublicKey = if (options.release_key.len == 0) null else blk: {
    @setEvalBranchQuota(100_000);
    break :blk minisign.PublicKey.fromFile(options.release_key) catch @compileError("src/dist/bayerz.pub is not a minisign public key");
};

/// Where releases are published.
pub const releases_url = "https://github.com/pankaspe/bayerz/releases";

test {
    _ = sums;
    _ = launcher;
    _ = @import("tests/minisign_test.zig");
    _ = @import("tests/release_test.zig");
    _ = @import("tests/install_test.zig");
    _ = @import("tests/fetch_test.zig");
    _ = @import("tests/changes_test.zig");
    _ = @import("tests/update_test.zig");
}
