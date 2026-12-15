//! A reader for the part of ZON that sidecars use: `.{ ... }` holding fields (`.name = value`)
//! or items, strings of printable UTF-8 (`core.text`) without escapes, decimal numbers, `.tag` literals,
//! `true`, `false`, and `//` comments. It builds a tree in an arena; nesting and the lengths
//! of names, strings and numbers are bounded. What the tree means is the caller's business.

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;
const Diagnostic = core.Diagnostic;

pub const Node = struct {
    /// Where the value starts in the input.
    offset: usize,
    value: Value,
};

pub const Value = union(enum) {
    /// `.{ .a = x, ... }`. `.{}` is read as no fields; `list` accepts it as no items.
    fields: []const Field,
    items: []const Node,
    string: []const u8,
    /// The text of the number, unparsed.
    number: []const u8,
    /// An enum literal's name, without its dot.
    literal: []const u8,
    boolean: bool,
};

pub const Field = struct {
    name: []const u8,
    /// Where the name starts.
    offset: usize,
    node: Node,
};

pub const Error = error{ OutOfMemory, Syntax };

/// How deep `.{` may nest.
pub const max_depth = 16;
pub const max_name = 64;
pub const max_string = 256;
pub const max_number = 64;
/// The most fields of one object: what an edit's objects need, with room to spare. It also keeps
/// a reader's check for fields given twice (quadratic in the count) cheap.
pub const max_fields = 64;
/// The most values in one document: the tree of a full 16 MiB sidecar fits, a flood of tiny
/// values does not cost hundreds of megabytes.
pub const max_values = 2 << 20;

/// Reads `bytes` as one value. Every allocation is from `arena`; the tree points into `bytes`.
pub fn parse(arena: Allocator, bytes: []const u8, diag: ?*Diagnostic) Error!Node {
    var p: Parser = .{ .arena = arena, .bytes = bytes, .diag = diag };
    const node = try p.value(0);
    try p.skip();
    if (p.pos != bytes.len) return p.fail("trailing bytes after the value");
    return node;
}

