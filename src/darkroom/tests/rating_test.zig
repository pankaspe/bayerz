const std = @import("std");
const rating = @import("../rating.zig");
const testing = std.testing;

test "the rating keys" {
    try testing.expectEqual(rating.Key{ .set = .three }, rating.ofKey(.@"3").?);
    try testing.expectEqual(rating.Key{ .set = .five }, rating.ofKey(.keypad_5).?);
    try testing.expectEqual(rating.Key{ .set = .none }, rating.ofKey(.@"0").?);
    try testing.expectEqual(rating.Key.toggle_rejected, rating.ofKey(.x).?);
    try testing.expect(rating.ofKey(.@"6") == null);
    try testing.expect(rating.ofKey(.y) == null);
    // X rejects, and X again takes the rejection back; stars replace it.
    try testing.expectEqual(.rejected, rating.apply(.toggle_rejected, .four));
    try testing.expectEqual(.none, rating.apply(.toggle_rejected, .rejected));
    try testing.expectEqual(.two, rating.apply(.{ .set = .two }, .rejected));
}
