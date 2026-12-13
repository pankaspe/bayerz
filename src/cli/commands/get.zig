//! `bayerz get`: the values of a picture's edit, every one with the defaults included, as
//! `key = value` lines that `bayerz edit FILE set` takes back.

const std = @import("std");
const core = @import("bz_core");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const cli = @import("../root.zig");
const sidecars = @import("../sidecar.zig");
const mask_words = @import("../mask_words.zig");
const retouch_words = @import("../retouch_words.zig");
const reading = @import("../reading.zig");
const Edit = modules.Edit;
const Writer = std.Io.Writer;

/// The `get` command.
pub const command: cli.commands.Command = .{
    .name = "get",
    .summary = "show the values of a picture's edit",
    .usage = "FILE [KEY...] [--variant NAME]",
    .description = "Prints every parameter of the edit in the picture's sidecar, FILE.bz (its " ++
        "current variant, or --variant NAME), defaults included, one 'key = value' line each " ++
        "in pipeline order: what bayerz edit FILE set takes back. A module that runs without " ++
        "the edit naming it (the highlights, capture sharpening, the picture's own white " ++
        "balance and exposure, AgX) shows its values all the same: the picture's own exposure " ++
        "is then the camera's, read from FILE (left out, with a note, when FILE cannot be " ++
        "read); a repeatable one shows each of its instances. A white balance following a " ++
        "preset shows no temperature and tint (KEY asks for them). KEY narrows it to a parameter (exposure.ev, exposure:sky.ev) or an instance " ++
        "(exposure:sky) or a named mask (named-mask:sky), in the order given. An instance " ++
        "switched off shows 'INSTANCE.enabled = false' first, one with a label 'INSTANCE.label = ...' before that. Masks are 'mask INSTANCE = ...' and 'named-mask " ++
        "NAME = ...' lines (named masks first), in the words bayerz edit FILE mask and " ++
        "named-mask take. On a terminal the values are aligned. --json gives the instances with " ++
        "their parameters as typed values, and the masks in those words.",
    .run = run,
};

/// An instance to show, and which of its parameters (all when null).
const Row = struct {
    instance: Edit.Instance,
    field: ?usize = null,
    /// Only its switch (`KEY.enabled`).
    switch_only: bool = false,
    /// Only its label (`KEY.label`).
    label_only: bool = false,
};

