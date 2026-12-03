//! bz_darkroom: what the darkroom does with a photo besides drawing the interface: develop the
//! views the canvas asks for, on the GPU (or the CPU), into the photos the renderer draws; keep
//! the photo's edit in its sidecar; list the modules in the sidebar.

const std = @import("std");

pub const Developer = @import("Developer.zig");
pub const Document = @import("Document.zig");
pub const sidebar = @import("sidebar.zig");
/// The sidebar's History tab.
pub const history = @import("history.zig");
/// The modules' words in the interface.
pub const words = @import("words.zig");

test {
    std.testing.refAllDecls(@This());
    _ = @import("tests/developer_test.zig");
    _ = @import("tests/document_test.zig");
    _ = @import("tests/sidebar_test.zig");
}
