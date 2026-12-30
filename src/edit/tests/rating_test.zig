const std = @import("std");
const core = @import("bz_core");
const Sidecar = @import("../Sidecar.zig");
const rating = @import("../rating.zig");
const Rating = Sidecar.Rating;
const testing = std.testing;
const gpa = testing.allocator;
const io = testing.io;

const body = ".current = \"default\", .variants = .{ .{ .name = \"default\", .edit = .{} } } }";

test "a rating is written on its own line and read back" {
    for ([_]Rating{ .one, .three, .five, .rejected }) |r| {
        var s = try Sidecar.init(gpa);
        defer s.deinit(gpa);
        s.rating = r;
        const bytes = try s.serialize(gpa);
        defer gpa.free(bytes);
        const line = if (r == .rejected) "\n    .rating = .rejected,\n" else "\n    .rating = ";
        try testing.expect(std.mem.indexOf(u8, bytes, line) != null);
        var back = try Sidecar.parse(gpa, bytes, null);
        defer back.deinit(gpa);
        try testing.expectEqual(r, back.rating);
        try testing.expectEqual(r, try Sidecar.ratingOf(gpa, bytes));
    }
    // None: no line at all.
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    const bytes = try s.serialize(gpa);
    defer gpa.free(bytes);
    try testing.expect(std.mem.indexOf(u8, bytes, ".rating") == null);
    try testing.expectEqual(Rating.none, try Sidecar.ratingOf(gpa, bytes));
}

test "ratings that are not one" {
    const cases = [_][]const u8{ "0", "6", "-1", "3.5", "\"3\"", ".maybe", "true", ".{}" };
    for (cases) |v| {
        const text = try std.mem.concat(gpa, u8, &.{ ".{ .schema = 16, .written_by = \"Bayerz 1\", .rating = ", v, ", ", body });
        defer gpa.free(text);
        try testing.expect(std.meta.isError(Sidecar.parse(gpa, text, null)));
        try testing.expectEqual(Rating.none, try Sidecar.ratingOf(gpa, text));
    }
    // Before schema 16 no sidecar has one.
    const old = ".{ .schema = 15, .written_by = \"Bayerz 1\", .rating = 3, " ++ body;
    try testing.expectError(error.Schema, Sidecar.parse(gpa, old, null));
    try testing.expectEqual(Rating.none, try Sidecar.ratingOf(gpa, old));
    // Nor does a newer one count.
    try testing.expectEqual(Rating.none, try Sidecar.ratingOf(gpa, ".{ .schema = 99, .rating = 3 }"));
    try testing.expectEqual(Rating.none, try Sidecar.ratingOf(gpa, "not zon"));
    try testing.expectEqual(Rating.three, try Sidecar.ratingOf(gpa, ".{ .schema = 16, .rating = 3, " ++ body));
}

test "the edit's part leaves the rating out" {
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    // A sidecar holding only a rating holds no edit.
    s.rating = .four;
    const rated = try s.serialize(gpa);
    defer gpa.free(rated);
    try testing.expect(Sidecar.editPart(rated) == null);
    // Nor one an earlier Bayerz wrote.
    const by = std.mem.indexOf(u8, rated, "    .written_by").?;
    const older = try std.mem.concat(gpa, u8, &.{ rated[0..by], "    .written_by = \"Bayerz 0.12.12\"", rated[std.mem.indexOfPos(u8, rated, by, ",\n").?..] });
    defer gpa.free(older);
    try testing.expect(!std.mem.eql(u8, older, rated));
    try testing.expect(Sidecar.editPart(older) == null);
    try testing.expect(!try s.bare(gpa));
    s.rating = .none;
    try testing.expect(try s.bare(gpa));

    try s.active().apply(gpa, .{ .set = "exposure.ev=0.7" }, 1795515120, null);
    try testing.expect(!try s.bare(gpa));
    const plain = try s.serialize(gpa);
    defer gpa.free(plain);
    s.rating = .rejected;
    const marked = try s.serialize(gpa);
    defer gpa.free(marked);
    const a = Sidecar.editPart(plain).?;
    const b = Sidecar.editPart(marked).?;
    const joined_a = try std.mem.concat(gpa, u8, &a);
    defer gpa.free(joined_a);
    const joined_b = try std.mem.concat(gpa, u8, &b);
    defer gpa.free(joined_b);
    try testing.expectEqualStrings(plain, joined_a);
    try testing.expectEqualStrings(plain, joined_b);
}

