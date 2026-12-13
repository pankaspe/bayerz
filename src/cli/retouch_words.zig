//! A retouching spot in words, as `bayerz edit FILE retouch add` takes it and `bayerz get`
//! prints it:
//!
//! ```
//! circle 0.42 0.31 0.004 from 0.01 0 soft 0.002
//! path 0.5 0.1 0.55 0.1 in -0.01 0 out 0.01 0 0.6 0.4 from -0.05 0 clone opacity 0.8
//! ```
//!
//! A shape first: `circle X Y R` (a disc; R a fraction of the longer side) or `path X Y [in DX DY]
//! [out DX DY] X Y ...` (a closed path through three points or more, each with its handles as
//! offsets from it, none for a corner). Positions are fractions of the picture as the camera's
//! sensor recorded it, before it is turned upright and before the lens is corrected (0 0 its top
//! left corner). Then, once each, in any order: `from DX DY` (where its picture comes from, an
//! offset in fractions of the width and height; left out, Bayerz finds the best place nearby),
//! `soft S` (how far beyond the shape it fades out, a fraction of the longer side, 0.002 by
//! default), `heal` (the default: the source's texture with the light and colour around the
//! spot) or `clone` (the source as it is), `opacity O`.

const std = @import("std");
const core = @import("bz_core");
const pipe = @import("bz_pipe");
const Spot = pipe.retouch.Spot;
const Diagnostic = core.Diagnostic;
const Writer = std.Io.Writer;

pub const Error = error{ OutOfMemory, InvalidSpot };

pub const Parsed = struct {
    /// A path's nodes are owned by the caller (`deinit`).
    spot: Spot,
    /// `from` was given: else the source is to be found.
    from: bool,

    pub fn deinit(p: Parsed, gpa: std.mem.Allocator) void {
        if (p.spot.shape == .path) gpa.free(p.spot.shape.path);
    }
};

/// `words` as one spot, checked.
pub fn parse(gpa: std.mem.Allocator, words: []const []const u8, diag: ?*Diagnostic) Error!Parsed {
    if (words.len == 0) return fail(diag, "a spot starts with circle X Y R or path X Y X Y X Y");
    var k: usize = 1;
    var out: Parsed = .{ .spot = .{ .shape = undefined, .source = .{ 0, 0 } }, .from = false };
    if (std.mem.eql(u8, words[0], "circle")) {
        const v = try numbers(3, words, &k, diag, "a circle needs three numbers: X Y R");
        out.spot.shape = .{ .circle = .{ .centre = .{ v[0], v[1] }, .radius = v[2] } };
    } else if (std.mem.eql(u8, words[0], "path")) {
        out.spot.shape = .{ .path = try path(gpa, words, &k, diag) };
    } else return fail(diag, "a spot starts with circle X Y R or path X Y X Y X Y");
    errdefer out.deinit(gpa);
    var seen: [4]bool = @splat(false);
    while (k < words.len) {
        const Setting = enum { from, soft, heal, clone, opacity };
        const which = std.meta.stringToEnum(Setting, words[k]) orelse return fail(diag, "after its shape a spot takes from DX DY, soft S, heal or clone, opacity O");
        const slot: usize = switch (which) {
            .from => 0,
            .soft => 1,
            .heal, .clone => 2,
            .opacity => 3,
        };
        if (seen[slot]) return fail(diag, "a spot's setting given twice");
        seen[slot] = true;
        k += 1;
        switch (which) {
            .from => {
                out.spot.source = try numbers(2, words, &k, diag, "from needs two numbers: DX DY");
                out.from = true;
            },
            .soft => out.spot.feather = (try numbers(1, words, &k, diag, "soft needs a number"))[0],
            .heal => out.spot.mode = .heal,
            .clone => out.spot.mode = .clone,
            .opacity => out.spot.opacity = (try numbers(1, words, &k, diag, "opacity needs a number"))[0],
        }
    }
    // Its source is checked once found.
    var probe = out.spot;
    if (!out.from) probe.source = .{ 0, 0 };
    if (pipe.retouch.problem(&.{probe})) |why| return fail(diag, why);
    return out;
}

/// A path's points after `path`, owned by the caller.
fn path(gpa: std.mem.Allocator, words: []const []const u8, k: *usize, diag: ?*Diagnostic) Error![]const pipe.mask.Node {
    var nodes: std.ArrayList(pipe.mask.Node) = .empty;
    errdefer nodes.deinit(gpa);
    while (k.* < words.len and pipe.param.parseNumber(words[k.*]) != null) {
        if (nodes.items.len == pipe.mask.Path.max_nodes) return fail(diag, "a path has 256 points at most");
        var n: pipe.mask.Node = .{ .at = try numbers(2, words, k, diag, "a path's point needs two numbers: X Y") };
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
    }
    if (nodes.items.len < pipe.mask.Path.min_nodes) return fail(diag, "a path needs three points at least: X Y X Y X Y");
    return nodes.toOwnedSlice(gpa);
}

