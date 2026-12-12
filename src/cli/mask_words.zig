//! A mask in words, as `bayerz edit FILE mask` takes it and `bayerz get` prints it:
//!
//! ```
//! add luminance 45 55 100 100  intersect hue 340 350 370 380 invert  subtract mask sky
//! feather 12  blur 4  contrast 0.3  opacity 0.8
//! ```
//!
//! Parts start with `add`, `intersect` or `subtract`, then a channel and its four points (a
//! trapezoid; `invert` after them flips it), a shape, or `mask NAME` (a named mask). Shapes are
//! on the upright picture, positions in fractions of its width and height (0 0 the top left
//! corner, 1 1 the bottom right), sizes in fractions of its longer side:
//! `gradient X1 Y1 X2 Y2` (no effect at the first point, full at the second and beyond) and
//! `ellipse X Y RX RY [angle DEGREES] [soft S]` (full inside, fading out over S times the radii,
//! 0.5 by default) and `path X Y [in DX DY] [out DX DY] X Y ... [soft S]` (a closed path through
//! three points or more, each with its handles as offsets from it, none for a corner; full
//! inside, fading out over S of the longer side, 0.02 by default). The refinements and the opacity may come anywhere after the parts' words,
//! once each. No parts: the whole picture.

const std = @import("std");
const core = @import("bz_core");
const pipe = @import("bz_pipe");
const Component = pipe.mask.Component;
const Refine = pipe.mask.Refine;
const Diagnostic = core.Diagnostic;
const Writer = std.Io.Writer;

pub const Error = error{ OutOfMemory, InvalidMask };

pub const Parsed = struct {
    /// Owned by the caller (`deinit`; names point into the words).
    components: []Component,
    refine: Refine = .{},
    opacity: f32 = 1,

    pub fn deinit(p: Parsed, gpa: std.mem.Allocator) void {
        freeParts(gpa, p.components);
        gpa.free(p.components);
    }
};

/// Frees the paths' nodes of `parts` (names are the words').
fn freeParts(gpa: std.mem.Allocator, parts: []const Component) void {
    for (parts) |c| if (c.source == .path) gpa.free(c.source.path.nodes);
}

/// What a mask may say: an instance's has an opacity and may use named masks; a named mask
/// has neither.
pub const Kind = enum { instance, named };

