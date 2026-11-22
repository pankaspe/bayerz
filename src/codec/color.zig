//! How a written picture says which colours its numbers mean. Bayerz's own output is sRGB;
//! other spaces come with an ICC profile, which every format can carry.

const std = @import("std");

pub const Color = union(enum) {
    /// Nothing is written: readers will assume sRGB, or ask.
    untagged,
    /// Marked as sRGB (PNG gets its sRGB chunk; the other formats have no short form and
    /// say nothing: an sRGB profile is the way there).
    srgb,
    /// Described by an ICC profile, embedded as given.
    icc: Icc,

    pub const Icc = struct {
        /// The profile, a whole ICC file.
        data: []const u8,
        /// Its name, where the format wants one (PNG): 1 to 79 plain characters.
        description: []const u8 = "ICC",

        pub fn name(i: Icc) []const u8 {
            return i.description;
        }
    };

    pub const Error = error{InvalidProfile};

    /// Checks what a writer relies on: an ICC profile has a header that states its own size and
    /// the `acsp` signature, and a name PNG can store.
    pub fn validate(c: Color) Error!void {
        const icc = switch (c) {
            .icc => |i| i,
            else => return,
        };
        if (icc.data.len < 128 or icc.data.len > (16 << 20)) return error.InvalidProfile;
        if (std.mem.readInt(u32, icc.data[0..4], .big) != icc.data.len) return error.InvalidProfile;
        if (!std.mem.eql(u8, icc.data[36..40], "acsp")) return error.InvalidProfile;
        const name = icc.description;
        if (name.len == 0 or name.len > 79) return error.InvalidProfile;
        for (name) |ch| if (ch < 32 or ch > 126) return error.InvalidProfile;
        // PNG's rules for a profile name: no space at either end, none after another.
        if (name[0] == ' ' or name[name.len - 1] == ' ' or std.mem.indexOf(u8, name, "  ") != null) return error.InvalidProfile;
    }
};

/// A header-only profile for tests: valid for `validate`, and no more.
pub fn testProfile(buf: *[128]u8) []const u8 {
    @memset(buf, 0);
    std.mem.writeInt(u32, buf[0..4], 128, .big);
    buf[36..40].* = "acsp".*;
    return buf;
}

test "validate" {
    var buf: [128]u8 = undefined;
    const good = testProfile(&buf);
    try (Color{ .icc = .{ .data = good } }).validate();
    try (Color{ .srgb = {} }).validate();
    try std.testing.expectError(error.InvalidProfile, (Color{ .icc = .{ .data = good[0..100] } }).validate());
    try std.testing.expectError(error.InvalidProfile, (Color{ .icc = .{ .data = good, .description = "" } }).validate());
    for ([_][]const u8{ " a", "a ", "a  b" }) |bad| {
        try std.testing.expectError(error.InvalidProfile, (Color{ .icc = .{ .data = good, .description = bad } }).validate());
    }
    try (Color{ .icc = .{ .data = good, .description = "sRGB IEC61966 2.1" } }).validate();
    buf[36] = 'x';
    try std.testing.expectError(error.InvalidProfile, (Color{ .icc = .{ .data = good } }).validate());
}