const max_keys = 256;

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var positional: [max_keys + 1][]const u8 = undefined;
    var count: usize = 0;
    var variant_name: ?[]const u8 = null;
    var k: usize = 0;
    while (k < ctx.args.len) : (k += 1) {
        const arg = ctx.args[k];
        if (std.mem.eql(u8, arg, "--variant")) {
            k += 1;
            if (k == ctx.args.len) return ctx.fail(.usage, "get: --variant needs a value", .{});
            variant_name = ctx.args[k];
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            return ctx.fail(.usage, "get: unknown option '{f}'", .{cli.text(arg)});
        } else {
            if (count == positional.len) return ctx.fail(.usage, "get: {d} keys at most", .{max_keys});
            positional[count] = arg;
            count += 1;
        }
    }
    if (count == 0) return ctx.fail(.usage, "get: missing FILE", .{});
    const keys = positional[1..count];

    var opened = switch (try sidecars.open(ctx, positional[0])) {
        .opened => |o| o,
        .failed => |code| return code,
    };
    defer opened.deinit(ctx.gpa);
    const s = &opened.sidecar;
    const index = switch (try sidecars.pick(ctx, "get", s, variant_name)) {
        .index => |i| i,
        .failed => |code| return code,
    };
    const name = s.variants.items[index].name;
    const e = &s.variants.items[index].variant.edit;

    var rows: std.ArrayList(Row) = .empty;
    defer rows.deinit(ctx.gpa);
    var camera: Camera = .{ .file = positional[0] };
    // Named masks asked for by key (`named-mask:NAME`); with no keys, all of them.
    var named: std.ArrayList([]const u8) = .empty;
    defer named.deinit(ctx.gpa);
    if (keys.len == 0) {
        for (modules.infos, 0..) |about, id_index| {
            const id: modules.Id = @fromBackingInt(@intCast(id_index));
            // What runs without the edit naming it, first: the picture's own comes first.
            if (about.implied() and e.find(id, "") == null) {
                if (try camera.absent(ctx, id)) |i| try rows.append(ctx.gpa, .{ .instance = i });
            }
            for (e.instances.items) |i| if (i.id() == id) try rows.append(ctx.gpa, .{ .instance = i });
        }
    } else for (keys) |key| {
        if (std.mem.startsWith(u8, key, Edit.named_mask_prefix)) {
            if (e.findMask(key[Edit.named_mask_prefix.len..]) == null) return ctx.fail(.usage, "get {f}: the edit has no such named mask", .{cli.text(key)});
            try named.append(ctx.gpa, key[Edit.named_mask_prefix.len..]);
            continue;
        }
        var why: core.Diagnostic = .{ .reason = "invalid" };
        const parsed = Edit.parseKey(key, &why) catch return ctx.fail(.usage, "get {f}: {s}", .{ cli.text(key), why.reason });
        const instance: Edit.Instance = if (e.find(parsed.module, parsed.instance)) |i| i.* else if (parsed.instance.len == 0 and modules.info(parsed.module).implied())
            try camera.absent(ctx, parsed.module) orelse return ctx.fail(.failure, "get {f}: the camera's exposure is read from the picture, which cannot be", .{cli.text(key)})
        else
            return ctx.fail(.usage, "get {f}: the edit has no such instance", .{cli.text(key)});
        var row: Row = .{ .instance = instance };
        if (std.mem.eql(u8, parsed.field, pipe.enabled_field)) {
            row.switch_only = true;
        } else if (std.mem.eql(u8, parsed.field, pipe.label_field)) {
            row.label_only = true;
        } else if (parsed.field.len != 0) {
            const fields = modules.info(parsed.module).fields;
            row.field = for (fields, 0..) |fd, n| {
                if (std.mem.eql(u8, fd.name, parsed.field)) break n;
            } else return ctx.fail(.usage, "get {f}: unknown parameter", .{cli.text(key)});
        }
        try rows.append(ctx.gpa, row);
    }

    if (ctx.json) return json(ctx, opened, name, e, keys.len == 0, rows.items);

    if (keys.len == 0) for (e.masks.items) |m| try named.append(ctx.gpa, m.name);
    var first = true;
    for (named.items) |name_wanted| {
        const m = e.findMask(name_wanted).?;
        try ctx.out.print("named-mask {s} = ", .{m.name});
        try mask_words.write(ctx.out, m.components, m.refine, null);
        try ctx.out.writeByte('\n');
        first = false;
    }

    // On a terminal: the values in one column, a blank line between instances.
    var width: usize = 0;
    if (ctx.terminal) for (rows.items) |row| {
        const fields = modules.info(row.instance.id()).fields;
        if (showsSwitch(row)) width = @max(width, keyLength(row.instance) + 1 + pipe.enabled_field.len);
        if (row.label_only or (row.field == null and !row.switch_only and row.instance.label.len != 0)) width = @max(width, keyLength(row.instance) + 1 + pipe.label_field.len);
        if (!row.switch_only) for (fields, 0..) |fd, n| if (row.field == n or (row.field == null and acts(row.instance.params, fd.name))) {
            width = @max(width, keyLength(row.instance) + 1 + fd.name.len);
        };
    };
    for (rows.items) |row| {
        const fields = modules.info(row.instance.id()).fields;
        const masked = isMasked(row.instance);
        if (fields.len == 0 and !masked and !showsSwitch(row) and row.instance.spots.len == 0) continue;
        if (ctx.terminal and !first) try ctx.out.writeByte('\n');
        first = false;
        if (row.label_only or (row.field == null and !row.switch_only and row.instance.label.len != 0)) {
            try Edit.writeKey(row.instance, ctx.out);
            try ctx.out.print(".{s}", .{pipe.label_field});
            try ctx.out.splatByteAll(' ', width -| (keyLength(row.instance) + 1 + pipe.label_field.len));
            try ctx.out.print(" = {s}\n", .{row.instance.label});
            if (row.label_only) continue;
        }
        if (showsSwitch(row)) {
            try Edit.writeKey(row.instance, ctx.out);
            try ctx.out.print(".{s}", .{pipe.enabled_field});
            try ctx.out.splatByteAll(' ', width -| (keyLength(row.instance) + 1 + pipe.enabled_field.len));
            try ctx.out.print(" = {s}\n", .{if (row.instance.enabled) "true" else "false"});
            if (row.switch_only) continue;
        }
        if (masked and row.field == null) {
            try ctx.out.writeAll("mask ");
            try Edit.writeKey(row.instance, ctx.out);
            try ctx.out.writeAll(" = ");
            try mask_words.write(ctx.out, row.instance.mask, row.instance.refine, row.instance.opacity);
            try ctx.out.writeByte('\n');
        }
        if (row.field == null) for (row.instance.spots, 1..) |sp, n| {
            try ctx.out.print("retouch spot {d} = ", .{n});
            try retouch_words.write(ctx.out, sp);
            try ctx.out.writeByte('\n');
        };
        for (fields, 0..) |fd, n| if (row.field == n or (row.field == null and acts(row.instance.params, fd.name))) {
            try Edit.writeKey(row.instance, ctx.out);
            try ctx.out.print(".{s}", .{fd.name});
            const used = keyLength(row.instance) + 1 + fd.name.len;
            try ctx.out.splatByteAll(' ', width -| used);
            try ctx.out.writeAll(" = ");
            try writeValue(ctx.out, row.instance.params, fd.name);
            try ctx.out.writeByte('\n');
        };
    }
    return .ok;
}

