//! Why an operation on external data failed, in a form both people and programs can read
//! (design_doc/architecture.md §10). Functions that can fail on bad input take an optional
//! `*Diagnostic` and fill it before returning the error. No allocation: `reason` is static.

const std = @import("std");
const Diagnostic = @This();

/// What went wrong, in a few words, lowercase ("ifd entry count over limit").
reason: []const u8,
/// Byte offset in the input where it was found, when known.
offset: ?u64 = null,
/// The offending value, when there is one (a count, a size, a tag).
value: ?u64 = null,
/// The limit or expected value it was checked against, when there is one.
expected: ?u64 = null,

/// Stores `d` in `out` when the caller asked for diagnostics.
pub fn set(out: ?*Diagnostic, d: Diagnostic) void {
    if (out) |o| o.* = d;
}

/// One line for people: `reason (at offset 0x1a2b, value 70000, expected 65535)`.
pub fn format(d: Diagnostic, w: *std.Io.Writer) std.Io.Writer.Error!void {
    try w.writeAll(d.reason);
    if (d.offset == null and d.value == null and d.expected == null) return;
    var sep: []const u8 = " (";
    if (d.offset) |o| {
        try w.print("{s}at offset 0x{x}", .{ sep, o });
        sep = ", ";
    }
    if (d.value) |v| {
        try w.print("{s}value {d}", .{ sep, v });
        sep = ", ";
    }
    if (d.expected) |e| try w.print("{s}expected {d}", .{ sep, e });
    try w.writeByte(')');
}

/// A JSON object for programs; absent fields are left out. Integers beyond 2^53 (which a
/// JSON reader using doubles would round) are written as strings.
pub fn writeJson(d: Diagnostic, w: *std.Io.Writer) std.Io.Writer.Error!void {
    try std.json.Stringify.value(d, .{ .emit_null_optional_fields = false, .emit_nonportable_numbers_as_strings = true }, w);
}

test format {
    var buf: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try w.print("{f}", .{Diagnostic{ .reason = "ifd entry count over limit", .offset = 0x1a2b, .value = 70000, .expected = 65535 }});
    try std.testing.expectEqualStrings("ifd entry count over limit (at offset 0x1a2b, value 70000, expected 65535)", w.buffered());

    w = .fixed(&buf);
    try w.print("{f}", .{Diagnostic{ .reason = "truncated" }});
    try std.testing.expectEqualStrings("truncated", w.buffered());

    w = .fixed(&buf);
    try w.print("{f}", .{Diagnostic{ .reason = "bad tag", .value = 7 }});
    try std.testing.expectEqualStrings("bad tag (value 7)", w.buffered());
}

test writeJson {
    var buf: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try (Diagnostic{ .reason = "truncated", .offset = 16 }).writeJson(&w);
    try std.testing.expectEqualStrings("{\"reason\":\"truncated\",\"offset\":16}", w.buffered());

    w = .fixed(&buf);
    try (Diagnostic{ .reason = "huge", .value = std.math.maxInt(u64) }).writeJson(&w);
    try std.testing.expectEqualStrings("{\"reason\":\"huge\",\"value\":\"18446744073709551615\"}", w.buffered());
}

test set {
    var d: Diagnostic = .{ .reason = "" };
    set(&d, .{ .reason = "x" });
    try std.testing.expectEqualStrings("x", d.reason);
    set(null, .{ .reason = "ignored" });
}
