//! A widget's name across frames: where it is written (`@src()`), an index for widgets made in
//! a loop, and the element it sits in. The same call in another container is another widget.

const std = @import("std");

pub const Id = enum(u64) {
    /// No widget; also the window itself.
    none = 0,
    _,

    pub fn from(parent: Id, src: std.builtin.SourceLocation, index: u64) Id {
        var h: std.hash.Wyhash = .init(@backingInt(parent));
        h.update(src.file);
        h.update(std.mem.asBytes(&src.line));
        h.update(std.mem.asBytes(&src.column));
        h.update(std.mem.asBytes(&index));
        return nonzero(h.final());
    }

    /// A second element with the same id in a frame: told apart by how many came before.
    pub fn again(i: Id, count: u32) Id {
        var h: std.hash.Wyhash = .init(@backingInt(i));
        h.update(std.mem.asBytes(&count));
        return nonzero(h.final());
    }

    fn nonzero(v: u64) Id {
        return @fromBackingInt(@intCast(if (v == 0) 1 else v));
    }
};