/// The camera's own exposure, read from the picture once when an edit leaves it to the camera.
const Camera = struct {
    file: []const u8,
    read: bool = false,
    exposure: ?f32 = null,

    /// What the unnamed instance of module `id` (one that runs without the edit naming it) is
    /// when the edit lacks it: its defaults, and for exposure the camera's; null when that cannot
    /// be read (said once on the error output).
    fn absent(c: *Camera, ctx: *const cli.Context, id: modules.Id) cli.Error!?Edit.Instance {
        var params = modules.defaults(id);
        if (id == .exposure) {
            params.exposure.ev = try c.ev(ctx) orelse return null;
        }
        return .{ .name = "", .params = params };
    }

    fn ev(c: *Camera, ctx: *const cli.Context) cli.Error!?f32 {
        if (c.read) return c.exposure;
        c.read = true;
        const handle = std.Io.Dir.cwd().openFile(ctx.io, c.file, .{}) catch |err| {
            try ctx.err.print("get: {f}: cannot open ({t}): exposure.ev, the camera's, left out\n", .{ cli.text(c.file), err });
            return null;
        };
        defer handle.close(ctx.io);
        var why: reading.Report = .{};
        var decoded = reading.decode(ctx, handle, &why) catch |err| {
            try ctx.err.print("get: {f}: unread ({t}): exposure.ev, the camera's, left out\n", .{ cli.text(c.file), err });
            return null;
        };
        defer decoded.deinit(ctx.gpa);
        c.exposure = std.math.clamp(@as(f32, @floatCast(decoded.image.color.baseline_exposure)), -10, 10);
        return c.exposure;
    }
};

/// Whether field `name` of `params` changes the picture: a white balance's temperature and tint
/// only for custom (a preset's light is its own). The listing leaves out those that do not, so
/// its lines set back give the same picture (a temperature set makes the preset custom).
fn acts(params: modules.Params, name: []const u8) bool {
    return switch (params) {
        .white_balance => |p| p.preset == .custom or !(std.mem.eql(u8, name, "temperature") or std.mem.eql(u8, name, "tint")),
        else => true,
    };
}

fn showsSwitch(row: Row) bool {
    return row.switch_only or (row.field == null and !row.instance.enabled);
}

fn isMasked(i: Edit.Instance) bool {
    return i.mask.len != 0 or i.opacity != 1 or !i.refine.isNone();
}

fn keyLength(i: Edit.Instance) usize {
    return @tagName(i.id()).len + if (i.name.len == 0) 0 else 1 + i.name.len;
}

fn writeValue(w: *Writer, params: modules.Params, field: []const u8) Writer.Error!void {
    switch (params) {
        inline else => |p| pipe.param.write(@TypeOf(p), p, field, w) catch |err| switch (err) {
            error.WriteFailed => return error.WriteFailed,
            error.UnknownParameter => unreachable, // named from the module's own fields
        },
    }
}

