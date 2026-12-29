const std = @import("std");
const raw = @import("bz_raw");
const core = @import("bz_core");
const library = @import("bz_library");
const Thumbnails = @import("../Thumbnails.zig");
const thumbs = library.thumbs;
const bz_edit = @import("bz_edit");
const codec = @import("bz_codec");
const testing = std.testing;
const gpa = testing.allocator;
const io = testing.io;

test "made smaller: each pixel the mean of those it covers; larger: the nearest" {
    const src = [_]u32{ 0xff000000, 0xff0000ff, 0xff00ff00, 0xffff0000 };
    var one: [1]u32 = undefined;
    Thumbnails.resample(&src, 2, 2, &one, 1, 1);
    // (0+0+0+255)/4, (0+0+255+0)/4, (0+255+0+0)/4, rounded.
    try testing.expectEqual(@as(u32, 0xff404040), one[0]);
    var four: [16]u32 = undefined;
    Thumbnails.resample(&src, 2, 2, &four, 4, 4);
    try testing.expectEqual(src[0], four[0]);
    try testing.expectEqual(src[1], four[3]);
    try testing.expectEqual(src[3], four[15]);
}

test "the camera's preview turned upright as it is made small" {
    // 3 × 2 "ABC/DEF", one byte per letter in each channel.
    const letters = "ABCDEF";
    var src: [18]u8 = undefined;
    for (letters, 0..) |c, i| @memset(src[i * 3 ..][0..3], c);
    var out: [18]u8 = undefined;
    // Turned a quarter clockwise: 2 × 3 "DA/EB/FC".
    Thumbnails.shrinkUpright(&src, 3, 2, .rotate_90_cw, &out, 2, 3);
    var got: [6]u8 = undefined;
    for (&got, 0..) |*g, i| g.* = out[i * 3];
    try testing.expectEqualStrings("DAEBFC", &got);
    // Made 1 × 1: the mean of all.
    var mean: [3]u8 = undefined;
    Thumbnails.shrinkUpright(&src, 3, 2, .normal, &mean, 1, 1);
    try testing.expectEqual(@as(u8, ('A' + 'B' + 'C' + 'D' + 'E' + 'F' + 3) / 6), mean[0]);
}

test "a thumbnail leaves out what its size does not show" {
    const o = Thumbnails.thumbOptions(.{ .denoise = .{}, .lateral_ca = true, .show_mask = true, .output = .{} });
    try testing.expect(o.denoise == null and !o.lateral_ca and !o.show_mask and o.output == null);
}

fn orfBytes() ![]u8 {
    const px = try raw.testing.sensorPattern(gpa, 64, 48, 3);
    defer gpa.free(px);
    return raw.testing.compressedOrf(gpa, px, 64, 48);
}

fn settle(th: *Thumbnails) !void {
    var rounds: usize = 0;
    while (th.busy()) : (rounds += 1) {
        try testing.expect(rounds < 10_000);
        _ = try th.step();
        if (th.lane.busy()) try io.sleep(.fromMilliseconds(1), .awake);
    }
}

