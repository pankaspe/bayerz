//! Every word the interface shows, by a stable name. A call site names a `Str`, never a
//! literal, so a translation later is one more table and no call site changes. Templates hold
//! numbered places `{0}`, `{1}` filled with already formatted text (`{{` writes a `{`).

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Str = enum(u16) {
    app_name,
    menu_file,
    menu_edit,
    menu_help,
    mode_darkroom,
    demo_title,
    demo_hint,
    demo_clicked,
    demo_panel,
    demo_row,
    demo_reset,
    demo_wide,
};

pub const Language = enum { english };

const Table = std.enums.EnumArray(Str, []const u8);

const english: Table = .init(.{
    .app_name = "Bayerz",
    .menu_file = "File",
    .menu_edit = "Edit",
    .menu_help = "Help",
    .mode_darkroom = "Darkroom",
    .demo_title = "Bayerz — interface demo",
    .demo_hint = "Click, drag, Tab between boxes, Escape quits",
    .demo_clicked = "Clicked {0} times",
    .demo_panel = "Panel",
    .demo_row = "Row {0}",
    .demo_reset = "Reset",
    .demo_wide = "Grows with the window",
});

pub fn get(language: Language, s: Str) []const u8 {
    return switch (language) {
        .english => english.get(s),
    };
}

pub const FormatError = Allocator.Error || error{BadTemplate};

/// `s`'s template with `{n}` replaced by `args[n]`, in `arena`.
pub fn format(arena: Allocator, language: Language, s: Str, args: []const []const u8) FormatError![]const u8 {
    return fill(arena, get(language, s), args);
}

pub fn fill(arena: Allocator, template: []const u8, args: []const []const u8) FormatError![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < template.len) {
        const c = template[i];
        if (c == '}') {
            if (i + 1 < template.len and template[i + 1] == '}') {
                try out.append(arena, '}');
                i += 2;
                continue;
            }
            return error.BadTemplate;
        }
        if (c != '{') {
            try out.append(arena, c);
            i += 1;
            continue;
        }
        if (i + 1 < template.len and template[i + 1] == '{') {
            try out.append(arena, '{');
            i += 2;
            continue;
        }
        const close = std.mem.indexOfScalarPos(u8, template, i + 1, '}') orelse return error.BadTemplate;
        const n = std.fmt.parseInt(u8, template[i + 1 .. close], 10) catch return error.BadTemplate;
        if (n >= args.len) return error.BadTemplate;
        try out.appendSlice(arena, args[n]);
        i = close + 1;
    }
    return out.items;
}

/// How many places a template needs (one past the largest `{n}`), or an error if it is malformed.
pub fn places(template: []const u8) error{BadTemplate}!usize {
    var buf: [4096]u8 = undefined;
    var fba: std.heap.FixedBufferAllocator = .init(&buf);
    var args: [10][]const u8 = @splat("");
    var need: usize = 0;
    for (0..args.len + 1) |n| {
        fba.reset();
        if (fill(fba.allocator(), template, args[0..n])) |_| {
            need = n;
            break;
        } else |err| switch (err) {
            error.BadTemplate => if (n == args.len) return error.BadTemplate,
            error.OutOfMemory => return error.BadTemplate,
        }
    }
    return need;
}
