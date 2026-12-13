//! `bayerz edit`: changes a picture's edit in its sidecar: set parameters, remove instances, undo
//! and redo. Every change is one entry of the variant's history; one run saves once, all of its
//! changes or none.

const std = @import("std");
const core = @import("bz_core");
const edit = @import("bz_edit");
const pipe = @import("bz_pipe");
const modules = @import("bz_modules");
const cli = @import("../root.zig");
const sidecars = @import("../sidecar.zig");
const mask_words = @import("../mask_words.zig");
const retouch_words = @import("../retouch_words.zig");
const reading = @import("../reading.zig");
const developing = @import("../developing.zig");
const kernels = @import("bz_kernels");
const Variant = edit.Variant;

/// The `edit` command.
pub const command: cli.commands.Command = .{
    .name = "edit",
    .summary = "change a picture's edit: set parameters, masks, remove or reset instances, paste another's, undo, redo",
    .usage = "FILE [--variant NAME] (set KEY=VALUE... | remove INSTANCE... | reset INSTANCE... | off INSTANCE... | on INSTANCE... | mask INSTANCE [PART...] [SETTING...] | " ++
        "named-mask NAME [PART...] [SETTING...] | rename-mask NAME TO | delete-mask NAME | detach INSTANCE NAME | retouch add SPOT | retouch remove N | pick-white [INSTANCE] X Y [W H] | auto-range | paste OTHER | " ++
        "undo [N] | redo [N])",
    .description = "Changes the edit kept in the picture's sidecar, FILE.bz (created when needed), " ++
        "in its current variant or --variant NAME. Each change is one entry of the history; all " ++
        "the changes of one run are saved together or not at all.\n" ++
        "\n" ++
        "Changes:\n" ++
        "  set KEY=VALUE...\n" ++
        "      Sets a parameter (KEY = VALUE, three words, as get prints it, works too). KEY is " ++
        "module.field or module:instance.field, the instance added when the edit lacks it " ++
        "(bayerz modules --schema lists them). A named instance takes a label the darkroom " ++
        "shows in place of its name: module:instance.label=WORDS (1 to 32 printable characters " ++
        "but quotes and backslashes; empty: none); its key keeps the name.\n" ++
        "  remove INSTANCE...\n" ++
        "      Takes out module:instance, or a module's unnamed one (a module that runs once goes " ++
        "back to its defaults). remove named-mask:NAME takes out a named mask no instance uses.\n" ++
        "  reset INSTANCE...\n" ++
        "      Puts an instance's values back to its module's defaults; it stays where it is, on " ++
        "or off, with its mask. The picture's own white balance and exposure go back to the " ++
        "camera's (as shot, and the camera's own exposure).\n" ++
        "  off INSTANCE... / on INSTANCE...\n" ++
        "      Switches an instance off: it keeps its values and does nothing until on (the same " ++
        "as set INSTANCE.enabled=false or true; set module:*.enabled=false switches every " ++
        "instance of a module that can be, as one change). Always on: the demosaic, AgX, and the " ++
        "picture's own white balance and exposure (their unnamed instances); hot pixels, the " ++
        "highlights and capture sharpening are on until switched off (the highlights off: " ++
        "clipped light keeps the colour the white balance gives it).\n" ++
        "  mask INSTANCE [PART...] [SETTING...]\n" ++
        "      Gives an instance a mask, replacing the one it had (the instance is added when the " ++
        "edit lacks it, and the output says so). No parts: the whole picture.\n" ++
        "  named-mask NAME [PART...] [SETTING...]\n" ++
        "      Defines a mask any instance may use (no opacity). It reads the picture before any " ++
        "exposure, so it is the same zone wherever it is used.\n" ++
        "  rename-mask NAME TO\n" ++
        "      Renames a named mask; the instances using it follow.\n" ++
        "  delete-mask NAME\n" ++
        "      Takes out a named mask; each instance using it first gets a copy of its own (NAME_2, " ++
        "NAME_3, …), so the picture does not change.\n" ++
        "  detach INSTANCE NAME\n" ++
        "      Gives an instance a copy of named mask NAME of its own (NAME_2, …) in place of NAME: " ++
        "the picture does not change, and later changes to NAME no longer reach it.\n" ++
        "  retouch add SPOT / retouch remove N\n" ++
        "      Covers something small (sensor dust, a twig, a trail in the sky) with the picture " ++
        "from nearby, or takes spot N (from 1, as get lists them) away. SPOT is a shape then its " ++
        "settings: circle X Y R, or path X Y [in DX DY] [out DX DY] X Y ... (a closed path " ++
        "through three points or more); then from DX DY (where its picture comes from: left out, " ++
        "the best place nearby is read from the RAW file), soft S (how far it fades out, 0.002 " ++
        "of the longer side by default), heal (the default: the source's texture, the light and " ++
        "colour around the spot) or clone (the source as it is), opacity O. Positions are " ++
        "fractions of the picture as the sensor recorded it, before it is turned upright and the " ++
        "lens corrected (bayerz info prints the orientation): dust lies at the same place on every " ++
        "photo of a shoot, so spots pasted to another photo land on it.\n" ++
        "  pick-white [INSTANCE] X Y [W H]\n" ++
        "      Balances the picture for the light of something that should be neutral: the area " ++
        "of the upright picture at X Y, W wide and H high (fractions, as for shapes; a point by " ++
        "default), is read from the RAW file and its colour taken as grey. Sets the temperature " ++
        "and tint of INSTANCE (white_balance by default), which makes it custom.\n" ++
        "  auto-range\n" ++
        "      Sets AgX's white and black exposure to hold the picture's light: the picture is " ++
        "developed at half size with its edit so far (exposure and white balance in) and read: " ++
        "its brightest light but for a few highlights lands near white and its darkest but for a " ++
        "few shadows near black, on AgX's curve as the edit has it.\n" ++
        "  paste OTHER\n" ++
        "      The edit becomes the one of picture OTHER (its current variant; unedited when it has " ++
        "no sidecar), all of it, as one change: the darkroom's Ctrl+Shift+C and Ctrl+Shift+V. " ++
        "Nothing changes when it is that edit already.\n" ++
        "  undo [N] / redo [N]\n" ++
        "      undo takes back the last N changes (1 by default), redo brings back what was " ++
        "undone; a new change drops what is left to redo. A change made to the sidecar by hand " ++
        "is kept in the history and undone like any other.\n" ++
        "\n" ++
        "Mask parts, combined in order, each starting with add, intersect or subtract (a first " ++
        "part that intersects or subtracts starts from the whole picture):\n" ++
        "  CHANNEL P0 P1 P2 P3 [invert]\n" ++
        "      A range: no effect up to P0, rising to full at P1, full to P2, none from P3.\n" ++
        "  gradient X1 Y1 X2 Y2\n" ++
        "      No effect at the first point, full at the second and beyond (a graduated filter " ++
        "darkening the sky: add gradient 0.5 0.6 0.5 0.2).\n" ++
        "  ellipse X Y RX RY [angle DEGREES] [soft S]\n" ++
        "      Full inside, fading out over S times the radii (0.5 by default; angle clockwise).\n" ++
        "  mask NAME\n" ++
        "      A named mask.\n" ++
        "Shapes lie on the upright picture: positions as fractions of its width and height (0 0 " ++
        "top left, 1 1 bottom right), sizes as fractions of its longer side.\n" ++
        "\n" ++
        "Channels:\n" ++
        "  luminance, red, green, blue\n" ++
        "      Read as light as they look in the finished picture: 0 black, about 53 a mid grey, " ++
        "66 a stop brighter, 100 white (shadows: luminance 0 0 25 35; highlights: luminance 65 " ++
        "75 100 100).\n" ++
        "  hue\n" ++
        "      In degrees: red about 30, yellow 110, green 140, cyan 195, blue 265, magenta 330; " ++
        "past 360 to wrap (340 350 400 410: magenta to red).\n" ++
        "  chroma\n" ++
        "      0-100, how saturated. Greys under 6 have no hue: a hue range leaves them out.\n" ++
        "\n" ++
        "Mask settings:\n" ++
        "  feather R\n" ++
        "      Edges that follow the picture's, over R pixels (0 to 500; 10 to 40 keep a hue or " ++
        "narrow range from looking speckled).\n" ++
        "  blur R\n" ++
        "      Blurs the mask over R pixels (0 to 500).\n" ++
        "  contrast C\n" ++
        "      -1 flatter to 1 firmer.\n" ++
        "  opacity O\n" ++
        "      0 to 1.\n" ++
        "\n" ++
        "bayerz get prints masks in the same words.",
    .run = run,
};

const Action = enum { set, remove, reset, off, on, mask, @"named-mask", @"rename-mask", @"delete-mask", detach, retouch, @"pick-white", @"auto-range", paste, undo, redo };

