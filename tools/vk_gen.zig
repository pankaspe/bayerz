//! Generates `src/gpu/vk.zig`, the Vulkan bindings, from the Khronos registry (`vk.xml`).
//! Only what the list of commands below needs is written: the commands, and every type they
//! reach (structures, enumerations, flags, handles, function pointers).
//!
//! Usage: vk-gen VK.XML OUT.zig [--c-check OUT.c]
//!
//! `--c-check` writes a C program that prints the size and member offsets of every generated
//! structure, to be compiled against the official headers: its output is the table the layout
//! test compares the Zig structures with.

const std = @import("std");
const Allocator = std.mem.Allocator;
const xml = @import("vk_xml.zig");

/// The commands the renderer uses. Add one here and run the generator again.
const wanted_commands = [_][]const u8{
    // Loader and instance
    "vkGetInstanceProcAddr",
    "vkEnumerateInstanceVersion",
    "vkEnumerateInstanceExtensionProperties",
    "vkEnumerateInstanceLayerProperties",
    "vkCreateInstance",
    "vkDestroyInstance",
    "vkEnumeratePhysicalDevices",
    "vkGetPhysicalDeviceProperties",
    "vkGetPhysicalDeviceProperties2",
    "vkGetPhysicalDeviceFeatures2",
    "vkGetPhysicalDeviceQueueFamilyProperties",
    "vkGetPhysicalDeviceMemoryProperties",
    "vkEnumerateDeviceExtensionProperties",
    "vkCreateDevice",
    "vkGetDeviceProcAddr",
    // Debug messages (an extension: optional)
    "vkCreateDebugUtilsMessengerEXT",
    "vkDestroyDebugUtilsMessengerEXT",
    // Device, queues, synchronisation
    "vkDestroyDevice",
    "vkGetDeviceQueue",
    "vkQueueSubmit",
    "vkQueueWaitIdle",
    "vkDeviceWaitIdle",
    "vkCreateFence",
    "vkDestroyFence",
    "vkWaitForFences",
    "vkResetFences",
    // Memory and buffers
    "vkCreateBuffer",
    "vkDestroyBuffer",
    "vkGetBufferMemoryRequirements",
    "vkAllocateMemory",
    "vkFreeMemory",
    "vkBindBufferMemory",
    "vkMapMemory",
    "vkUnmapMemory",
    "vkFlushMappedMemoryRanges",
    "vkInvalidateMappedMemoryRanges",
    // Pipelines and descriptors
    "vkCreateShaderModule",
    "vkDestroyShaderModule",
    "vkCreateDescriptorSetLayout",
    "vkDestroyDescriptorSetLayout",
    "vkCreatePipelineLayout",
    "vkDestroyPipelineLayout",
    "vkCreateComputePipelines",
    "vkDestroyPipeline",
    "vkCreateDescriptorPool",
    "vkDestroyDescriptorPool",
    "vkAllocateDescriptorSets",
    "vkUpdateDescriptorSets",
    // Commands
    "vkCreateCommandPool",
    "vkDestroyCommandPool",
    "vkResetCommandPool",
    "vkAllocateCommandBuffers",
    "vkFreeCommandBuffers",
    "vkResetCommandBuffer",
    "vkBeginCommandBuffer",
    "vkEndCommandBuffer",
    "vkCmdBindPipeline",
    "vkCmdBindDescriptorSets",
    "vkCmdPushConstants",
    "vkCmdDispatch",
    "vkCmdDispatchBase",
    "vkCmdPipelineBarrier",
    "vkCmdCopyBuffer",
    "vkCmdFillBuffer",
    // Timestamps, to time the kernels
    "vkCreateQueryPool",
    "vkDestroyQueryPool",
    "vkCmdResetQueryPool",
    "vkCmdWriteTimestamp",
    "vkGetQueryPoolResults",
    // Memory shared with other processes as dma-buf (extensions: optional)
    "vkGetPhysicalDeviceExternalBufferProperties",
    "vkGetMemoryFdKHR",
};

/// Types written even though no command reaches them: the feature and property chains.
const extra_types = [_][]const u8{
    "VkPhysicalDeviceVulkan11Features",
    "VkPhysicalDeviceVulkan12Features",
    "VkPhysicalDeviceVulkan11Properties",
    "VkPhysicalDeviceVulkan12Properties",
    "VkPhysicalDeviceSubgroupProperties",
    "VkPhysicalDeviceDrmPropertiesEXT",
    "VkExternalMemoryBufferCreateInfo",
    "VkExportMemoryAllocateInfo",
    "VkMemoryDedicatedAllocateInfo",
};

/// Constants written under their own names (the others are only used as array lengths).
const exported_constants = [_][]const u8{ "VK_WHOLE_SIZE", "VK_QUEUE_FAMILY_IGNORED" };

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var buf: [1024]u8 = undefined;
    var stderr: std.Io.File.Writer = .init(.stderr(), io, &buf);
    const err = &stderr.interface;
    defer err.flush() catch {};
    if (args.len != 3 and args.len != 5) {
        try err.writeAll("Usage: vk-gen VK.XML OUT.zig [--c-check OUT.c]\n");
        return 2;
    }
    var c_check: ?[]const u8 = null;
    if (args.len == 5) {
        if (!std.mem.eql(u8, args[3], "--c-check")) {
            try err.writeAll("Usage: vk-gen VK.XML OUT.zig [--c-check OUT.c]\n");
            return 2;
        }
        c_check = args[4];
    }

    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const source = try std.Io.Dir.cwd().readFileAlloc(io, args[1], gpa, .limited64(64 << 20));
    defer gpa.free(source);
    const root = xml.parse(arena, source) catch |e| {
        try err.print("vk-gen: {s} is not a registry I can read ({t})\n", .{ args[1], e });
        return 1;
    };
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var c_out: std.Io.Writer.Allocating = .init(gpa);
    defer c_out.deinit();
    generate(arena, root, &out.writer, &c_out.writer) catch |e| {
        try err.print("vk-gen: {t}\n", .{e});
        return 1;
    };
    const cwd = std.Io.Dir.cwd();
    try cwd.writeFile(io, .{ .sub_path = args[2], .data = out.written() });
    if (c_check) |path| try cwd.writeFile(io, .{ .sub_path = path, .data = c_out.written() });
    return 0;
}

// ---------------------------------------------------------------------------------------------
// The registry

const EnumValue = struct {
    name: []const u8,
    value: i64,
    /// Set for a flag: its bit.
    bit: ?u6,
};

const EnumDef = struct {
    name: []const u8,
    is_bitmask: bool,
    bitwidth: u8,
    values: std.ArrayList(EnumValue) = .empty,
};