fn json(ctx: *const cli.Context, opened: sidecars.Opened, variant: []const u8, e: *const Edit, all: bool, rows: []const Row) cli.Error!cli.ExitCode {
    var jw: std.json.Stringify = .{ .writer = ctx.out };
    try jw.beginObject();
    try jw.objectField("sidecar");
    try jw.write(if (opened.exists) cli.text(opened.path) else null);
    try jw.objectField("variant");
    try jw.write(variant);
    if (all) {
        try jw.objectField("named_masks");
        try jw.beginArray();
        for (e.masks.items) |m| {
            try jw.beginObject();
            try jw.objectField("name");
            try jw.write(m.name);
            try jw.objectField("mask");
            try writeWords(&jw, m.components, m.refine, null);
            try jw.endObject();
        }
        try jw.endArray();
    }
    try jw.objectField("instances");
    try jw.beginArray();
    for (rows) |row| {
        const i = row.instance;
        try jw.beginObject();
        try jw.objectField("key");
        try jw.beginWriteRaw();
        try jw.writer.writeByte('"');
        try Edit.writeKey(i, jw.writer);
        try jw.writer.writeByte('"');
        jw.endWriteRaw();
        try jw.objectField("module");
        try jw.write(@tagName(i.id()));
        try jw.objectField("instance");
        try jw.write(i.name);
        if (i.label.len != 0) {
            try jw.objectField("label");
            try jw.write(i.label);
        }
        try jw.objectField("enabled");
        try jw.write(i.enabled);
        try jw.objectField("params");
        try jw.beginObject();
        switch (i.params) {
            inline else => |p| {
                const st = @typeInfo(@TypeOf(p)).@"struct";
                inline for (st.field_names, st.field_types, 0..) |f, F, n| if (row.field == null or row.field == n) {
                    try jw.objectField(f);
                    const v = @field(p, f);
                    switch (@typeInfo(F)) {
                        .float => try sidecars.jsonFloat(&jw, v),
                        .bool => try jw.write(v),
                        .@"enum" => try jw.write(@tagName(v)),
                        else => comptime unreachable,
                    }
                };
            },
        }
        try jw.endObject();
        if (modules.info(i.id()).masks) {
            try jw.objectField("opacity");
            try sidecars.jsonFloat(&jw, i.opacity);
            try jw.objectField("mask_parts");
            try jw.write(i.mask.len);
            try jw.objectField("mask");
            try writeWords(&jw, i.mask, i.refine, i.opacity);
        }
        if (i.id() == .retouch) {
            try jw.objectField("spots");
            try jw.beginArray();
            for (i.spots) |sp| {
                try jw.beginWriteRaw();
                try jw.writer.writeByte('"');
                try retouch_words.write(jw.writer, sp);
                try jw.writer.writeByte('"');
                jw.endWriteRaw();
            }
            try jw.endArray();
        }
        try jw.endObject();
    }
    try jw.endArray();
    try jw.endObject();
    try ctx.out.writeByte('\n');
    return .ok;
}

/// A mask's words as a JSON string (names and numbers need no escaping).
fn writeWords(jw: *std.json.Stringify, components: []const pipe.mask.Component, refine: pipe.mask.Refine, opacity: ?f32) Writer.Error!void {
    try jw.beginWriteRaw();
    try jw.writer.writeByte('"');
    try mask_words.write(jw.writer, components, refine, opacity);
    try jw.writer.writeByte('"');
    jw.endWriteRaw();
}

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;
const cli_testing = @import("../testing.zig");
const runCli = cli_testing.runCli;
const Fixture = cli_testing.Fixture;
const expectContains = cli_testing.expectContains;