/// Most operands of one run.
const max_operands = 256;

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var positional: [max_operands + 2][]const u8 = undefined;
    var count: usize = 0;
    var variant_name: ?[]const u8 = null;
    var k: usize = 0;
    while (k < ctx.args.len) : (k += 1) {
        const arg = ctx.args[k];
        if (std.mem.eql(u8, arg, "--variant")) {
            k += 1;
            if (k == ctx.args.len) return ctx.fail(.usage, "edit: --variant needs a value", .{});
            variant_name = ctx.args[k];
        } else if (std.mem.startsWith(u8, arg, "--") or (arg.len > 1 and arg[0] == '-' and !std.ascii.isDigit(arg[1]) and arg[1] != '.')) {
            return ctx.fail(.usage, "edit: unknown option '{f}'", .{cli.text(arg)});
        } else {
            if (count == positional.len) return ctx.fail(.usage, "edit: {d} changes at most in one run", .{max_operands});
            positional[count] = arg;
            count += 1;
        }
    }
    if (count == 0) return ctx.fail(.usage, "edit: missing FILE", .{});
    if (count == 1) return ctx.fail(.usage, "edit: missing set, remove, reset, off, on, mask, named-mask, rename-mask, delete-mask, detach, retouch, pick-white, auto-range, paste, undo or redo", .{});
    const file = positional[0];
    const action = std.meta.stringToEnum(Action, positional[1]) orelse
        return ctx.fail(.usage, "edit: '{f}' is not set, remove, reset, off, on, mask, named-mask, rename-mask, delete-mask, detach, retouch, pick-white, auto-range, paste, undo or redo", .{cli.text(positional[1])});
    const operands = positional[2..count];

    var steps: usize = 1;
    switch (action) {
        .set, .remove, .reset, .off, .on => if (operands.len == 0)
            return ctx.fail(.usage, "edit {t}: missing {s}", .{ action, if (action == .set) "KEY=VALUE" else "INSTANCE" }),
        .mask, .@"named-mask" => if (operands.len == 0)
            return ctx.fail(.usage, "edit {t}: missing {s}", .{ action, if (action == .mask) "INSTANCE" else "NAME" }),
        .@"rename-mask" => if (operands.len != 2) return ctx.fail(.usage, "edit rename-mask: NAME and TO", .{}),
        .@"delete-mask" => if (operands.len != 1) return ctx.fail(.usage, "edit delete-mask: one NAME", .{}),
        .detach => if (operands.len != 2) return ctx.fail(.usage, "edit detach: INSTANCE and NAME", .{}),
        .retouch => {
            const ok = operands.len >= 2 and (std.mem.eql(u8, operands[0], "add") or (std.mem.eql(u8, operands[0], "remove") and operands.len == 2));
            if (!ok) return ctx.fail(.usage, "edit retouch: add SPOT, or remove N", .{});
        },
        .@"pick-white" => {},
        .@"auto-range" => if (operands.len != 0) return ctx.fail(.usage, "edit auto-range: takes nothing more", .{}),
        .paste => if (operands.len != 1) return ctx.fail(.usage, "edit paste: one picture to take the edit of", .{}),
        .undo, .redo => {
            if (operands.len > 1) return ctx.fail(.usage, "edit {t}: takes one number at most", .{action});
            if (operands.len == 1) steps = std.fmt.parseInt(u16, operands[0], 10) catch 0;
            if (steps == 0 or steps > Variant.max_history)
                return ctx.fail(.usage, "edit {t}: '{f}' is not a count of 1 to {d}", .{ action, cli.text(operands[0]), Variant.max_history });
        },
    }

    var pasted: ?edit.Variant.Op = null;
    defer if (pasted) |p| ctx.gpa.free(p.paste.from);
    var source: ?sidecars.Opened = null;
    defer if (source) |*o| o.deinit(ctx.gpa);
    if (action == .paste) {
        source = switch (try sidecars.open(ctx, operands[0])) {
            .opened => |o| o,
            .failed => |code| return code,
        };
        const sc = &source.?.sidecar;
        var buf: [Variant.max_from]u8 = undefined;
        const from = try ctx.gpa.dupe(u8, Variant.fromLabel(&buf, operands[0]));
        pasted = .{ .paste = .{ .from = from, .edit = sc.variants.items[sc.current].variant.edit } };
    }

    var opened = switch (try sidecars.open(ctx, file)) {
        .opened => |o| o,
        .failed => |code| return code,
    };
    defer opened.deinit(ctx.gpa);
    const s = &opened.sidecar;
    const index = switch (try sidecars.pick(ctx, "edit", s, variant_name)) {
        .index => |i| i,
        .failed => |code| return code,
    };
    const name = s.variants.items[index].name;
    const v = &s.variants.items[index].variant;
    const now = std.Io.Clock.real.now(ctx.io).toSeconds();

    // Read where the edit shows the picture: through its lens corrections.
    var picked: ?Picked = null;
    if (action == .@"pick-white") picked = switch (try pick(ctx, file, operands, modules.lens.useOf(&v.edit))) {
        .picked => |p| p,
        .failed => |code| return code,
    };

    // An instance `mask` added (it did not exist): said, so a typo in its name shows.
    var new_instance: ?[]const u8 = null;
    // A paste of the edit it has: nothing saved.
    var already = false;
    // What auto-range read.
    var ranged: ?Range = null;
    // What was changed, for the report: the `set` texts and the keys removed.
    var done: std.ArrayList([]u8) = .empty;
    defer {
        for (done.items) |d| ctx.gpa.free(d);
        done.deinit(ctx.gpa);
    }
    switch (action) {
        .set => {
            var n: usize = 0;
            while (n < operands.len) : (n += 1) {
                const arg = operands[n];
                var key: []const u8 = undefined;
                var value: []const u8 = undefined;
                if (n + 2 < operands.len and std.mem.eql(u8, operands[n + 1], "=") and std.mem.indexOfScalar(u8, arg, '=') == null) {
                    key = arg;
                    value = operands[n + 2];
                    n += 2;
                } else if (std.mem.indexOfScalar(u8, arg, '=')) |eq| {
                    key = arg[0..eq];
                    value = arg[eq + 1 ..];
                } else return ctx.fail(.usage, "edit set: '{f}' is not KEY=VALUE", .{cli.text(arg)});
                var why: core.Diagnostic = .{ .reason = "invalid" };
                const text = modules.Edit.normalize(ctx.gpa, key, value, &why) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => return ctx.fail(.usage, "edit set {f}={f}: {s}", .{ cli.text(key), cli.text(value), why.reason }),
                };
                {
                    errdefer ctx.gpa.free(text);
                    v.apply(ctx.gpa, .{ .set = text }, now, &why) catch |err| switch (err) {
                        error.OutOfMemory => return error.OutOfMemory,
                        else => {
                            // A reported failure returns a code: `errdefer` frees only when the report fails.
                            const code = try ctx.fail(.usage, "edit set {f}={f}: {s}", .{ cli.text(key), cli.text(value), why.reason });
                            ctx.gpa.free(text);
                            return code;
                        },
                    };
                    try done.append(ctx.gpa, text);
                }
            }
        },
        .off, .on => for (operands) |key| {
            var why: core.Diagnostic = .{ .reason = "invalid" };
            const parsed_key = modules.Edit.parseKey(key, &why) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return ctx.fail(.usage, "edit {t} {f}: {s}", .{ action, cli.text(key), why.reason }),
            };
            if (parsed_key.field.len != 0) return ctx.fail(.usage, "edit {t} {f}: key names a parameter, not an instance", .{ action, cli.text(key) });
            if (modules.info(parsed_key.module).fixed(parsed_key.instance)) return ctx.fail(.usage, "edit {t} {f}: always on", .{ action, cli.text(key) });
            // Only an instance the edit has, so a typo adds none; but a module's own (unnamed)
            // instance is there without the edit having it (`on denoise`, `off capture_sharpening`).
            const adds = !modules.info(parsed_key.module).repeatable or parsed_key.instance.len == 0;
            if (!adds and v.edit.find(parsed_key.module, parsed_key.instance) == null)
                return ctx.fail(.usage, "edit {t} {f}: the edit has no such instance", .{ action, cli.text(key) });
            const text = try std.fmt.allocPrint(ctx.gpa, "{s}.{s}={s}", .{ key, pipe.enabled_field, if (action == .on) "true" else "false" });
            errdefer ctx.gpa.free(text);
            v.apply(ctx.gpa, .{ .set = text }, now, &why) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {
                    // A reported failure returns a code: `errdefer` frees only when the report fails.
                    const code = try ctx.fail(.usage, "edit {t} {f}: {s}", .{ action, cli.text(key), why.reason });
                    ctx.gpa.free(text);
                    return code;
                },
            };
            try done.append(ctx.gpa, text);
        },
        .remove, .reset => for (operands) |key| {
            var why: core.Diagnostic = .{ .reason = "invalid" };
            const op: Variant.Op = if (action == .remove) .{ .remove = key } else .{ .reset = key };
            v.apply(ctx.gpa, op, now, &why) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return ctx.fail(.usage, "edit {t} {f}: {s}", .{ action, cli.text(key), why.reason }),
            };
            const copy = try ctx.gpa.dupe(u8, key);
            errdefer ctx.gpa.free(copy);
            try done.append(ctx.gpa, copy);
        },
        .mask, .@"named-mask" => {
            const target = operands[0];
            const rest = if (operands.len > 1 and std.mem.eql(u8, operands[1], "=")) operands[2..] else operands[1..];
            // A mask quoted as one argument reads like its words given one by one.
            var words: std.ArrayList([]const u8) = .empty;
            defer words.deinit(ctx.gpa);
            for (rest) |arg| {
                var it = std.mem.tokenizeAny(u8, arg, " \t\n");
                while (it.next()) |word| try words.append(ctx.gpa, word);
            }
            var why: core.Diagnostic = .{ .reason = "invalid" };
            const kind: mask_words.Kind = if (action == .mask) .instance else .named;
            const parsed = mask_words.parse(ctx.gpa, words.items, kind, &why) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                error.InvalidMask => return ctx.fail(.usage, "edit {t} {f}: {s}", .{ action, cli.text(target), why.reason }),
            };
            defer parsed.deinit(ctx.gpa);
            var added = false;
            if (action == .mask) {
                const parsed_key = modules.Edit.parseKey(target, null) catch null;
                if (parsed_key) |key| added = key.field.len == 0 and v.edit.find(key.module, key.instance) == null;
            }
            const op: Variant.Op = if (action == .mask)
                .{ .mask = .{ .instance = target, .components = parsed.components, .refine = parsed.refine, .opacity = parsed.opacity } }
            else
                .{ .named_mask = .{ .name = target, .components = parsed.components, .refine = parsed.refine } };
            v.apply(ctx.gpa, op, now, &why) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return ctx.fail(.usage, "edit {t} {f}: {s}", .{ action, cli.text(target), why.reason }),
            };
            var w: std.Io.Writer.Allocating = .init(ctx.gpa);
            defer w.deinit();
            w.writer.print("{t} {s} = ", .{ action, target }) catch return error.OutOfMemory;
            mask_words.write(&w.writer, parsed.components, parsed.refine, if (action == .mask) parsed.opacity else null) catch return error.OutOfMemory;
            if (parsed.components.len == 0 and parsed.refine.isNone() and parsed.opacity == 1)
                w.writer.writeAll("(the whole picture)") catch return error.OutOfMemory;
            if (added) new_instance = target;
            const text = w.toOwnedSlice() catch return error.OutOfMemory;
            errdefer ctx.gpa.free(text);
            try done.append(ctx.gpa, text);
        },
        .@"rename-mask", .@"delete-mask", .detach => {
            var why: core.Diagnostic = .{ .reason = "invalid" };
            const target = operands[0];
            // The instances using the mask, for the report (each keeps a copy when deleted).
            var users: std.ArrayList([]u8) = .empty;
            defer {
                for (users.items) |u| ctx.gpa.free(u);
                users.deinit(ctx.gpa);
            }
            if (action == .@"delete-mask") for (v.edit.instances.items) |i| for (i.mask) |c| {
                if (c.source == .named and std.mem.eql(u8, c.source.named, target)) {
                    var kw: std.Io.Writer.Allocating = .init(ctx.gpa);
                    defer kw.deinit();
                    modules.Edit.writeKey(i, &kw.writer) catch return error.OutOfMemory;
                    try users.append(ctx.gpa, kw.toOwnedSlice() catch return error.OutOfMemory);
                    break;
                }
            };
            const op: Variant.Op = switch (action) {
                .@"rename-mask" => .{ .rename_mask = .{ .name = target, .to = operands[1] } },
                .@"delete-mask" => .{ .delete_mask = target },
                else => .{ .detach_mask = .{ .instance = target, .name = operands[1] } },
            };
            v.apply(ctx.gpa, op, now, &why) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return ctx.fail(.usage, "edit {t} {f}: {s}", .{ action, cli.text(target), why.reason }),
            };
            var w: std.Io.Writer.Allocating = .init(ctx.gpa);
            defer w.deinit();
            switch (action) {
                .@"rename-mask" => w.writer.print("renamed mask {s} to {s}", .{ target, operands[1] }) catch return error.OutOfMemory,
                .@"delete-mask" => w.writer.print("deleted mask {s}", .{target}) catch return error.OutOfMemory,
                else => w.writer.print("{s} uses {s}, a copy of {s}", .{ target, ownCopy(&v.edit, target), operands[1] }) catch return error.OutOfMemory,
            }
            {
                const text = w.toOwnedSlice() catch return error.OutOfMemory;
                errdefer ctx.gpa.free(text);
                try done.append(ctx.gpa, text);
            }
            // One line each: the copies a deletion left.
            for (users.items) |u| {
                const text = try std.fmt.allocPrint(ctx.gpa, "{s} keeps a copy, {s}", .{ u, ownCopy(&v.edit, u) });
                errdefer ctx.gpa.free(text);
                try done.append(ctx.gpa, text);
            }
        },
        .retouch => {
            var why: core.Diagnostic = .{ .reason = "invalid" };
            const count_now: usize = if (v.edit.find(.retouch, "")) |i| i.spots.len else 0;
            if (std.mem.eql(u8, operands[0], "remove")) {
                const n = std.fmt.parseInt(u16, operands[1], 10) catch 0;
                if (n == 0 or n > count_now) return ctx.fail(.usage, "edit retouch remove: '{f}' is not a spot of the edit (it has {d})", .{ cli.text(operands[1]), count_now });
                v.apply(ctx.gpa, .{ .spot = .{ .index = n - 1, .spot = null } }, now, &why) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => return ctx.fail(.usage, "edit retouch remove: {s}", .{why.reason}),
                };
                const text = try std.fmt.allocPrint(ctx.gpa, "removed spot {d}", .{n});
                errdefer ctx.gpa.free(text);
                try done.append(ctx.gpa, text);
            } else {
                // A spot quoted as one argument reads like its words given one by one.
                var words: std.ArrayList([]const u8) = .empty;
                defer words.deinit(ctx.gpa);
                for (operands[1..]) |arg| {
                    var it = std.mem.tokenizeAny(u8, arg, " \t\n");
                    while (it.next()) |word| try words.append(ctx.gpa, word);
                }
                var parsed = retouch_words.parse(ctx.gpa, words.items, &why) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    error.InvalidSpot => return ctx.fail(.usage, "edit retouch add: {s}", .{why.reason}),
                };
                defer parsed.deinit(ctx.gpa);
                if (!parsed.from) {
                    parsed.spot.source = switch (try findSource(ctx, file, &v.edit, parsed.spot)) {
                        .source => |d| d,
                        .failed => |code| return code,
                    };
                }
                v.apply(ctx.gpa, .{ .spot = .{ .index = @intCast(count_now), .spot = parsed.spot } }, now, &why) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => return ctx.fail(.usage, "edit retouch add: {s}", .{why.reason}),
                };
                var w: std.Io.Writer.Allocating = .init(ctx.gpa);
                defer w.deinit();
                w.writer.print("retouch spot {d} = ", .{count_now + 1}) catch return error.OutOfMemory;
                retouch_words.write(&w.writer, parsed.spot) catch return error.OutOfMemory;
                if (!parsed.from) w.writer.writeAll(" (source found)") catch return error.OutOfMemory;
                const text = w.toOwnedSlice() catch return error.OutOfMemory;
                errdefer ctx.gpa.free(text);
                try done.append(ctx.gpa, text);
            }
        },
        .@"pick-white" => {
            const p = picked.?;
            var buf: [2][96]u8 = undefined;
            const texts = [2][]const u8{
                std.fmt.bufPrint(&buf[0], "{s}.temperature={d}", .{ p.instance, p.kelvin }) catch unreachable,
                std.fmt.bufPrint(&buf[1], "{s}.tint={d}", .{ p.instance, p.tint }) catch unreachable,
            };
            for (texts) |t| {
                const eq = std.mem.indexOfScalar(u8, t, '=').?;
                var why: core.Diagnostic = .{ .reason = "invalid" };
                const text = modules.Edit.normalize(ctx.gpa, t[0..eq], t[eq + 1 ..], &why) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => return ctx.fail(.usage, "edit pick-white {f}: {s}", .{ cli.text(p.instance), why.reason }),
                };
                errdefer ctx.gpa.free(text);
                v.apply(ctx.gpa, .{ .set = text }, now, &why) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => {
                        // A reported failure returns a code: `errdefer` frees only when the report fails.
                        const code = try ctx.fail(.usage, "edit pick-white {f}: {s}", .{ cli.text(p.instance), why.reason });
                        ctx.gpa.free(text);
                        return code;
                    },
                };
                try done.append(ctx.gpa, text);
            }
        },
        .@"auto-range" => {
            const r = switch (try autoRange(ctx, file, &v.edit)) {
                .range => |r| r,
                .failed => |code| return code,
            };
            ranged = r;
            var buf: [2][64]u8 = undefined;
            const texts = [2][]const u8{
                std.fmt.bufPrint(&buf[0], "agx.white={d}", .{r.white}) catch unreachable,
                std.fmt.bufPrint(&buf[1], "agx.black={d}", .{r.black}) catch unreachable,
            };
            for (texts) |t| {
                const eq = std.mem.indexOfScalar(u8, t, '=').?;
                var why: core.Diagnostic = .{ .reason = "invalid" };
                const text = modules.Edit.normalize(ctx.gpa, t[0..eq], t[eq + 1 ..], &why) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => return ctx.fail(.failure, "edit auto-range: {s}", .{why.reason}),
                };
                errdefer ctx.gpa.free(text);
                v.apply(ctx.gpa, .{ .set = text }, now, &why) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => {
                        // A reported failure returns a code: `errdefer` frees only when the report fails.
                        const code = try ctx.fail(.failure, "edit auto-range: {s}", .{why.reason});
                        ctx.gpa.free(text);
                        return code;
                    },
                };
                try done.append(ctx.gpa, text);
            }
        },
        .paste => {
            const p = pasted.?.paste;
            if (try Variant.same(ctx.gpa, &v.edit, &p.edit)) {
                already = true;
            } else {
                var why: core.Diagnostic = .{ .reason = "invalid" };
                v.apply(ctx.gpa, pasted.?, now, &why) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => return ctx.fail(.invalid_input, "edit paste {f}: {s}", .{ cli.text(operands[0]), why.reason }),
                };
                const n = p.edit.instances.items.len;
                const text = try std.fmt.allocPrint(ctx.gpa, "pasted the edit of {s} ({d} instance{s})", .{ p.from, n, plural(n) });
                errdefer ctx.gpa.free(text);
                try done.append(ctx.gpa, text);
            }
        },
        .undo => {
            const can = try v.undoable(ctx.gpa);
            v.undo(ctx.gpa, steps, now) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return nothing(ctx, action, opened.path, name, can),
            };
        },
        .redo => {
            const can = try v.redoable(ctx.gpa);
            v.redo(ctx.gpa, steps) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return nothing(ctx, action, opened.path, name, can),
            };
        },
    }
    if (!already) if (try sidecars.save(ctx, opened.path, s)) |code| return code;

    const undo_left = try v.undoable(ctx.gpa);
    const redo_left = try v.redoable(ctx.gpa);
    if (ctx.json) {
        var jw: std.json.Stringify = .{ .writer = ctx.out };
        try jw.beginObject();
        try jw.objectField("sidecar");
        try jw.write(cli.text(opened.path));
        try jw.objectField("variant");
        try jw.write(name);
        try jw.objectField("action");
        try jw.write(@tagName(action));
        if (ranged) |r| {
            try jw.objectField("range");
            try jw.beginObject();
            try jw.objectField("white");
            try jw.write(r.white);
            try jw.objectField("black");
            try jw.write(r.black);
            try jw.endObject();
        }
        if (picked) |p| {
            try jw.objectField("picked");
            try jw.beginObject();
            try jw.objectField("temperature");
            try jw.write(p.kelvin);
            try jw.objectField("tint");
            try jw.write(p.tint);
            try jw.objectField("clamped");
            try jw.write(p.clamped);
            try jw.endObject();
        }
        switch (action) {
            .set, .remove, .reset, .off, .on, .mask, .@"named-mask", .@"rename-mask", .@"delete-mask", .detach, .retouch, .@"pick-white", .@"auto-range", .paste => {
                try jw.objectField("changes");
                try jw.beginArray();
                for (done.items) |d| try jw.write(cli.text(d));
                try jw.endArray();
            },
            .undo, .redo => {
                try jw.objectField("steps");
                try jw.write(steps);
            },
        }
        if (already) {
            try jw.objectField("unchanged");
            try jw.write(true);
        }
        if (new_instance) |n| {
            try jw.objectField("added");
            try jw.write(cli.text(n));
        }
        try jw.objectField("undo");
        try jw.write(undo_left);
        try jw.objectField("redo");
        try jw.write(redo_left);
        try jw.endObject();
        try ctx.out.writeByte('\n');
        return .ok;
    }
    if (ranged) |r| try ctx.out.print("read a range of {d} EV over a mid grey to {d} under it\n", .{ r.white, -r.black });
    if (picked) |p| {
        try ctx.out.print("picked a light of {d} K, tint {d}", .{ p.kelvin, p.tint });
        if (p.clamped) try ctx.out.writeAll(" (beyond the sliders' range: brought within it)");
        try ctx.out.writeByte('\n');
    }
    for (done.items) |d| switch (action) {
        .set, .off, .on, .@"pick-white", .@"auto-range" => {
            const eq = std.mem.indexOfScalar(u8, d, '=').?;
            try ctx.out.print("{s} = {s}\n", .{ d[0..eq], d[eq + 1 ..] });
        },
        .remove => try ctx.out.print("removed {f}\n", .{cli.text(d)}),
        .reset => {
            const own = if (modules.Edit.parseKey(d, null)) |key| key.instance.len == 0 and modules.info(key.module).presence == .main else |_| false;
            try ctx.out.print("reset {f} to {s}\n", .{ cli.text(d), if (own) "the camera's" else "its defaults" });
        },
        .mask, .@"named-mask", .@"rename-mask", .@"delete-mask", .detach, .retouch, .paste => try ctx.out.print("{f}\n", .{cli.text(d)}),
        .undo, .redo => unreachable,
    };
    if (new_instance) |n| try ctx.out.print("{f} is a new instance: its values are the defaults\n", .{cli.text(n)});
    if (already) try ctx.out.print("the edit of {f} already\n", .{cli.text(operands[0])});
    try ctx.out.print("{f} ({s}): ", .{ cli.text(opened.path), name });
    switch (action) {
        .set, .remove, .reset, .off, .on, .mask, .@"named-mask", .@"rename-mask", .@"delete-mask", .detach, .retouch, .@"pick-white", .@"auto-range" => try ctx.out.writeAll("saved"),
        .paste => try ctx.out.writeAll(if (already) "nothing changed" else "saved"),
        .undo => try ctx.out.print("undid {d} change{s}", .{ steps, plural(steps) }),
        .redo => try ctx.out.print("redid {d} change{s}", .{ steps, plural(steps) }),
    }
    try ctx.out.print("; {d} to undo, {d} to redo\n", .{ undo_left, redo_left });
    return .ok;
}