const Registry = struct {
    arena: Allocator,
    /// Struct, handle, bitmask, basetype, funcpointer and enum nodes, by name.
    types: std.StringHashMapUnmanaged(*const xml.Node) = .empty,
    type_alias: std.StringHashMapUnmanaged([]const u8) = .empty,
    enums: std.StringHashMapUnmanaged(*EnumDef) = .empty,
    constants: std.StringHashMapUnmanaged([]const u8) = .empty,
    commands: std.StringHashMapUnmanaged(*const xml.Node) = .empty,
    command_alias: std.StringHashMapUnmanaged([]const u8) = .empty,
    /// Commands a core version provides; the others come from extensions.
    core_commands: std.StringHashMapUnmanaged(void) = .empty,
    /// Flags type of each flag-bits enumeration.
    bits_to_flags: std.StringHashMapUnmanaged([]const u8) = .empty,
    header_version: u32 = 0,

    fn nodeName(reg: *Registry, n: *const xml.Node) !?[]const u8 {
        if (n.attr("name")) |v| return v;
        if (n.child("proto")) |proto| return try proto.childText(reg.arena, "name");
        return try n.childText(reg.arena, "name");
    }

    fn load(reg: *Registry, root: *const xml.Node) !void {
        var top = root.elements();
        while (top.next()) |section| {
            if (std.mem.eql(u8, section.tag, "types")) {
                try reg.loadTypes(section);
            } else if (std.mem.eql(u8, section.tag, "enums")) {
                try reg.loadEnums(section);
            } else if (std.mem.eql(u8, section.tag, "commands")) {
                try reg.loadCommands(section);
            }
        }
        // Features and extensions add enumeration values and say where commands come from;
        // they come after the definitions they extend.
        top = root.elements();
        while (top.next()) |section| {
            if (std.mem.eql(u8, section.tag, "feature")) {
                if (apiOk(section)) try reg.loadRequires(section, null, true);
            } else if (std.mem.eql(u8, section.tag, "extensions")) {
                var exts = section.elements();
                while (exts.next()) |ext| {
                    if (!std.mem.eql(u8, ext.tag, "extension")) continue;
                    const supported = ext.attr("supported") orelse continue;
                    if (!listHas(supported, "vulkan")) continue;
                    const number = std.fmt.parseInt(u32, ext.attr("number") orelse continue, 10) catch continue;
                    try reg.loadRequires(ext, number, false);
                }
            }
        }
    }

    fn loadTypes(reg: *Registry, section: *const xml.Node) !void {
        var it = section.elements();
        while (it.next()) |t| {
            if (!std.mem.eql(u8, t.tag, "type") or !apiOk(t)) continue;
            const category = t.attr("category") orelse "";
            if (std.mem.eql(u8, category, "define")) {
                const name = (try t.childText(reg.arena, "name")) orelse continue;
                if (std.mem.eql(u8, name, "VK_HEADER_VERSION")) {
                    const text = try t.allText(reg.arena);
                    const at = std.mem.lastIndexOfScalar(u8, text, ' ') orelse continue;
                    reg.header_version = std.fmt.parseInt(u32, std.mem.trim(u8, text[at + 1 ..], " \t\r\n"), 10) catch 0;
                }
                continue;
            }
            const name = (try reg.nodeName(t)) orelse continue;
            if (t.attr("alias")) |a| {
                try reg.type_alias.put(reg.arena, name, a);
                continue;
            }
            try reg.types.put(reg.arena, name, t);
            if (std.mem.eql(u8, category, "bitmask")) {
                if (t.attr("requires") orelse t.attr("bitvalues")) |bits| try reg.bits_to_flags.put(reg.arena, bits, name);
            }
        }
    }

    fn loadEnums(reg: *Registry, section: *const xml.Node) !void {
        const name = section.attr("name") orelse return;
        const kind = section.attr("type");
        var it = section.elements();
        if (kind == null or std.mem.eql(u8, name, "API Constants")) {
            while (it.next()) |e| {
                if (!std.mem.eql(u8, e.tag, "enum") or !apiOk(e) or e.attr("alias") != null) continue;
                const n = e.attr("name") orelse continue;
                const v = e.attr("value") orelse continue;
                try reg.constants.put(reg.arena, n, v);
            }
            return;
        }
        const def = try reg.arena.create(EnumDef);
        const bitwidth: u8 = if (section.attr("bitwidth")) |b| try std.fmt.parseInt(u8, b, 10) else 32;
        def.* = .{ .name = name, .is_bitmask = std.mem.eql(u8, kind.?, "bitmask"), .bitwidth = bitwidth };
        try reg.enums.put(reg.arena, name, def);
        while (it.next()) |e| {
            if (!std.mem.eql(u8, e.tag, "enum")) continue;
            try reg.addValue(def, e, null);
        }
    }

    fn addValue(reg: *Registry, def: *EnumDef, e: *const xml.Node, ext_number: ?u32) !void {
        if (!apiOk(e) or e.attr("alias") != null) return;
        const name = e.attr("name") orelse return;
        var value: i64 = undefined;
        var bit: ?u6 = null;
        if (e.attr("bitpos")) |b| {
            const pos = try std.fmt.parseInt(u6, b, 10);
            bit = pos;
            value = @bitCast(@as(u64, 1) << pos);
        } else if (e.attr("offset")) |o| {
            const number = if (e.attr("extnumber")) |n| try std.fmt.parseInt(u32, n, 10) else ext_number orelse return;
            const off = try std.fmt.parseInt(i64, o, 10);
            value = 1_000_000_000 + (@as(i64, number) - 1) * 1000 + off;
            if (e.attr("dir")) |d| if (std.mem.eql(u8, d, "-")) {
                value = -value;
            };
        } else if (e.attr("value")) |v| {
            value = std.fmt.parseInt(i64, v, 0) catch return;
            if (def.is_bitmask and value > 0 and std.math.isPowerOfTwo(@as(u64, @intCast(value)))) {
                bit = @intCast(std.math.log2_int(u64, @intCast(value)));
            }
        } else return;
        for (def.values.items) |old| {
            if (std.mem.eql(u8, old.name, name)) return;
            if (def.is_bitmask) {
                if (bit != null and old.bit == bit) return;
            } else if (old.value == value) return;
        }
        try def.values.append(reg.arena, .{ .name = name, .value = value, .bit = bit });
    }

    fn loadCommands(reg: *Registry, section: *const xml.Node) !void {
        var it = section.elements();
        while (it.next()) |c| {
            if (!std.mem.eql(u8, c.tag, "command") or !apiOk(c)) continue;
            if (c.attr("alias")) |a| {
                try reg.command_alias.put(reg.arena, c.attr("name").?, a);
                continue;
            }
            const proto = c.child("proto") orelse continue;
            const name = (try proto.childText(reg.arena, "name")) orelse continue;
            try reg.commands.put(reg.arena, name, c);
        }
    }

    fn loadRequires(reg: *Registry, owner: *const xml.Node, ext_number: ?u32, core: bool) !void {
        var reqs = owner.elements();
        while (reqs.next()) |req| {
            if (!std.mem.eql(u8, req.tag, "require") or !apiOk(req)) continue;
            var items = req.elements();
            while (items.next()) |item| {
                if (std.mem.eql(u8, item.tag, "enum")) {
                    const extends = item.attr("extends") orelse continue;
                    const def = reg.enums.get(extends) orelse continue;
                    try reg.addValue(def, item, ext_number);
                } else if (core and std.mem.eql(u8, item.tag, "command")) {
                    if (item.attr("name")) |n| try reg.core_commands.put(reg.arena, n, {});
                }
            }
        }
    }

    fn constantValue(reg: *Registry, name: []const u8) !u64 {
        const text = reg.constants.get(name) orelse return error.UnknownConstant;
        if (std.mem.startsWith(u8, text, "(~")) {
            const digits_end = std.mem.indexOfAnyPos(u8, text, 2, "UL)") orelse return error.UnknownConstant;
            const n = try std.fmt.parseInt(u64, text[2..digits_end], 10);
            const wide = std.mem.indexOf(u8, text, "ULL") != null;
            const all: u64 = if (wide) std.math.maxInt(u64) else std.math.maxInt(u32);
            return all - n;
        }
        return std.fmt.parseInt(u64, text, 0);
    }
};

