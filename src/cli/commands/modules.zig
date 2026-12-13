//! `bayerz modules`: the processing modules in pipeline order, and with `--schema` their
//! parameters; all of it read from the modules' own declarations.

const std = @import("std");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const cli = @import("../root.zig");
const sidecars = @import("../sidecar.zig");
const Field = pipe.param.Field;

/// The `modules` command.
pub const command: cli.commands.Command = .{
    .name = "modules",
    .summary = "list the processing modules and their parameters",
    .usage = "[--schema]",
    .description = "Lists the modules in the order the pipeline runs them: name, section, whether " ++
        "an edit may have several instances of it (repeatable), whether it takes a mask, and " ++
        "how it is present: always on (the base of every picture), first always (its first " ++
        "instance is the picture's own, with no switch and no mask; others are switched), on " ++
        "with a switch (it runs until switched off) or off with a switch (only once added). " ++
        "--schema adds each parameter: its type, range or choices, unit and default, the keys " ++
        "bayerz edit set takes (module.field). With --json the schema is always complete.",
    .run = run,
};

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var schema = false;
    for (ctx.args) |arg| {
        if (std.mem.eql(u8, arg, "--schema")) {
            schema = true;
        } else return ctx.fail(.usage, "modules: unexpected '{f}'", .{cli.text(arg)});
    }
    if (ctx.json) return json(ctx);

    var width: usize = 0;
    for (modules.infos) |m| width = @max(width, m.name.len);
    for (modules.infos) |m| {
        try ctx.out.writeAll(m.name);
        try ctx.out.splatByteAll(' ', width - m.name.len + 2);
        try ctx.out.print("{s:<14} {s:<10} {s:<8} {s:<12} {s}\n", .{
            @tagName(m.section),
            if (m.repeatable) "repeatable" else "once",
            if (m.masks) "masks" else "no masks",
            presenceWords(m.presence),
            m.doc,
        });
        if (!schema) continue;
        for (m.fields) |fd| {
            try ctx.out.print("    {s}.{s}: ", .{ m.name, fd.name });
            switch (fd.kind) {
                .float => |f| {
                    try ctx.out.writeAll("number ");
                    try pipe.param.writeFloat(ctx.out, f.min);
                    try ctx.out.writeAll(" to ");
                    try pipe.param.writeFloat(ctx.out, f.max);
                    if (fd.unit != .none) try ctx.out.print(" {t}", .{fd.unit});
                    try ctx.out.writeAll(", default ");
                    try pipe.param.writeFloat(ctx.out, f.default);
                },
                .boolean => |b| try ctx.out.print("true or false, default {}", .{b.default}),
                .choice => |c| {
                    for (c.names, 0..) |n, i| try ctx.out.print("{s}{s}", .{ if (i == 0) "" else " | ", n });
                    try ctx.out.print(", default {s}", .{c.names[c.default]});
                },
            }
            if (fd.advanced) try ctx.out.writeAll(", advanced");
            if (fd.group) |g| try ctx.out.print(", group {s}", .{g});
            try ctx.out.print(". {s}\n", .{fd.doc});
        }
    }
    return .ok;
}

/// How a module is present in an edit, in a few words.
fn presenceWords(p: pipe.Presence) []const u8 {
    return switch (p) {
        .always => "always on",
        .main => "first always",
        .on => "on, switch",
        .off => "off, switch",
    };
}

fn json(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var jw: std.json.Stringify = .{ .writer = ctx.out };
    try jw.beginObject();
    try jw.objectField("modules");
    try jw.beginArray();
    for (modules.infos, 0..) |m, order| {
        try jw.beginObject();
        try jw.objectField("name");
        try jw.write(m.name);
        try jw.objectField("order");
        try jw.write(order);
        try jw.objectField("section");
        try jw.write(@tagName(m.section));
        try jw.objectField("doc");
        try jw.write(m.doc);
        try jw.objectField("repeatable");
        try jw.write(m.repeatable);
        try jw.objectField("masks");
        try jw.write(m.masks);
        try jw.objectField("presence");
        try jw.write(@tagName(m.presence));
        try jw.objectField("params");
        try jw.beginArray();
        for (m.fields) |fd| try param(&jw, fd);
        try jw.endArray();
        try jw.endObject();
    }
    try jw.endArray();
    try jw.endObject();
    try ctx.out.writeByte('\n');
    return .ok;
}