/// The named mask instance `key` of `e` uses (its first), for a report.
fn ownCopy(e: *const modules.Edit, key: []const u8) []const u8 {
    const k = modules.Edit.parseKey(key, null) catch return "?";
    const i = e.find(k.module, k.instance) orelse return "?";
    for (i.mask) |c| if (c.source == .named) return c.source.named;
    return "?";
}

/// What `pick-white` read: the instance to set, and the light found.
const Picked = struct {
    instance: []const u8,
    /// Rounded to a kelvin and a tenth of tint, within the sliders' ranges.
    kelvin: f32,
    tint: f32,
    /// Whether the light was beyond the ranges.
    clamped: bool,
};

fn pick(ctx: *const cli.Context, file: []const u8, operands: []const []const u8, use: kernels.lens.Use) cli.Error!union(enum) { picked: Picked, failed: cli.ExitCode } {
    var rest = operands;
    var instance: []const u8 = "white_balance";
    if (rest.len != 0 and pipe.param.parseNumber(rest[0]) == null) {
        instance = rest[0];
        rest = rest[1..];
        var why: core.Diagnostic = .{ .reason = "invalid" };
        const key = modules.Edit.parseKey(instance, &why) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return .{ .failed = try ctx.fail(.usage, "edit pick-white {f}: {s}", .{ cli.text(instance), why.reason }) },
        };
        if (key.module != .white_balance or key.field.len != 0)
            return .{ .failed = try ctx.fail(.usage, "edit pick-white {f}: not a white_balance instance", .{cli.text(instance)}) };
    }
    if (rest.len != 2 and rest.len != 4)
        return .{ .failed = try ctx.fail(.usage, "edit pick-white: X Y or X Y W H, as fractions of the picture", .{}) };
    var n: [4]f64 = undefined;
    for (rest, 0..) |t, i| {
        const v = pipe.param.parseNumber(t) orelse
            return .{ .failed = try ctx.fail(.usage, "edit pick-white: '{f}' is not a number", .{cli.text(t)}) };
        n[i] = v;
    }
    const wp = kernels.white_point;
    const area: [4]f64 = if (rest.len == 4) n else wp.pointArea(n[0], n[1]);
    if (!(area[0] >= 0 and area[1] >= 0 and area[2] > 0 and area[3] > 0 and area[0] + area[2] <= 1 + 1e-9 and area[1] + area[3] <= 1 + 1e-9))
        return .{ .failed = try ctx.fail(.usage, "edit pick-white: the area is not within the picture (0 to 1)", .{}) };

    const handle = std.Io.Dir.cwd().openFile(ctx.io, file, .{}) catch |err| switch (err) {
        error.FileNotFound => return .{ .failed = try ctx.fail(.failure, "{f}: no such file", .{cli.text(file)}) },
        else => return .{ .failed = try ctx.fail(.failure, "{f}: cannot open ({t})", .{ cli.text(file), err }) },
    };
    defer handle.close(ctx.io);
    var why: reading.Report = .{};
    var decoded = reading.decode(ctx, handle, &why) catch |err| return .{ .failed = try reading.fail(ctx, file, err, why.diagnostic) };
    defer decoded.deinit(ctx.gpa);
    const tt = wp.pickedLight(decoded.image, area, use) catch |err| return .{ .failed = switch (err) {
        error.Outside => try ctx.fail(.usage, "edit pick-white: the area is not within the picture (0 to 1)", .{}),
        error.Unreadable => try ctx.fail(.failure, "edit pick-white: nothing to read there (clipped, or too dark)", .{}),
        error.NoCalibration => try ctx.fail(.unsupported, "{f}: no colour matrix for this camera", .{cli.text(file)}),
        error.NoLight => try ctx.fail(.failure, "edit pick-white: that colour is no light", .{}),
    } };
    const p = modules.white_balance.pickedOf(tt.kelvin, tt.tint);
    return .{ .picked = .{ .instance = instance, .kelvin = p.temperature, .tint = p.tint, .clamped = p.clamped } };
}