/// `words` as a mask, checked as far as the words go (named masks that exist, ranges in order,
/// refinements in range: the edit checks those when it is applied).
pub fn parse(gpa: std.mem.Allocator, words: []const []const u8, kind: Kind, diag: ?*Diagnostic) Error!Parsed {
    var list: std.ArrayList(Component) = .empty;
    errdefer {
        freeParts(gpa, list.items);
        list.deinit(gpa);
    }
    var out: Parsed = .{ .components = &.{} };
    var seen: [4]bool = @splat(false);
    var k: usize = 0;
    while (k < words.len) {
        const word = words[k];
        k += 1;
        if (std.meta.stringToEnum(pipe.mask.Op, word)) |op| {
            if (k == words.len) return fail(diag, "a part needs a channel or mask NAME after it");
            const what = words[k];
            k += 1;
            const source: pipe.mask.Source = if (std.meta.stringToEnum(pipe.mask.Channel, what)) |channel| blk: {
                var r: pipe.mask.Range = .{ .channel = channel, .points = try numbers(4, words, &k, diag, "a range needs four numbers") };
                if (k < words.len and std.mem.eql(u8, words[k], "invert")) {
                    r.invert = true;
                    k += 1;
                }
                break :blk .{ .range = r };
            } else if (std.mem.eql(u8, what, "mask")) blk: {
                if (kind == .named) return fail(diag, "a named mask cannot use another");
                if (k == words.len) return fail(diag, "mask needs the name of a named mask");
                k += 1;
                break :blk .{ .named = words[k - 1] };
            } else if (std.mem.eql(u8, what, "gradient")) blk: {
                const v = try numbers(4, words, &k, diag, "a gradient needs four numbers: X1 Y1 X2 Y2");
                break :blk .{ .gradient = .{ .from = v[0..2].*, .to = v[2..4].* } };
            } else if (std.mem.eql(u8, what, "ellipse")) blk: {
                const v = try numbers(4, words, &k, diag, "an ellipse needs four numbers: X Y RX RY");
                var e: pipe.mask.Ellipse = .{ .centre = v[0..2].*, .radii = v[2..4].* };
                var given: [2]bool = .{ false, false };
                while (k < words.len) {
                    const which = std.meta.stringToEnum(enum { angle, soft }, words[k]) orelse break;
                    if (given[@backingInt(which)]) return fail(diag, "an ellipse's angle or soft given twice");
                    given[@backingInt(which)] = true;
                    k += 1;
                    const n = (try numbers(1, words, &k, diag, "angle and soft need a number"))[0];
                    switch (which) {
                        .angle => e.angle = n,
                        .soft => e.feather = n,
                    }
                }
                break :blk .{ .ellipse = e };
            } else if (std.mem.eql(u8, what, "path")) blk: {
                break :blk .{ .path = try path(gpa, words, &k, diag) };
            } else return fail(diag, "a part reads luminance, red, green, blue, hue, chroma, gradient, ellipse, path or mask NAME");
            errdefer if (source == .path) gpa.free(source.path.nodes);
            switch (source) {
                .gradient, .ellipse, .path => if (pipe.mask.problem(&.{.{ .op = op, .source = source }}, false)) |why| return fail(diag, why),
                else => {},
            }
            if (list.items.len == pipe.mask.max_components) return fail(diag, "32 parts at most");
            try list.append(gpa, .{ .op = op, .source = source });
            continue;
        }
        const setting = std.meta.stringToEnum(enum { feather, blur, contrast, opacity }, word) orelse
            return fail(diag, "expected add, intersect, subtract, feather, blur, contrast or opacity");
        if (setting == .opacity and kind == .named) return fail(diag, "a named mask has no opacity: the instances that use it have");
        if (seen[@backingInt(setting)]) return fail(diag, "a setting given twice");
        seen[@backingInt(setting)] = true;
        const v = (try numbers(1, words, &k, diag, "a setting needs a number"))[0];
        switch (setting) {
            .feather => out.refine.feather = v,
            .blur => out.refine.blur = v,
            .contrast => out.refine.contrast = v,
            .opacity => out.opacity = v,
        }
    }
    out.refine.check() catch return fail(diag, "feather and blur of 0 to 500, contrast of -1 to 1");
    if (!(out.opacity >= 0 and out.opacity <= 1)) return fail(diag, "opacity of 0 to 1");
    out.components = try list.toOwnedSlice(gpa);
    return out;
}

/// A path's words after `path`: its points, each X Y then `in DX DY` and `out DX DY` if it has
/// handles, then `soft S`. Its nodes are owned by the caller.
fn path(gpa: std.mem.Allocator, words: []const []const u8, k: *usize, diag: ?*Diagnostic) Error!pipe.mask.Path {
    var nodes: std.ArrayList(pipe.mask.Node) = .empty;
    errdefer nodes.deinit(gpa);
    var out: pipe.mask.Path = .{ .nodes = &.{} };
    var soft = false;
    while (k.* < words.len) {
        const word = words[k.*];
        if (pipe.param.parseNumber(word) != null) {
            if (soft) return fail(diag, "a path's soft comes after its points");
            if (nodes.items.len == pipe.mask.Path.max_nodes) return fail(diag, "a path has 256 points at most");
            const v = try numbers(2, words, k, diag, "a path's point needs two numbers: X Y");
            var n: pipe.mask.Node = .{ .at = v };
            var given: [2]bool = .{ false, false };
            while (k.* < words.len) {
                const which = std.meta.stringToEnum(enum { in, out }, words[k.*]) orelse break;
                if (given[@backingInt(which)]) return fail(diag, "a point's in or out given twice");
                given[@backingInt(which)] = true;
                k.* += 1;
                const h = try numbers(2, words, k, diag, "in and out need two numbers: DX DY");
                switch (which) {
                    .in => n.in = h,
                    .out => n.out = h,
                }
            }
            try nodes.append(gpa, n);
        } else if (std.mem.eql(u8, word, "soft")) {
            if (soft) return fail(diag, "a path's soft given twice");
            soft = true;
            k.* += 1;
            out.feather = (try numbers(1, words, k, diag, "soft needs a number"))[0];
        } else break;
    }
    if (nodes.items.len < pipe.mask.Path.min_nodes) return fail(diag, "a path needs three points at least: X Y X Y X Y");
    out.nodes = try nodes.toOwnedSlice(gpa);
    return out;
}