fn listHas(list: []const u8, item: []const u8) bool {
    var it = std.mem.tokenizeScalar(u8, list, ',');
    while (it.next()) |x| if (std.mem.eql(u8, x, item)) return true;
    return false;
}

/// An element with no `api` attribute, or one that names `vulkan`.
fn apiOk(n: *const xml.Node) bool {
    const a = n.attr("api") orelse return true;
    return listHas(a, "vulkan");
}

// ---------------------------------------------------------------------------------------------
// Names

const Case = struct {
    /// `camelCase` or `PascalCase` to `snake_case`.
    fn snake(arena: Allocator, s: []const u8) ![]const u8 {
        var out: std.ArrayList(u8) = .empty;
        for (s, 0..) |c, i| {
            if (std.ascii.isUpper(c) and i > 0) {
                const prev = s[i - 1];
                const next: u8 = if (i + 1 < s.len) s[i + 1] else 0;
                if (std.ascii.isLower(prev) or ((std.ascii.isUpper(prev) or std.ascii.isDigit(prev)) and std.ascii.isLower(next)))
                    try out.append(arena, '_');
            }
            try out.append(arena, std.ascii.toLower(c));
        }
        return out.items;
    }

    fn upperSnake(arena: Allocator, s: []const u8) ![]const u8 {
        const low = try snake(arena, s);
        for (@constCast(low)) |*c| c.* = std.ascii.toUpper(c.*);
        return low;
    }

    fn pascalFromSnake(arena: Allocator, s: []const u8) ![]const u8 {
        var out: std.ArrayList(u8) = .empty;
        var up = true;
        for (s) |c| {
            if (c == '_') {
                up = true;
                continue;
            }
            try out.append(arena, if (up) std.ascii.toUpper(c) else c);
            up = false;
        }
        return out.items;
    }
};

/// `VkFoo` → `Foo`, `PFN_vkFoo` → `PfnFoo`, a C type → its Zig type.
fn zigTypeName(arena: Allocator, vk: []const u8) ![]const u8 {
    if (std.mem.startsWith(u8, vk, "PFN_vk")) return std.fmt.allocPrint(arena, "Pfn{s}", .{vk[6..]});
    if (std.mem.startsWith(u8, vk, "Vk")) return vk[2..];
    return vk;
}

fn cBuiltin(c: []const u8) ?[]const u8 {
    const table = [_][2][]const u8{
        .{ "void", "anyopaque" },
        .{ "char", "u8" },
        .{ "float", "f32" },
        .{ "double", "f64" },
        .{ "uint8_t", "u8" },
        .{ "uint16_t", "u16" },
        .{ "uint32_t", "u32" },
        .{ "uint64_t", "u64" },
        .{ "int8_t", "i8" },
        .{ "int32_t", "i32" },
        .{ "int64_t", "i64" },
        .{ "int", "c_int" },
        .{ "size_t", "usize" },
    };
    for (table) |row| if (std.mem.eql(u8, row[0], c)) return row[1];
    return null;
}

/// The name of an enumeration constant in Zig: `VK_BUFFER_USAGE_STORAGE_BUFFER_BIT` of
/// `VkBufferUsageFlagBits` is `storage_buffer`.
fn valueName(arena: Allocator, enum_type: []const u8, c_name: []const u8, is_bits: bool) ![]const u8 {
    var base = enum_type;
    if (std.mem.startsWith(u8, base, "Vk")) base = base[2..];
    // A vendor tag at the end of the type name (`...FlagBitsEXT`) is not in the prefix.
    var end = base.len;
    while (end > 0 and std.ascii.isUpper(base[end - 1])) end -= 1;
    if (end > 0 and base.len - end >= 2 and base.len - end <= 6) {
        // `FlagBitsEXT`: the run of capitals after a lower-case letter is the tag.
        base = base[0..end];
    }
    if (std.mem.endsWith(u8, base, "FlagBits")) base = base[0 .. base.len - 8];
    const prefix = if (std.mem.eql(u8, base, "Result"))
        "VK_"
    else
        try std.fmt.allocPrint(arena, "VK_{s}_", .{try Case.upperSnake(arena, base)});
    var rest = c_name;
    if (std.mem.startsWith(u8, rest, prefix)) rest = rest[prefix.len..];
    if (is_bits) {
        if (std.mem.endsWith(u8, rest, "_BIT")) {
            rest = rest[0 .. rest.len - 4];
        } else if (std.mem.lastIndexOf(u8, rest, "_BIT_")) |at| {
            rest = rest[0..at];
        }
    }
    const low = try arena.dupe(u8, rest);
    for (low) |*c| c.* = std.ascii.toLower(c.*);
    return low;
}

fn fmtId(name: []const u8) std.fmt.Alt([]const u8, formatId) {
    return .{ .data = name };
}

