const std = @import("std");
const core = @import("bz_core");
const saved = @import("../saved.zig");
const testing = std.testing;
const gpa = testing.allocator;
const io = testing.io;

test "saved filters written and read back; a name saved again replaces it" {
    var l: saved.List = .{};
    defer l.deinit(gpa);
    try testing.expect(try l.put(gpa, "Migliori", "stars>=4 -rejected"));
    try testing.expect(try l.put(gpa, "Alta ISO", "iso=3200.."));
    try testing.expect(try l.put(gpa, "Migliori", "stars>=5"));
    try testing.expectEqual(@as(usize, 2), l.items.items.len);
    try testing.expectEqualStrings("stars>=5", l.items.items[0].line);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try saved.write(&l, &out.writer);
    try testing.expectEqualStrings("Migliori\tstars>=5\nAlta ISO\tiso=3200..\n", out.written());
    var back = try saved.parse(gpa, out.written());
    defer back.deinit(gpa);
    try testing.expectEqual(@as(usize, 2), back.items.items.len);
    try testing.expectEqualStrings("Alta ISO", back.items.items[1].name);
    back.remove(gpa, 0);
    try testing.expectEqual(@as(?usize, 0), back.find("Alta ISO"));
}

test "names and lines that cannot be kept are refused; bad lines in a file left out" {
    var l: saved.List = .{};
    defer l.deinit(gpa);
    try testing.expect(!try l.put(gpa, "", "x"));
    try testing.expect(!try l.put(gpa, "   ", "x"));
    try testing.expect(!try l.put(gpa, "a\tb", "x"));
    try testing.expect(!try l.put(gpa, "a", "x\ny"));
    try testing.expect(!try l.put(gpa, "\xff", "x"));
    var p = try saved.parse(gpa, "no tab here\nok\tstars>=1\r\nok\tduplicate\n\tno name\n");
    defer p.deinit(gpa);
    try testing.expectEqual(@as(usize, 1), p.items.items.len);
    try testing.expectEqualStrings("stars>=1", p.items.items[0].line);
}

test "saved filters kept in a folder; a missing file is none" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const dir = try std.fs.path.join(gpa, &.{ root, "made" });
    defer gpa.free(dir);
    var none = try saved.load(gpa, io, dir);
    defer none.deinit(gpa);
    try testing.expectEqual(@as(usize, 0), none.items.items.len);
    var l: saved.List = .{};
    defer l.deinit(gpa);
    _ = try l.put(gpa, "Uscite", "edited");
    try saved.save(gpa, io, dir, &l);
    var back = try saved.load(gpa, io, dir);
    defer back.deinit(gpa);
    try testing.expectEqualStrings("Uscite", back.items.items[0].name);
}

fn parseOne(a: std.mem.Allocator, bytes: []const u8) !void {
    var l = try saved.parse(a, bytes);
    l.deinit(a);
}

test "reading saved filters survives every allocation failing" {
    try core.testing.expectAllocationFailureSafe(parseOne, "a\tstars>=1\nb\tedited\n");
}

test "fuzz: saved filters file" {
    try core.testing.fuzzParser(parseOne, &.{ "Migliori\tstars>=4 -rejected\nAlta ISO\tiso=3200..\n", "x\t\n" });
}

test "what another window did to the saved filters is taken in" {
    var was = try saved.parse(gpa, "a\tedited\nb\tedited\nc\tedited\n");
    defer was.deinit(gpa);
    var now = try saved.parse(gpa, "a\tedited\nc\tstars=5\nnew\tedited\n");
    defer now.deinit(gpa);
    var l = try saved.parse(gpa, "b\tedited\nc\tedited\nmine\tedited\n");
    defer l.deinit(gpa);
    try saved.merge(&l, gpa, &was, &now);
    try testing.expect(l.find("a") == null and l.find("b") == null);
    try testing.expect(l.find("mine") != null and l.find("new") != null);
    try testing.expectEqualStrings("stars=5", l.items.items[l.find("c").?].line);
}