/// What `auto-range` read: AgX's white and black exposure, as the parameters take them.
const Range = struct { white: f32, black: f32 };

/// The range of `file` developed with `e`.
fn autoRange(ctx: *const cli.Context, file: []const u8, e: *const modules.Edit) cli.Error!union(enum) { range: Range, failed: cli.ExitCode } {
    const handle = std.Io.Dir.cwd().openFile(ctx.io, file, .{}) catch |err| switch (err) {
        error.FileNotFound => return .{ .failed = try ctx.fail(.failure, "{f}: no such file", .{cli.text(file)}) },
        else => return .{ .failed = try ctx.fail(.failure, "{f}: cannot open ({t})", .{ cli.text(file), err }) },
    };
    defer handle.close(ctx.io);
    var why: reading.Report = .{};
    var decoded = reading.decode(ctx, handle, &why) catch |err| return .{ .failed = try reading.fail(ctx, file, err, why.diagnostic) };
    defer decoded.deinit(ctx.gpa);
    var plan = try modules.plan.make(ctx.gpa, e);
    defer plan.deinit();
    const r = kernels.develop.autoRange(ctx.gpa, ctx.io, decoded.image, plan.options) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return .{ .failed = try developing.failure(ctx, file, err) },
    };
    const p = modules.agx.rangeOf(r);
    return .{ .range = .{ .white = p.white, .black = p.black } };
}