fn formatId(name: []const u8, w: *std.Io.Writer) std.Io.Writer.Error!void {
    try w.print("{f}", .{std.zig.fmtId(name)});
}

// ---------------------------------------------------------------------------------------------
// C declarations

const Decl = struct {
    type_name: []const u8,
    name: []const u8,
    /// `const` before the type.
    is_const: bool,
    /// What stands between the type and the name: `*`, `* const*`, …
    after_type: []const u8,
    array_len: ?u64,
    /// The `optional` and `len` attributes, one entry per pointer level, outermost first.
    optional: []const u8,
    len: []const u8,
};

fn parseDecl(reg: *Registry, n: *const xml.Node) !Decl {
    var before: std.ArrayList(u8) = .empty;
    var between: std.ArrayList(u8) = .empty;
    var after: std.ArrayList(u8) = .empty;
    var type_name: ?[]const u8 = null;
    var name: ?[]const u8 = null;
    for (n.children) |c| switch (c) {
        .text => |t| {
            if (name != null) {
                try after.appendSlice(reg.arena, t);
            } else if (type_name != null) {
                try between.appendSlice(reg.arena, t);
            } else try before.appendSlice(reg.arena, t);
        },
        .node => |e| {
            if (std.mem.eql(u8, e.tag, "type")) {
                type_name = try e.allText(reg.arena);
            } else if (std.mem.eql(u8, e.tag, "name")) {
                name = try e.allText(reg.arena);
            } else if (std.mem.eql(u8, e.tag, "enum")) {
                try after.appendSlice(reg.arena, try e.allText(reg.arena));
            }
        },
    };
    var array_len: ?u64 = null;
    const tail = std.mem.trim(u8, after.items, " \t\r\n");
    if (tail.len > 0) {
        if (tail[0] != '[' or tail[tail.len - 1] != ']' or std.mem.count(u8, tail, "[") != 1) return error.UnsupportedDeclaration;
        const inner = tail[1 .. tail.len - 1];
        array_len = std.fmt.parseInt(u64, inner, 10) catch try reg.constantValue(inner);
    }
    return .{
        .type_name = type_name orelse return error.UnsupportedDeclaration,
        .name = name orelse return error.UnsupportedDeclaration,
        .is_const = std.mem.indexOf(u8, before.items, "const") != null,
        .after_type = std.mem.trim(u8, between.items, " \t\r\n"),
        .array_len = array_len,
        .optional = n.attr("optional") orelse "",
        .len = n.attr("len") orelse "",
    };
}

fn nthItem(list: []const u8, index: usize) ?[]const u8 {
    var it = std.mem.splitScalar(u8, list, ',');
    var i: usize = 0;
    while (it.next()) |x| : (i += 1) if (i == index) return x;
    return null;
}

const Mode = enum { member, param, callback, result };

const Kind = enum { builtin, base, handle, enumeration, flags, bits, structure, funcpointer };

const Generator = struct {
    arena: Allocator,
    reg: *Registry,
    /// Names written, in the order they were found.
    needed: std.StringArrayHashMapUnmanaged(void) = .empty,
    /// Flag-bits enumerations used on their own (a plain bit, not a set).
    direct_bits: std.StringArrayHashMapUnmanaged(void) = .empty,

    fn resolve(g: *Generator, name: []const u8) []const u8 {
        var n = name;
        while (g.reg.type_alias.get(n)) |a| n = a;
        return n;
    }

    fn kindOf(g: *Generator, raw: []const u8) !Kind {
        if (cBuiltin(raw) != null) return .builtin;
        const name = g.resolve(raw);
        const node = g.reg.types.get(name) orelse {
            if (g.reg.enums.get(name)) |def| return if (def.is_bitmask) .bits else .enumeration;
            std.log.err("type {s} is not in the registry", .{name});
            return error.UnknownType;
        };
        const category = node.attr("category") orelse return error.UnknownType;
        if (std.mem.eql(u8, category, "struct")) return .structure;
        if (std.mem.eql(u8, category, "handle")) return .handle;
        if (std.mem.eql(u8, category, "basetype")) return .base;
        if (std.mem.eql(u8, category, "bitmask")) return .flags;
        if (std.mem.eql(u8, category, "funcpointer")) return .funcpointer;
        if (std.mem.eql(u8, category, "enum")) {
            const def = g.reg.enums.get(name) orelse return error.UnknownType;
            return if (def.is_bitmask) .bits else .enumeration;
        }
        return error.UnsupportedType;
    }

    /// Marks a type (and what it needs) as to be written.
    fn require(g: *Generator, raw: []const u8) anyerror!void {
        if (cBuiltin(raw) != null) return;
        const name = g.resolve(raw);
        if (g.needed.contains(name)) return;
        const kind = try g.kindOf(name);
        try g.needed.put(g.arena, name, {});
        switch (kind) {
            .structure => {
                const node = g.reg.types.get(name).?;
                var it = node.elements();
                while (it.next()) |m| {
                    if (!std.mem.eql(u8, m.tag, "member") or !apiOk(m)) continue;
                    const d = try parseDecl(g.reg, m);
                    try g.require(d.type_name);
                }
            },
            .funcpointer => try g.requireSignature(g.reg.types.get(name).?),
            .flags => {
                const node = g.reg.types.get(name).?;
                if (node.attr("requires") orelse node.attr("bitvalues")) |bits| try g.require(bits);
            },
            .bits => {
                // The flags type of the bits is written with them.
                if (g.reg.bits_to_flags.get(name)) |flags| try g.require(flags);
            },
            .base, .handle, .enumeration, .builtin => {},
        }
    }

    fn requireSignature(g: *Generator, n: *const xml.Node) anyerror!void {
        var it = n.elements();
        while (it.next()) |p| {
            if (!std.mem.eql(u8, p.tag, "proto") and !std.mem.eql(u8, p.tag, "param")) continue;
            if (!apiOk(p)) continue;
            const d = try parseDecl(g.reg, p);
            if (!std.mem.eql(u8, d.type_name, "void") or d.after_type.len > 0) try g.require(d.type_name);
        }
    }

    /// The Zig type of a declaration.
    fn zigType(g: *Generator, d: Decl, mode: Mode) ![]const u8 {
        const arena = g.arena;
        const kind = try g.kindOf(d.type_name);
        var cur: []const u8 = switch (kind) {
            .builtin => cBuiltin(d.type_name).?,
            else => try zigTypeName(arena, g.resolve(d.type_name)),
        };
        // Pointers: the stars in order, innermost first, each followed or not by `const`.
        var stars: std.ArrayList(bool) = .empty; // is this pointer itself const
        var i: usize = 0;
        const s = d.after_type;
        while (i < s.len) {
            switch (s[i]) {
                '*' => {
                    try stars.append(arena, false);
                    i += 1;
                },
                'c' => {
                    if (std.mem.startsWith(u8, s[i..], "const") and stars.items.len > 0) stars.items[stars.items.len - 1] = true;
                    i += 5;
                },
                else => i += 1,
            }
        }
        var pointee_const = d.is_const;
        const levels = stars.items.len;
        const is_void = std.mem.eql(u8, cur, "anyopaque");
        for (stars.items, 0..) |ptr_const, star| {
            const k = levels - 1 - star; // 0 = outermost
            const opt_attr = nthItem(d.optional, k);
            var optional = if (opt_attr) |o| std.mem.eql(u8, o, "true") else false;
            const len_attr = nthItem(d.len, k);
            var sentinel = false;
            var many = false;
            if (len_attr) |l| {
                if (std.mem.eql(u8, l, "null-terminated")) sentinel = true else if (l.len > 0) many = true;
            }
            if (is_void and star == 0) {
                many = false;
                sentinel = false;
            }
            switch (mode) {
                // A count of zero lets the pointer be null.
                .member => if (many or sentinel or std.mem.eql(u8, d.name, "pNext")) {
                    optional = true;
                },
                // An array with a count of zero is not looked at, whatever the registry says.
                .param => if (many or sentinel) {
                    optional = true;
                },
                // What a callback is given or returns may be null; a pointer to a structure
                // is not.
                .callback => if (is_void) {
                    optional = true;
                },
                .result => optional = true,
            }
            const q: []const u8 = if (optional) "?" else "";
            const c: []const u8 = if (pointee_const) "const " else "";
            if (sentinel and std.mem.eql(u8, cur, "u8") and star == 0) {
                cur = try std.fmt.allocPrint(arena, "{s}[*:0]{s}u8", .{ q, c });
            } else if (many) {
                cur = try std.fmt.allocPrint(arena, "{s}[*]{s}{s}", .{ q, c, cur });
            } else {
                cur = try std.fmt.allocPrint(arena, "{s}*{s}{s}", .{ q, c, cur });
            }
            pointee_const = ptr_const;
        }
        if (d.array_len) |n| cur = try std.fmt.allocPrint(arena, "[{d}]{s}", .{ n, cur });
        return cur;
    }
};

