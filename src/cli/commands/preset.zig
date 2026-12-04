//! `bayerz preset`: parts of an edit kept under a name, to give to other pictures. Saved from a
//! picture's edit (all its instances, or those of some modules) into the presets folder, applied
//! to one picture or a whole shoot as one change of each one's history.

const std = @import("std");
const core = @import("bz_core");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const edit = @import("bz_edit");
const cli = @import("../root.zig");
const sidecars = @import("../sidecar.zig");
const mask_words = @import("../mask_words.zig");
const Preset = edit.Preset;
const Edit = modules.Edit;
const Variant = edit.Variant;
const Writer = std.Io.Writer;

/// The `preset` command.
pub const command: cli.commands.Command = .{
    .name = "preset",
    .summary = "save part of an edit under a name, and apply it to other pictures",
    .usage = "(list | save NAME FILE [--modules M,...] [--variant V] [--force] | apply PRESET FILE... " ++
        "[--variant V] | show PRESET | delete NAME)",
    .description = "A preset keeps the instances of a picture's edit (all of them, or those of the " ++
        "modules --modules names: --modules exposure) with their masks, switches and the named " ++
        "masks they use, in the presets folder ($XDG_CONFIG_HOME/bayerz/presets, else " ++
        "~/.config/bayerz/presets) as NAME.bzp.\n" ++
        "\n" ++
        "Actions:\n" ++
        "  save NAME FILE\n" ++
        "      Takes them from FILE's current variant (or --variant V); refuses to replace a " ++
        "preset of that name without --force.\n" ++
        "  apply PRESET FILE...\n" ++
        "      Gives it to each picture: its instances replace those of the same name, the others " ++
        "are added, the rest of the edit stays. It is one change of each picture's history, " ++
        "undone like any other, and the history keeps what the preset held then. A picture that " ++
        "fails does not stop the others; the exit code is then the first failure's.\n" ++
        "  list\n" ++
        "      Shows the folder's presets.\n" ++
        "  show PRESET\n" ++
        "      What one holds, in the words of bayerz get.\n" ++
        "  delete NAME\n" ++
        "      Removes one.\n" ++
        "\n" ++
        "PRESET is a name in the folder or a preset file (a path, or a name ending in .bzp): " ++
        "shared presets are read with every check sidecars get.",
    .run = run,
};

const Action = enum { list, save, apply, show, delete };

const max_files = 4096;

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var positional: std.ArrayList([]const u8) = .empty;
    defer positional.deinit(ctx.gpa);
    var variant_name: ?[]const u8 = null;
    var module_list: ?[]const u8 = null;
    var force = false;
    var k: usize = 0;
    while (k < ctx.args.len) : (k += 1) {
        const arg = ctx.args[k];
        if (std.mem.eql(u8, arg, "--variant") or std.mem.eql(u8, arg, "--modules")) {
            k += 1;
            if (k == ctx.args.len) return ctx.fail(.usage, "preset: {s} needs a value", .{arg});
            if (arg[2] == 'v') variant_name = ctx.args[k] else module_list = ctx.args[k];
        } else if (std.mem.eql(u8, arg, "--force")) {
            force = true;
        } else if (std.mem.startsWith(u8, arg, "-") and arg.len > 1) {
            return ctx.fail(.usage, "preset: unknown option '{f}'", .{cli.text(arg)});
        } else {
            if (positional.items.len == max_files + 2) return ctx.fail(.usage, "preset: {d} files at most", .{max_files});
            try positional.append(ctx.gpa, arg);
        }
    }
    const words = positional.items;
    if (words.len == 0) return ctx.fail(.usage, "preset: missing list, save, apply, show or delete", .{});
    const action = std.meta.stringToEnum(Action, words[0]) orelse
        return ctx.fail(.usage, "preset: '{f}' is not list, save, apply, show or delete", .{cli.text(words[0])});
    const operands = words[1..];
    if (module_list != null and action != .save) return ctx.fail(.usage, "preset: --modules goes with save", .{});
    if (force and action != .save) return ctx.fail(.usage, "preset: --force goes with save", .{});
    if (variant_name != null and action != .save and action != .apply) return ctx.fail(.usage, "preset: --variant goes with save and apply", .{});
    switch (action) {
        .list => if (operands.len != 0) return ctx.fail(.usage, "preset list takes nothing more", .{}),
        .save => if (operands.len != 2) return ctx.fail(.usage, "preset save: NAME FILE", .{}),
        .apply => if (operands.len < 2) return ctx.fail(.usage, "preset apply: PRESET FILE...", .{}),
        .show, .delete => if (operands.len != 1) return ctx.fail(.usage, "preset {t}: one {s}", .{ action, if (action == .show) "PRESET" else "NAME" }),
    }
    return switch (action) {
        .list => list(ctx),
        .save => save(ctx, operands[0], operands[1], module_list, variant_name, force),
        .apply => apply(ctx, operands[0], operands[1..], variant_name),
        .show => show(ctx, operands[0]),
        .delete => delete(ctx, operands[0]),
    };
}

