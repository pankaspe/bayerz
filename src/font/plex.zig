//! IBM Plex Sans, the interface's font: Regular and SemiBold, as IBM publishes them (SIL Open
//! Font License 1.1, `plex/OFL.txt`; the font's name is reserved, so the files are never
//! changed or renamed).

pub const regular: []const u8 = @embedFile("plex/IBMPlexSans-Regular.ttf");
pub const semibold: []const u8 = @embedFile("plex/IBMPlexSans-SemiBold.ttf");
pub const licence: []const u8 = @embedFile("plex/OFL.txt");