// ---------------------------------------------------------------------------------------------
// Writing

fn generate(arena: Allocator, root: *const xml.Node, w: *std.Io.Writer, c_check: *std.Io.Writer) !void {
    var reg: Registry = .{ .arena = arena };
    try reg.load(root);
    var g: Generator = .{ .arena = arena, .reg = &reg };

    // The commands, and what they reach.
    var commands: std.ArrayList(Command) = .empty;
    for (wanted_commands) |cname| {
        const real = reg.command_alias.get(cname) orelse cname;
        const node = reg.commands.get(real) orelse return error.UnknownCommand;
        try g.requireSignature(node);
        try commands.append(arena, .{ .c_name = cname, .node = node, .core = reg.core_commands.contains(cname) });
    }
    for (extra_types) |t| try g.require(t);
    try g.require("VkResult");
    try g.require("VkStructureType");

    try w.print(
        \\//! Vulkan bindings, generated by tools/vk_gen.zig from the Khronos registry (vk.xml,
        \\//! header version {d}); do not edit. Only the commands the renderer uses are here:
        \\//! add one to `wanted_commands` in the generator and run it again.
        \\
        \\pub const header_version = {d};
        \\
        \\
    , .{ reg.header_version, reg.header_version });

    for (exported_constants) |c| {
        const v = try reg.constantValue(c);
        const name = try Case.snake(arena, c["VK_".len..]);
        try w.print("pub const {f}: u{d} = 0x{x};\n", .{ fmtId(name), @as(u8, if (v > std.math.maxInt(u32)) 64 else 32), v });
    }
    try w.writeAll("\n");

    var names: std.ArrayList([]const u8) = .empty;
    for (g.needed.keys()) |k| try names.append(arena, k);
    std.mem.sort([]const u8, names.items, {}, lessString);

    var structs: std.ArrayList(*const xml.Node) = .empty;
    for (names.items) |name| {
        const kind = try g.kindOf(name);
        const zname = try zigTypeName(arena, name);
        switch (kind) {
            .builtin => unreachable,
            .base => try writeBase(&g, w, name, zname),
            .handle => {
                const node = reg.types.get(name).?;
                const dispatchable = std.mem.eql(u8, try node.childText(arena, "type") orelse "", "VK_DEFINE_HANDLE");
                try w.print("pub const {s} = enum({s}) {{ null_handle = 0, _ }};\n", .{ zname, if (dispatchable) "usize" else "u64" });
            },
            .enumeration => try writeEnum(&g, w, name, zname),
            // Written with their flags type, below.
            .bits => {},
            .flags => try writeFlags(&g, w, name, zname),
            .funcpointer => try writeFunction(&g, w, reg.types.get(name).?, zname, true),
            .structure => try structs.append(arena, reg.types.get(name).?),
        }
    }
    // A plain bit used where one flag is expected is the same type as the flags.
    for (names.items) |name| {
        if (try g.kindOf(name) != .bits) continue;
        const flags = reg.bits_to_flags.get(name) orelse continue;
        try w.print("pub const {s} = {s};\n", .{ try zigTypeName(arena, name), try zigTypeName(arena, flags) });
    }
    try w.writeAll("\n");

    try c_check.writeAll("#include <stdio.h>\n#include <stddef.h>\n#include <vulkan/vulkan_core.h>\n\nint main(void) {\n");
    for (structs.items) |node| try writeStruct(&g, w, c_check, node);
    try c_check.writeAll("    return 0;\n}\n");

    try writeCommands(&g, w, commands.items);
    try writeErrors(&g, w);
}

fn isNumber(zig_type: []const u8) bool {
    for ([_][]const u8{ "u8", "u16", "u32", "u64", "i8", "i32", "i64", "usize", "c_int", "f32", "f64" }) |n| {
        if (std.mem.eql(u8, n, zig_type)) return true;
    }
    return false;
}

