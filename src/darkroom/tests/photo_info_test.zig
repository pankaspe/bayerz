const std = @import("std");
const testing = std.testing;
const font = @import("bz_font");
const bz_ui = @import("bz_ui");
const timeline = @import("bz_library").timeline;
const photo_info = @import("../photo_info.zig");
const Ui = bz_ui.Ui;

const Driver = struct {
    ui: Ui,
    shown: ?photo_info.Shown = null,
    kind: bz_ui.scopes.Kind = .histogram,
    data: ?*const bz_ui.scopes.Data = null,

    fn run(d: *Driver) !void {
        d.ui.requestFrame();
        var n: u32 = 0;
        while (d.ui.needsFrame(0)) : (n += 1) {
            if (n > 16) return error.NeverSettles;
            try d.ui.begin(0);
            try d.ui.open(.none, .{ .width = .px(320), .height = .fill, .direction = .column });
            _ = try photo_info.tab(&d.ui, d.ui.id(@src()), d.shown, &d.kind, d.data);
            d.ui.close();
            _ = try d.ui.end();
        }
    }

    /// The texts drawn, joined by spaces, hold `s`.
    fn shows(d: *const Driver, s: []const u8) bool {
        var all: std.ArrayList(u8) = .empty;
        defer all.deinit(testing.allocator);
        for (d.ui.packet()) |c| switch (c) {
            .text => |t| {
                all.appendSlice(testing.allocator, t.s) catch return false;
                all.append(testing.allocator, ' ') catch return false;
            },
            else => {},
        };
        return std.mem.indexOf(u8, all.items, s) != null;
    }

    fn expectShown(d: *const Driver, all: []const []const u8) !void {
        for (all) |s| if (!d.shows(s)) {
            std.debug.print("not shown: {s}\n", .{s});
            return error.NotShown;
        };
    }
};

test "info of a Library photo: its shot, mode and series, the file, its place and disk" {
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1200, .one), .{}) };
    defer d.ui.deinit();

    // Nothing chosen: said so.
    try d.run();
    try d.expectShown(&.{"Choose a photo"});

    const taken = timeline.dayFromCivil(2026, 12, 13) * std.time.s_per_day + 14 * 3600 + 32 * 60;
    d.shown = .{
        .name = "_D130042.ORF",
        .folder = "/run/media/me/Photos/2026/Dolomites",
        .rating = .three,
        .edited = true,
        .shot = .{ .camera = "OM Digital Solutions OM-1", .lens = "OLYMPUS M.12-100mm F4.0", .focal = 350, .aperture = 80, .exposure = 1.0 / 800.0, .iso = 200 },
        .taken = taken,
        .mode = .{ .stack = .{ .kind = .high_res_tripod }, .series = .{ .kind = .bracket, .varies = .initOne(.exposure), .shot = 2, .of = 5 } },
        .bytes = 23_450_000,
        .where = .{ .place = "Photos", .disk = "1c2d-77aa", .connected = true },
        .source = .camera,
    };
    try d.run();
    try d.expectShown(&.{
        "Shot",      "Taken",                         "13 December 2026", "14:32",
        "OM-1",      "OLYMPUS M.12-100mm F4.0",       "35 mm",            "f/8",
        "1/800 s",   "200",                           "Tripod High Res",  "Exposure bracket, frame 2 of 5",
        "File",      "_D130042.ORF",                  "Dolomites",        "23.5 MB",
        "Edited",    "In Folders",                    "Photos",           "Connected",
        "1c2d-77aa", "The thumbnail isn't ready yet",
    });
    try testing.expect(!d.shows("Rejected"));
    // A long UUID cut short.
    d.shown.?.where.disk = "01681a8c-95b1-4a37-ab85-4b101f6e2c11";
    try d.run();
    try d.expectShown(&.{"01681a8c…"});
    try testing.expect(!d.shows("95b1"));

    // Counted from the camera's preview; a disk not connected; rejected; not edited.
    var data: bz_ui.scopes.Data = undefined;
    const words = [_]u32{ 0xff102030, 0xffa0b0c0, 0xff000000, 0xffffffff };
    data.count(&words, 2, 2);
    d.data = &data;
    d.shown.?.where.connected = false;
    d.shown.?.rating = .rejected;
    d.shown.?.edited = false;
    try d.run();
    try d.expectShown(&.{ "Measured from the camera's preview", "Not connected", "Rejected", "Not edited" });
    d.shown.?.source = .render;
    try d.run();
    try d.expectShown(&.{"Measured from the thumbnail"});

    // In no place, nothing known of the shot: the file's rows stay, no disk.
    d.shown = .{ .name = "loose.dng", .folder = "/tmp/x" };
    try d.run();
    try d.expectShown(&.{ "loose.dng", "Not in Folders", "Add its folder to Folders to see the shooting data." });
    try testing.expect(!d.shows("Disk") and !d.shows("Lens") and !d.shows("Taken"));
}

test "info in Italian: decimal comma, the words translated" {
    const regular: font.Font = try .init(font.plex.regular);
    const semibold: font.Font = try .init(font.plex.semibold);
    var d: Driver = .{ .ui = .init(testing.allocator, .{ .regular = &regular, .semibold = &semibold }, try .fromLogical(320, 1200, .one), .{ .language = .italian }) };
    defer d.ui.deinit();
    d.shown = .{ .name = "a.ORF", .folder = "/f", .shot = .{ .focal = 125, .aperture = 56, .exposure = 1.3 }, .bytes = 1_250_000, .where = .{ .place = "Foto", .connected = false } };
    try d.run();
    try d.expectShown(&.{ "12,5 mm", "f/5,6", "1,3 s", "1,3 MB", "In Cartelle", "Non collegato", "Non modificata" });
}