fn param(jw: *std.json.Stringify, fd: Field) std.Io.Writer.Error!void {
    try jw.beginObject();
    try jw.objectField("name");
    try jw.write(fd.name);
    try jw.objectField("doc");
    try jw.write(fd.doc);
    try jw.objectField("unit");
    try jw.write(@tagName(fd.unit));
    if (fd.advanced) {
        try jw.objectField("advanced");
        try jw.write(true);
    }
    if (fd.group) |g| {
        try jw.objectField("group");
        try jw.write(g);
    }
    switch (fd.kind) {
        .float => |f| {
            try jw.objectField("type");
            try jw.write("number");
            try jw.objectField("min");
            try sidecars.jsonFloat(jw, f.min);
            try jw.objectField("max");
            try sidecars.jsonFloat(jw, f.max);
            try jw.objectField("default");
            try sidecars.jsonFloat(jw, f.default);
        },
        .boolean => |b| {
            try jw.objectField("type");
            try jw.write("boolean");
            try jw.objectField("default");
            try jw.write(b.default);
        },
        .choice => |c| {
            try jw.objectField("type");
            try jw.write("choice");
            try jw.objectField("choices");
            try jw.write(c.names);
            try jw.objectField("default");
            try jw.write(c.names[c.default]);
        },
    }
    try jw.endObject();
}

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;
const cli_testing = @import("../testing.zig");
const runCli = cli_testing.runCli;