test "a folder's thumbnails: developed, kept in the cache, made again when the edit changes" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const orf = try orfBytes();
    defer gpa.free(orf);
    try tmp.dir.writeFile(io, .{ .sub_path = "a.ORF", .data = orf });
    try tmp.dir.writeFile(io, .{ .sub_path = "a.ORF.bz", .data = "not a sidecar the darkroom reads" });
    try tmp.dir.writeFile(io, .{ .sub_path = "b.ORF", .data = "not a RAW" });
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const cache = try std.fs.path.join(gpa, &.{ root, "cache" });
    defer gpa.free(cache);
    const a = try std.fs.path.join(gpa, &.{ root, "a.ORF" });
    defer gpa.free(a);
    const b = try std.fs.path.join(gpa, &.{ root, "b.ORF" });
    defer gpa.free(b);
    const gone = try std.fs.path.join(gpa, &.{ root, "gone.ORF" });
    defer gpa.free(gone);

    {
        var th: Thumbnails = try .init(gpa, io, cache);
        defer th.deinit();
        try th.start(.in_process, null);
        defer th.stop();
        try th.show(&.{ .{ .path = a }, .{ .path = b }, .{ .path = gone } });
        try settle(&th);
        const ea = th.folder.items[0];
        try testing.expect(ea.edited());
        try testing.expectEqual(thumbs.Kind.render, ea.have.?.kind);
        try testing.expectEqual(ea.edit, ea.have.?.edit);
        try testing.expect(!ea.provisional(false));
        try testing.expect(ea.have.?.width > 0 and ea.have.?.width <= thumbs.side and ea.have.?.height > 0);
        const words = (try ea.at(gpa, 10, 8)).?;
        try testing.expectEqual(@as(usize, 80), words.len);
        // Not a RAW: nothing made, nothing more asked.
        const eb = th.folder.items[1];
        try testing.expect(eb.have == null and eb.camera_failed and eb.render_failed);
        // Neither readable nor in the index: unknown.
        try testing.expect(th.folder.items[2].unknown);
        try testing.expectEqual(@as(usize, 3), th.progress().done);
    }
    {
        // From the cache at once, nothing developed; then a new edit is developed again.
        var th: Thumbnails = try .init(gpa, io, cache);
        defer th.deinit();
        try th.start(.in_process, null);
        defer th.stop();
        try th.show(&.{.{ .path = a }});
        try settle(&th);
        const e = th.folder.items[0];
        try testing.expectEqual(thumbs.Kind.render, e.have.?.kind);
        const before = e.have.?.edit;
        try tmp.dir.writeFile(io, .{ .sub_path = "a.ORF.bz", .data = "another edit" });
        th.changed(a);
        try testing.expect(th.busy());
        try settle(&th);
        try testing.expect(e.have.?.edit != before);
        try testing.expectEqual(Thumbnails.editKeyOf("another edit"), e.have.?.edit);
    }
    {
        // Its disk not connected: the index's size and head find the thumbnail it had.
        var th: Thumbnails = try .init(gpa, io, cache);
        defer th.deinit();
        try th.start(.in_process, null);
        defer th.stop();
        const head = library.Index.headHash(orf[0..@min(orf.len, library.Index.head_bytes)]);
        try th.show(&.{.{ .path = gone, .hint = .{ .size = orf.len, .head = head } }});
        try settle(&th);
        const e = th.folder.items[0];
        try testing.expect(e.offline);
        try testing.expectEqual(thumbs.Kind.render, e.have.?.kind);
        try testing.expect(e.edited());
    }
}

test "a JPEG shown as it is: made once, rated, large in the viewer, unreadable when damaged" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var px: [90 * 60 * 3]u8 = undefined;
    for (0..90 * 60) |i| px[i * 3 ..][0..3].* = .{ 200, 100, 50 };
    var file: std.Io.Writer.Allocating = .init(gpa);
    defer file.deinit();
    try codec.jpeg.encode(gpa, io, &file.writer, .{ .width = 90, .height = 60, .channels = .rgb, .samples = .{ .@"8" = &px } }, .{ .quality = 100 });
    try tmp.dir.writeFile(io, .{ .sub_path = "a.jpg", .data = file.written() });
    try bz_edit.rating.write(gpa, io, tmp.dir, "a.jpg", .three);
    try tmp.dir.writeFile(io, .{ .sub_path = "b.JPG", .data = file.written()[0..40] });
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const a = try std.fs.path.join(gpa, &.{ root, "a.jpg" });
    defer gpa.free(a);
    const b = try std.fs.path.join(gpa, &.{ root, "b.JPG" });
    defer gpa.free(b);
    // The same whether RAWs show the camera's preview or are developed.
    for ([_]bool{ false, true }) |camera_only| {
        var th: Thumbnails = try .init(gpa, io, null);
        defer th.deinit();
        th.camera_only = camera_only;
        try th.start(.in_process, null);
        defer th.stop();
        try th.show(&.{ .{ .path = a }, .{ .path = b } });
        try th.wantLarge(&.{a}, .{ 45, 45 });
        try settle(&th);
        const e = th.folder.items[0];
        try testing.expectEqual(@as(u32, 90), e.have.?.width);
        try testing.expect(!e.provisional(camera_only) and !e.unreadable(camera_only) and !e.edited());
        try testing.expectEqual(@as(u8, 3), e.shownRating().stars());
        try testing.expect(th.folder.items[1].unreadable(camera_only));
        try testing.expect(!th.busy());
        const l = th.large(a).?;
        try testing.expectEqual(@as(u32, 45), l.width);
        try testing.expectEqual(@as(u32, 30), l.height);
        const p = l.words.?[l.words.?.len / 2];
        for ([_]u32{ p >> 16 & 0xff, p >> 8 & 0xff, p & 0xff }, [_]u32{ 200, 100, 50 }) |got, want| try testing.expect(@max(got, want) - @min(got, want) <= 2);
    }
}

