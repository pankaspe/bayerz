//! A tab whose photo cannot be developed. When it is a RAW of a kind Bayerz does not read yet,
//! or of a camera whose colours it does not know, the camera is named and a report on it offered: a new
//! GitHub issue filled in, opened in the browser. Nothing is sent from here.

const std = @import("std");
const bz_ui = @import("bz_ui");
const core = @import("bz_core");
const crash_report = @import("crash_report.zig");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const Ui = bz_ui.Ui;
const Id = bz_ui.Id;
const w = bz_ui.widgets;

/// Where sample photos of every camera are given, under CC0.
pub const samples = "https://raw.pixls.us/";
/// Another such place, for when the first does not answer: it looks at each photo before showing it.
pub const rawdb = "https://rawdb.dnglab.org/upload";
/// The widest its words go.
const max_width = 560;
/// The most of a camera's name, and of an extension, kept.
const max_camera = 120;
const max_format = 8;

/// What Bayerz lacks to develop a photo.
pub const Missing = struct {
    pub const Kind = enum {
        /// The file cannot be read.
        format,
        /// It is read; the camera's colours are not known.
        colours,
        /// It is read; its pixels hold neither one value nor three colours.
        linear,
        /// It is read; its sensor's colours are not laid out as Bayer's.
        pattern,
    };

    kind: Kind,
    /// The file's extension, as it is written.
    format: []const u8,
    /// Empty when the file does not say.
    camera: []const u8,

    /// The address of a new GitHub issue about it, in English; `why` is the decoder's reason.
    pub fn url(m: Missing, arena: Allocator, why: []const u8) Allocator.Error![]const u8 {
        const format = try std.ascii.allocUpperString(arena, m.format);
        const camera = if (m.camera.len > 0) m.camera else "not named by the file";
        const title = try std.fmt.allocPrint(arena, "Camera: {s} ({s})", .{ camera, format });
        const body = try std.fmt.allocPrint(arena,
            \\Camera: {s}
            \\File: {s}
            \\Missing: {s}
            \\Reason: {s}
            \\Bayerz {s}
            \\
            \\A sample photo helps most. Give one to {s} or {s} (public, CC0) and write its link here:
            \\
            \\
        , .{ camera, format, switch (m.kind) {
            .format => "reading the file",
            .colours => "the camera's colours",
            .linear, .pattern => "developing the file",
        }, switch (m.kind) {
            .format => why,
            .colours => "no colour matrix for this camera",
            .linear => "linear raw of two or four colours",
            .pattern => "neither a Bayer nor an X-Trans sensor",
        }, core.version, samples, rawdb });
        var out: Writer.Allocating = .init(arena);
        address(&out.writer, title, body) catch return error.OutOfMemory;
        return out.written();
    }

    fn address(out: *Writer, title: []const u8, body: []const u8) Writer.Error!void {
        try out.writeAll(crash_report.issues ++ "?title=");
        try crash_report.encode(out, title);
        try out.writeAll("&body=");
        try crash_report.encode(out, body);
    }
};

/// What a develop that failed with `err` lacks; null: nothing to report.
pub fn missingOf(err: anyerror) ?Missing.Kind {
    return switch (err) {
        error.NoCalibration => .colours,
        error.NotMosaic => .linear,
        error.NotBayer => .pattern,
        else => null,
    };
}

/// Why a tab has no photo; everything owned.
pub const Failure = struct {
    words: []u8,
    missing: ?Missing = null,
    /// What became of the report.
    said: ?crash_report.Said = null,

    pub fn init(gpa: Allocator, words: []const u8, missing: ?Missing) Allocator.Error!Failure {
        const own = try gpa.dupe(u8, words);
        errdefer gpa.free(own);
        const m = missing orelse return .{ .words = own };
        const format = try gpa.dupe(u8, m.format[0..@min(m.format.len, max_format)]);
        errdefer gpa.free(format);
        return .{ .words = own, .missing = .{ .kind = m.kind, .format = format, .camera = try gpa.dupe(u8, cut(m.camera)) } };
    }

    pub fn deinit(f: *Failure, gpa: Allocator) void {
        gpa.free(f.words);
        if (f.missing) |m| {
            gpa.free(m.format);
            gpa.free(m.camera);
        }
        f.* = undefined;
    }
};