/// The presets folder, or the failure reported when there is none.
fn folder(ctx: *const cli.Context, buf: []u8) cli.Error!union(enum) { path: []const u8, failed: cli.ExitCode } {
    const dir = ctx.config_dir orelse return .{ .failed = try ctx.fail(.failure, "preset: no folder for presets (set HOME or XDG_CONFIG_HOME)", .{}) };
    const path = std.fmt.bufPrint(buf, "{s}/presets", .{dir}) catch return .{ .failed = try ctx.fail(.failure, "preset: the presets folder's path is too long", .{}) };
    return .{ .path = path };
}

/// Where preset `name` of the folder is.
fn fileOf(ctx: *const cli.Context, buf: []u8, name: []const u8) cli.Error!union(enum) { path: []const u8, failed: cli.ExitCode } {
    if (!Preset.validName(name)) return .{ .failed = try ctx.fail(.usage, "preset: '{f}' is not a name of 1 to 32 a-z 0-9 _ -, starting with a letter", .{cli.text(name)}) };
    var dir_buf: [std.fs.max_path_bytes]u8 = undefined;
    const dir = switch (try folder(ctx, &dir_buf)) {
        .path => |p| p,
        .failed => |code| return .{ .failed = code },
    };
    const path = std.fmt.bufPrint(buf, "{s}/{s}{s}", .{ dir, name, Preset.extension }) catch return .{ .failed = try ctx.fail(.failure, "preset: the presets folder's path is too long", .{}) };
    return .{ .path = path };
}

/// A preset read: its name and what it holds.
const Loaded = struct {
    name: []const u8,
    edit: Edit,
};

/// Reads `preset`: a name in the folder, or a file (a path, or a name ending in `.bzp`).
fn load(ctx: *const cli.Context, preset: []const u8, name_buf: []u8) cli.Error!union(enum) { loaded: Loaded, failed: cli.ExitCode } {
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const is_file = std.mem.indexOfScalar(u8, preset, '/') != null or std.mem.endsWith(u8, preset, Preset.extension);
    const path, const name = if (is_file) blk: {
        const base = std.Io.Dir.path.basename(preset);
        const stem = if (std.mem.endsWith(u8, base, Preset.extension)) base[0 .. base.len - Preset.extension.len] else base;
        if (!Preset.validName(stem)) return .{ .failed = try ctx.fail(.usage, "preset: a preset file is named NAME.bzp, NAME of 1 to 32 a-z 0-9 _ -, starting with a letter: '{f}'", .{cli.text(preset)}) };
        break :blk .{ preset, stem };
    } else blk: {
        const p = switch (try fileOf(ctx, &path_buf, preset)) {
            .path => |p| p,
            .failed => |code| return .{ .failed = code },
        };
        break :blk .{ p, preset };
    };
    const bytes = std.Io.Dir.cwd().readFileAlloc(ctx.io, path, ctx.gpa, .limited(Preset.max_bytes + 1)) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.FileNotFound => return .{ .failed = if (is_file)
            try ctx.fail(.failure, "{f}: no such file", .{cli.text(path)})
        else
            try ctx.fail(.usage, "preset: no preset '{f}' (bayerz preset list shows them)", .{cli.text(preset)}) },
        error.StreamTooLong => return .{ .failed = try ctx.fail(.invalid_input, "{f}: preset over {d} bytes", .{ cli.text(path), Preset.max_bytes }) },
        else => return .{ .failed = try ctx.fail(.failure, "{f}: cannot read ({t})", .{ cli.text(path), err }) },
    };
    defer ctx.gpa.free(bytes);
    var why: core.Diagnostic = .{ .reason = "invalid" };
    const e = Preset.parse(ctx.gpa, bytes, &why) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.NewerSchema => return .{ .failed = try ctx.fail(.unsupported, "{f}: written by a newer Bayerz (format {d}; this one reads up to {d})", .{ cli.text(path), why.value orelse 0, edit.Sidecar.schema }) },
        else => {
            const at = edit.zon.position(bytes, why.offset orelse 0);
            return .{ .failed = try ctx.fail(.invalid_input, "{f}:{d}:{d}: {s}", .{ cli.text(path), at.line, at.column, why.reason }) };
        },
    };
    @memcpy(name_buf[0..name.len], name);
    return .{ .loaded = .{ .name = name_buf[0..name.len], .edit = e } };
}

