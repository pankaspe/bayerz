//! The words the sidebar shows for the modules, by the names the modules declare: a module is
//! `module_NAME`, a parameter `param_MODULE_FIELD`, a choice `choice_MODULE_FIELD_TAG`, a
//! section `section_NAME`, a unit `unit_NAME`. A module, parameter or choice without its word is
//! a compile error, so the sidebar never shows a name meant for programs.

const std = @import("std");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const Str = @import("bz_ui").Str;

fn word(comptime name: []const u8) Str {
    if (!@hasField(Str, name)) @compileError("the interface has no word " ++ name);
    return @field(Str, name);
}

const Module = struct {
    title: Str,
    /// What it does, in one short sentence.
    about: Str,
    /// One per field, in order.
    params: []const Str,
    /// One list per field: its choices' words (empty for numbers and switches).
    choices: []const []const Str,
    /// One per field: its group's name, null for none.
    groups: []const ?Str,
};

const table: [modules.list.len]Module = blk: {
    var out: [modules.list.len]Module = undefined;
    for (modules.infos, 0..) |info, i| {
        var params: [info.fields.len]Str = undefined;
        var lists: [info.fields.len][]const Str = undefined;
        var groups: [info.fields.len]?Str = undefined;
        for (info.fields, 0..) |f, k| {
            groups[k] = if (f.group) |g| word("group_" ++ info.name ++ "_" ++ g) else null;
            params[k] = word("param_" ++ info.name ++ "_" ++ f.name);
            lists[k] = switch (f.kind) {
                .choice => |c| names: {
                    var ws: [c.names.len]Str = undefined;
                    for (c.names, 0..) |n, j| ws[j] = word("choice_" ++ info.name ++ "_" ++ f.name ++ "_" ++ n);
                    const final = ws;
                    break :names &final;
                },
                else => &.{},
            };
        }
        const p = params;
        const c = lists;
        const g = groups;
        out[i] = .{ .title = word("module_" ++ info.name), .about = word("about_module_" ++ info.name), .params = &p, .choices = &c, .groups = &g };
    }
    break :blk out;
};

pub fn module(id: modules.Id) Str {
    return table[@backingInt(id)].title;
}

/// What module `id` does, in one short sentence.
pub fn about(id: modules.Id) Str {
    return table[@backingInt(id)].about;
}

/// The word of module `id`'s `field`th parameter.
pub fn param(id: modules.Id, field: usize) Str {
    return table[@backingInt(id)].params[field];
}

/// The name of the group of module `id`'s `field`th parameter, null for none.
pub fn group(id: modules.Id, field: usize) ?Str {
    return table[@backingInt(id)].groups[field];
}

/// The words of the choices of module `id`'s `field`th parameter.
pub fn choices(id: modules.Id, field: usize) []const Str {
    return table[@backingInt(id)].choices[field];
}

const sections = blk: {
    const tags = std.enums.values(pipe.Section);
    var out: [tags.len]Str = undefined;
    for (tags, 0..) |t, i| out[i] = word("section_" ++ @tagName(t));
    break :blk out;
};

pub fn section(s: pipe.Section) Str {
    return sections[@backingInt(s)];
}

const section_abouts = blk: {
    const tags = std.enums.values(pipe.Section);
    var out: [tags.len]Str = undefined;
    for (tags, 0..) |t, i| out[i] = word("about_section_" ++ @tagName(t));
    break :blk out;
};

/// What section `s` holds, in one short line.
pub fn sectionAbout(s: pipe.Section) Str {
    return section_abouts[@backingInt(s)];
}

/// The unit's symbol, or null for none.
pub fn unit(u: pipe.param.Unit) ?Str {
    return switch (u) {
        .none => null,
        inline else => |t| word("unit_" ++ @tagName(t)),
    };
}

test "every module, parameter and choice has its word" {
    const strings = @import("bz_ui").strings;
    for (modules.infos, 0..) |info, i| {
        const id: modules.Id = @fromBackingInt(@intCast(i));
        try std.testing.expect(strings.get(.english, module(id)).len > 0);
        try std.testing.expect(strings.get(.english, about(id)).len > 0);
        for (info.fields, 0..) |f, k| {
            try std.testing.expect(strings.get(.english, param(id, k)).len > 0);
            const n = if (f.kind == .choice) f.kind.choice.names.len else 0;
            try std.testing.expectEqual(n, choices(id, k).len);
        }
    }
    try std.testing.expectEqualStrings("White balance", strings.get(.english, module(.white_balance)));
    try std.testing.expectEqualStrings("As shot", strings.get(.english, choices(.white_balance, 0)[0]));
    try std.testing.expectEqualStrings("Tone", strings.get(.english, section(.tone)));
    for (std.enums.values(pipe.Section)) |sec| try std.testing.expect(strings.get(.english, sectionAbout(sec)).len > 0);
    try std.testing.expectEqualStrings("Input range", strings.get(.english, group(.agx, 0).?));
    try std.testing.expectEqual(null, group(.exposure, 0));
    try std.testing.expectEqualStrings("EV", strings.get(.english, unit(.ev).?));
    try std.testing.expectEqual(null, unit(.none));
}

/// A preset's level, in words.
pub fn preset(level: modules.Level) Str {
    return switch (level) {
        .low => .preset_low,
        .medium => .preset_medium,
        .high => .preset_high,
    };
}
