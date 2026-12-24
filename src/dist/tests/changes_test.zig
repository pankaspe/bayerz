const std = @import("std");
const core = @import("bz_core");
const changes = @import("../changes.zig");
const Version = @import("../release.zig").Version;
const testing = std.testing;

const sample =
    \\# Changelog
    \\
    \\Words before any version.
    \\
    \\## [1.3.0] - 2030-03-03
    \\
    \\- Not yet out.
    \\
    \\## [1.2.0] - 2030-02-02
    \\
    \\### Added
    \\- **Bold** and `code`, a line
    \\  that goes on, a [link](https://example.org/x) in it.
    \\- Another.
    \\
    \\A paragraph
    \\of two lines.
    \\
    \\## [1.1.0] - 2030-01-01
    \\
    \\### Fixed
    \\- Older, still new here.
    \\
    \\## [1.0.0] - 2029-01-01
    \\
    \\- Known already.
;

test "what changed between two versions, without its marks" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const c = try changes.between(arena.allocator(), sample, try .parse("1.0.0"), try .parse("1.2.0"));
    try testing.expect(!c.cut);
    const want = [_]changes.Block{
        .{ .kind = .version, .text = "1.2.0 - 2030-02-02" },
        .{ .kind = .heading, .text = "Added" },
        .{ .kind = .point, .text = "Bold and code, a line that goes on, a link in it." },
        .{ .kind = .point, .text = "Another." },
        .{ .kind = .paragraph, .text = "A paragraph of two lines." },
        .{ .kind = .version, .text = "1.1.0 - 2030-01-01" },
        .{ .kind = .heading, .text = "Fixed" },
        .{ .kind = .point, .text = "Older, still new here." },
    };
    try testing.expectEqual(want.len, c.blocks.len);
    for (want, c.blocks) |a, b| {
        try testing.expectEqual(a.kind, b.kind);
        try testing.expectEqualStrings(a.text, b.text);
    }
    // Nothing new, and what is not text.
    try testing.expectEqual(0, (try changes.between(arena.allocator(), sample, try .parse("1.2.0"), try .parse("1.2.0"))).blocks.len);
    try testing.expectError(error.NotText, changes.between(arena.allocator(), "## [1.1.0]\n\xff", try .parse("1.0.0"), try .parse("1.2.0")));
}

test "a list too long is cut, and says so" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var text: std.Io.Writer.Allocating = .init(arena.allocator());
    try text.writer.writeAll("## [1.1.0]\n");
    for (0..changes.max_blocks) |_| try text.writer.writeAll("- a\n");
    const c = try changes.between(arena.allocator(), text.written(), try .parse("1.0.0"), try .parse("1.1.0"));
    try testing.expect(c.cut);
    try testing.expectEqual(changes.max_blocks, c.blocks.len);
}

fn parse(gpa: std.mem.Allocator, bytes: []const u8) anyerror!void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const c = try changes.between(arena.allocator(), bytes, .{ .major = 1, .minor = 0, .patch = 0 }, .{ .major = 1, .minor = 2, .patch = 0 });
    for (c.blocks) |b| if (b.text.len == 0 or !std.unicode.utf8ValidateSlice(b.text)) @panic("a block no one can read");
}

test "any list of changes is read safely" {
    try core.testing.expectAllocationFailureSafe(parse, sample);
    try core.testing.fuzzParser(parse, &.{ sample, "## [1.1.0]\n- [a](b", "## [1.1.0]\n**\n]" });
}

test "a line of links never closed is read once" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const n = 1 << 19;
    const pairs = try a.alloc([2]u8, n);
    @memset(pairs, "](".*);
    const text = try std.mem.concat(a, u8, &.{ "## [2.0.0]\n- ", @ptrCast(pairs), "\n" });
    const c = try changes.between(a, text, .{ .major = 1, .minor = 0, .patch = 0 }, .{ .major = 2, .minor = 0, .patch = 0 });
    // Each `(` kept as it is; read again at each, this would take minutes.
    try testing.expectEqual(n, c.blocks[1].text.len);
}
