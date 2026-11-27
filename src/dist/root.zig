//! bz_dist: what a release is made of and how it is checked: minisign signatures and
//! `SHA256SUMS`.

pub const minisign = @import("minisign.zig");
pub const sums = @import("sums.zig");

test {
    _ = sums;
    _ = @import("tests/minisign_test.zig");
}
