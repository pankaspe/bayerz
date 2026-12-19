//! Every word of the interface in English and in a translation side by side, as a Markdown
//! table on the standard output, to read a translation through: `zig build strings-review --
//! [it]`.

const std = @import("std");
const strings = @import("bz_ui").strings;

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const language: strings.Language = if (args.len > 1 and !std.mem.eql(u8, args[1], "it")) {
        std.log.err("only it is translated", .{});
        std.process.exit(2);
    } else .italian;
    var buf: [4096]u8 = undefined;
    var out: std.Io.File.Writer = .init(.stdout(), init.io, &buf);
    const w = &out.interface;
    try w.print("| name | English | {t} |\n|---|---|---|\n", .{language});
    for (std.enums.values(strings.Str)) |s| {
        try w.print("| `{t}` | ", .{s});
        try cell(w, strings.get(.english, s));
        try w.writeAll(" | ");
        try cell(w, strings.get(language, s));
        try w.writeAll(" |\n");
    }
    try w.flush();
}

/// A table cell: its bars escaped.
fn cell(w: *std.Io.Writer, text: []const u8) !void {
    for (text) |c| if (c == '|') try w.writeAll("\\|") else try w.writeByte(c);
}
