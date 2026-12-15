//! bz_pipe: what a processing module is. A module is a Zig file that declares
//!
//! ```
//! pub const name = "exposure";      // lowercase letters and `_`
//! pub const doc = "...";            // one line
//! pub const section: Section = .base;
//! pub const masks = true;           // takes a mask and an opacity
//! pub const repeatable = true;      // several instances in one edit
//! pub const presence: Presence = .main; // what runs when the edit says nothing (see `Presence`)
//! pub const Params = struct { ... pub const meta = .{ ... }; };
//! ```
//!
//! and everything else (parsing, checking, hashing, listing) is derived from that.

const std = @import("std");
const core = @import("bz_core");

/// A module's parameters: description, parsing, checks, hash.
pub const param = @import("param.zig");
/// Masks as data.
pub const mask = @import("mask.zig");
/// Retouching spots as data.
pub const retouch = @import("retouch.zig");

/// Where a module is listed (the GUI's sidebar, `bayerz modules`, the MCP server).
pub const Section = enum { base, tone, color_grading, detail, retouch, geometry, effects };

/// Whether a module runs when the edit says nothing of it, and what can be switched off.
pub const Presence = enum {
    /// The base of every picture (the demosaic, the image formation): it runs once, with its
    /// defaults unless the edit sets them, and has no switch.
    always,
    /// Its unnamed instance is the picture's own (white balance, exposure): always there, with
    /// no switch and no mask. Further instances are switched, and masked where it takes masks.
    main,
    /// It runs once, with its defaults, until switched off (capture sharpening).
    on,
    /// It runs only as the instances the edit has.
    off,
};

/// A module as its declarations describe it.
pub const Info = struct {
    name: []const u8,
    doc: []const u8,
    section: Section,
    masks: bool,
    repeatable: bool,
    presence: Presence,
    fields: []const param.Field,

    /// Whether its instance called `instance` (empty: the unnamed one) is always on: no switch.
    pub fn fixed(i: Info, instance: []const u8) bool {
        return i.presence == .always or (i.presence == .main and instance.len == 0);
    }

    /// Whether its unnamed instance runs, with its defaults, when the edit lacks it.
    pub fn implied(i: Info) bool {
        return i.presence != .off;
    }
};

/// The pseudo-parameter of every instance that switches it on or off: `exposure:sky.enabled`.
/// No module may have a parameter of that name.
pub const enabled_field = "enabled";

/// The pseudo-parameter of a named instance that gives it a label of the user's, shown in place
/// of its name: `exposure:sky.label=Blue sky` (empty: none). Its key keeps the name.
pub const label_field = "label";

/// The longest label, in characters.
pub const max_label = 32;

/// Whether `s` can be a label: 1 to 32 printable characters (`core.text`, any script) but `"`
/// and `\`, not starting or ending with a space.
pub fn validLabel(s: []const u8) bool {
    if (s.len == 0 or s.len > 4 * max_label or s[0] == ' ' or s[s.len - 1] == ' ') return false;
    return core.text.printableText(s, "\"\\") and core.text.count(s) <= max_label;
}

/// The description of module `M`, checked: a mistake in its declarations is a compile error.
pub fn info(comptime M: type) Info {
    comptime {
        for (.{ "name", "doc", "section", "masks", "repeatable", "presence", "Params" }) |d| {
            if (!@hasDecl(M, d)) @compileError(@typeName(M) ++ " does not declare " ++ d);
        }
        if (M.name.len == 0 or M.name.len > max_name) @compileError("module name of 1 to 32 characters: " ++ M.name);
        for (M.name) |c| if (!(std.ascii.isLower(c) or c == '_')) @compileError("module name of lowercase letters and _: " ++ M.name);
        if (M.doc.len == 0) @compileError(M.name ++ " has no doc");
        if (@hasField(M.Params, enabled_field)) @compileError(M.name ++ ": `enabled` is every instance's switch, not a parameter");
        if (@hasField(M.Params, label_field)) @compileError(M.name ++ ": `label` is every named instance's label, not a parameter");
        if (M.presence == .always and M.repeatable) @compileError(M.name ++ ": a module always on runs once");
        if (M.presence == .main and !M.repeatable) @compileError(M.name ++ ": a module with a main instance takes others");
        // A sidecar's reader takes 64 fields per object at most (`zon.max_fields`).
        if (@typeInfo(M.Params).@"struct".field_names.len > 64) @compileError(M.name ++ ": 64 parameters at most");
        return .{
            .name = M.name,
            .doc = M.doc,
            .section = M.section,
            .masks = M.masks,
            .repeatable = M.repeatable,
            .presence = M.presence,
            .fields = param.fields(M.Params),
        };
    }
}

/// Longest name of a module, an instance or a named mask.
pub const max_name = 32;

/// Whether `name` may name an instance or a mask: 1 to 32 of lowercase letters, digits, `_`
/// and `-`, starting with a letter.
pub fn validName(name: []const u8) bool {
    if (name.len == 0 or name.len > max_name or !std.ascii.isLower(name[0])) return false;
    for (name) |c| if (!(std.ascii.isLower(c) or std.ascii.isDigit(c) or c == '_' or c == '-')) return false;
    return true;
}

test validName {
    try std.testing.expect(validName("sky"));
    try std.testing.expect(validName("face-2_left"));
    for ([_][]const u8{ "", "Sky", "2sky", "-a", "a b", "a.b", "a:b", "a=b", "é", &@as([max_name + 1]u8, @splat('a')) }) |bad| {
        try std.testing.expect(!validName(bad));
    }
}

test {
    std.testing.refAllDecls(@This());
}
