//! bz_font: text for the interface. TrueType fonts read from untrusted bytes (`Font`), lines
//! laid out with kerning (`layout`), glyphs drawn as anti-aliased coverage (`raster`) and kept
//! in an atlas (`Cache`). The interface's own font is embedded (`plex`).

const std = @import("std");

pub const Font = @import("Font.zig");
pub const GlyphId = Font.GlyphId;
pub const Outline = Font.Outline;
pub const layout = @import("layout.zig");
pub const raster = @import("raster.zig");
pub const Cache = @import("Cache.zig");
pub const plex = @import("plex.zig");

test {
    std.testing.refAllDecls(@This());
    _ = @import("tests/font_test.zig");
    _ = @import("tests/raster_test.zig");
    _ = @import("tests/layout_test.zig");
    _ = @import("tests/cache_test.zig");
    _ = @import("tests/plex_test.zig");
}
