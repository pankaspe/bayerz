//! A small XML reader, enough for the Vulkan registry (`vk.xml`): elements, attributes, text,
//! comments, the processing instruction, and the five predefined entities. No DTD, namespaces
//! or CDATA. Everything it returns lives in the arena it is given.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Node = struct {
    tag: []const u8,
    attrs: []const Attr,
    children: []const Child,

    pub const Attr = struct { name: []const u8, value: []const u8 };
    pub const Child = union(enum) {
        text: []const u8,
        node: *const Node,
    };

    pub fn attr(n: *const Node, name: []const u8) ?[]const u8 {
        for (n.attrs) |a| if (std.mem.eql(u8, a.name, name)) return a.value;
        return null;
    }

    /// The first child element named `tag`.
    pub fn child(n: *const Node, tag: []const u8) ?*const Node {
        for (n.children) |c| switch (c) {
            .node => |e| if (std.mem.eql(u8, e.tag, tag)) return e,
            .text => {},
        };
        return null;
    }

    /// The text of the first child element named `tag` (its own text, markup flattened).
    pub fn childText(n: *const Node, arena: Allocator, tag: []const u8) Allocator.Error!?[]const u8 {
        const c = n.child(tag) orelse return null;
        return try c.allText(arena);
    }

    /// All the text inside the node, children included, in order.
    pub fn allText(n: *const Node, arena: Allocator) Allocator.Error![]const u8 {
        var out: std.ArrayList(u8) = .empty;
        try n.appendText(arena, &out);
        return out.items;
    }

    fn appendText(n: *const Node, arena: Allocator, out: *std.ArrayList(u8)) Allocator.Error!void {
        for (n.children) |c| switch (c) {
            .text => |t| try out.appendSlice(arena, t),
            .node => |e| try e.appendText(arena, out),
        };
    }

    /// The child elements, in order.
    pub fn elements(n: *const Node) ElementIterator {
        return .{ .children = n.children };
    }

    pub const ElementIterator = struct {
        children: []const Child,
        i: usize = 0,

        pub fn next(it: *ElementIterator) ?*const Node {
            while (it.i < it.children.len) {
                const c = it.children[it.i];
                it.i += 1;
                switch (c) {
                    .node => |e| return e,
                    .text => {},
                }
            }
            return null;
        }
    };
};

pub const Error = error{Malformed} || Allocator.Error;

/// Parses a document and returns its root element.
pub fn parse(arena: Allocator, source: []const u8) Error!*const Node {
    var p: Parser = .{ .arena = arena, .src = source };
    p.skipMisc();
    if (p.pos >= p.src.len or p.src[p.pos] != '<') return error.Malformed;
    const root = try p.element();
    p.skipMisc();
    if (p.pos != p.src.len) return error.Malformed;
    return root;
}