test "only the camera's previews: nothing developed, a RAW without one left as it is" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const orf = try orfBytes();
    defer gpa.free(orf);
    try tmp.dir.writeFile(io, .{ .sub_path = "a.ORF", .data = orf });
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const a = try std.fs.path.join(gpa, &.{ root, "a.ORF" });
    defer gpa.free(a);
    var th: Thumbnails = try .init(gpa, io, null);
    defer th.deinit();
    th.camera_only = true;
    try th.start(.in_process, null);
    defer th.stop();
    try th.show(&.{.{ .path = a }});
    try settle(&th);
    const e = th.folder.items[0];
    try testing.expect(e.camera_failed and !e.render_failed and e.have == null);
}

test "thumbnails beyond the budget are let go of, and come back once on screen" {
    var th: Thumbnails = try .init(gpa, io, null);
    defer th.deinit();
    var paths: [Thumbnails.max_kept + 5]Thumbnails.Shown = undefined;
    var names: [Thumbnails.max_kept + 5][16]u8 = undefined;
    for (&paths, &names, 0..) |*p, *n, i| p.* = .{ .path = try std.fmt.bufPrint(n, "/x/{d}.orf", .{i}) };
    try th.show(&paths);
    th.nextRound();
    for (th.folder.items, 0..) |e, i| {
        e.looked = true;
        e.have = .{ .kind = .render, .edit = 0, .width = 1, .height = 1 };
        e.words = try gpa.dupe(u32, &.{0xff000000});
        e.seen = if (i < 5) th.round else 0;
    }
    // No developer: `step` only takes and lets go.
    _ = try th.step();
    var kept: usize = 0;
    for (th.folder.items) |e| kept += @intFromBool(e.words != null);
    try testing.expectEqual(@as(usize, Thumbnails.max_kept), kept);
    for (th.folder.items[0..5]) |e| try testing.expect(e.words != null);
}

test "fitted in a box, never made larger" {
    try testing.expectEqual([2]u32{ 100, 75 }, Thumbnails.fitIn(400, 300, .{ 100, 100 }));
    try testing.expectEqual([2]u32{ 50, 100 }, Thumbnails.fitIn(300, 600, .{ 100, 100 }));
    try testing.expectEqual([2]u32{ 40, 30 }, Thumbnails.fitIn(40, 30, .{ 1000, 1000 }));
    try testing.expectEqual([2]u32{ 1, 1 }, Thumbnails.fitIn(10000, 1, .{ 1, 1 }));
}

