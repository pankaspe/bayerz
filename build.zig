//! Bayerz build. Module graph and dependency direction: design_doc/architecture.md §3.

const std = @import("std");
const manifest = @import("build.zig.zon");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // The version is defined once, in build.zig.zon, and handed to the code from here.
    const build_options = b.addOptions();
    build_options.addOption([]const u8, "version", manifest.version);
    const options_mod = build_options.createModule();

    const core = b.addModule("bz_core", .{
        .root_source_file = b.path("src/core/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "build_options", .module = options_mod }},
    });
    const raw = b.addModule("bz_raw", .{
        .root_source_file = b.path("src/raw/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "bz_core", .module = core }},
    });
    const cli = b.addModule("bz_cli", .{
        .root_source_file = b.path("src/cli/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_raw", .module = raw },
        },
    });

    // bayerz: CLI and GUI. Linked against the system libc because GPU drivers need it (§2).
    const bayerz = b.addExecutable(.{
        .name = "bayerz",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{
                .{ .name = "bz_core", .module = core },
                .{ .name = "bz_cli", .module = cli },
            },
        }),
    });
    b.installArtifact(bayerz);

    // bayerz-decode: the sandboxed decoder. Static, no libc, only core + raw (§6).
    const decode = b.addExecutable(.{
        .name = "bayerz-decode",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/decode_main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = false,
            .imports = &.{
                .{ .name = "bz_core", .module = core },
                .{ .name = "bz_raw", .module = raw },
            },
        }),
    });
    b.installArtifact(decode);

    const run_cmd = b.addRunArtifact(bayerz);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();
    b.step("run", "Run bayerz").dependOn(&run_cmd.step);

    const test_step = b.step("test", "Run all unit tests");
    for ([_]*std.Build.Module{ core, raw, cli, bayerz.root_module, decode.root_module }) |mod| {
        const t = b.addTest(.{ .root_module = mod });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }

    const fmt_paths: []const std.Build.LazyPath = &.{ b.path("build.zig"), b.path("build.zig.zon"), b.path("src") };
    b.step("fmt", "Format all sources").dependOn(&b.addFmt(.{ .paths = fmt_paths }).step);
    b.step("fmt-check", "Check formatting").dependOn(&b.addFmt(.{ .paths = fmt_paths, .check = true }).step);
}
