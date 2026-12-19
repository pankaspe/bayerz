const std = @import("std");
const testing = std.testing;
const io = testing.io;
const gpa = testing.allocator;
const filterbar = @import("../filterbar.zig");

test "a filter saved under a name, used again, removed; kept in the data folder" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(dir);
    {
        var st = try filterbar.State.init(gpa, io, dir);
        defer st.deinit();
        st.filter.stars = 4;
        st.filter.rejected = .no;
        st.naming = .{};
        try testing.expect(!try st.saveAs(io, "   "));
        try testing.expect(st.naming.?.problem != null);
        try testing.expect(try st.saveAs(io, " Migliori "));
        try testing.expect(try st.isUsed(gpa, 0));
        st.clear();
        try testing.expect(st.filter.empty());
        try testing.expect(!try st.isUsed(gpa, 0));
    }
    {
        var st = try filterbar.State.init(gpa, io, dir);
        defer st.deinit();
        try testing.expectEqual(@as(usize, 1), st.saved.items.items.len);
        try testing.expectEqualStrings("Migliori", st.saved.items.items[0].name);
        try st.use(0);
        try testing.expectEqual(@as(u8, 4), st.filter.stars);
        try testing.expect(try st.isUsed(gpa, 0));
        st.remove(io, 0);
    }
    var st = try filterbar.State.init(gpa, io, dir);
    defer st.deinit();
    try testing.expectEqual(@as(usize, 0), st.saved.items.items.len);
}

test "the typed words kept when a saved filter is used; the hash follows the filter" {
    var st = try filterbar.State.init(gpa, io, null);
    defer st.deinit();
    const empty = st.hash();
    _ = try st.saved.put(gpa, "Alpi", "camera=\"OM-1\" alpi");
    try st.use(0);
    try testing.expectEqualStrings("alpi", st.search.slice());
    try testing.expect(st.hash() != empty);
    // Not kept between runs without a folder: nothing written, nothing fails.
    st.remove(io, 0);
}

test "range ends snap to ISO thirds and whole millimetres, and step within the photos'" {
    const K = filterbar.RangeKind;
    try testing.expectEqual(@as(u32, 3200), filterbar.snap(3100, 200, 6400, K.iso));
    try testing.expectEqual(@as(u32, 200), filterbar.snap(150, 200, 6400, K.iso));
    try testing.expectEqual(@as(u32, 6400), filterbar.snap(9000, 200, 6400, K.iso));
    try testing.expectEqual(@as(u32, 250), filterbar.step(200, true, 200, 6400, K.iso));
    try testing.expectEqual(@as(u32, 200), filterbar.step(200, false, 200, 6400, K.iso));
    try testing.expectEqual(@as(u32, 6400), filterbar.step(6400, true, 200, 6400, K.iso));
    try testing.expectEqual(@as(u32, 250), filterbar.snap(247, 120, 1000, K.focal));
    try testing.expectEqual(@as(u32, 130), filterbar.step(120, true, 120, 1000, K.focal));
    try testing.expectEqual(@as(u32, 120), filterbar.step(125, false, 120, 1000, K.focal));
}