test "the viewer's pictures: made at the view's size first, again when it changes, let go of when not wanted" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const orf = try orfBytes();
    defer gpa.free(orf);
    try tmp.dir.writeFile(io, .{ .sub_path = "a.ORF", .data = orf });
    try tmp.dir.writeFile(io, .{ .sub_path = "b.ORF", .data = "not a RAW" });
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const a = try std.fs.path.join(gpa, &.{ root, "a.ORF" });
    defer gpa.free(a);
    const b = try std.fs.path.join(gpa, &.{ root, "b.ORF" });
    defer gpa.free(b);

    var th: Thumbnails = try .init(gpa, io, null);
    defer th.deinit();
    try th.start(.in_process, null);
    defer th.stop();
    try th.wantLarge(&.{ a, b }, .{ 40, 40 });
    try settle(&th);
    const l = th.large(a).?;
    try testing.expect(l.width <= 40 and l.height <= 40 and (l.width == 40 or l.height == 40));
    try testing.expectEqual(@as(usize, @as(usize, l.width) * l.height), l.words.?.len);
    // Not a RAW: none, and not asked again.
    try testing.expect(th.large(b) == null);
    try testing.expect(!th.busy());
    // A larger view: made again, the last one shown meanwhile.
    try th.wantLarge(&.{a}, .{ 60, 60 });
    try testing.expect(th.large(a) != null);
    try testing.expect(th.busy());
    try settle(&th);
    try testing.expect(th.large(a).?.width == 60 or th.large(a).?.height == 60);
    // b was let go of; wanting none lets a go too.
    try testing.expectEqual(@as(usize, 1), th.larges.items.len);
    try th.wantLarge(&.{}, .{ 0, 0 });
    try testing.expectEqual(@as(usize, 0), th.larges.items.len);
    // Never larger than the photo.
    try th.wantLarge(&.{a}, .{ 4000, 4000 });
    try settle(&th);
    try testing.expect(th.large(a).?.width <= 64 and th.large(a).?.height <= 64);
}

test "pictures wanted each at its own size: the 1:1 one beside the neighbours fitted" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const orf = try orfBytes();
    defer gpa.free(orf);
    try tmp.dir.writeFile(io, .{ .sub_path = "a.ORF", .data = orf });
    try tmp.dir.writeFile(io, .{ .sub_path = "b.ORF", .data = orf });
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const a = try std.fs.path.join(gpa, &.{ root, "a.ORF" });
    defer gpa.free(a);
    const b = try std.fs.path.join(gpa, &.{ root, "b.ORF" });
    defer gpa.free(b);

    var th: Thumbnails = try .init(gpa, io, null);
    defer th.deinit();
    try th.start(.in_process, null);
    defer th.stop();
    try th.wantLarges(&.{ .{ .path = a, .box = .{ 8192, 8192 } }, .{ .path = b, .box = .{ 20, 20 } } });
    try settle(&th);
    const big = th.large(a).?;
    const small = th.large(b).?;
    try testing.expect(big.width > 20 or big.height > 20);
    try testing.expectEqual([2]u32{ 8192, 8192 }, big.made);
    try testing.expect(small.width <= 20 and small.height <= 20);
    try testing.expectEqual([2]u32{ 20, 20 }, small.made);
    // Asked twice in one call: the first asking stands.
    try th.wantLarges(&.{ .{ .path = b, .box = .{ 20, 20 } }, .{ .path = b, .box = .{ 30, 30 } } });
    try testing.expectEqual(@as(usize, 1), th.larges.items.len);
    try testing.expectEqual([2]u32{ 20, 20 }, th.larges.items[0].box);
    try testing.expect(!th.busy());
}

test "a photo's 1:1 picture kept beside its fitted one: in and out of 1:1 makes nothing again" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const orf = try orfBytes();
    defer gpa.free(orf);
    try tmp.dir.writeFile(io, .{ .sub_path = "a.ORF", .data = orf });
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const a = try std.fs.path.join(gpa, &.{ root, "a.ORF" });
    defer gpa.free(a);

    var th: Thumbnails = try .init(gpa, io, null);
    defer th.deinit();
    try th.start(.in_process, null);
    defer th.stop();
    const fitted: Thumbnails.Want = .{ .path = a, .box = .{ 20, 20 } };
    const full: Thumbnails.Want = .{ .path = a, .box = .{ 8192, 8192 }, .full = true };
    // Fitted first, the 1:1 one made after it (preloaded).
    try th.wantLarges(&.{ fitted, full });
    try settle(&th);
    try testing.expectEqual(@as(usize, 2), th.larges.items.len);
    try testing.expectEqual([2]u32{ 20, 20 }, th.largeOf(a, false).?.made);
    try testing.expectEqual([2]u32{ 8192, 8192 }, th.largeOf(a, true).?.made);
    try testing.expect(th.largeOf(a, true).?.width > 20);
    // The fitted one is the one shown when both are made.
    try testing.expect(!th.large(a).?.full);
    // 1:1 now (the fitted one asked after), then out again: nothing to make either time.
    try th.wantLarges(&.{ full, fitted });
    try testing.expect(!th.busy());
    try th.wantLarges(&.{fitted});
    try testing.expect(!th.busy());
    _ = try th.step();
    // The 1:1 one not wanted any more: let go of; the fitted one stands alone.
    try testing.expectEqual(@as(usize, 1), th.larges.items.len);
    try testing.expect(th.largeOf(a, true) == null);
    try testing.expect(th.large(a) != null);
    // Only the 1:1 one wanted: it stands for the view too.
    try th.wantLarges(&.{full});
    try settle(&th);
    try th.wantLarges(&.{full});
    _ = try th.step();
    try testing.expectEqual(@as(usize, 1), th.larges.items.len);
    try testing.expect(th.large(a).?.full);
}