fn numbers(comptime n: usize, words: []const []const u8, k: *usize, diag: ?*Diagnostic, why: []const u8) Error![n]f32 {
    var out: [n]f32 = undefined;
    for (&out) |*o| {
        if (k.* == words.len) return fail(diag, why);
        o.* = pipe.param.parseNumber(words[k.*]) orelse return fail(diag, "a number is written in plain decimals: 12, -0.5, 0.004");
        k.* += 1;
    }
    return out;
}

fn fail(diag: ?*Diagnostic, reason: []const u8) Error {
    Diagnostic.set(diag, .{ .reason = reason });
    return error.InvalidSpot;
}

/// Writes a spot as `parse` reads it (its source always; defaults left out).
pub fn write(w: *Writer, s: Spot) Writer.Error!void {
    switch (s.shape) {
        .circle => |c| {
            try w.writeAll("circle");
            try floats(w, &(c.centre ++ [1]f32{c.radius}));
        },
        .path => |nodes| {
            try w.writeAll("path");
            for (nodes) |n| {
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
        },
    }
    try w.writeAll(" from");
    try floats(w, &s.source);
    const default: Spot = .{ .shape = s.shape, .source = s.source };
    if (s.feather != default.feather) {
        try w.writeAll(" soft");
        try floats(w, &.{s.feather});
    }
    if (s.mode != default.mode) try w.print(" {s}", .{@tagName(s.mode)});
    if (s.opacity != default.opacity) {
        try w.writeAll(" opacity");
        try floats(w, &.{s.opacity});
    }
}

fn floats(w: *Writer, vs: []const f32) Writer.Error!void {
    for (vs) |v| {
        try w.writeByte(' ');
        try pipe.param.writeFloat(w, v);
    }
}

const testing = std.testing;

fn roundTrip(text: []const u8) !void {
    var words: std.ArrayList([]const u8) = .empty;
    defer words.deinit(testing.allocator);
    var it = std.mem.tokenizeScalar(u8, text, ' ');
    while (it.next()) |word| try words.append(testing.allocator, word);
    const p = try parse(testing.allocator, words.items, null);
    defer p.deinit(testing.allocator);
    var out: Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try write(&out.writer, p.spot);
    try testing.expectEqualStrings(text, out.written());
}

test "spots in words: read and written back the same" {
    try roundTrip("circle 0.42 0.31 0.004 from 0.01 0");
    try roundTrip("circle 0.5 0.5 0.01 from -0.1 0.2 soft 0 clone opacity 0.5");
    try roundTrip("path 0.5 0.1 0.55 0.1 in -0.01 0 out 0.01 0 0.6 0.4 from -0.05 0 soft 0.003");
    const p = try parse(testing.allocator, &.{ "circle", "0.4", "0.3", "0.01" }, null);
    defer p.deinit(testing.allocator);
    try testing.expect(!p.from);
}

test "spots in words: what is refused, and why" {
    const cases = [_]struct { []const []const u8, []const u8 }{
        .{ &.{}, "a spot starts with" },
        .{ &.{ "square", "1" }, "a spot starts with" },
        .{ &.{ "circle", "0.5", "0.5" }, "three numbers" },
        .{ &.{ "circle", "0.5", "0.5", "0.9" }, "radius is 0.0001 to 0.25" },
        .{ &.{ "circle", "0.5", "0.5", "0.01", "from", "1" }, "two numbers" },
        .{ &.{ "circle", "0.5", "0.5", "0.01", "clone", "heal" }, "given twice" },
        .{ &.{ "circle", "0.5", "0.5", "0.01", "blur", "2" }, "after its shape" },
        .{ &.{ "circle", "0.5", "0.5", "0.01", "from", "3", "0" }, "source is an offset" },
        .{ &.{ "path", "0.1", "0.1", "0.2", "0.2" }, "three points" },
        .{ &.{ "circle", "0.5", "0.5", "0.01x" }, "plain decimals" },
    };
    for (cases) |c| {
        var why: Diagnostic = .{ .reason = "" };
        try testing.expectError(error.InvalidSpot, parse(testing.allocator, c[0], &why));
        try testing.expect(std.mem.indexOf(u8, why.reason, c[1]) != null);
    }
    // A path's nodes are freed when what follows it is wrong.
    try testing.checkAllAllocationFailures(testing.allocator, struct {
        fn run(a: std.mem.Allocator) !void {
            const p = parse(a, &.{ "path", "0.1", "0.1", "0.3", "0.1", "0.2", "0.3", "from", "0.1", "0" }, null) catch |err| switch (err) {
                error.InvalidSpot => unreachable,
                else => |e| return e,
            };
            p.deinit(a);
        }
    }.run, .{});
}