fn lessString(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

/// Which table a command is looked up through.
const Level = enum { base, instance, device };

const Command = struct {
    c_name: []const u8,
    node: *const xml.Node,
    core: bool,
};

fn writeBase(g: *Generator, w: *std.Io.Writer, name: []const u8, zname: []const u8) !void {
    if (std.mem.eql(u8, name, "VkBool32")) {
        try w.writeAll("pub const Bool32 = enum(u32) { @\"false\" = 0, @\"true\" = 1, _ };\n");
        return;
    }
    const node = g.reg.types.get(name).?;
    const under = (try node.childText(g.arena, "type")) orelse return error.UnsupportedType;
    const z = cBuiltin(under) orelse return error.UnsupportedType;
    try w.print("pub const {s} = {s};\n", .{ zname, z });
}

fn writeEnum(g: *Generator, w: *std.Io.Writer, name: []const u8, zname: []const u8) !void {
    const def = g.reg.enums.get(name).?;
    // Which values of the structure types are written: only those a written structure uses.
    const only_used = std.mem.eql(u8, name, "VkStructureType");
    var used: std.StringHashMapUnmanaged(void) = .empty;
    if (only_used) {
        for (g.needed.keys()) |t| {
            const node = g.reg.types.get(t) orelse continue;
            if (!std.mem.eql(u8, node.attr("category") orelse "", "struct")) continue;
            var it = node.elements();
            while (it.next()) |m| {
                if (!std.mem.eql(u8, m.tag, "member")) continue;
                if (m.attr("values")) |v| {
                    var vs = std.mem.splitScalar(u8, v, ',');
                    while (vs.next()) |one| try used.put(g.arena, one, {});
                }
            }
        }
    }
    try w.print("pub const {s} = enum(i32) {{\n", .{zname});
    for (def.values.items) |v| {
        if (only_used and !used.contains(v.name)) continue;
        try w.print("    {f} = {d},\n", .{ fmtId(try valueName(g.arena, name, v.name, false)), v.value });
    }
    try w.writeAll("    _,\n};\n");
}

fn writeFlags(g: *Generator, w: *std.Io.Writer, name: []const u8, zname: []const u8) !void {
    const node = g.reg.types.get(name).?;
    const bits_name = node.attr("requires") orelse node.attr("bitvalues");
    var width: u8 = 32;
    if (std.mem.eql(u8, (try node.childText(g.arena, "type")) orelse "", "VkFlags64")) width = 64;
    try w.print("pub const {s} = packed struct(u{d}) {{\n", .{ zname, width });
    var gap: u8 = 0;
    var pad_index: usize = 0;
    var bit_names: [64]?[]const u8 = @splat(null);
    if (bits_name) |bn| {
        if (g.reg.enums.get(g.resolve(bn))) |def| {
            for (def.values.items) |v| {
                const bit = v.bit orelse continue;
                if (bit >= width) continue;
                bit_names[bit] = try valueName(g.arena, g.resolve(bn), v.name, true);
            }
        }
    }
    var pos: u8 = 0;
    while (pos < width) : (pos += 1) {
        if (bit_names[pos]) |bit_name| {
            if (gap > 0) {
                try w.print("    _{d}: u{d} = 0,\n", .{ pad_index, gap });
                pad_index += 1;
                gap = 0;
            }
            try w.print("    {f}: bool = false,\n", .{fmtId(bit_name)});
        } else gap += 1;
    }
    if (gap > 0) try w.print("    _{d}: u{d} = 0,\n", .{ pad_index, gap });
    try w.writeAll("};\n");
}

/// A function type, from a `proto` and its `param`s (a command or a function pointer).
fn writeFunction(g: *Generator, w: *std.Io.Writer, node: *const xml.Node, zname: []const u8, is_callback: bool) !void {
    const arena = g.arena;
    var params: std.ArrayList(u8) = .empty;
    var ret: []const u8 = "void";
    var it = node.elements();
    var first = true;
    while (it.next()) |p| {
        const is_proto = std.mem.eql(u8, p.tag, "proto");
        if (!is_proto and !std.mem.eql(u8, p.tag, "param")) continue;
        if (!apiOk(p)) continue;
        const d = try parseDecl(g.reg, p);
        const void_result = is_proto and std.mem.eql(u8, d.type_name, "void") and d.after_type.len == 0;
        const mode: Mode = if (is_proto) .result else if (is_callback) .callback else .param;
        var t: []const u8 = if (void_result) "void" else try g.zigType(d, mode);
        // A function pointer returned (`PFN_vkVoidFunction`) may be null.
        if (is_proto and t[0] != '?' and try g.kindOf(d.type_name) == .funcpointer) t = try std.fmt.allocPrint(arena, "?{s}", .{t});
        if (is_proto) {
            ret = t;
            continue;
        }
        if (!first) try params.appendSlice(arena, ", ");
        first = false;
        const pname = try Case.snake(arena, d.name);
        try params.print(arena, "{f}: {s}", .{ fmtId(pname), t });
    }
    try w.print("pub const {s} = *const fn ({s}) callconv(.c) {s};\n", .{ zname, params.items, ret });
}

fn writeStruct(g: *Generator, w: *std.Io.Writer, c_check: *std.Io.Writer, node: *const xml.Node) !void {
    const arena = g.arena;
    const vk_name = node.attr("name").?;
    const zname = try zigTypeName(arena, vk_name);
    try w.print("pub const {s} = extern struct {{\n", .{zname});
    var member_names: std.ArrayList([]const u8) = .empty;
    var it = node.elements();
    while (it.next()) |m| {
        if (!std.mem.eql(u8, m.tag, "member") or !apiOk(m)) continue;
        const d = try parseDecl(g.reg, m);
        if (std.mem.indexOfScalar(u8, d.after_type, ':') != null) return error.UnsupportedDeclaration;
        const t = try g.zigType(d, .member);
        const field = try Case.snake(arena, d.name);
        try w.print("    {f}: {s}", .{ fmtId(field), t });
        if (m.attr("values")) |v| {
            var vs = std.mem.splitScalar(u8, v, ',');
            const first = vs.next().?;
            try w.print(" = .{f}", .{fmtId(try valueName(arena, "VkStructureType", first, false))});
        } else if (t[0] == '?') {
            try w.writeAll(" = null");
        } else switch (try g.kindOf(d.type_name)) {
            .flags, .bits => try w.writeAll(" = .{}"),
            .handle => try w.writeAll(" = .null_handle"),
            // Zero is what a create info means by "none": counts, sizes, versions, reserved.
            .builtin => if (isNumber(t)) try w.writeAll(" = 0"),
            .base => if (std.mem.eql(u8, d.type_name, "VkBool32")) {
                try w.writeAll(" = .@\"false\"");
            } else if (d.array_len == null) try w.writeAll(" = 0"),
            else => {},
        }
        try w.writeAll(",\n");
        try member_names.append(arena, d.name);
    }
    try w.writeAll("};\n");
    try c_check.print("    printf(\"    .{{ .name = \\\"{s}\\\", .size = %zu, .offsets = .{{ \", sizeof(Vk{s}));\n", .{ zname, zname });
    // One printf per member keeps the C source simple.
    for (member_names.items) |member| {
        try c_check.print("    printf(\"%zu, \", offsetof(Vk{s}, {s}));\n", .{ zname, member });
    }
    try c_check.writeAll("    printf(\"} },\\n\");\n");
}

fn writeCommands(g: *Generator, w: *std.Io.Writer, commands: []const Command) !void {
    const arena = g.arena;
    const levels = [_]Level{ .base, .instance, .device };
    for (commands) |c| {
        try writeFunction(g, w, c.node, try pfnName(arena, c.c_name), false);
    }
    try w.writeAll("\n");
    for (levels) |level| {
        const title = switch (level) {
            .base => "BaseCommands",
            .instance => "InstanceCommands",
            .device => "DeviceCommands",
        };
        try w.print("/// Looked up by name: {s}.\npub const {s} = struct {{\n    pub const names = [_][:0]const u8{{\n", .{ switch (level) {
            .base => "with no instance",
            .instance => "from an instance",
            .device => "from a device",
        }, title });
        for (commands) |c| {
            if (try levelOf(g, c) != level) continue;
            try w.print("        \"{s}\",\n", .{c.c_name});
        }
        try w.writeAll("    };\n");
        for (commands) |c| {
            if (try levelOf(g, c) != level) continue;
            const field = try fieldOf(arena, c.c_name);
            try w.print("    {f}: {s}{s},\n", .{ fmtId(field), if (c.core) "" else "?", try pfnName(arena, c.c_name) });
        }
        try w.writeAll("};\n\n");
    }
}

/// Which table a command is looked up through, from the kind of its first parameter.
fn levelOf(g: *Generator, c: Command) !Level {
    if (std.mem.eql(u8, c.c_name, "vkGetInstanceProcAddr")) return .base;
    if (std.mem.eql(u8, c.c_name, "vkGetDeviceProcAddr")) return .instance;
    const proto_or_param = blk: {
        var it = c.node.elements();
        while (it.next()) |p| if (std.mem.eql(u8, p.tag, "param")) break :blk p;
        return .base;
    };
    const d = try parseDecl(g.reg, proto_or_param);
    const t = d.type_name;
    if (std.mem.eql(u8, t, "VkDevice") or std.mem.eql(u8, t, "VkQueue") or std.mem.eql(u8, t, "VkCommandBuffer")) return .device;
    if (std.mem.eql(u8, t, "VkInstance") or std.mem.eql(u8, t, "VkPhysicalDevice")) return .instance;
    return .base;
}

fn pfnName(arena: Allocator, c_name: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena, "Pfn{s}", .{c_name[2..]});
}