const Parser = struct {
    arena: Allocator,
    bytes: []const u8,
    pos: usize = 0,
    diag: ?*Diagnostic,
    values: usize = 0,

    fn fail(p: *Parser, reason: []const u8) Error {
        Diagnostic.set(p.diag, .{ .reason = reason, .offset = p.pos });
        return error.Syntax;
    }

    fn peek(p: *const Parser, ahead: usize) ?u8 {
        return if (p.pos + ahead < p.bytes.len) p.bytes[p.pos + ahead] else null;
    }

    /// Skips white space and comments; any other control character is an error.
    fn skip(p: *Parser) Error!void {
        while (p.peek(0)) |c| switch (c) {
            ' ', '\t', '\n', '\r' => p.pos += 1,
            '/' => {
                if (p.peek(1) != '/') return p.fail("a single '/'");
                p.pos = std.mem.indexOfScalarPos(u8, p.bytes, p.pos, '\n') orelse p.bytes.len;
            },
            else => return,
        };
    }

    fn value(p: *Parser, depth: usize) Error!Node {
        p.values += 1;
        if (p.values > max_values) return p.fail("too many values");
        try p.skip();
        const start = p.pos;
        const c = p.peek(0) orelse return p.fail("expected a value, found the end");
        switch (c) {
            '.' => {
                if (p.peek(1) == '{') return .{ .offset = start, .value = try p.container(depth + 1) };
                p.pos += 1;
                return .{ .offset = start, .value = .{ .literal = try p.name() } };
            },
            '"' => return .{ .offset = start, .value = .{ .string = try p.string() } },
            '-', '0'...'9' => return .{ .offset = start, .value = .{ .number = try p.number() } },
            'a'...'z', 'A'...'Z', '_' => {
                const word = try p.name();
                if (std.mem.eql(u8, word, "true")) return .{ .offset = start, .value = .{ .boolean = true } };
                if (std.mem.eql(u8, word, "false")) return .{ .offset = start, .value = .{ .boolean = false } };
                p.pos = start;
                return p.fail("expected a value");
            },
            else => return p.fail("expected a value"),
        }
    }

    /// `.{` already seen at `pos`.
    fn container(p: *Parser, depth: usize) Error!Value {
        if (depth > max_depth) return p.fail("nested too deep");
        p.pos += 2;
        var fields: std.ArrayList(Field) = .empty;
        var items: std.ArrayList(Node) = .empty;
        var named: ?bool = null; // decided by the first entry
        while (true) {
            try p.skip();
            if (p.peek(0) == '}') break;
            // `.name =` starts a field; anything else is an item.
            const start = p.pos;
            var is_field = false;
            if (p.peek(0) == '.' and p.peek(1) != '{') {
                p.pos += 1;
                if (p.name()) |_| {
                    try p.skip();
                    is_field = p.peek(0) == '=';
                } else |_| {}
                p.pos = start;
            }
            if (named) |n| {
                if (n != is_field) return p.fail("fields and items mixed");
            } else named = is_field;
            if (is_field) {
                p.pos += 1;
                const n = try p.name();
                try p.skip();
                p.pos += 1; // '='
                if (fields.items.len == max_fields) return p.fail("too many fields in one object");
                const v = try p.value(depth);
                try fields.append(p.arena, .{ .name = n, .offset = start, .node = v });
            } else {
                try items.append(p.arena, try p.value(depth));
            }
            try p.skip();
            switch (p.peek(0) orelse return p.fail("unclosed '.{'")) {
                ',' => p.pos += 1,
                '}' => break,
                else => return p.fail("expected ',' or '}'"),
            }
        }
        p.pos += 1;
        if (named orelse true) return .{ .fields = fields.items };
        return .{ .items = items.items };
    }

    fn name(p: *Parser) Error![]const u8 {
        const start = p.pos;
        while (p.peek(0)) |c| switch (c) {
            'a'...'z', 'A'...'Z', '_' => p.pos += 1,
            '0'...'9' => {
                if (p.pos == start) break;
                p.pos += 1;
            },
            else => break,
        };
        if (p.pos == start) return p.fail("expected a name");
        if (p.pos - start > max_name) {
            p.pos = start;
            return p.fail("name too long");
        }
        return p.bytes[start..p.pos];
    }

    fn string(p: *Parser) Error![]const u8 {
        p.pos += 1;
        const start = p.pos;
        while (p.peek(0)) |c| : (p.pos += 1) switch (c) {
            '"' => {
                const s = p.bytes[start..p.pos];
                p.pos += 1;
                return s;
            },
            '\\' => return p.fail("escapes are not used in sidecars"),
            0x20...0x21, 0x23...0x5b, 0x5d...0x7e => if (p.pos - start == max_string) return p.fail("string too long"),
            0x80...0xff => {
                // A whole character, printable; the loop steps over its last byte.
                const n = std.unicode.utf8ByteSequenceLength(c) catch return p.fail("string not valid UTF-8");
                if (p.pos + n > p.bytes.len or p.pos - start + n > max_string) return p.fail("string not valid UTF-8 or too long");
                const seq = p.bytes[p.pos..][0..n];
                if (!core.text.printableText(seq, "")) return p.fail("string with a character not valid UTF-8 or not printable");
                p.pos += n - 1;
            },
            else => return p.fail("string with a control character"),
        };
        return p.fail("unclosed string");
    }

    fn number(p: *Parser) Error![]const u8 {
        const start = p.pos;
        while (p.peek(0)) |c| switch (c) {
            '0'...'9', '.', '-', '+', 'e', 'E' => {
                if (p.pos - start == max_number) return p.fail("number too long");
                p.pos += 1;
            },
            else => break,
        };
        return p.bytes[start..p.pos];
    }
};