fn save(ctx: *const cli.Context, name: []const u8, file: []const u8, module_list: ?[]const u8, variant_name: ?[]const u8, force: bool) cli.Error!cli.ExitCode {
    var ids_buf: [modules.list.len]modules.Id = undefined;
    var ids: ?[]const modules.Id = null;
    if (module_list) |text| {
        var n: usize = 0;
        var it = std.mem.splitScalar(u8, text, ',');
        while (it.next()) |word| {
            const id = modules.byName(word) orelse return ctx.fail(.usage, "preset save --modules: '{f}' is not a module (bayerz modules lists them)", .{cli.text(word)});
            if (std.mem.indexOfScalar(modules.Id, ids_buf[0..n], id) == null) {
                ids_buf[n] = id;
                n += 1;
            }
        }
        ids = ids_buf[0..n];
    }
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = switch (try fileOf(ctx, &path_buf, name)) {
        .path => |p| p,
        .failed => |code| return code,
    };
    var opened = switch (try sidecars.open(ctx, file)) {
        .opened => |o| o,
        .failed => |code| return code,
    };
    defer opened.deinit(ctx.gpa);
    const index = switch (try sidecars.pick(ctx, "preset save", &opened.sidecar, variant_name)) {
        .index => |i| i,
        .failed => |code| return code,
    };
    var p = try opened.sidecar.variants.items[index].variant.edit.extract(ctx.gpa, ids);
    defer p.deinit(ctx.gpa);
    if (p.instances.items.len == 0) return ctx.fail(.usage, "preset save: {f} has no instances{s} to keep", .{ cli.text(file), if (ids != null) " of those modules" else "" });
    const bytes = Preset.serialize(&p, ctx.gpa) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.TooLarge => return ctx.fail(.failure, "preset save: the preset would be over {d} bytes", .{Preset.max_bytes}),
    };
    defer ctx.gpa.free(bytes);

    const dir = std.Io.Dir.path.dirname(path).?;
    std.Io.Dir.cwd().createDirPath(ctx.io, dir) catch |err| return ctx.fail(.failure, "{f}: cannot create ({t})", .{ cli.text(dir), err });
    if (!force) {
        if (std.Io.Dir.cwd().access(ctx.io, path, .{})) |_| {
            return ctx.fail(.usage, "preset save: there is a preset {s} already (--force replaces it)", .{name});
        } else |_| {}
    }
    var atomic = std.Io.Dir.cwd().createFileAtomic(ctx.io, path, .{ .replace = true }) catch |err|
        return ctx.fail(.failure, "{f}: cannot create ({t})", .{ cli.text(path), err });
    defer atomic.deinit(ctx.io);
    var fw = atomic.file.writer(ctx.io, &.{});
    fw.interface.writeAll(bytes) catch return ctx.fail(.failure, "{f}: cannot write ({t})", .{ cli.text(path), fw.err orelse error.WriteFailed });
    atomic.replace(ctx.io) catch |err| return ctx.fail(.failure, "{f}: cannot replace ({t})", .{ cli.text(path), err });

    if (ctx.json) {
        var jw: std.json.Stringify = .{ .writer = ctx.out };
        try jw.beginObject();
        try jw.objectField("preset");
        try jw.write(name);
        try jw.objectField("file");
        try jw.write(cli.text(path));
        try jw.objectField("instances");
        try writeKeys(&jw, &p);
        try jw.endObject();
        try ctx.out.writeByte('\n');
        return .ok;
    }
    try ctx.out.print("{f}: saved {d} instance{s} (", .{ cli.text(path), p.instances.items.len, if (p.instances.items.len == 1) "" else "s" });
    for (p.instances.items, 0..) |i, n| {
        if (n != 0) try ctx.out.writeAll(", ");
        try Edit.writeKey(i, ctx.out);
    }
    try ctx.out.writeAll(")\n");
    return .ok;
}

