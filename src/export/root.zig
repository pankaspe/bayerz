//! Exporting a developed photo: the recipe (size, file, colour space, sharpening, metadata, name
//! and folder), the presets, the space's profile, the RAW's metadata as EXIF and the file
//! written whole. Shared by `bayerz render` and the darkroom's export window.

pub const Format = write.Format;
pub const write = @import("write.zig");
pub const space = @import("space.zig");
pub const Space = space.Space;
pub const metadata = @import("metadata.zig");
pub const Recipe = @import("Recipe.zig");
pub const presets = @import("presets.zig");
pub const user_dirs = @import("user_dirs.zig");
pub const queue = @import("queue.zig");

test {
    @import("std").testing.refAllDecls(@This());
    _ = Recipe;
    _ = presets;
    _ = user_dirs;
    _ = queue;
    _ = @import("tests/metadata_test.zig");
}