test "get: every value in pipeline order, or the keys asked for" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    {
        // No sidecar: nothing set; what runs all the same shows its defaults, the exposure the
        // camera's (this file is no picture: left out, said).
        var r = try runCli(&.{ "get", f.path });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try testing.expectEqualStrings(implied_lines ++ agx_lines, r.out.written());
        try expectContains(r.err.written(), "exposure.ev, the camera's, left out");
    }
    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data =
        \\.{ .schema = 3, .current = "a", .variants = .{ .{ .name = "a", .edit = .{ .instances = .{
        \\    .{ .module = .exposure, .name = "sky", .params = .{ .ev = -1 }, .opacity = 0.5 },
        \\    .{ .module = .exposure, .params = .{ .ev = 0.7 } },
        \\} } }, .{ .name = "b", .edit = .{} } } }
    });
    {
        var r = try runCli(&.{ "get", f.path });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        // The picture's own exposure first.
        try testing.expectEqualStrings(
            implied_lines ++
                "exposure.ev = 0.7\n" ++
                "mask exposure:sky = opacity 0.5\n" ++
                "exposure:sky.ev = -1\n" ++
                agx_lines,
            r.out.written(),
        );
        try testing.expectEqualStrings("", r.err.written());
    }
    {
        var r = try runCli(&.{ "get", f.path, "exposure.ev", "exposure:sky", "agx" });
        defer r.deinit();
        try testing.expectEqualStrings("exposure.ev = 0.7\nmask exposure:sky = opacity 0.5\nexposure:sky.ev = -1\n" ++ agx_lines, r.out.written());
    }
    {
        var r = try runCli(&.{ "get", f.path, "--variant", "b" });
        defer r.deinit();
        try testing.expectEqualStrings(implied_lines ++ agx_lines, r.out.written());
    }
    {
        var r = try runCli(&.{ "--json", "get", f.path });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "\"variant\":\"a\",\"named_masks\":[],\"instances\":[" ++
            "{\"key\":\"hot_pixels\",\"module\":\"hot_pixels\",\"instance\":\"\",\"enabled\":true,\"params\":{\"threshold\":2}},{\"key\":\"highlights\",\"module\":\"highlights\",\"instance\":\"\",\"enabled\":true,\"params\":{\"method\":\"reconstruct\"}}," ++
            "{\"key\":\"chromatic_aberration\",\"module\":\"chromatic_aberration\",\"instance\":\"\",\"enabled\":true,\"params\":{\"lateral\":true,\"fringe\":\"low\"}}," ++
            "{\"key\":\"demosaic\",\"module\":\"demosaic\",\"instance\":\"\",\"enabled\":true,\"params\":{\"false_colour\":\"low\"}}," ++
            "{\"key\":\"lens\",\"module\":\"lens\",\"instance\":\"\",\"enabled\":true,\"params\":{\"distortion\":true,\"vignetting\":true}}," ++
            "{\"key\":\"crop\",\"module\":\"crop\",\"instance\":\"\",\"enabled\":true,\"params\":{\"angle\":0,\"aspect\":\"original\",\"x\":50,\"y\":50,\"width\":100,\"height\":100}}," ++
            "{\"key\":\"white_balance\",\"module\":\"white_balance\",\"instance\":\"\",\"enabled\":true,\"params\":{\"preset\":\"as_shot\",\"temperature\":5500,\"tint\":0,\"adaptation\":100},\"opacity\":1,\"mask_parts\":0,\"mask\":\"\"}," ++
            "{\"key\":\"capture_sharpening\",\"module\":\"capture_sharpening\",\"instance\":\"\",\"enabled\":true,\"params\":{\"amount\":100,\"radius\":0.7,\"auto_radius\":true,\"iterations\":10,\"threshold\":1},\"opacity\":1,\"mask_parts\":0,\"mask\":\"\"}," ++
            "{\"key\":\"exposure\",\"module\":\"exposure\",\"instance\":\"\",\"enabled\":true,\"params\":{\"ev\":0.7},\"opacity\":1,\"mask_parts\":0,\"mask\":\"\"}," ++
            "{\"key\":\"exposure:sky\",\"module\":\"exposure\",\"instance\":\"sky\",\"enabled\":true,\"params\":{\"ev\":-1},\"opacity\":0.5,\"mask_parts\":0,\"mask\":\"opacity 0.5\"}," ++
            "{\"key\":\"agx\",\"module\":\"agx\",\"instance\":\"\",\"enabled\":true,\"params\":{\"white\":6.5,\"black\":-10,\"range_scaling\":0,\"contrast\":0,\"pivot\":0,\"toe\":2.65,\"shoulder\":2.54,\"pivot_output\":0,\"toe_start\":0,\"shoulder_start\":0,\"target_black\":0,\"target_white\":100,\"saturation\":0,\"brightness\":0,\"preserve_hue\":0}}]}\n");
    }
}

