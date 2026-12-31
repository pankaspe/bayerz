//! `bayerz launcher`: Bayerz in the desktop's applications menu, put there or taken away.

const std = @import("std");
const core = @import("bz_core");
const dist = @import("bz_dist");
const cli = @import("../root.zig");
const launcher = dist.launcher;

pub const command: cli.commands.Command = .{
    .name = "launcher",
    .summary = "put Bayerz in the applications menu (--remove takes it out)",
    .usage = "[--remove]",
    .description =
    \\Writes the menu's entry and its icon in your own data folder (~/.local/share), so that
    \\Bayerz starts from the applications menu and is offered to open RAW files; names the
    \\kinds of RAW file the desktop does not know (SRW, RWL, ORI). install.sh
    \\does it for you, and so does the first start after an update.
    \\
    \\  --remove  take what it wrote away; it is not put back until asked for
    \\
    \\An entry you changed by hand is left as it is. Works on an install made by install.sh.
    ,
    .run = run,
};

fn run(ctx: *const cli.Context) cli.Error!cli.ExitCode {
    var remove = false;
    for (ctx.args) |a| {
        if (!std.mem.eql(u8, a, "--remove") or remove) return ctx.fail(.usage, "launcher: unknown argument '{s}' (bayerz help launcher)", .{a});
        remove = true;
    }
    const location = ctx.update.location() orelse return ctx.fail(.unsupported, "this copy of Bayerz ({s}) was not installed by install.sh: its menu entry is up to who installed it", .{ctx.update.exe orelse "unknown path"});
    const place: launcher.Place = .{ .location = location, .data_home = ctx.update.data_home orelse return ctx.fail(.failure, "no home folder to write the menu's entry in", .{}) };
    const did = (if (remove) launcher.remove(ctx.io, place) else launcher.put(ctx.gpa, ctx.io, place, .asked)) catch |err| return switch (err) {
        error.NotCurrent => ctx.fail(.failure, "this is {s}, not the version in use in {s}: nothing was changed", .{ core.version, location.root }),
        error.BadPath => ctx.fail(.unsupported, "the path of this install cannot be written in a menu entry", .{}),
        else => ctx.fail(.failure, "cannot change the menu's entry in {s}: {t}", .{ place.data_home, err }),
    };
    if (did.written and ctx.update.refresh_menu) launcher.refresh(ctx.gpa, ctx.io, place);
    if (ctx.json) {
        try std.json.Stringify.value(.{ .launcher = .{ .removed = remove, .changed = did.written, .left_alone = did.kept } }, .{}, ctx.out);
        try ctx.out.writeByte('\n');
        return .ok;
    }
    try ctx.out.writeAll(if (did.written)
        (if (remove) "Bayerz is out of the applications menu.\n" else "Bayerz is in the applications menu.\n")
    else if (did.kept) "Nothing was changed.\n" else if (remove) "Bayerz was not in the applications menu.\n" else "Bayerz is in the applications menu already.\n");
    if (did.kept) try ctx.out.print("A file of that name that Bayerz did not write, or changed since, was left as it is: look at applications/bayerz.desktop, icons/hicolor/scalable/apps/bayerz.svg and mime/packages/bayerz.xml in {s}.\n", .{place.data_home});
    return .ok;
}

const testing = std.testing;
const cli_testing = @import("../testing.zig");

test "launcher puts Bayerz in the menu and takes it out" {
    if (dist.release.platform == null) return error.SkipZigTest;
    var w: dist.testing.World = undefined;
    try w.init(core.version, core.version);
    defer w.deinit();
    const data = try std.fs.path.join(testing.allocator, &.{ w.root, "data" });
    defer testing.allocator.free(data);
    var setup: cli.Setup = .{ .decoder = .in_process, .update = w.source() };
    setup.update.data_home = data;
    setup.update.refresh_menu = false;
    for ([_]struct { []const []const u8, []const u8 }{
        .{ &.{"launcher"}, "is in the applications menu." },
        .{ &.{"launcher"}, "already" },
        .{ &.{ "launcher", "--remove", "--json" }, "\"removed\":true,\"changed\":true,\"left_alone\":false" },
        .{ &.{ "launcher", "--remove" }, "was not in" },
    }) |x| {
        var r = try cli_testing.runWith(setup, x[0]);
        defer r.deinit();
        try testing.expectEqual(cli.ExitCode.ok, r.code);
        try cli_testing.expectContains(r.out.written(), x[1]);
    }
    var bad = try cli_testing.runWith(setup, &.{ "launcher", "now" });
    defer bad.deinit();
    try testing.expectEqual(cli.ExitCode.usage, bad.code);
    setup.update.exe = "/usr/bin/bayerz";
    var other = try cli_testing.runWith(setup, &.{"launcher"});
    defer other.deinit();
    try testing.expectEqual(cli.ExitCode.unsupported, other.code);
}