test "modules: the list, the schema, and the JSON of it" {
    {
        var r = try runCli(&.{"modules"});
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try testing.expectEqualStrings(
            "hot_pixels            base           once       no masks on, switch   Fixes the sensor's hot pixels, the lone red, green or blue dots of long exposures and high ISO\n" ++
                "highlights            base           once       no masks on, switch   Gives clipped highlights a likely colour instead of a pink cast\n" ++
                "chromatic_aberration  base           once       no masks on, switch   Takes out the lens's colour fringes: red and blue edges towards the corners, purple rims against bright light\n" ++
                "denoise               base           repeatable masks    off, switch  Takes the sensor's noise out before the demosaic, reading how much there is from the photo itself\n" ++
                "demosaic              base           once       no masks always on    Turns the sensor's colour mosaic into full colour pixels\n" ++
                "retouch               retouch        once       no masks off, switch  Covers small things (dust, a twig, a trail in the sky) with the picture from nearby\n" ++
                "lens                  base           once       no masks on, switch   Undoes the lens's distortion and its darker corners, as the camera recorded them in the file\n" ++
                "crop                  base           once       no masks on, switch   Straightens the photo and cuts it to a rectangle, freely or at a fixed shape\n" ++
                "white_balance         base           repeatable masks    first always Makes neutral what was neutral under the light of the scene: presets, temperature and tint, auto\n" ++
                "capture_sharpening    base           once       masks    on, switch   Undoes the softness the lens and the sensor give every picture, without halos or sharpened noise\n" ++
                "exposure              base           repeatable masks    first always Brightens or darkens the light before tone mapping, in stops\n" ++
                "graduated_density     effects        repeatable masks    off, switch  Darkens or lightens one side of the photo, eased across a line, like a graduated ND filter\n" ++
                "vignette              effects        repeatable masks    off, switch  Darkens or lightens the edges of the photo, eased from an oval around the subject\n" ++
                "local_contrast        detail         repeatable masks    off, switch  Brings out texture and depth without changing the photo's overall contrast\n" ++
                "colour_equalizer      color_grading  repeatable masks    off, switch  Changes the hue, saturation and brightness of each colour on its own\n" ++
                "black_white           color_grading  repeatable masks    off, switch  Makes the photo black and white, its colours deciding each part's light, finished with contrast, fade, toning and grain\n" ++
                "colour_grading        color_grading  repeatable masks    off, switch  Gives shadows, midtones and highlights their own colour, saturation and brilliance\n" ++
                "agx                   tone           once       no masks always on    Forms the picture from the scene's light and fits it to the display: the range of light it takes, its curve, and a look on top\n" ++
                "sharpen               detail         repeatable masks    off, switch  Sharpens the formed picture's detail, on its luminance only: no colour fringes, halos under control\n",
            r.out.written(),
        );
    }
    {
        var r = try runCli(&.{ "modules", "--schema" });
        defer r.deinit();
        try cli_testing.expectContains(r.out.written(), "\n    exposure.ev: number -10 to 10 ev, default 0. Exposure in stops: +1 doubles the light. The first exposure starts from the camera's own; another adds to it\ngraduated_density ");
        try cli_testing.expectContains(r.out.written(), "\n    graduated_density.angle: number -180 to 180 degrees, default 0, advanced. The line's angle");
        try cli_testing.expectContains(r.out.written(), "\n    vignette.roundness: number -100 to 100 percent, default 0. 0 follows the frame");
        try cli_testing.expectContains(r.out.written(), "\n    local_contrast.threshold: number 0.5 to 4 ev, default 1.5, advanced, group where. Steps of light");
        try cli_testing.expectContains(r.out.written(), "\n    colour_grading.highlights_start: number 5 to 95, default 70, advanced, group zones. Where the midtones");
        try cli_testing.expectContains(r.out.written(), "\n    colour_equalizer.saturation_5_at: number 0 to 360 degrees, default 260, advanced, group saturation. Node 5's colour");
        try cli_testing.expectContains(r.out.written(), "\n    white_balance.adaptation: number 0 to 100 percent, default 100, advanced. How fully");
        try cli_testing.expectContains(r.out.written(), "\n    agx.pivot: number -3 to 3 ev, default 0, group curve. The tone the curve turns around");
        try cli_testing.expectContains(r.out.written(), "\n    capture_sharpening.threshold: number 0 to 10, default 1, advanced. Local contrast");
        try cli_testing.expectContains(r.out.written(), "\n    white_balance.preset: as_shot | auto | daylight | cloudy | shade | tungsten | fluorescent | flash | custom, default as_shot. ");
    }
    {
        var r = try runCli(&.{ "--json", "modules" });
        defer r.deinit();
        const parsed = try std.json.parseFromSlice(std.json.Value, testing.allocator, r.out.written(), .{});
        defer parsed.deinit();
        const list = parsed.value.object.get("modules").?.array.items;
        try testing.expectEqual(modules.infos.len, list.len);
        const exposure = list[10].object;
        try testing.expectEqualStrings("exposure", exposure.get("name").?.string);
        try testing.expectEqual(10, exposure.get("order").?.integer);
        try testing.expect(exposure.get("repeatable").?.bool and exposure.get("masks").?.bool);
        const ev = exposure.get("params").?.array.items[0].object;
        try testing.expectEqualStrings("number", ev.get("type").?.string);
        try testing.expectEqualStrings("ev", ev.get("unit").?.string);
        try testing.expectEqual(-10, ev.get("min").?.integer);
        try testing.expectEqual(0, ev.get("default").?.integer);
        try testing.expectEqual(null, ev.get("group"));
        const white = list[17].object.get("params").?.array.items[0].object;
        try testing.expectEqualStrings("white", white.get("name").?.string);
        try testing.expectEqualStrings("range", white.get("group").?.string);
    }
    var bad = try runCli(&.{ "modules", "--scheme" });
    defer bad.deinit();
    try testing.expectEqual(.usage, bad.code);
}

test "modules: the schema of every kind of parameter" {
    const Sample = struct {
        on: bool = true,
        mode: enum { soft, hard } = .hard,
        pub const meta = .{ .on = .{ .doc = "Whether" }, .mode = .{ .doc = "Which" } };
    };
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    var jw: std.json.Stringify = .{ .writer = &out.writer };
    try jw.beginArray();
    for (comptime pipe.param.fields(Sample)) |fd| try param(&jw, fd);
    try jw.endArray();
    try testing.expectEqualStrings(
        "[{\"name\":\"on\",\"doc\":\"Whether\",\"unit\":\"none\",\"type\":\"boolean\",\"default\":true}," ++
            "{\"name\":\"mode\",\"doc\":\"Which\",\"unit\":\"none\",\"type\":\"choice\",\"choices\":[\"soft\",\"hard\"],\"default\":\"hard\"}]",
        out.written(),
    );
}