/// Where `spot` best takes its picture from, read from `file` developed by edit `e` up to its
/// retouching (the spots it has covered).
fn findSource(ctx: *const cli.Context, file: []const u8, e: *const modules.Edit, spot: pipe.retouch.Spot) cli.Error!union(enum) { source: [2]f32, failed: cli.ExitCode } {
    const handle = std.Io.Dir.cwd().openFile(ctx.io, file, .{}) catch |err| switch (err) {
        error.FileNotFound => return .{ .failed = try ctx.fail(.failure, "{f}: no such file", .{cli.text(file)}) },
        else => return .{ .failed = try ctx.fail(.failure, "{f}: cannot open ({t})", .{ cli.text(file), err }) },
    };
    defer handle.close(ctx.io);
    var why: reading.Report = .{};
    var decoded = reading.decode(ctx, handle, &why) catch |err| return .{ .failed = try reading.fail(ctx, file, err, why.diagnostic) };
    defer decoded.deinit(ctx.gpa);
    var plan = try modules.plan.make(ctx.gpa, e);
    defer plan.deinit();
    var arena: std.heap.ArenaAllocator = .init(ctx.gpa);
    defer arena.deinit();
    const ks = try modules.plan.kernelSpots(arena.allocator(), &.{spot});
    const found = kernels.develop.findSource(ctx.gpa, ctx.io, decoded.image, plan.options.making(), ks[0]) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return .{ .failed = try developing.failure(ctx, file, err) },
    };
    const d = found orelse return .{ .failed = try ctx.fail(.failure, "edit retouch add: no place nearby to take its picture from: give from DX DY", .{}) };
    // Rounded as the sidecar keeps it.
    return .{ .source = .{ @round(d[0] * 1e6) / 1e6, @round(d[1] * 1e6) / 1e6 } };
}

fn nothing(ctx: *const cli.Context, action: Action, path: []const u8, name: []const u8, can: usize) cli.Error!cli.ExitCode {
    if (can == 0) return ctx.fail(.failure, "edit {t}: nothing to {t} in {f} ({s})", .{ action, action, cli.text(path), name });
    return ctx.fail(.failure, "edit {t}: only {d} change{s} to {t} in {f} ({s})", .{ action, can, plural(can), action, cli.text(path), name });
}

fn plural(n: usize) []const u8 {
    return if (n == 1) "" else "s";
}

// --- Tests ----------------------------------------------------------------------------------

const testing = std.testing;
const cli_testing = @import("../testing.zig");
const runCli = cli_testing.runCli;
const Fixture = cli_testing.Fixture;
const expectContains = cli_testing.expectContains;
const Sidecar = edit.Sidecar;

fn sidecarOf(f: *Fixture) !Sidecar {
    return sidecarNamed(f, "shot.orf.bz");
}

fn sidecarNamed(f: *Fixture, name: []const u8) !Sidecar {
    const bytes = try f.tmp.dir.readFileAlloc(testing.io, name, testing.allocator, .unlimited);
    defer testing.allocator.free(bytes);
    return Sidecar.parse(testing.allocator, bytes, null);
}

fn runArgs(f: *Fixture, extra: []const []const u8) !cli_testing.Run {
    var args: std.ArrayList([]const u8) = .empty;
    defer args.deinit(testing.allocator);
    try args.appendSlice(testing.allocator, &.{ "edit", f.path });
    try args.appendSlice(testing.allocator, extra);
    return runCli(args.items);
}

