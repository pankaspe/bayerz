//! bz_darkroom: what the darkroom does with a photo besides drawing the interface: develop the
//! views the canvas asks for, on the GPU (or the CPU), into the photos the renderer draws; keep
//! the photo's edit in its sidecar; list the modules in the sidebar.

const std = @import("std");

pub const Developer = @import("Developer.zig");
pub const Document = @import("Document.zig");
pub const sidebar = @import("sidebar.zig");
/// The sidebar's History tab.
pub const history = @import("history.zig");
/// One folder's RAW photos and folders, to open photos from.
pub const Library = @import("Library.zig");
/// The Library's index kept up to date in the background.
pub const Places = @import("Places.zig");
/// The Library's thumbnails, made in the background.
pub const Thumbnails = @import("Thumbnails.zig");
/// The Library's grid of thumbnails.
pub const grid = @import("grid.zig");
/// A photo's shooting data in one line.
pub const shot = @import("shot.zig");
/// The Library's file operations, on a lane of their own.
pub const filing = @import("filing.zig");
/// The photos' ratings, written on a lane of their own.
pub const rating = @import("rating.zig");
/// Tags given to the Library's photos.
pub const tagging = @import("tagging.zig");
/// The darkroom's filmstrip of the Library's photos.
pub const filmstrip = @import("filmstrip.zig");
pub const crumbs = @import("crumbs.zig");
/// The Library's photo shown large.
pub const Viewer = @import("viewer.zig");
/// The Library sidebar's chosen photo.
pub const chosen = @import("chosen.zig");
/// The Library sidebar's Info tab.
pub const photo_info = @import("photo_info.zig");
/// The Library's filter bar.
pub const filterbar = @import("filterbar.zig");
/// The Library's sidebar list and the galleries.
pub const sources = @import("sources.zig");
/// The darkroom program itself (`bayerz darkroom`).
pub const app = @import("app.zig");
/// When photos outside every place were taken.
pub const PairTimes = @import("PairTimes.zig");
/// One task at a time on a thread of its own.
pub const Lane = @import("Lane.zig").Lane;
/// Which open photos keep their decoded RAW.
pub const tiers = @import("tiers.zig");
/// The darkroom's settings, kept between runs.
pub const settings = @import("settings.zig");
/// The log on this computer.
pub const logging = @import("logging.zig");
/// The log saved for someone else to read.
pub const log_copy = @import("log_copy.zig");
/// What a crash left in the log, offered at the next start.
pub const crash_report = @import("crash_report.zig");
/// A photo Bayerz cannot develop yet: its tab, and the report on its camera.
pub const unsupported = @import("unsupported.zig");
/// The export window.
pub const exporting = @import("exporting.zig");
/// The Library's exports, in the background.
pub const Exports = @import("Exports.zig");
/// The modules' words in the interface.
pub const words = @import("words.zig");

test {
    std.testing.refAllDecls(@This());
    _ = @import("tests/developer_test.zig");
    _ = @import("tests/document_test.zig");
    _ = @import("tests/sidebar_test.zig");
    _ = @import("tests/library_test.zig");
    _ = @import("tests/photo_info_test.zig");
    _ = @import("tests/places_test.zig");
    _ = @import("tests/lane_test.zig");
    _ = @import("tests/tiers_test.zig");
    _ = @import("tests/settings_test.zig");
    _ = @import("tests/logging_test.zig");
    _ = @import("tests/exporting_test.zig");
    _ = @import("tests/app_test.zig");
}