/// The 1-based line and column of byte `offset` of `bytes`, for messages.
pub fn position(bytes: []const u8, offset: usize) struct { line: usize, column: usize } {
    const end = @min(offset, bytes.len);
    const line = std.mem.count(u8, bytes[0..end], "\n") + 1;
    const line_start = if (std.mem.lastIndexOfScalar(u8, bytes[0..end], '\n')) |n| n + 1 else 0;
    return .{ .line = line, .column = end - line_start + 1 };
}

const testing = std.testing;

fn repeat(comptime n: usize, comptime c: u8) [n]u8 {
    return @splat(c);
}

test "values and containers" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const n = try parse(a,
        \\// a comment
        \\.{
        \\    .schema = 1,
        \\    .name = "sky", // another
        \\    .on = true,
        \\    .mode = .add,
        \\    .points = .{ 40, -5.5e-1, 100 },
        \\    .empty = .{},
        \\    .list = .{ .{ .a = false }, .{} },
        \\}
    , null);
    const f = n.value.fields;
    try testing.expectEqual(7, f.len);
    try testing.expectEqualStrings("schema", f[0].name);
    try testing.expectEqualStrings("1", f[0].node.value.number);
    try testing.expectEqualStrings("sky", f[1].node.value.string);
    try testing.expect(f[2].node.value.boolean);
    try testing.expectEqualStrings("add", f[3].node.value.literal);
    try testing.expectEqualStrings("-5.5e-1", f[4].node.value.items[1].value.number);
    try testing.expectEqual(0, f[5].node.value.fields.len);
    try testing.expectEqual(2, f[6].node.value.items.len);
    try testing.expectEqual(0, f[6].node.value.items[1].value.fields.len);
    // Strings of any script, as UTF-8.
    try testing.expectEqualStrings("Città è là — 東京", (try parse(a, ".{ .a = \"Città è là — 東京\" }", null)).value.fields[0].node.value.string);
    // Items that are literals are items, not fields.
    try testing.expectEqual(2, (try parse(a, ".{ .a, .b }", null)).value.items.len);
    try testing.expectEqual(1, (try parse(a, ".{ .a = .b, }", null)).value.fields.len);
}

test "malformed input is refused with its offset" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var d: Diagnostic = undefined;
    const cases = [_]struct { text: []const u8, reason: []const u8, at: usize }{
        .{ .text = "", .reason = "expected a value, found the end", .at = 0 },
        .{ .text = ".{ .a = 1 } x", .reason = "trailing bytes after the value", .at = 12 },
        .{ .text = ".{ .a = 1, 2 }", .reason = "fields and items mixed", .at = 11 },
        .{ .text = ".{ .a = 1 .b = 2 }", .reason = "expected ',' or '}'", .at = 10 },
        .{ .text = ".{ .a = \"x\\\"\" }", .reason = "escapes are not used in sidecars", .at = 10 },
        .{ .text = ".{ .a = \"\x80\" }", .reason = "string not valid UTF-8", .at = 9 },
        .{ .text = ".{ .a = \"\xc0\xaf\" }", .reason = "string with a character not valid UTF-8 or not printable", .at = 9 },
        .{ .text = ".{ .a = \"a\xe2\x80\xae\" }", .reason = "string with a character not valid UTF-8 or not printable", .at = 10 },
        .{ .text = ".{ .a = \"\xc2\x85\" }", .reason = "string with a character not valid UTF-8 or not printable", .at = 9 },
        .{ .text = ".{ .a = \"\xe8\x80\" }", .reason = "string with a character not valid UTF-8 or not printable", .at = 9 },
        .{ .text = ".{ .a = \"\xe8", .reason = "string not valid UTF-8 or too long", .at = 9 },
        .{ .text = ".{ .a = \"\x01\" }", .reason = "string with a control character", .at = 9 },
        .{ .text = ".{ .a = \"x", .reason = "unclosed string", .at = 10 },
        .{ .text = ".{ .a = 1", .reason = "unclosed '.{'", .at = 9 },
        .{ .text = ".{ .a = maybe }", .reason = "expected a value", .at = 8 },
        .{ .text = ".{ .a = / }", .reason = "a single '/'", .at = 8 },
        .{ .text = ".{ .a = \x01 }", .reason = "expected a value", .at = 8 },
        .{ .text = ".{ . = 1 }", .reason = "expected a name", .at = 4 },
    };
    for (cases) |c| {
        try testing.expectError(error.Syntax, parse(a, c.text, &d));
        try testing.expectEqualStrings(c.reason, d.reason);
        try testing.expectEqual(@as(?u64, c.at), d.offset);
    }
}