fn numbers(comptime n: usize, words: []const []const u8, k: *usize, diag: ?*Diagnostic, why: []const u8) Error![n]f32 {
    var out: [n]f32 = undefined;
    for (&out) |*o| {
        if (k.* == words.len) return fail(diag, why);
        o.* = pipe.param.parseNumber(words[k.*]) orelse return fail(diag, "a number is written in plain decimals: 12, -0.5, 45.25");
        k.* += 1;
    }
    return out;
}

fn fail(diag: ?*Diagnostic, reason: []const u8) Error {
    Diagnostic.set(diag, .{ .reason = reason });
    return error.InvalidMask;
}

/// Writes a mask as `parse` reads it (no leading or trailing space); `opacity` null for a named
/// mask. Nothing at all for the whole picture at full opacity.
pub fn write(w: *Writer, components: []const Component, refine: Refine, opacity: ?f32) Writer.Error!void {
    var first = true;
    for (components) |c| {
        if (!first) try w.writeByte(' ');
        first = false;
        try w.print("{s} ", .{@tagName(c.op)});
        switch (c.source) {
            .range => |r| {
                try w.writeAll(@tagName(r.channel));
                try floats(w, &r.points);
                if (r.invert) try w.writeAll(" invert");
            },
            .named => |n| try w.print("mask {s}", .{n}),
            .gradient => |g| {
                try w.writeAll("gradient");
                try floats(w, &(g.from ++ g.to));
            },
            .ellipse => |e| {
                try w.writeAll("ellipse");
                try floats(w, &(e.centre ++ e.radii));
                if (e.angle != 0) {
                    try w.writeAll(" angle");
                    try floats(w, &.{e.angle});
                }
                if (e.feather != (pipe.mask.Ellipse{ .centre = e.centre, .radii = e.radii }).feather) {
                    try w.writeAll(" soft");
                    try floats(w, &.{e.feather});
                }
            },
            .path => |pa| {
                try w.writeAll("path");
                for (pa.nodes) |n| {
                    try floats(w, &n.at);
                    if (n.in[0] != 0 or n.in[1] != 0) {
                        try w.writeAll(" in");
                        try floats(w, &n.in);
                    }
                    if (n.out[0] != 0 or n.out[1] != 0) {
                        try w.writeAll(" out");
                        try floats(w, &n.out);
                    }
                }
                if (pa.feather != (pipe.mask.Path{ .nodes = &.{} }).feather) {
                    try w.writeAll(" soft");
                    try floats(w, &.{pa.feather});
                }
            },
        }
    }
    const settings = [_]struct { []const u8, f32, f32 }{
        .{ "feather", refine.feather, 0 },
        .{ "blur", refine.blur, 0 },
        .{ "contrast", refine.contrast, 0 },
        .{ "opacity", opacity orelse 1, 1 },
    };
    for (settings) |s| if (s[1] != s[2]) {
        if (!first) try w.writeByte(' ');
        first = false;
        try w.print("{s} ", .{s[0]});
        try pipe.param.writeFloat(w, s[1]);
    };
}