fn writeKeys(jw: *std.json.Stringify, e: *const Edit) Writer.Error!void {
    try jw.beginArray();
    for (e.instances.items) |i| {
        try jw.beginWriteRaw();
        try jw.writer.writeByte('"');
        try Edit.writeKey(i, jw.writer);
        try jw.writer.writeByte('"');
        jw.endWriteRaw();
    }
    try jw.endArray();
}

fn apply(ctx: *const cli.Context, preset: []const u8, files: []const []const u8, variant_name: ?[]const u8) cli.Error!cli.ExitCode {
    var name_buf: [pipe.max_name]u8 = undefined;
    var p = switch (try load(ctx, preset, &name_buf)) {
        .loaded => |l| l,
        .failed => |code| return code,
    };
    defer p.edit.deinit(ctx.gpa);
    const now = std.Io.Clock.real.now(ctx.io).toSeconds();

    var first_failure: ?cli.ExitCode = null;
    var jw: std.json.Stringify = .{ .writer = ctx.out };
    if (ctx.json) {
        try jw.beginObject();
        try jw.objectField("preset");
        try jw.write(p.name);
        try jw.objectField("applied");
        try jw.beginArray();
    }
    var failed: std.ArrayList([]const u8) = .empty;
    defer failed.deinit(ctx.gpa);
    for (files) |file| {
        const code = try applyOne(ctx, &p, file, variant_name, now, &jw);
        if (code != .ok) {
            if (first_failure == null) first_failure = code;
            try failed.append(ctx.gpa, file);
        }
    }
    if (ctx.json) {
        try jw.endArray();
        try jw.objectField("failed");
        try jw.beginArray();
        for (failed.items) |f| try jw.write(cli.text(f));
        try jw.endArray();
        try jw.endObject();
        try ctx.out.writeByte('\n');
    }
    return first_failure orelse .ok;
}

fn applyOne(ctx: *const cli.Context, p: *const Loaded, file: []const u8, variant_name: ?[]const u8, now: i64, jw: *std.json.Stringify) cli.Error!cli.ExitCode {
    var opened = switch (try sidecars.open(ctx, file)) {
        .opened => |o| o,
        .failed => |code| return code,
    };
    defer opened.deinit(ctx.gpa);
    const s = &opened.sidecar;
    const index = switch (try sidecars.pick(ctx, "preset apply", s, variant_name)) {
        .index => |i| i,
        .failed => |code| return code,
    };
    const v = &s.variants.items[index].variant;
    var why: core.Diagnostic = .{ .reason = "invalid" };
    v.apply(ctx.gpa, .{ .preset = .{ .name = p.name, .edit = p.edit } }, now, &why) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return ctx.fail(.usage, "preset apply {s} to {f}: {s}", .{ p.name, cli.text(file), why.reason }),
    };
    if (try sidecars.save(ctx, opened.path, s)) |code| return code;
    const name = s.variants.items[index].name;
    if (ctx.json) {
        try jw.beginObject();
        try jw.objectField("sidecar");
        try jw.write(cli.text(opened.path));
        try jw.objectField("variant");
        try jw.write(name);
        try jw.objectField("undo");
        try jw.write(try v.undoable(ctx.gpa));
        try jw.endObject();
    } else {
        try ctx.out.print("{f} ({s}): applied {s}; {d} to undo\n", .{ cli.text(opened.path), name, p.name, try v.undoable(ctx.gpa) });
    }
    return .ok;
}