const Parser = struct {
    arena: Allocator,
    src: []const u8,
    pos: usize = 0,

    fn startsWith(p: *Parser, s: []const u8) bool {
        return std.mem.startsWith(u8, p.src[p.pos..], s);
    }

    /// Skips whitespace, comments and processing instructions between elements.
    fn skipMisc(p: *Parser) void {
        while (true) {
            while (p.pos < p.src.len and std.ascii.isWhitespace(p.src[p.pos])) p.pos += 1;
            if (p.startsWith("<!--")) {
                const end = std.mem.indexOfPos(u8, p.src, p.pos + 4, "-->") orelse {
                    p.pos = p.src.len;
                    return;
                };
                p.pos = end + 3;
            } else if (p.startsWith("<?")) {
                const end = std.mem.indexOfPos(u8, p.src, p.pos + 2, "?>") orelse {
                    p.pos = p.src.len;
                    return;
                };
                p.pos = end + 2;
            } else return;
        }
    }

    fn name(p: *Parser) Error![]const u8 {
        const start = p.pos;
        while (p.pos < p.src.len) : (p.pos += 1) {
            const c = p.src[p.pos];
            if (!(std.ascii.isAlphanumeric(c) or c == '_' or c == '-' or c == ':' or c == '.')) break;
        }
        if (p.pos == start) return error.Malformed;
        return p.src[start..p.pos];
    }

    fn element(p: *Parser) Error!*const Node {
        p.pos += 1; // '<'
        const tag = try p.name();
        var attrs: std.ArrayList(Node.Attr) = .empty;
        while (true) {
            while (p.pos < p.src.len and std.ascii.isWhitespace(p.src[p.pos])) p.pos += 1;
            if (p.pos >= p.src.len) return error.Malformed;
            const c = p.src[p.pos];
            if (c == '/' or c == '>') break;
            const attr_name = try p.name();
            while (p.pos < p.src.len and std.ascii.isWhitespace(p.src[p.pos])) p.pos += 1;
            if (p.pos >= p.src.len or p.src[p.pos] != '=') return error.Malformed;
            p.pos += 1;
            while (p.pos < p.src.len and std.ascii.isWhitespace(p.src[p.pos])) p.pos += 1;
            if (p.pos >= p.src.len) return error.Malformed;
            const quote = p.src[p.pos];
            if (quote != '"' and quote != '\'') return error.Malformed;
            const end = std.mem.indexOfScalarPos(u8, p.src, p.pos + 1, quote) orelse return error.Malformed;
            const raw = p.src[p.pos + 1 .. end];
            p.pos = end + 1;
            try attrs.append(p.arena, .{ .name = attr_name, .value = try p.decode(raw) });
        }
        const node = try p.arena.create(Node);
        if (p.src[p.pos] == '/') {
            if (!p.startsWith("/>")) return error.Malformed;
            p.pos += 2;
            node.* = .{ .tag = tag, .attrs = attrs.items, .children = &.{} };
            return node;
        }
        p.pos += 1; // '>'
        var children: std.ArrayList(Node.Child) = .empty;
        while (true) {
            if (p.pos >= p.src.len) return error.Malformed;
            if (p.startsWith("</")) {
                p.pos += 2;
                const close = try p.name();
                if (!std.mem.eql(u8, close, tag)) return error.Malformed;
                while (p.pos < p.src.len and std.ascii.isWhitespace(p.src[p.pos])) p.pos += 1;
                if (p.pos >= p.src.len or p.src[p.pos] != '>') return error.Malformed;
                p.pos += 1;
                break;
            } else if (p.startsWith("<!--")) {
                const end = std.mem.indexOfPos(u8, p.src, p.pos + 4, "-->") orelse return error.Malformed;
                p.pos = end + 3;
            } else if (p.src[p.pos] == '<') {
                try children.append(p.arena, .{ .node = try p.element() });
            } else {
                const end = std.mem.indexOfScalarPos(u8, p.src, p.pos, '<') orelse return error.Malformed;
                try children.append(p.arena, .{ .text = try p.decode(p.src[p.pos..end]) });
                p.pos = end;
            }
        }
        node.* = .{ .tag = tag, .attrs = attrs.items, .children = children.items };
        return node;
    }

    fn decode(p: *Parser, raw: []const u8) Error![]const u8 {
        if (std.mem.indexOfScalar(u8, raw, '&') == null) return raw;
        var out: std.ArrayList(u8) = .empty;
        var i: usize = 0;
        while (i < raw.len) {
            if (raw[i] != '&') {
                try out.append(p.arena, raw[i]);
                i += 1;
                continue;
            }
            const end = std.mem.indexOfScalarPos(u8, raw, i, ';') orelse return error.Malformed;
            const entity = raw[i + 1 .. end];
            const c: u8 = if (std.mem.eql(u8, entity, "amp")) '&' else if (std.mem.eql(u8, entity, "lt")) '<' else if (std.mem.eql(u8, entity, "gt")) '>' else if (std.mem.eql(u8, entity, "quot")) '"' else if (std.mem.eql(u8, entity, "apos")) '\'' else return error.Malformed;
            try out.append(p.arena, c);
            i = end + 1;
        }
        return out.items;
    }
};

test "elements, attributes, text and entities" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const root = try parse(arena,
        \\<?xml version='1.0'?>
        \\<!-- a comment -->
        \\<a x="1" y='&quot;q&quot;'>text <b/> and <c k="v">inner &amp; <d>deep</d></c><!-- c --></a>
    );
    try std.testing.expectEqualStrings("a", root.tag);
    try std.testing.expectEqualStrings("1", root.attr("x").?);
    try std.testing.expectEqualStrings("\"q\"", root.attr("y").?);
    try std.testing.expectEqual(@as(?[]const u8, null), root.attr("z"));
    try std.testing.expect(root.child("b") != null);
    try std.testing.expectEqualStrings("inner & deep", (try root.childText(arena, "c")).?);
    var it = root.elements();
    try std.testing.expectEqualStrings("b", it.next().?.tag);
    try std.testing.expectEqualStrings("c", it.next().?.tag);
    try std.testing.expectEqual(@as(?*const Node, null), it.next());
}

test "malformed documents are refused" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    for ([_][]const u8{ "", "<a>", "<a></b>", "<a x=1/>", "<a>&nope;</a>", "<a/><b/>", "text" }) |bad| {
        try std.testing.expectError(error.Malformed, parse(arena, bad));
    }
}