fn fieldOf(arena: Allocator, c_name: []const u8) ![]const u8 {
    const rest = try arena.dupe(u8, c_name[2..]);
    rest[0] = std.ascii.toLower(rest[0]);
    return rest;
}

/// `Error` (the failure codes of `Result`) and `check`.
fn writeErrors(g: *Generator, w: *std.Io.Writer) !void {
    const arena = g.arena;
    const def = g.reg.enums.get("VkResult").?;
    try w.writeAll("/// The failure codes of `Result`.\npub const Error = error{\n");
    var cases: std.ArrayList(u8) = .empty;
    for (def.values.items) |v| {
        if (v.value >= 0) continue;
        const zig = try valueName(arena, "VkResult", v.name, false);
        const pascal = try Case.pascalFromSnake(arena, if (std.mem.startsWith(u8, zig, "error_")) zig["error_".len..] else zig);
        try w.print("    {s},\n", .{pascal});
        try cases.print(arena, "        .{f} => error.{s},\n", .{ fmtId(zig), pascal });
    }
    try w.writeAll("    Unexpected,\n};\n\n");
    try w.print(
        \\/// A failure code as an error; any other code (`success`, `incomplete`, `timeout`, …) is
        \\/// returned for the caller to look at.
        \\pub fn check(result: Result) Error!Result {{
        \\    return switch (result) {{
        \\{s}        else => if (@intFromEnum(result) < 0) error.Unexpected else result,
        \\    }};
        \\}}
        \\
    , .{cases.items});
}

// ---------------------------------------------------------------------------------------------

test "names" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    try std.testing.expectEqualStrings("s_type", try Case.snake(a, "sType"));
    try std.testing.expectEqualStrings("pipeline_cache_uuid", try Case.snake(a, "pipelineCacheUUID"));
    try std.testing.expectEqualStrings("max_image_dimension1d", try Case.snake(a, "maxImageDimension1D"));
    try std.testing.expectEqualStrings("shader_int64_atomics", try Case.snake(a, "shaderInt64Atomics"));
    try std.testing.expectEqualStrings("vendor_id", try Case.snake(a, "vendorID"));
    try std.testing.expectEqualStrings("storage_buffer", try valueName(a, "VkBufferUsageFlagBits", "VK_BUFFER_USAGE_STORAGE_BUFFER_BIT", true));
    try std.testing.expectEqualStrings("general", try valueName(a, "VkDebugUtilsMessageTypeFlagBitsEXT", "VK_DEBUG_UTILS_MESSAGE_TYPE_GENERAL_BIT_EXT", true));
    try std.testing.expectEqualStrings("debug_utils_label_ext", try valueName(a, "VkStructureType", "VK_STRUCTURE_TYPE_DEBUG_UTILS_LABEL_EXT", false));
    try std.testing.expectEqualStrings("error_out_of_host_memory", try valueName(a, "VkResult", "VK_ERROR_OUT_OF_HOST_MEMORY", false));
    try std.testing.expectEqualStrings("compute", try valueName(a, "VkPipelineBindPoint", "VK_PIPELINE_BIND_POINT_COMPUTE", false));
    try std.testing.expectEqualStrings("OutOfHostMemory", try Case.pascalFromSnake(a, "out_of_host_memory"));
    try std.testing.expectEqualStrings("PfnFoo", try zigTypeName(a, "PFN_vkFoo"));
}