fn floats(w: *Writer, vs: []const f32) Writer.Error!void {
    for (vs) |v| {
        try w.writeByte(' ');
        try pipe.param.writeFloat(w, v);
    }
}

const testing = std.testing;

fn split(gpa: std.mem.Allocator, text: []const u8) ![]const []const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    errdefer list.deinit(gpa);
    var it = std.mem.tokenizeScalar(u8, text, ' ');
    while (it.next()) |word| try list.append(gpa, word);
    return list.toOwnedSlice(gpa);
}

fn roundTrip(text: []const u8, kind: Kind) !void {
    const gpa = testing.allocator;
    const words = try split(gpa, text);
    defer gpa.free(words);
    const p = try parse(gpa, words, kind, null);
    defer p.deinit(gpa);
    var w: Writer.Allocating = .init(gpa);
    defer w.deinit();
    try write(&w.writer, p.components, p.refine, if (kind == .instance) p.opacity else null);
    try testing.expectEqualStrings(text, w.written());
}

test "masks in words, and back" {
    try roundTrip("add luminance 45 55 100 100 intersect hue 340 350 370 380 invert subtract mask sky feather 12 blur 4 contrast 0.3 opacity 0.8", .instance);
    try roundTrip("intersect chroma 20 30 100 100", .named);
    try roundTrip("opacity 0.5", .instance);
    try roundTrip("add gradient 0.5 0 0.5 0.6 subtract ellipse 0.3 0.4 0.1 0.05 angle 30 soft 0.2 feather 8", .instance);
    try roundTrip("add ellipse 0.5 0.5 0.2 0.2", .named);
    try roundTrip("intersect ellipse 0.5 0.5 0.2 0.1 soft 0", .named);
    try roundTrip("add path 0.2 0.2 0.8 0.3 in 0.05 -0.1 out -0.05 0.1 0.4 0.9 subtract path 0.1 0.1 0.2 0.1 out 0 0.01 0.2 0.2 soft 0 feather 4", .instance);
    try roundTrip("", .instance);
    // Settings anywhere after the parts' words.
    const gpa = testing.allocator;
    const words = try split(gpa, "blur 2 add red 0 10 20 30 feather 1");
    defer gpa.free(words);
    const p = try parse(gpa, words, .named, null);
    defer p.deinit(gpa);
    try testing.expectEqual(@as(f32, 2), p.refine.blur);
    try testing.expectEqual(@as(f32, 1), p.refine.feather);
    try testing.expectEqual(@as(usize, 1), p.components.len);
}