/// Whole characters of at most `max_camera` bytes.
fn cut(s: []const u8) []const u8 {
    if (s.len <= max_camera) return s;
    var n: usize = max_camera;
    while (n > 0 and s[n] & 0xc0 == 0x80) n -= 1;
    return s[0..n];
}

pub const Asked = enum { none, open, report, samples, rawdb };

/// The tab of the photo `name`: what is missing, or only why it cannot be opened.
pub fn view(ui: *Ui, id: Id, name: []const u8, f: *const Failure) Ui.Error!Asked {
    const t = &ui.theme;
    var asked: Asked = .none;
    try ui.open(.none, .{ .width = .fill, .height = .fill, .fill = t.workspace, .direction = .column, .align_x = .center, .align_y = .center, .gap = 8 });
    defer ui.close();
    const m = f.missing orelse {
        try ui.text(.none, try ui.format(.open_failed, &.{ name, f.words }), .{ .size = t.text_size, .color = t.text });
        try ui.leaf(.none, .{ .height = .px(4) });
        if (try w.button(ui, openId(id), .{ .str = .open_button }, .{ .kind = .primary })) asked = .open;
        return asked;
    };
    const width = @min(max_width, @max(ui.geometry.logical().w - 32, 200));
    try ui.open(.none, .{ .width = .px(width), .direction = .column, .align_x = .center, .gap = 8 });
    defer ui.close();
    const format = try std.ascii.allocUpperString(ui.arena(), m.format);
    const title: Ui.Label = if (m.kind == .colours and m.camera.len > 0)
        try ui.format(.missing_colours, &.{m.camera})
    else if (std.mem.eql(u8, format, "DNG"))
        .{ .str = .missing_dng }
    else if (m.camera.len > 0)
        try ui.format(.missing_camera, &.{m.camera})
    else
        try ui.format(.missing_format, &.{format});
    const small: Ui.TextStyle = .{ .size = t.small_size, .color = t.text_dim };
    try w.paragraphAligned(ui, Id.from(id, @src(), 0), title, .{ .size = 16, .weight = .semibold, .color = t.text }, .{}, .center);
    try w.paragraphAligned(ui, Id.from(id, @src(), 0), try ui.format(.missing_why, &.{ name, f.words }), small, .{}, .center);
    try ui.leaf(.none, .{ .height = .px(4) });
    try w.paragraphAligned(ui, Id.from(id, @src(), 0), .{ .str = .missing_help }, .{ .size = t.text_size, .color = t.text }, .{}, .center);
    try ui.leaf(.none, .{ .height = .px(4) });
    try ui.open(.none, .{ .gap = 8, .align_y = .center });
    if (try w.button(ui, reportId(id), .{ .str = .missing_report }, .{ .kind = .primary })) asked = .report;
    if (try w.button(ui, samplesId(id), .{ .str = .missing_samples }, .{})) asked = .samples;
    if (try w.button(ui, rawdbId(id), .{ .str = .missing_rawdb }, .{})) asked = .rawdb;
    if (try w.button(ui, openId(id), .{ .str = .open_button }, .{})) asked = .open;
    ui.close();
    try ui.leaf(.none, .{ .height = .px(4) });
    if (f.said) |s| try w.paragraphAligned(ui, Id.from(id, @src(), 0), .{ .str = s.text() }, .{ .size = t.text_size, .color = t.text }, .{}, .center);
    try w.paragraphAligned(ui, Id.from(id, @src(), 0), .{ .str = .missing_note }, small, .{}, .center);
    return asked;
}

pub fn openId(id: Id) Id {
    return Id.from(id, @src(), 0);
}

pub fn reportId(id: Id) Id {
    return Id.from(id, @src(), 0);
}

pub fn samplesId(id: Id) Id {
    return Id.from(id, @src(), 0);
}

pub fn rawdbId(id: Id) Id {
    return Id.from(id, @src(), 0);
}

test {
    _ = @import("tests/unsupported_test.zig");
}