/// A registry cut down to a few definitions, enough to run the generator end to end.
const sample_registry =
    \\<registry>
    \\  <types>
    \\    <type category="define">#define <name>VK_HEADER_VERSION</name> 7</type>
    \\    <type category="basetype">typedef <type>uint32_t</type> <name>VkBool32</name>;</type>
    \\    <type category="basetype">typedef <type>uint32_t</type> <name>VkFlags</name>;</type>
    \\    <type category="basetype">typedef <type>uint64_t</type> <name>VkDeviceSize</name>;</type>
    \\    <type category="handle" objtypeenum="X"><type>VK_DEFINE_HANDLE</type>(<name>VkInstance</name>)</type>
    \\    <type category="handle" objtypeenum="X"><type>VK_DEFINE_NON_DISPATCHABLE_HANDLE</type>(<name>VkBuffer</name>)</type>
    \\    <type name="VkResult" category="enum"/>
    \\    <type name="VkStructureType" category="enum"/>
    \\    <type requires="VkBufferUsageFlagBits" category="bitmask">typedef <type>VkFlags</type> <name>VkBufferUsageFlags</name>;</type>
    \\    <type name="VkBufferUsageFlagBits" category="enum"/>
    \\    <type category="struct" name="VkBufferCreateInfo">
    \\      <member values="VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO"><type>VkStructureType</type> <name>sType</name></member>
    \\      <member optional="true">const <type>void</type>* <name>pNext</name></member>
    \\      <member><type>VkDeviceSize</type> <name>size</name></member>
    \\      <member><type>VkBufferUsageFlags</type> <name>usage</name></member>
    \\      <member optional="true" len="queueFamilyIndexCount">const <type>uint32_t</type>* <name>pQueueFamilyIndices</name></member>
    \\      <member><type>uint32_t</type> <name>queueFamilyIndexCount</name></member>
    \\      <member len="null-terminated"><type>char</type> <name>label</name>[<enum>VK_NAME_SIZE</enum>]</member>
    \\    </type>
    \\  </types>
    \\  <enums name="API Constants" type="constants">
    \\    <enum type="uint32_t" value="16" name="VK_NAME_SIZE"/>
    \\    <enum type="uint64_t" value="(~0ULL)" name="VK_WHOLE_SIZE"/>
    \\    <enum type="uint32_t" value="(~0U)" name="VK_QUEUE_FAMILY_IGNORED"/>
    \\  </enums>
    \\  <enums name="VkResult" type="enum">
    \\    <enum value="0" name="VK_SUCCESS"/>
    \\    <enum value="-1" name="VK_ERROR_OUT_OF_HOST_MEMORY"/>
    \\  </enums>
    \\  <enums name="VkStructureType" type="enum">
    \\    <enum value="12" name="VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO"/>
    \\  </enums>
    \\  <enums name="VkBufferUsageFlagBits" type="bitmask">
    \\    <enum bitpos="0" name="VK_BUFFER_USAGE_TRANSFER_SRC_BIT"/>
    \\    <enum bitpos="5" name="VK_BUFFER_USAGE_STORAGE_BUFFER_BIT"/>
    \\  </enums>
    \\  <commands>
    \\    <command>
    \\      <proto><type>VkResult</type> <name>vkCreateBuffer</name></proto>
    \\      <param><type>VkInstance</type> <name>instance</name></param>
    \\      <param>const <type>VkBufferCreateInfo</type>* <name>pCreateInfo</name></param>
    \\      <param><type>VkBuffer</type>* <name>pBuffer</name></param>
    \\    </command>
    \\  </commands>
    \\  <feature api="vulkan" name="VK_VERSION_1_0" number="1.0">
    \\    <require><command name="vkCreateBuffer"/></require>
    \\  </feature>
    \\  <extensions>
    \\    <extension name="VK_EXT_x" number="5" supported="vulkan">
    \\      <require><enum offset="3" extends="VkResult" dir="-" name="VK_ERROR_X_EXT"/></require>
    \\    </extension>
    \\  </extensions>
    \\</registry>
;

test "the registry's values, its extensions, and its constants" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const root = try xml.parse(arena, sample_registry);
    var reg: Registry = .{ .arena = arena };
    try reg.load(root);
    try std.testing.expectEqual(@as(u32, 7), reg.header_version);
    try std.testing.expectEqual(std.math.maxInt(u64), try reg.constantValue("VK_WHOLE_SIZE"));
    try std.testing.expectEqual(@as(u64, std.math.maxInt(u32)), try reg.constantValue("VK_QUEUE_FAMILY_IGNORED"));
    const result = reg.enums.get("VkResult").?;
    try std.testing.expectEqual(@as(usize, 3), result.values.items.len);
    // 1000000000 + (5 - 1) * 1000 + 3, negated.
    try std.testing.expectEqual(@as(i64, -1_000_004_003), result.values.items[2].value);
    try std.testing.expect(reg.core_commands.contains("vkCreateBuffer"));
}

test "the sample registry becomes valid Zig with the expected shapes" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const root = try xml.parse(arena, sample_registry);
    var reg: Registry = .{ .arena = arena };
    try reg.load(root);
    var g: Generator = .{ .arena = arena, .reg = &reg };
    var out: std.Io.Writer.Allocating = .init(arena);
    var c_out: std.Io.Writer.Allocating = .init(arena);
    const node = reg.commands.get("vkCreateBuffer").?;
    try g.requireSignature(node);
    try g.require("VkResult");
    try g.require("VkStructureType");
    try writeFunction(&g, &out.writer, node, "PfnCreateBuffer", false);
    try writeStruct(&g, &out.writer, &c_out.writer, reg.types.get("VkBufferCreateInfo").?);
    try writeFlags(&g, &out.writer, "VkBufferUsageFlags", "BufferUsageFlags");
    try writeEnum(&g, &out.writer, "VkStructureType", "StructureType");
    const text = out.written();
    for ([_][]const u8{
        "pub const PfnCreateBuffer = *const fn (instance: Instance, p_create_info: *const BufferCreateInfo, p_buffer: *Buffer) callconv(.c) Result;",
        "s_type: StructureType = .buffer_create_info,",
        "p_next: ?*const anyopaque = null,",
        "usage: BufferUsageFlags = .{},",
        "p_queue_family_indices: ?[*]const u32 = null,",
        "label: [16]u8,",
        "transfer_src: bool = false,",
        "storage_buffer: bool = false,",
        "_0: u4 = 0,",
        "_1: u26 = 0,",
        "buffer_create_info = 12,",
    }) |needle| {
        try std.testing.expect(std.mem.indexOf(u8, text, needle) != null);
    }
    try std.testing.expect(std.mem.indexOf(u8, c_out.written(), "offsetof(VkBufferCreateInfo, pQueueFamilyIndices)") != null);
    // What was written is Zig that parses.
    const z = try arena.dupeSentinel(u8, text, 0);
    const ast = try std.zig.Ast.parse(arena, z, .{});
    try std.testing.expectEqual(@as(usize, 0), ast.errors.len);
}