test "bounds" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var deep: [2 * (max_depth + 1) + 1]u8 = undefined;
    for (0..max_depth + 1) |i| {
        deep[2 * i] = '.';
        deep[2 * i + 1] = '{';
    }
    deep[deep.len - 1] = '}';
    var d: Diagnostic = undefined;
    try testing.expectError(error.Syntax, parse(a, &deep, &d));
    try testing.expectEqualStrings("nested too deep", d.reason);
    // At the limit it nests fine.
    var ok: [4 * max_depth]u8 = undefined;
    for (0..max_depth) |i| {
        ok[2 * i] = '.';
        ok[2 * i + 1] = '{';
        ok[2 * max_depth + i] = '}';
    }
    @memset(ok[3 * max_depth ..], ' ');
    _ = try parse(a, &ok, null);

    const long_string = "\"" ++ repeat(max_string + 1, 'a') ++ "\"";
    try testing.expectError(error.Syntax, parse(a, long_string, &d));
    try testing.expectEqualStrings("string too long", d.reason);
    // Bytes count: a two-byte character past the limit too.
    try testing.expectError(error.Syntax, parse(a, "\"" ++ repeat(max_string - 1, 'a') ++ "è\"", &d));
    _ = try parse(a, "\"" ++ repeat(max_string - 2, 'a') ++ "è\"", null);
    _ = try parse(a, "\"" ++ repeat(max_string, 'a') ++ "\"", null);
    try testing.expectError(error.Syntax, parse(a, &repeat(max_number + 1, '1'), null));
    try testing.expectError(error.Syntax, parse(a, "." ++ repeat(max_name + 1, 'a'), null));
}

test position {
    const text = "ab\ncd\n\nx";
    try testing.expectEqual(1, position(text, 0).line);
    try testing.expectEqual(2, position(text, 1).column);
    try testing.expectEqual(2, position(text, 3).line);
    try testing.expectEqual(1, position(text, 3).column);
    try testing.expectEqual(4, position(text, 7).line);
    try testing.expectEqual(4, position(text, 99).line);
}

test "floods of fields or values are refused early" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // 200 000 distinct fields: refused at the 65th, long before a reader compares names.
    var w: std.Io.Writer.Allocating = .init(testing.allocator);
    defer w.deinit();
    try w.writer.writeAll(".{ ");
    for (0..200_000) |i| try w.writer.print(".f{d} = 1, ", .{i});
    try w.writer.writeAll("}");
    var why: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.Syntax, parse(a, w.written(), &why));
    try testing.expectEqualStrings("too many fields in one object", why.reason);
    // Millions of tiny values in lists.
    w.clearRetainingCapacity();
    try w.writer.writeAll(".{ ");
    for (0..(max_values + 10) / 1000) |_| {
        try w.writer.writeAll(".{ ");
        for (0..1000) |_| try w.writer.writeAll("1,");
        try w.writer.writeAll("}, ");
    }
    try w.writer.writeAll("}");
    try testing.expectError(error.Syntax, parse(a, w.written(), &why));
    try testing.expectEqualStrings("too many values", why.reason);
    // 64 fields are fine.
    w.clearRetainingCapacity();
    try w.writer.writeAll(".{ ");
    for (0..max_fields) |i| try w.writer.print(".f{d} = 1, ", .{i});
    try w.writer.writeAll("}");
    _ = try parse(a, w.written(), null);
}