test "get: aligned on a terminal" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = ".{ .schema = 3, .current = \"a\", .variants = .{ .{ .name = \"a\", .edit = .{ .instances = .{ .{ .module = .exposure, .params = .{ .ev = 0.7 } }, .{ .module = .exposure, .name = \"sky\", .params = .{ .ev = -1 } } } } } } }" });
    var r = try cli_testing.runCliOnTerminal(&.{ "get", f.path });
    defer r.deinit();
    try testing.expectEqualStrings("hot_pixels.threshold           = 2\n\nhighlights.method              = reconstruct\n\nchromatic_aberration.lateral   = true\nchromatic_aberration.fringe    = low\n\ndemosaic.false_colour          = low\n\nlens.distortion                = true\nlens.vignetting                = true\n\ncrop.angle                     = 0\ncrop.aspect                    = original\ncrop.x                         = 50\ncrop.y                         = 50\ncrop.width                     = 100\ncrop.height                    = 100\n\nwhite_balance.preset           = as_shot\nwhite_balance.adaptation       = 100\n\ncapture_sharpening.amount      = 100\ncapture_sharpening.radius      = 0.7\ncapture_sharpening.auto_radius = true\ncapture_sharpening.iterations  = 10\ncapture_sharpening.threshold   = 1\n\nexposure.ev                    = 0.7\n\nexposure:sky.ev                = -1\n\nagx.white                      = 6.5\nagx.black                      = -10\nagx.range_scaling              = 0\nagx.contrast                   = 0\nagx.pivot                      = 0\nagx.toe                        = 2.65\nagx.shoulder                   = 2.54\nagx.pivot_output               = 0\nagx.toe_start                  = 0\nagx.shoulder_start             = 0\nagx.target_black               = 0\nagx.target_white               = 100\nagx.saturation                 = 0\nagx.brightness                 = 0\nagx.preserve_hue               = 0\n", r.out.written());
}

test "get: what goes back into edit set gives the same edit" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    var set = try runCli(&.{ "edit", f.path, "set", "exposure:sky.ev=-1.25", "exposure.ev=0.1" });
    defer set.deinit();
    var got = try runCli(&.{ "get", f.path });
    defer got.deinit();

    var g: Fixture = .{ .tmp = undefined };
    try g.init("other.orf", "not read");
    defer g.deinit();
    var args: std.ArrayList([]const u8) = .empty;
    defer args.deinit(testing.allocator);
    try args.appendSlice(testing.allocator, &.{ "edit", g.path, "set" });
    var lines = std.mem.tokenizeScalar(u8, got.out.written(), '\n');
    while (lines.next()) |line| {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        while (words.next()) |w| try args.append(testing.allocator, w);
    }
    var again = try runCli(args.items);
    defer again.deinit();
    try testing.expectEqual(.ok, again.code);
    var got_again = try runCli(&.{ "get", g.path });
    defer got_again.deinit();
    try testing.expectEqualStrings(got.out.written(), got_again.out.written());
}

test "get: masks print as edit takes them, and go back the same" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    const changes = [_][]const []const u8{
        &.{ "named-mask", "sky", "add", "luminance", "45", "55", "100", "100", "blur", "4" },
        &.{ "mask", "exposure:sky", "=", "add", "mask", "sky", "subtract", "hue", "20", "40", "80", "100", "invert", "feather", "12", "opacity", "0.9" },
        &.{ "set", "exposure:sky.ev=-1.5" },
    };
    for (changes) |c| {
        var args: std.ArrayList([]const u8) = .empty;
        defer args.deinit(testing.allocator);
        try args.appendSlice(testing.allocator, &.{ "edit", f.path });
        try args.appendSlice(testing.allocator, c);
        var r = try runCli(args.items);
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
    }
    var got = try runCli(&.{ "get", f.path });
    defer got.deinit();
    const want =
        "named-mask sky = add luminance 45 55 100 100 blur 4\n" ++
        implied_lines ++
        "mask exposure:sky = add mask sky subtract hue 20 40 80 100 invert feather 12 opacity 0.9\n" ++
        "exposure:sky.ev = -1.5\n" ++
        agx_lines;
    try testing.expectEqualStrings(want, got.out.written());
    {
        var j = try runCli(&.{ "--json", "get", f.path });
        defer j.deinit();
        try expectContains(j.out.written(), "\"named_masks\":[{\"name\":\"sky\",\"mask\":\"add luminance 45 55 100 100 blur 4\"}]");
        try expectContains(j.out.written(), "\"mask_parts\":2,\"mask\":\"add mask sky subtract hue 20 40 80 100 invert feather 12 opacity 0.9\"");
    }

    // Each line after `bayerz edit FILE` (set before the key = value ones) gives the same edit.
    var g: Fixture = .{ .tmp = undefined };
    try g.init("other.orf", "not read");
    defer g.deinit();
    var lines = std.mem.tokenizeScalar(u8, got.out.written(), '\n');
    while (lines.next()) |line| {
        var args: std.ArrayList([]const u8) = .empty;
        defer args.deinit(testing.allocator);
        try args.appendSlice(testing.allocator, &.{ "edit", g.path });
        if (!std.mem.startsWith(u8, line, "mask ") and !std.mem.startsWith(u8, line, "named-mask ")) try args.append(testing.allocator, "set");
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        while (words.next()) |w| try args.append(testing.allocator, w);
        var r = try runCli(args.items);
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
    }
    var again = try runCli(&.{ "get", g.path });
    defer again.deinit();
    try testing.expectEqualStrings(want, again.out.written());
}