test "edit: paste gives the picture another's edit, one entry; the same again changes nothing" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "other.orf", .data = "not read" });
    var other_buf: [160]u8 = undefined;
    const other = try std.fmt.bufPrint(&other_buf, "{s}/other.orf", .{std.fs.path.dirname(f.path).?});
    {
        var r = try runCli(&.{ "edit", other, "set", "exposure.ev=1.5", "exposure:sky.ev=-1" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
    }
    {
        var r = try runArgs(&f, &.{ "set", "exposure.ev=0.5" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
    }
    {
        var r = try runArgs(&f, &.{ "paste", other });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "pasted the edit of other.orf (2 instances)\n");
        try expectContains(r.out.written(), "saved; 2 to undo, 0 to redo\n");
    }
    {
        var s = try sidecarOf(&f);
        defer s.deinit(testing.allocator);
        const v = s.active();
        try testing.expectEqualStrings("other.orf", v.history.items[1].op.paste.from);
        try testing.expectEqual(1.5, v.edit.find(.exposure, "").?.params.exposure.ev);
        try testing.expect(v.edit.find(.exposure, "sky") != null);
    }
    {
        var r = try runCli(&.{ "--json", "edit", f.path, "paste", other });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const parsed = try std.json.parseFromSlice(std.json.Value, testing.allocator, r.out.written(), .{});
        defer parsed.deinit();
        try testing.expect(parsed.value.object.get("unchanged").?.bool);
        try testing.expectEqual(0, parsed.value.object.get("changes").?.array.items.len);
    }
    {
        var r = try runArgs(&f, &.{"undo"});
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        var s = try sidecarOf(&f);
        defer s.deinit(testing.allocator);
        try testing.expectEqual(0.5, s.active().edit.find(.exposure, "").?.params.exposure.ev);
        try testing.expect(s.active().edit.find(.exposure, "sky") == null);
    }
    {
        var r = try runArgs(&f, &.{"paste"});
        defer r.deinit();
        try testing.expectEqual(.usage, r.code);
        try expectContains(r.err.written(), "edit paste: one picture to take the edit of");
    }
    {
        var r = try runArgs(&f, &.{ "paste", "nowhere.orf" });
        defer r.deinit();
        try testing.expectEqual(.failure, r.code);
        try expectContains(r.err.written(), "nowhere.orf: no such file");
    }
}

test "edit: reset puts an instance's values back, its switch and mask kept, one entry" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    {
        var r = try runArgs(&f, &.{ "set", "exposure:sky.ev=-1", "exposure:sky.enabled=false" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
    }
    {
        var r = try runArgs(&f, &.{ "mask", "exposure:sky", "add", "gradient", "0", "0", "0", "1" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
    }
    {
        var r = try runArgs(&f, &.{ "reset", "exposure:sky" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "reset exposure:sky to its defaults\n");
        try expectContains(r.out.written(), "saved; 4 to undo, 0 to redo\n");
    }
    {
        var s = try sidecarOf(&f);
        defer s.deinit(testing.allocator);
        const v = s.active();
        try testing.expectEqualStrings("exposure:sky", v.history.items[3].op.reset);
        const i = v.edit.find(.exposure, "sky").?;
        try testing.expectEqual(modules.defaults(.exposure).exposure.ev, i.params.exposure.ev);
        try testing.expect(!i.enabled);
        try testing.expect(i.mask.len == 1);
    }
    {
        var r = try runArgs(&f, &.{ "reset", "exposure:moon" });
        defer r.deinit();
        try testing.expectEqual(.usage, r.code);
        try expectContains(r.err.written(), "edit reset exposure:moon: the edit has no such instance");
    }
    {
        var r = try runArgs(&f, &.{"undo"});
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        var s = try sidecarOf(&f);
        defer s.deinit(testing.allocator);
        try testing.expectEqual(@as(f32, -1), s.active().edit.find(.exposure, "sky").?.params.exposure.ev);
    }
    {
        // The picture's own exposure: back to the camera's, the edit no longer having it.
        var set = try runArgs(&f, &.{ "set", "exposure.ev=2" });
        defer set.deinit();
        var r = try runArgs(&f, &.{ "reset", "exposure" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "reset exposure to the camera's\n");
        var s = try sidecarOf(&f);
        defer s.deinit(testing.allocator);
        try testing.expectEqual(null, s.active().edit.find(.exposure, ""));
    }
}

test "edit: set, remove, undo, redo, each change one entry" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();

    {
        var r = try runArgs(&f, &.{ "set", "exposure.ev=+0.50", "exposure:sky.ev", "=", "-1" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try testing.expect(std.mem.startsWith(u8, r.out.written(), "exposure.ev = 0.5\nexposure:sky.ev = -1\n"));
        try expectContains(r.out.written(), "shot.orf.bz (default): saved; 2 to undo, 0 to redo\n");
    }
    {
        var s = try sidecarOf(&f);
        defer s.deinit(testing.allocator);
        const v = s.active();
        try testing.expectEqual(2, v.history.items.len);
        try testing.expectEqualStrings("exposure.ev=0.5", v.history.items[0].op.set);
        try testing.expectEqual(@as(f32, -1), v.edit.find(.exposure, "sky").?.params.exposure.ev);
    }
    {
        var r = try runArgs(&f, &.{ "remove", "exposure:sky" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "removed exposure:sky\n");
        try expectContains(r.out.written(), "saved; 3 to undo, 0 to redo\n");
    }
    {
        var r = try runArgs(&f, &.{ "undo", "2" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "(default): undid 2 changes; 1 to undo, 2 to redo\n");
        var l = try runCli(&.{ "variant", f.path });
        defer l.deinit();
        try testing.expectEqualStrings("* default  1 instance, 1 change, 2 undone\n", l.out.written());
        var s = try sidecarOf(&f);
        defer s.deinit(testing.allocator);
        try testing.expectEqual(null, s.active().edit.find(.exposure, "sky"));
        try testing.expectEqual(@as(f32, 0.5), s.active().edit.find(.exposure, "").?.params.exposure.ev);
    }
    {
        var r = try runArgs(&f, &.{"redo"});
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "redid 1 change; 2 to undo, 1 to redo\n");
    }
    {
        var r = try runCli(&.{ "--json", "edit", f.path, "set", "exposure.ev=1" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const parsed = try std.json.parseFromSlice(std.json.Value, testing.allocator, r.out.written(), .{});
        defer parsed.deinit();
        const o = parsed.value.object;
        try testing.expectEqualStrings("default", o.get("variant").?.string);
        try testing.expectEqualStrings("exposure.ev=1", o.get("changes").?.array.items[0].string);
        try testing.expectEqual(3, o.get("undo").?.integer);
        try testing.expectEqual(0, o.get("redo").?.integer); // the new change dropped it
    }
}

test "edit: --variant changes that one and leaves the current one current" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    {
        var r = try runCli(&.{ "variant", f.path, "create", "punchy" });
        defer r.deinit();
        var back = try runCli(&.{ "variant", f.path, "switch", "default" });
        defer back.deinit();
    }
    var r = try runArgs(&f, &.{ "--variant", "punchy", "set", "exposure.ev=2" });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    try expectContains(r.out.written(), "(punchy): saved");
    var s = try sidecarOf(&f);
    defer s.deinit(testing.allocator);
    try testing.expectEqualStrings("default", s.currentName());
    try testing.expectEqual(0, s.active().edit.instances.items.len);
    try testing.expectEqual(@as(f32, 2), s.variants.items[s.find("punchy").?].variant.edit.find(.exposure, "").?.params.exposure.ev);
}

test "edit: what is refused, and nothing is written then" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    var buf: [256]u8 = undefined;
    const missing = try std.fmt.bufPrint(&buf, "{s}x", .{f.path});
    const cases = [_]struct { args: []const []const u8, code: cli.ExitCode, says: []const u8 }{
        .{ .args = &.{"edit"}, .code = .usage, .says = "edit: missing FILE" },
        .{ .args = &.{ "edit", f.path }, .code = .usage, .says = "missing set, remove, reset, off, on, mask, named-mask, rename-mask, delete-mask, detach, retouch, pick-white, auto-range, paste, undo or redo" },
        .{ .args = &.{ "edit", f.path, "put", "a=1" }, .code = .usage, .says = "is not set, remove, reset, off, on, mask, named-mask, rename-mask, delete-mask, detach, retouch, pick-white, auto-range, paste, undo or redo" },
        .{ .args = &.{ "edit", f.path, "mask" }, .code = .usage, .says = "edit mask: missing INSTANCE" },
        .{ .args = &.{ "edit", f.path, "named-mask" }, .code = .usage, .says = "edit named-mask: missing NAME" },
        .{ .args = &.{ "edit", f.path, "mask", "exposure:a", "add", "luminance", "1" }, .code = .usage, .says = "edit mask exposure:a: a range needs four numbers" },
        .{ .args = &.{ "edit", f.path, "mask", "exposure:a", "add", "luminance", "50", "40", "60", "70" }, .code = .usage, .says = "edit mask exposure:a: the four points of a range must not go down" },
        .{ .args = &.{ "edit", f.path, "mask", "exposure:a", "add", "mask", "sky" }, .code = .usage, .says = "no named mask of that name" },
        .{ .args = &.{ "edit", f.path, "mask", "agx", "add", "red", "0", "1", "2", "3" }, .code = .usage, .says = "module takes no mask" },
        .{ .args = &.{ "edit", f.path, "named-mask", "Sky" }, .code = .usage, .says = "mask name not of" },
        .{ .args = &.{ "edit", f.path, "set" }, .code = .usage, .says = "edit set: missing KEY=VALUE" },
        .{ .args = &.{ "edit", f.path, "remove" }, .code = .usage, .says = "edit remove: missing INSTANCE" },
        .{ .args = &.{ "edit", f.path, "set", "exposure.ev" }, .code = .usage, .says = "is not KEY=VALUE" },
        .{ .args = &.{ "edit", f.path, "set", "exposure.ev", "=" }, .code = .usage, .says = "is not KEY=VALUE" },
        .{ .args = &.{ "edit", f.path, "set", "exposure.ev=11" }, .code = .usage, .says = "edit set exposure.ev=11: out of range" },
        .{ .args = &.{ "edit", f.path, "set", "exposure.ev=1", "agx:a.x=1" }, .code = .usage, .says = "module has one instance only" },
        .{ .args = &.{ "edit", f.path, "set", "watermark.amount=1" }, .code = .usage, .says = "unknown module" },
        .{ .args = &.{ "edit", f.path, "remove", "exposure:sky" }, .code = .usage, .says = "edit remove exposure:sky: the edit has no such instance" },
        .{ .args = &.{ "edit", f.path, "remove", "exposure.ev" }, .code = .usage, .says = "names a parameter, not an instance" },
        .{ .args = &.{ "edit", f.path, "undo" }, .code = .failure, .says = "edit undo: nothing to undo in" },
        .{ .args = &.{ "edit", f.path, "redo", "3" }, .code = .failure, .says = "edit redo: nothing to redo" },
        .{ .args = &.{ "edit", f.path, "undo", "0" }, .code = .usage, .says = "'0' is not a count of 1 to 1000" },
        .{ .args = &.{ "edit", f.path, "undo", "1", "2" }, .code = .usage, .says = "takes one number at most" },
        .{ .args = &.{ "edit", f.path, "--variant", "b", "set", "exposure.ev=1" }, .code = .usage, .says = "edit: no variant 'b' (there is default)" },
        .{ .args = &.{ "edit", f.path, "set", "exposure.ev=1", "--variant" }, .code = .usage, .says = "--variant needs a value" },
        .{ .args = &.{ "edit", f.path, "--force", "set", "exposure.ev=1" }, .code = .usage, .says = "unknown option '--force'" },
        .{ .args = &.{ "edit", missing, "set", "exposure.ev=1" }, .code = .failure, .says = "no such file" },
    };
    for (cases) |c| {
        var r = try runCli(c.args);
        defer r.deinit();
        try testing.expectEqual(c.code, r.code);
        try expectContains(r.err.written(), c.says);
    }
    try testing.expectError(error.FileNotFound, f.tmp.dir.access(testing.io, "shot.orf.bz", .{}));

    // A run with one bad change saves none of them; asking for more undo than there is changes
    // nothing either.
    {
        var r = try runArgs(&f, &.{ "set", "exposure.ev=1" });
        defer r.deinit();
    }
    const before = try f.tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited);
    defer testing.allocator.free(before);
    for ([_][]const []const u8{ &.{ "set", "exposure.ev=2", "exposure.ev=x" }, &.{ "undo", "2" }, &.{"redo"} }) |extra| {
        var r = try runArgs(&f, extra);
        defer r.deinit();
        try testing.expect(r.code != .ok);
        const after = try f.tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited);
        defer testing.allocator.free(after);
        try testing.expectEqualStrings(before, after);
    }
    var r = try runArgs(&f, &.{ "undo", "2" });
    defer r.deinit();
    try expectContains(r.err.written(), "only 1 change to undo");
}

test "edit: masks, each one change, undone like any other" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    {
        var r = try runArgs(&f, &.{ "named-mask", "sky", "=", "add", "luminance", "45", "55", "100", "100", "contrast", "-0.25" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "named-mask sky = add luminance 45 55 100 100 contrast -0.25\n");
    }
    {
        var r = try runArgs(&f, &.{ "mask", "exposure:sky", "intersect mask sky", "feather 8" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "mask exposure:sky = intersect mask sky feather 8\nexposure:sky is a new instance: its values are the defaults\n");
        try expectContains(r.out.written(), "2 to undo, 0 to redo");
    }
    const bz = try f.tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited);
    defer testing.allocator.free(bz);
    try expectContains(bz, ".refine = .{ .feather = 8, .blur = 0, .contrast = 0 }");
    {
        // No parts: the whole picture again.
        var r = try runArgs(&f, &.{ "mask", "exposure:sky" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        var u = try runArgs(&f, &.{"undo"});
        defer u.deinit();
        var j = try runCli(&.{ "--json", "get", f.path, "exposure:sky" });
        defer j.deinit();
        try expectContains(j.out.written(), "\"mask\":\"intersect mask sky feather 8\"");
    }
    {
        // A named mask in use stays; read alone; gone once nothing uses it.
        var used = try runArgs(&f, &.{ "remove", "named-mask:sky" });
        defer used.deinit();
        try expectContains(used.err.written(), "an instance still uses that named mask");
        var one = try runCli(&.{ "get", f.path, "named-mask:sky" });
        defer one.deinit();
        try testing.expectEqualStrings("named-mask sky = add luminance 45 55 100 100 contrast -0.25\n", one.out.written());
        var whole = try runArgs(&f, &.{ "mask", "exposure:sky" });
        defer whole.deinit();
        try expectContains(whole.out.written(), "mask exposure:sky = (the whole picture)\n");
        var gone = try runArgs(&f, &.{ "remove", "named-mask:sky" });
        defer gone.deinit();
        try testing.expectEqual(.ok, gone.code);
        var none = try runCli(&.{ "get", f.path, "named-mask:sky" });
        defer none.deinit();
        try expectContains(none.err.written(), "no such named mask");
    }
}

test "edit: named masks renamed, detached and deleted, each one change" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    const steps = [_]struct { args: []const []const u8, says: []const u8 }{
        .{ .args = &.{ "named-mask", "sky", "add", "luminance", "45", "55", "100", "100" }, .says = "named-mask sky" },
        .{ .args = &.{ "mask", "exposure:a", "add", "mask", "sky" }, .says = "mask exposure:a" },
        .{ .args = &.{ "mask", "exposure:b", "add", "mask", "sky" }, .says = "mask exposure:b" },
        .{ .args = &.{ "rename-mask", "sky", "cielo" }, .says = "renamed mask sky to cielo\n" },
        .{ .args = &.{ "detach", "exposure:a", "cielo" }, .says = "exposure:a uses cielo_2, a copy of cielo\n" },
        .{ .args = &.{ "delete-mask", "cielo" }, .says = "deleted mask cielo\nexposure:b keeps a copy, cielo_3\n" },
    };
    for (steps) |st| {
        var r = try runArgs(&f, st.args);
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), st.says);
    }
    var g = try runCli(&.{ "get", f.path, "exposure:b" });
    defer g.deinit();
    try expectContains(g.out.written(), "add mask cielo_3");
    const refused = [_]struct { args: []const []const u8, says: []const u8 }{
        .{ .args = &.{ "rename-mask", "cielo_2" }, .says = "edit rename-mask: NAME and TO" },
        .{ .args = &.{ "rename-mask", "cielo_2", "Bad" }, .says = "mask name not of" },
        .{ .args = &.{ "rename-mask", "cielo_2", "cielo_3" }, .says = "a named mask already has that name" },
        .{ .args = &.{ "delete-mask", "sea" }, .says = "no named mask of that name" },
        .{ .args = &.{"delete-mask"}, .says = "edit delete-mask: one NAME" },
        .{ .args = &.{ "detach", "exposure:b", "cielo_2" }, .says = "does not use that named mask" },
    };
    for (refused) |st| {
        var r = try runArgs(&f, st.args);
        defer r.deinit();
        try testing.expectEqual(.usage, r.code);
        try expectContains(r.err.written(), st.says);
    }
}

test "edit: gradients and ellipses, in words and back" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    var r = try runArgs(&f, &.{ "mask", "exposure:sky", "add", "gradient", "0.5", "0.6", "0.5", "0", "subtract", "ellipse", "0.3", "0.2", "0.1", "0.05", "angle", "20", "soft", "0.3" });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    var g = try runCli(&.{ "get", f.path, "exposure:sky" });
    defer g.deinit();
    try expectContains(g.out.written(), "mask exposure:sky = add gradient 0.5 0.6 0.5 0 subtract ellipse 0.3 0.2 0.1 0.05 angle 20 soft 0.3\n");
    var bad = try runArgs(&f, &.{ "mask", "exposure:sky", "add", "ellipse", "0.3", "0.2", "0", "0.05" });
    defer bad.deinit();
    try testing.expectEqual(.usage, bad.code);
    try expectContains(bad.err.written(), "radii above 0");
}

test "edit: off and on, shown by get, refused for the base and for instances the edit lacks" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    {
        var r = try runArgs(&f, &.{ "set", "exposure:sky.ev=-1" });
        defer r.deinit();
        var off = try runArgs(&f, &.{ "off", "exposure:sky" });
        defer off.deinit();
        try testing.expectEqual(.ok, off.code);
        try expectContains(off.out.written(), "exposure:sky.enabled = false\n");
    }
    {
        var g = try runCli(&.{ "get", f.path, "exposure:sky" });
        defer g.deinit();
        try testing.expectEqualStrings("exposure:sky.enabled = false\nexposure:sky.ev = -1\n", g.out.written());
        var one = try runCli(&.{ "get", f.path, "exposure:sky.enabled" });
        defer one.deinit();
        try testing.expectEqualStrings("exposure:sky.enabled = false\n", one.out.written());
        var j = try runCli(&.{ "--json", "get", f.path, "exposure:sky" });
        defer j.deinit();
        try expectContains(j.out.written(), "\"enabled\":false");
    }
    {
        var on = try runArgs(&f, &.{ "on", "exposure:sky" });
        defer on.deinit();
        try testing.expectEqual(.ok, on.code);
        var g = try runCli(&.{ "get", f.path, "exposure:sky" });
        defer g.deinit();
        try testing.expectEqualStrings("exposure:sky.ev = -1\n", g.out.written());
    }
    const cases = [_]struct { args: []const []const u8, says: []const u8 }{
        .{ .args = &.{ "off", "agx" }, .says = "edit off agx: always on" },
        .{ .args = &.{ "off", "exposure" }, .says = "edit off exposure: always on" },
        .{ .args = &.{ "set", "white_balance.enabled=false" }, .says = "cannot be switched off" },
        .{ .args = &.{ "mask", "exposure", "add", "luminance", "50", "60", "100", "100" }, .says = "takes no mask" },
        .{ .args = &.{ "off", "exposure:nope" }, .says = "the edit has no such instance" },
        .{ .args = &.{ "on", "exposure:nope" }, .says = "the edit has no such instance" },
        .{ .args = &.{ "on", "exposure.ev" }, .says = "names a parameter" },
        .{ .args = &.{ "set", "demosaic.enabled=false" }, .says = "cannot be switched off" },
        .{ .args = &.{"off"}, .says = "missing INSTANCE" },
    };
    for (cases) |c| {
        var r = try runArgs(&f, c.args);
        defer r.deinit();
        try testing.expectEqual(.usage, r.code);
        try expectContains(r.err.written(), c.says);
    }
}

test "edit: capture sharpening is on until switched off, the edit lacking it or not" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    {
        var g = try runCli(&.{ "get", f.path, "capture_sharpening" });
        defer g.deinit();
        try testing.expectEqualStrings("capture_sharpening.amount = 100\ncapture_sharpening.radius = 0.7\ncapture_sharpening.auto_radius = true\ncapture_sharpening.iterations = 10\ncapture_sharpening.threshold = 1\n", g.out.written());
    }
    var off = try runArgs(&f, &.{ "off", "capture_sharpening" });
    defer off.deinit();
    try testing.expectEqual(.ok, off.code);
    {
        var all = try runCli(&.{ "get", f.path });
        defer all.deinit();
        try expectContains(all.out.written(), "capture_sharpening.enabled = false\n");
    }
    var on = try runArgs(&f, &.{ "on", "capture_sharpening" });
    defer on.deinit();
    try testing.expectEqual(.ok, on.code);
    var g = try runCli(&.{ "get", f.path, "capture_sharpening.enabled" });
    defer g.deinit();
    try testing.expectEqualStrings("capture_sharpening.enabled = true\n", g.out.written());
    // A repeatable module's own instance too (off until switched on); a named one must exist.
    for ([_][]const u8{ "denoise", "sharpen" }) |key| {
        var r = try runArgs(&f, &.{ "on", key });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
    }
    var d = try runCli(&.{ "get", f.path, "denoise.enabled" });
    defer d.deinit();
    try testing.expectEqualStrings("denoise.enabled = true\n", d.out.written());
    var typo = try runArgs(&f, &.{ "on", "denoise:sky" });
    defer typo.deinit();
    try testing.expect(typo.code != .ok);
}

test "edit: a change refused after it was read frees what it held" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    // An edit already at the most instances: one more is refused by the edit, not by the
    // words (the testing allocator reports a leak).
    var w: std.Io.Writer.Allocating = .init(testing.allocator);
    defer w.deinit();
    try w.writer.writeAll(".{ .schema = 4, .current = \"default\", .variants = .{ .{ .name = \"default\", .edit = .{ .instances = .{ ");
    for (0..modules.Edit.max_instances) |i| try w.writer.print(".{{ .module = .exposure, .name = \"i{d}\" }}, ", .{i});
    try w.writer.writeAll("} } } } }");
    try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = w.written() });
    for ([_][]const []const u8{ &.{ "set", "exposure:new.ev=1" }, &.{ "set", "exposure:new.enabled=false" } }) |args| {
        var r = try runArgs(&f, args);
        defer r.deinit();
        try testing.expectEqual(.usage, r.code);
        try expectContains(r.err.written(), "too many instances");
    }
}