fn show(ctx: *const cli.Context, preset: []const u8) cli.Error!cli.ExitCode {
    var name_buf: [pipe.max_name]u8 = undefined;
    var p = switch (try load(ctx, preset, &name_buf)) {
        .loaded => |l| l,
        .failed => |code| return code,
    };
    defer p.edit.deinit(ctx.gpa);
    const e = &p.edit;
    if (ctx.json) {
        var jw: std.json.Stringify = .{ .writer = ctx.out };
        try jw.beginObject();
        try jw.objectField("preset");
        try jw.write(p.name);
        try jw.objectField("lines");
        try jw.beginArray();
        var w: Writer.Allocating = .init(ctx.gpa);
        defer w.deinit();
        writeLines(&w.writer, e) catch return error.OutOfMemory;
        var it = std.mem.splitScalar(u8, w.written(), '\n');
        while (it.next()) |line| if (line.len != 0) try jw.write(line);
        try jw.endArray();
        try jw.endObject();
        try ctx.out.writeByte('\n');
        return .ok;
    }
    try writeLines(ctx.out, e);
    return .ok;
}

/// What `e` holds, as `bayerz get` writes an edit: named masks, then each instance's switch,
/// mask and parameters.
fn writeLines(w: *Writer, e: *const Edit) Writer.Error!void {
    for (e.masks.items) |m| {
        try w.print("named-mask {s} = ", .{m.name});
        try mask_words.write(w, m.components, m.refine, null);
        try w.writeByte('\n');
    }
    for (e.instances.items) |i| {
        if (!i.enabled) {
            try Edit.writeKey(i, w);
            try w.print(".{s} = false\n", .{pipe.enabled_field});
        }
        if (i.mask.len != 0 or i.opacity != 1 or !i.refine.isNone()) {
            try w.writeAll("mask ");
            try Edit.writeKey(i, w);
            try w.writeAll(" = ");
            try mask_words.write(w, i.mask, i.refine, i.opacity);
            try w.writeByte('\n');
        }
        for (modules.info(i.id()).fields) |fd| {
            try Edit.writeKey(i, w);
            try w.print(".{s} = ", .{fd.name});
            switch (i.params) {
                inline else => |params| pipe.param.write(@TypeOf(params), params, fd.name, w) catch |err| switch (err) {
                    error.WriteFailed => return error.WriteFailed,
                    error.UnknownParameter => unreachable, // the module's own field
                },
            }
            try w.writeByte('\n');
        }
    }
}

fn list(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var dir_buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = switch (try folder(ctx, &dir_buf)) {
        .path => |p| p,
        .failed => |code| return code,
    };
    var names: std.ArrayList([]u8) = .empty;
    defer {
        for (names.items) |n| ctx.gpa.free(n);
        names.deinit(ctx.gpa);
    }
    if (std.Io.Dir.cwd().openDir(ctx.io, path, .{ .iterate = true })) |opened| {
        var dir = opened;
        defer dir.close(ctx.io);
        var it = dir.iterate();
        while (it.next(ctx.io) catch |err| return ctx.fail(.failure, "{f}: cannot list ({t})", .{ cli.text(path), err })) |entry| {
            if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, Preset.extension)) continue;
            const stem = entry.name[0 .. entry.name.len - Preset.extension.len];
            if (!Preset.validName(stem)) continue;
            const copy = try ctx.gpa.dupe(u8, stem);
            errdefer ctx.gpa.free(copy);
            try names.append(ctx.gpa, copy);
        }
    } else |err| switch (err) {
        error.FileNotFound => {},
        else => return ctx.fail(.failure, "{f}: cannot open ({t})", .{ cli.text(path), err }),
    }
    std.mem.sort([]u8, names.items, {}, struct {
        fn less(_: void, a: []u8, b: []u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    }.less);
    if (ctx.json) {
        var jw: std.json.Stringify = .{ .writer = ctx.out };
        try jw.beginObject();
        try jw.objectField("folder");
        try jw.write(cli.text(path));
        try jw.objectField("presets");
        try jw.beginArray();
        for (names.items) |n| try jw.write(n);
        try jw.endArray();
        try jw.endObject();
        try ctx.out.writeByte('\n');
        return .ok;
    }
    if (names.items.len == 0) {
        try ctx.out.print("no presets yet in {f} (bayerz preset save NAME FILE makes one)\n", .{cli.text(path)});
        return .ok;
    }
    for (names.items) |n| try ctx.out.print("{s}\n", .{n});
    return .ok;
}