test "get: what is refused" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    const cases = [_]struct { args: []const []const u8, code: cli.ExitCode, says: []const u8 }{
        .{ .args = &.{"get"}, .code = .usage, .says = "get: missing FILE" },
        .{ .args = &.{ "get", f.path, "exposure:sky" }, .code = .usage, .says = "get exposure:sky: the edit has no such instance" },
        .{ .args = &.{ "get", f.path, "agx.look" }, .code = .usage, .says = "get agx.look: unknown parameter" },
        .{ .args = &.{ "get", f.path, "watermark" }, .code = .usage, .says = "unknown module" },
        .{ .args = &.{ "get", f.path, "--variant", "b" }, .code = .usage, .says = "get: no variant 'b'" },
        .{ .args = &.{ "get", f.path, "-x" }, .code = .usage, .says = "unknown option" },
        .{ .args = &.{ "get", "/nonexistent/x.orf" }, .code = .failure, .says = "no such file" },
    };
    for (cases) |c| {
        var r = try runCli(c.args);
        defer r.deinit();
        try testing.expectEqual(c.code, r.code);
        try expectContains(r.err.written(), c.says);
    }
}

const implied_lines = cli_testing.implied_lines;
const agx_lines = cli_testing.agx_lines;

test "get: the picture's own exposure is the camera's while the edit lacks it" {
    var f: Fixture = .{ .tmp = undefined };
    const dng = try cli_testing.brightenedDng(testing.allocator, .{ 37, 100 });
    defer testing.allocator.free(dng);
    try f.init("shot.dng", dng);
    defer f.deinit();
    {
        var r = try runCli(&.{ "get", f.path, "exposure" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try testing.expectEqualStrings("exposure.ev = 0.37\n", r.out.written());
    }
    {
        var r = try runCli(&.{ "get", f.path });
        defer r.deinit();
        try expectContains(r.out.written(), "capture_sharpening.threshold = 1\nexposure.ev = 0.37\nagx.white");
    }
    // Set, it is the edit's.
    var set = try runCli(&.{ "edit", f.path, "set", "exposure.ev=1" });
    defer set.deinit();
    var r = try runCli(&.{ "get", f.path, "exposure.ev" });
    defer r.deinit();
    try testing.expectEqualStrings("exposure.ev = 1\n", r.out.written());
    // A file that is no picture: asked for, the camera's exposure is a failure.
    var g: Fixture = .{ .tmp = undefined };
    try g.init("shot.orf", "not read");
    defer g.deinit();
    var bad = try runCli(&.{ "get", g.path, "exposure.ev" });
    defer bad.deinit();
    try testing.expectEqual(.failure, bad.code);
    try expectContains(bad.err.written(), "the camera's exposure is read from the picture");
}

test "get: a layer's label, before its values; asked alone; in the JSON" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    var set = try runCli(&.{ "edit", f.path, "set", "exposure:sky.ev=-1", "exposure:sky.label=Blue sky" });
    defer set.deinit();
    try testing.expectEqual(.ok, set.code);
    var one = try runCli(&.{ "get", f.path, "exposure:sky" });
    defer one.deinit();
    try testing.expectEqualStrings("exposure:sky.label = Blue sky\nexposure:sky.ev = -1\n", one.out.written());
    var alone = try runCli(&.{ "get", f.path, "exposure:sky.label" });
    defer alone.deinit();
    try testing.expectEqualStrings("exposure:sky.label = Blue sky\n", alone.out.written());
    var js = try runCli(&.{ "get", "--json", f.path, "exposure:sky" });
    defer js.deinit();
    try testing.expect(std.mem.indexOf(u8, js.out.written(), "\"label\":\"Blue sky\"") != null);
}
