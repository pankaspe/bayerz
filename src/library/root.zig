//! bz_library: the Library's index of the user's photos. Places (folders the user added, on
//! disks known by their UUID), every RAW file under them with what the helper read of it, and
//! how the index is kept up to date: scans that read only changed files, folders watched while
//! Bayerz is open. The index points at files; it never copies or moves them by itself (`files`
//! does, when the user asks).

const std = @import("std");

pub const Index = @import("Index.zig");
/// Which disk a folder is on, and where that disk is mounted now.
pub const disks = @import("disks.zig");
/// Listing a place and bringing its photos up to date.
pub const scan = @import("scan.zig");
/// The places' folders watched for changes.
pub const Watch = if (@import("builtin").os.tag == .linux) @import("Watch.zig") else @import("NoWatch.zig");
/// The index's file in Bayerz's data folder.
pub const store = @import("store.zig");
/// The thumbnails kept in the cache folder.
pub const thumbs = @import("thumbs.zig");
/// Rename, copy, move, trash and delete, asked by the user.
pub const files = @import("files.zig");
/// The photos by the time they were taken, in outings.
pub const timeline = @import("timeline.zig");
/// A place's folders as the index has them, for the Folders tree.
pub const folders = @import("folders.zig");
/// A RAW and the JPEG of its shot: one photo.
pub const pairs = @import("pairs.zig");
/// Narrowing the photos shown: by rating, mode, camera, words typed.
pub const filter = @import("filter.zig");
/// Filters saved under a name.
pub const saved = @import("saved.zig");
/// Photos put together under a name; the marked photos.
pub const galleries = @import("galleries.zig");

test {
    std.testing.refAllDecls(@This());
}