test "what is not a mask says why" {
    const gpa = testing.allocator;
    const cases = [_]struct { []const u8, Kind, []const u8 }{
        .{ "add", .instance, "a part needs" },
        .{ "add luminance 1 2 3", .instance, "four numbers" },
        .{ "add luminance 1 2 x 4", .instance, "plain decimals" },
        .{ "add luminance 1 2 nan 4", .instance, "plain decimals" },
        .{ "add gradient 0 0 1", .instance, "X1 Y1 X2 Y2" },
        .{ "add gradient 0.5 0.5 0.5 0.5", .instance, "two different points" },
        .{ "add gradient 0 0 9 1", .instance, "-4 to 4" },
        .{ "add ellipse 0.5 0.5 0.1", .instance, "X Y RX RY" },
        .{ "add ellipse 0.5 0.5 0 0.1", .instance, "radii above 0" },
        .{ "add gradient 0 0 0.00001 0", .instance, "0.0001 apart" },
        .{ "add ellipse 0.5 0.5 0.1 0.1 angle 1 angle 2", .instance, "twice" },
        .{ "add ellipse 0.5 0.5 0.1 0.1 soft", .instance, "need a number" },
        .{ "add ellipse 0.5 0.5 0.1 0.1 soft -1", .instance, "feather of 0 to 4" },
        .{ "add sky", .instance, "a part reads" },
        .{ "add path 0.1 0.1 0.5 0.1", .instance, "three points" },
        .{ "add path 0.1 0.1 0.5 0.1 0.3", .instance, "two numbers: X Y" },
        .{ "add path 0.1 0.1 in 0 0 in 1 1 0.5 0.1 0.3 0.5", .instance, "given twice" },
        .{ "add path 0.1 0.1 out 0.1 x 0.5 0.1 0.3 0.5", .instance, "plain decimals" },
        .{ "add path 0.1 0.1 0.5 0.1 0.3 0.5 soft 2", .instance, "feather is 0 to 1" },
        .{ "add path 0.1 0.1 0.5 0.1 0.3 0.5 soft 0.1 0.2 0.2", .instance, "soft comes after" },
        .{ "add path 0.1 0.5 0.5 0.5 0.9 0.5", .instance, "on a line" },
        .{ "add mask", .instance, "name of a named mask" },
        .{ "add mask sky", .named, "cannot use another" },
        .{ "opacity 0.5", .named, "no opacity" },
        .{ "blur 1 blur 2", .instance, "twice" },
        .{ "blur 600", .instance, "0 to 500" },
        .{ "contrast -2", .instance, "-1 to 1" },
        .{ "opacity 2", .instance, "0 to 1" },
        .{ "invert", .instance, "expected add" },
    };
    for (cases) |c| {
        const words = try split(gpa, c[0]);
        defer gpa.free(words);
        var why: Diagnostic = .{ .reason = "" };
        try testing.expectError(error.InvalidMask, parse(gpa, words, c[1], &why));
        if (std.mem.indexOf(u8, why.reason, c[2]) == null) {
            std.log.err("{s}: {s}", .{ c[0], why.reason });
            return error.TestUnexpectedResult;
        }
    }
}

test "out of memory while parsing" {
    const Run = struct {
        fn run(gpa: std.mem.Allocator) !void {
            const p = try parse(gpa, &.{ "add", "red", "0", "1", "2", "3", "intersect", "mask", "a", "add", "path", "0.1", "0.1", "0.5", "0.1", "out", "0", "0.1", "0.3", "0.5", "subtract", "path", "0.2", "0.2", "0.3", "0.2", "0.3", "0.3" }, .instance, null);
            p.deinit(gpa);
        }
    };
    try testing.checkAllAllocationFailures(testing.allocator, Run.run, .{});
}

fn parseText(gpa: std.mem.Allocator, text: []const u8) anyerror!void {
    const words = try split(gpa, text);
    defer gpa.free(words);
    const p = try parse(gpa, words, .instance, null);
    defer p.deinit(gpa);
    // What parses, writes, and reads back the same.
    var w: Writer.Allocating = .init(gpa);
    defer w.deinit();
    try write(&w.writer, p.components, p.refine, p.opacity);
    const again = try split(gpa, w.written());
    defer gpa.free(again);
    const q = parse(gpa, again, .instance, null) catch @panic("a mask written does not read back");
    defer q.deinit(gpa);
    if (q.components.len != p.components.len) @panic("a mask read back has other parts");
}

test "fuzz mask words" {
    try core.testing.fuzzParser(parseText, &.{
        "add luminance 45 55 100 100 intersect hue 340 350 370 380 invert feather 3",
        "subtract mask sky opacity 0.5 contrast -0.2",
        "add chroma 10 20 100 100 blur 2",
        "add gradient 0 0.2 0 0.8 intersect ellipse 0.5 0.5 0.3 0.2 angle -15 soft 0.4",
        "add path 0.2 0.2 0.8 0.3 in 0.05 -0.1 out -0.05 0.1 0.4 0.9 soft 0.05",
    });
}