test "edit: a negative value is a value, not an option" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    var r = try runArgs(&f, &.{ "set", "exposure.ev", "=", "-0.5" });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    try expectContains(r.out.written(), "exposure.ev = -0.5\n");
}

test "edit and get: out of memory anywhere is reported as such, and the sidecar is whole" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    const runs = [_][]const []const u8{
        &.{ "edit", f.path, "set", "exposure.ev=1", "exposure:sky.ev=-1" },
        &.{ "edit", f.path, "remove", "exposure:sky" },
        &.{ "edit", f.path, "named-mask", "sky", "add", "blue", "0", "10", "20", "30", "blur", "2" },
        &.{ "edit", f.path, "mask", "exposure:sky", "add", "mask", "sky", "opacity", "0.5" },
        &.{ "edit", f.path, "undo", "2" },
        &.{ "edit", f.path, "redo" },
        &.{ "get", f.path },
        &.{ "--json", "get", f.path, "exposure.ev" },
    };
    for (runs) |args| {
        // Every run starts from the sidecar the previous one left.
        const start = f.tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited) catch null;
        defer if (start) |b| testing.allocator.free(b);
        var fail_index: usize = 0;
        while (true) : (fail_index += 1) {
            if (start) |b| try f.tmp.dir.writeFile(testing.io, .{ .sub_path = "shot.orf.bz", .data = b });
            var failing: std.testing.FailingAllocator = .init(testing.allocator, .{ .fail_index = fail_index });
            var out: std.Io.Writer.Allocating = .init(testing.allocator);
            defer out.deinit();
            var err: std.Io.Writer.Allocating = .init(testing.allocator);
            defer err.deinit();
            const code = try cli.run(failing.allocator(), testing.io, .{ .decoder = .in_process }, args, &out.writer, &err.writer);
            if (!failing.has_induced_failure) {
                try testing.expectEqual(.ok, code);
                break;
            }
            try testing.expectEqual(.failure, code);
            // Whatever is on disk reads.
            const now = f.tmp.dir.readFileAlloc(testing.io, "shot.orf.bz", testing.allocator, .unlimited) catch continue;
            defer testing.allocator.free(now);
            var s = try Sidecar.parse(testing.allocator, now, null);
            s.deinit(testing.allocator);
        }
    }
}