test "the viewer closed during a frame: its picture kept for that frame's painting, let go of at the next step" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const orf = try orfBytes();
    defer gpa.free(orf);
    try tmp.dir.writeFile(io, .{ .sub_path = "a.ORF", .data = orf });
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const a = try std.fs.path.join(gpa, &.{ root, "a.ORF" });
    defer gpa.free(a);

    var th: Thumbnails = try .init(gpa, io, null);
    defer th.deinit();
    try th.start(.in_process, null);
    defer th.stop();
    try th.wantLarge(&.{a}, .{ 40, 40 });
    try settle(&th);
    const words = th.large(a).?.words.?;
    th.letGoLarges();
    // Still readable, as a frame painting it would.
    try testing.expectEqual(@as(usize, 1), th.larges.items.len);
    var sum: u64 = 0;
    for (words) |w| sum +%= w;
    std.mem.doNotOptimizeAway(sum);
    try testing.expect(!th.busy());
    _ = try th.step();
    try testing.expectEqual(@as(usize, 0), th.larges.items.len);
}

test "an edit changed while its photo is on the lane is looked at again once it is back" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const orf = try orfBytes();
    defer gpa.free(orf);
    try tmp.dir.writeFile(io, .{ .sub_path = "a.ORF", .data = orf });
    try tmp.dir.writeFile(io, .{ .sub_path = "a.ORF.bz", .data = "first edit" });
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const a = try std.fs.path.join(gpa, &.{ root, "a.ORF" });
    defer gpa.free(a);
    var th: Thumbnails = try .init(gpa, io, null);
    defer th.deinit();
    try th.start(.in_process, null);
    defer th.stop();
    try th.show(&.{.{ .path = a }});
    // Given to the lane: busy.
    _ = try th.step();
    const e = th.folder.items[0];
    try testing.expect(e.busy);
    try tmp.dir.writeFile(io, .{ .sub_path = "a.ORF.bz", .data = "second edit" });
    th.changed(a);
    try settle(&th);
    try testing.expectEqual(Thumbnails.editKeyOf("second edit"), e.edit);
    try testing.expectEqual(Thumbnails.editKeyOf("second edit"), e.have.?.edit);
}

test "a rating is read with the edit, and a sidecar holding only one is no edit" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const orf = try orfBytes();
    defer gpa.free(orf);
    try tmp.dir.writeFile(io, .{ .sub_path = "a.ORF", .data = orf });
    try bz_edit.rating.write(gpa, io, tmp.dir, "a.ORF", .four);
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const a = try std.fs.path.join(gpa, &.{ root, "a.ORF" });
    defer gpa.free(a);
    var th: Thumbnails = try .init(gpa, io, null);
    defer th.deinit();
    try th.start(.in_process, null);
    defer th.stop();
    try th.show(&.{.{ .path = a }});
    try settle(&th);
    const e = th.folder.items[0];
    try testing.expectEqual(.four, e.shownRating());
    try testing.expect(!e.edited());
    // Shown at once while written, read again after.
    e.wanted = .rejected;
    try testing.expectEqual(.rejected, e.shownRating());
    try bz_edit.rating.write(gpa, io, tmp.dir, "a.ORF", .rejected);
    e.wanted = null;
    th.changed(a);
    // Its camera preview failed, and it still waits to be looked at.
    try testing.expect(th.busy());
    try settle(&th);
    try testing.expect(e.looked);
    try testing.expectEqual(.rejected, e.shownRating());
    try testing.expect(!e.edited());
}