fn delete(ctx: *const cli.Context, name: []const u8) cli.Error!cli.ExitCode {
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = switch (try fileOf(ctx, &path_buf, name)) {
        .path => |p| p,
        .failed => |code| return code,
    };
    std.Io.Dir.cwd().deleteFile(ctx.io, path) catch |err| switch (err) {
        error.FileNotFound => return ctx.fail(.usage, "preset: no preset '{s}' (bayerz preset list shows them)", .{name}),
        else => return ctx.fail(.failure, "{f}: cannot delete ({t})", .{ cli.text(path), err }),
    };
    if (ctx.json) {
        try std.json.Stringify.value(.{ .deleted = name, .file = cli.text(path) }, .{}, ctx.out);
        try ctx.out.writeByte('\n');
    } else try ctx.out.print("{f}: deleted\n", .{cli.text(path)});
    return .ok;
}

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;
const cli_testing = @import("../testing.zig");
const Fixture = cli_testing.Fixture;
const expectContains = cli_testing.expectContains;

/// `bayerz ARGS` with the presets folder in `dir`.
fn runIn(dir: []const u8, args: []const []const u8) !cli_testing.Run {
    return cli_testing.runWith(.{ .decoder = .in_process, .config_dir = dir }, args);
}

test "preset: save, list, show, apply to several pictures (one step each), delete" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("a.orf", "not read");
    defer f.deinit();
    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "b.orf", .data = "not read" });
    var dir_buf: [256]u8 = undefined;
    const cfg = try cli_testing.sibling(&f, &dir_buf, "cfg");
    var b_buf: [256]u8 = undefined;
    const b = try cli_testing.sibling(&f, &b_buf, "b.orf");
    for ([_][]const []const u8{
        &.{ "edit", f.path, "set", "exposure.ev=0.4" },
        &.{ "edit", f.path, "named-mask", "top", "add", "gradient", "0.5", "0.6", "0.5", "0.2" },
        &.{ "edit", f.path, "mask", "exposure:sky", "add", "mask", "top" },
        &.{ "edit", f.path, "set", "exposure:sky.ev=-1" },
        &.{ "edit", f.path, "off", "exposure:sky" },
        &.{ "edit", b, "set", "exposure:face.ev=0.3" },
    }) |args| {
        var r = try runIn(cfg, args);
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
    }
    {
        var empty = try runIn(cfg, &.{ "preset", "list" });
        defer empty.deinit();
        try expectContains(empty.out.written(), "no presets yet");
        var r = try runIn(cfg, &.{ "preset", "save", "moody", f.path });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "saved 2 instances (exposure, exposure:sky)");
        var again = try runIn(cfg, &.{ "preset", "save", "moody", f.path });
        defer again.deinit();
        try testing.expectEqual(.usage, again.code);
        try expectContains(again.err.written(), "--force replaces it");
        var forced = try runIn(cfg, &.{ "preset", "save", "moody", f.path, "--force" });
        defer forced.deinit();
        try testing.expectEqual(.ok, forced.code);
        var l = try runIn(cfg, &.{ "preset", "list" });
        defer l.deinit();
        try testing.expectEqualStrings("moody\n", l.out.written());
        var sh = try runIn(cfg, &.{ "preset", "show", "moody" });
        defer sh.deinit();
        try testing.expectEqualStrings("named-mask top = add gradient 0.5 0.6 0.5 0.2\nexposure.ev = 0.4\nexposure:sky.enabled = false\nmask exposure:sky = add mask top\nexposure:sky.ev = -1\n", sh.out.written());
    }
    {
        // Applied to b and to a missing file: b changes, the other is reported, exit code its.
        var r = try runIn(cfg, &.{ "preset", "apply", "moody", b, "nope.orf" });
        defer r.deinit();
        try testing.expectEqual(.failure, r.code);
        try expectContains(r.out.written(), "applied moody; 2 to undo");
        try expectContains(r.err.written(), "nope.orf: no such file");
        var g = try runIn(cfg, &.{ "get", b });
        defer g.deinit();
        try testing.expectEqualStrings("named-mask top = add gradient 0.5 0.6 0.5 0.2\nhighlights.method = reconstruct\nexposure:face.ev = 0.3\nexposure.ev = 0.4\nexposure:sky.enabled = false\nmask exposure:sky = add mask top\nexposure:sky.ev = -1\n" ++ agx_lines, g.out.written());
        var u = try runIn(cfg, &.{ "edit", b, "undo" });
        defer u.deinit();
        var after = try runIn(cfg, &.{ "get", b });
        defer after.deinit();
        try testing.expectEqualStrings("highlights.method = reconstruct\nexposure:face.ev = 0.3\n" ++ agx_lines, after.out.written());
    }
    {
        // A preset file given by its path; --json.
        var path_buf: [300]u8 = undefined;
        const path = try std.fmt.bufPrint(&path_buf, "{s}/presets/moody.bzp", .{cfg});
        var r = try runIn(cfg, &.{ "--json", "preset", "apply", path, b });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "{\"preset\":\"moody\",\"applied\":[{");
        try expectContains(r.out.written(), "\"failed\":[]}");
    }
    {
        var only = try runIn(cfg, &.{ "preset", "save", "none", f.path, "--modules", "agx" });
        defer only.deinit();
        try testing.expectEqual(.usage, only.code);
        try expectContains(only.err.written(), "no instances of those modules");
        var d = try runIn(cfg, &.{ "preset", "delete", "moody" });
        defer d.deinit();
        try testing.expectEqual(.ok, d.code);
        var gone = try runIn(cfg, &.{ "preset", "show", "moody" });
        defer gone.deinit();
        try expectContains(gone.err.written(), "no preset 'moody'");
    }
}