test "edit pick-white: a neutral area read from the RAW sets the temperature and tint" {
    var f: Fixture = .{ .tmp = undefined };
    try cli_testing.developableFile(&f);
    defer f.deinit();
    {
        var r = try runArgs(&f, &.{ "pick-white", "0", "0", "1", "1" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "picked a light of ");
        try expectContains(r.out.written(), "\nwhite_balance.temperature = ");
        try expectContains(r.out.written(), "\nwhite_balance.tint = ");
        try expectContains(r.out.written(), "saved; 2 to undo, 0 to redo\n");
    }
    {
        var s = try sidecarNamed(&f, "shot.dng.bz");
        defer s.deinit(testing.allocator);
        const p = s.active().edit.find(.white_balance, "").?.params.white_balance;
        try testing.expectEqual(.custom, p.preset);
        try testing.expect(p.temperature >= 2000 and p.temperature <= 12000);
    }
    {
        // A point, on a named instance; JSON says what was picked.
        var r = try runCli(&.{ "--json", "edit", f.path, "pick-white", "white_balance:lamp", "0.5", "0.5" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const parsed = try std.json.parseFromSlice(std.json.Value, testing.allocator, r.out.written(), .{});
        defer parsed.deinit();
        const o = parsed.value.object;
        try testing.expectEqualStrings("pick-white", o.get("action").?.string);
        try testing.expect(o.get("picked").?.object.get("temperature") != null);
        try testing.expectEqual(2, o.get("changes").?.array.items.len);
    }
    for ([_]struct { args: []const []const u8, code: cli.ExitCode, says: []const u8 }{
        .{ .args = &.{"pick-white"}, .code = .usage, .says = "X Y or X Y W H" },
        .{ .args = &.{ "pick-white", "0.5" }, .code = .usage, .says = "X Y or X Y W H" },
        .{ .args = &.{ "pick-white", "exposure", "0.5", "0.5" }, .code = .usage, .says = "not a white_balance instance" },
        .{ .args = &.{ "pick-white", "white_balance.tint", "0.5", "0.5" }, .code = .usage, .says = "not a white_balance instance" },
        .{ .args = &.{ "pick-white", "0.5", "0.5", "0.6", "0.1" }, .code = .usage, .says = "not within the picture" },
        .{ .args = &.{ "pick-white", "0.5", "x" }, .code = .usage, .says = "'x' is not a number" },
    }) |case| {
        var r = try runArgs(&f, case.args);
        defer r.deinit();
        try testing.expectEqual(case.code, r.code);
        try expectContains(r.err.written(), case.says);
    }
    // A file that is no RAW.
    var g: Fixture = .{ .tmp = undefined };
    try g.init("shot.orf", "not read");
    defer g.deinit();
    var r = try runArgs(&g, &.{ "pick-white", "0.5", "0.5" });
    defer r.deinit();
    try testing.expect(r.code != .ok);
}

test "edit: setting a temperature or tint makes the white balance custom" {
    var f: Fixture = .{ .tmp = undefined };
    try f.init("shot.orf", "not read");
    defer f.deinit();
    var r = try runArgs(&f, &.{ "set", "white_balance.preset=tungsten", "white_balance.tint=5" });
    defer r.deinit();
    try testing.expectEqual(.ok, r.code);
    var s = try sidecarOf(&f);
    defer s.deinit(testing.allocator);
    try testing.expectEqual(.custom, s.active().edit.find(.white_balance, "").?.params.white_balance.preset);
}

test "edit auto-range: AgX's white and black read from the picture" {
    var f: Fixture = .{ .tmp = undefined };
    try cli_testing.developableFile(&f);
    defer f.deinit();
    {
        var r = try runArgs(&f, &.{"auto-range"});
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        try expectContains(r.out.written(), "read a range of ");
        try expectContains(r.out.written(), "\nagx.white = ");
        try expectContains(r.out.written(), "\nagx.black = ");
        try expectContains(r.out.written(), "saved; 2 to undo, 0 to redo\n");
    }
    {
        var s = try sidecarNamed(&f, "shot.dng.bz");
        defer s.deinit(testing.allocator);
        const p = s.active().edit.find(.agx, "").?.params.agx;
        try testing.expect(p.white >= 0.5 and p.white <= 20 and p.black >= -20 and p.black <= -0.5);
        try testing.expect(p.white != 6.5 or p.black != -10);
    }
    {
        var r = try runCli(&.{ "--json", "edit", f.path, "auto-range" });
        defer r.deinit();
        try testing.expectEqual(.ok, r.code);
        const parsed = try std.json.parseFromSlice(std.json.Value, testing.allocator, r.out.written(), .{});
        defer parsed.deinit();
        const o = parsed.value.object;
        try testing.expectEqualStrings("auto-range", o.get("action").?.string);
        try testing.expect(o.get("range").?.object.get("white") != null);
    }
    var bad = try runArgs(&f, &.{ "auto-range", "agx" });
    defer bad.deinit();
    try testing.expectEqual(.usage, bad.code);
    try expectContains(bad.err.written(), "takes nothing more");
    var g: Fixture = .{ .tmp = undefined };
    try g.init("shot.orf", "not read");
    defer g.deinit();
    var r = try runArgs(&g, &.{"auto-range"});
    defer r.deinit();
    try testing.expect(r.code != .ok);
}