test "a rating in the file" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = tmp.dir;
    try dir.writeFile(io, .{ .sub_path = "P.ORF", .data = "raw" });

    // None asked of a photo without a sidecar: nothing made.
    try rating.write(gpa, io, dir, "P.ORF", .none);
    try testing.expectError(error.FileNotFound, dir.access(io, "P.ORF.bz", .{}));
    try rating.write(gpa, io, dir, "P.ORF", .two);
    try testing.expectEqual(Rating.two, try rating.read(gpa, io, dir, "P.ORF"));
    try rating.write(gpa, io, dir, "P.ORF", .rejected);
    try testing.expectEqual(Rating.rejected, try rating.read(gpa, io, dir, "P.ORF"));
    // Taken away: the sidecar held nothing else, so it goes.
    try rating.write(gpa, io, dir, "P.ORF", .none);
    try testing.expectError(error.FileNotFound, dir.access(io, "P.ORF.bz", .{}));
    try testing.expectEqual(Rating.none, try rating.read(gpa, io, dir, "P.ORF"));

    // An edit stays when the rating comes and goes.
    var s = try Sidecar.init(gpa);
    defer s.deinit(gpa);
    try s.active().apply(gpa, .{ .set = "exposure.ev=0.7" }, 1795515120, null);
    const edited = try s.serialize(gpa);
    defer gpa.free(edited);
    try dir.writeFile(io, .{ .sub_path = "P.ORF.bz", .data = edited });
    try rating.write(gpa, io, dir, "P.ORF", .five);
    try rating.write(gpa, io, dir, "P.ORF", .none);
    const back = try dir.readFileAlloc(io, "P.ORF.bz", gpa, .limited(1 << 20));
    defer gpa.free(back);
    try testing.expectEqualStrings(edited, back);

    // Never written over: a newer one, a broken one.
    const newer = ".{ .schema = 99 }";
    try dir.writeFile(io, .{ .sub_path = "P.ORF.bz", .data = newer });
    try testing.expectError(error.NewerSchema, rating.write(gpa, io, dir, "P.ORF", .one));
    try dir.writeFile(io, .{ .sub_path = "P.ORF.bz", .data = "garbage" });
    try testing.expectError(error.InvalidSidecar, rating.write(gpa, io, dir, "P.ORF", .one));
    const kept = try dir.readFileAlloc(io, "P.ORF.bz", gpa, .limited(1 << 20));
    defer gpa.free(kept);
    try testing.expectEqualStrings("garbage", kept);

    // No photo, no sidecar.
    try testing.expectError(error.FileNotFound, rating.write(gpa, io, dir, "Q.ORF", .one));
    try testing.expectError(error.FileNotFound, dir.access(io, "Q.ORF.bz", .{}));
}

fn ratingOfAndBack(a: std.mem.Allocator, bytes: []const u8) !void {
    _ = try Sidecar.ratingOf(a, bytes);
    _ = Sidecar.editPart(bytes);
    var s = try Sidecar.parse(a, bytes, null);
    defer s.deinit(a);
    _ = try s.bare(a);
}

const seeds = [_][]const u8{
    ".{ .schema = 16, .written_by = \"Bayerz 1\", .rating = 3, " ++ body,
    ".{ .schema = 16, .written_by = \"Bayerz 1\", .rating = .rejected, " ++ body,
    ".{ .schema = 16, .rating = 9 }",
    ".{ .schema = 17, .written_by = \"Bayerz 1\", .rating = 3, .tags = .{ \"alba\", \"Monte Rosa\" }, " ++ body,
    ".{ .schema = 17, .tags = .{ \"b\", \"a\", \"B\" }, " ++ body,
};

test "allocation failures while reading a rating" {
    for (seeds) |s| try core.testing.expectAllocationFailureSafe(ratingOfAndBack, s);
}

test "fuzz the rating's reading" {
    try core.testing.fuzzParser(ratingOfAndBack, &seeds);
}

test "tags in the file: beside the rating and the edit, none left when taken away" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = tmp.dir;
    try dir.writeFile(io, .{ .sub_path = "P.ORF", .data = "raw" });
    // Nothing to take away: nothing made.
    try rating.change(gpa, io, dir, "P.ORF", .{ .remove = "alba" });
    try testing.expectError(error.FileNotFound, dir.access(io, "P.ORF.bz", .{}));
    try rating.change(gpa, io, dir, "P.ORF", .{ .add = "roccia\nAlba" });
    try rating.write(gpa, io, dir, "P.ORF", .two);
    try rating.change(gpa, io, dir, "P.ORF", .{ .add = "alba\ncittà" });
    {
        const bytes = try dir.readFileAlloc(io, "P.ORF.bz", gpa, .limited(1 << 20));
        defer gpa.free(bytes);
        try testing.expect(std.mem.indexOf(u8, bytes, "\n    .rating = 2,\n    .tags = .{ \"Alba\", \"città\", \"roccia\" },\n    .current") != null);
        // No edit in it.
        try testing.expect(Sidecar.editPart(bytes) == null);
        const s = try Sidecar.saidOf(gpa, bytes);
        defer gpa.free(s.tags);
        try testing.expectEqualStrings("Alba\ncittà\nroccia", s.tags);
        try testing.expectEqual(Rating.two, s.rating);
    }
    try rating.write(gpa, io, dir, "P.ORF", .none);
    {
        const bytes = try dir.readFileAlloc(io, "P.ORF.bz", gpa, .limited(1 << 20));
        defer gpa.free(bytes);
        try testing.expect(Sidecar.editPart(bytes) == null);
        const s = try rating.said(gpa, io, dir, "P.ORF");
        defer gpa.free(s.tags);
        try testing.expectEqualStrings("Alba\ncittà\nroccia", s.tags);
    }
    try rating.change(gpa, io, dir, "P.ORF", .{ .remove = "ALBA\nCITTÀ\nroccia" });
    try testing.expectError(error.FileNotFound, dir.access(io, "P.ORF.bz", .{}));
}

test "tags a sidecar may not have" {
    for ([_][]const u8{
        ".{ .schema = 17, .tags = .{ \"a\", \"A\" }, ",
        ".{ .schema = 17, .tags = .{ \"a,b\" }, ",
        ".{ .schema = 17, .tags = .{ \"\" }, ",
        ".{ .schema = 17, .tags = \"a\", ",
        ".{ .schema = 16, .tags = .{ \"a\" }, ",
    }) |start| {
        const text = try std.mem.concat(gpa, u8, &.{ start, body });
        defer gpa.free(text);
        try testing.expect(std.meta.isError(Sidecar.parse(gpa, text, null)));
        const s = try Sidecar.saidOf(gpa, text);
        try testing.expectEqual(@as(usize, 0), s.tags.len);
    }
}