test "preset: what is refused says why" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("a.orf", "not read");
    defer f.deinit();
    var dir_buf: [256]u8 = undefined;
    const cfg = try cli_testing.sibling(&f, &dir_buf, "cfg");
    var bad_buf: [256]u8 = undefined;
    const bad = try cli_testing.sibling(&f, &bad_buf, "bad.bzp");
    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "bad.bzp", .data = ".{ .schema = 4, .edit = .{ .instances = .{ .{ .module = .agx, .enabled = false } } } }" });
    const cases = [_]struct { args: []const []const u8, code: cli.ExitCode, says: []const u8 }{
        .{ .args = &.{"preset"}, .code = .usage, .says = "missing list, save" },
        .{ .args = &.{ "preset", "frobnicate" }, .code = .usage, .says = "is not list, save" },
        .{ .args = &.{ "preset", "save", "Bad Name", f.path }, .code = .usage, .says = "is not a name" },
        .{ .args = &.{ "preset", "save", "x", f.path, "--modules", "nope" }, .code = .usage, .says = "is not a module" },
        .{ .args = &.{ "preset", "save", "x", f.path }, .code = .usage, .says = "has no instances to keep" },
        .{ .args = &.{ "preset", "apply", "x" }, .code = .usage, .says = "PRESET FILE..." },
        .{ .args = &.{ "preset", "apply", "missing", f.path }, .code = .usage, .says = "no preset 'missing'" },
        .{ .args = &.{ "preset", "apply", bad, f.path }, .code = .invalid_input, .says = "always on" },
        .{ .args = &.{ "preset", "list", "--force" }, .code = .usage, .says = "--force goes with save" },
        .{ .args = &.{ "preset", "delete", "missing" }, .code = .usage, .says = "no preset 'missing'" },
    };
    for (cases) |c| {
        var r = try runIn(cfg, c.args);
        defer r.deinit();
        try testing.expectEqual(c.code, r.code);
        try expectContains(r.err.written(), c.says);
    }
    // Without a folder (no HOME): said.
    var none = try cli_testing.runCli(&.{ "preset", "list" });
    defer none.deinit();
    try expectContains(none.err.written(), "no folder for presets");
}

/// What `get` prints for AgX at its defaults.
const agx_lines = "agx.white = 6.5\nagx.black = -10\nagx.range_scaling = 0\nagx.contrast = 0\nagx.pivot = 0\nagx.toe = 2.65\nagx.shoulder = 2.54\nagx.pivot_output = 0\nagx.toe_start = 0\nagx.shoulder_start = 0\nagx.target_black = 0\nagx.target_white = 100\nagx.saturation = 0\nagx.brightness = 0\nagx.preserve_hue = 0\n";
