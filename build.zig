//! Bayerz build.

const std = @import("std");
const manifest = @import("build.zig.zon");

// Zig's language and std change between releases, and the manifest's minimum is not enforced
// by Zig itself: the build stops at once with any other version, older or newer.
comptime {
    const want = std.SemanticVersion.parse(manifest.minimum_zig_version) catch unreachable;
    const have = @import("builtin").zig_version;
    if (have.order(want) != .eq) @compileError("Bayerz builds with Zig " ++ manifest.minimum_zig_version ++
        " exactly, this is Zig " ++ @import("builtin").zig_version_string ++ ": https://ziglang.org/download/");
}

/// The library modules, built for one optimize mode. Called once for the main build and once
/// more for tools that always run optimised (bench), so the graph is described only here.
const EngineModules = struct {
    core: *std.Build.Module,
    raw: *std.Build.Module,
    describe: *std.Build.Module,
    isolate: *std.Build.Module,
    kernels: *std.Build.Module,
    codec: *std.Build.Module,
    gpu: *std.Build.Module,
    pipe: *std.Build.Module,
    modules: *std.Build.Module,
    edit: *std.Build.Module,
    analysis: *std.Build.Module,
    dist: *std.Build.Module,
    cli: *std.Build.Module,
    platform: *std.Build.Module,
    present: *std.Build.Module,
    font: *std.Build.Module,
    render: *std.Build.Module,
    ui: *std.Build.Module,
    darkroom: *std.Build.Module,
    exporter: *std.Build.Module,
    library: *std.Build.Module,
};

/// Kernels that have a GPU entry point in `src/kernels/gpu/NAME.zig`.
const gpu_kernels = [_][]const u8{ "exposure", "agx", "normalize", "white_balance", "highlights", "input_color", "demosaic", "xtrans", "linear", "denoise_xtrans", "quantize", "scale", "superpixel", "mask_part", "mask_refine", "box", "exposure_mask", "matrix_mask", "colour_equalizer", "colour_grading", "bw_mix", "bw_finish", "graduated", "vignette", "lens", "local_contrast", "sharpen", "unsharp", "denoise", "hot_pixels", "false_colour", "chromatic", "fringe", "retouch", "pattern", "ui", "window", "display", "cube" };

/// Compiles every GPU entry point to SPIR-V with Zig's own backend (no external compiler) and
/// wraps the blobs in a module of aligned byte slices. The entry points import the same
/// kernel modules as the CPU build, here built for the SPIR-V target.
fn spirvModule(b: *std.Build) *std.Build.Module {
    const target = b.resolveTargetQuery(.{ .cpu_arch = .spirv64, .os_tag = .vulkan, .ofmt = .spirv });
    // Debug on purpose: Zig 0.17.1's SPIR-V backend crashes in every release mode, even on an
    // empty kernel (docs/buglog.md). Debug output is what the driver's compiler optimises.
    const mods = engineModules(b, target, .debug, false);
    // Runs on the build machine, whatever the target.
    const fixer = b.addExecutable(.{
        .name = "spirv-fix",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/spirv_fix.zig"),
            .target = b.graph.host,
            .optimize = .safe,
        }),
    });
    const files = b.addWriteFiles();
    var root: std.Io.Writer.Allocating = .init(b.allocator);
    for (gpu_kernels) |name| {
        const obj = b.addObject(.{
            .name = name,
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("src/kernels/gpu/{s}.zig", .{name})),
                .target = target,
                .optimize = .debug,
                .imports = &.{
                    .{ .name = "bz_core", .module = mods.core },
                    .{ .name = "bz_kernels", .module = mods.kernels },
                },
            }),
        });
        const fix = b.addRunArtifact(fixer);
        fix.addFileArg(obj.getEmittedBin());
        const fixed = fix.addOutputFileArg(b.fmt("{s}.spv", .{name}));
        _ = files.addCopyFile(fixed, b.fmt("{s}.spv", .{name}));
        root.writer.print(
            \\const {0s}_bytes align(4) = @embedFile("{0s}.spv").*;
            \\pub const {0s}: []align(4) const u8 = &{0s}_bytes;
            \\
        , .{name}) catch @panic("OOM");
    }
    const root_file = files.add("root.zig", root.written());
    return b.createModule(.{ .root_source_file = root_file });
}

fn engineModules(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, with_spirv: bool) EngineModules {
    // The version is defined once, in build.zig.zon, and handed to the code from here.
    const build_options = b.addOptions();
    build_options.addOption([]const u8, "version", manifest.version);

    const core = b.createModule(.{
        .root_source_file = b.path("src/core/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "build_options", .module = build_options.createModule() }},
    });
    // Code that reads untrusted bytes keeps its runtime safety checks (bounds, overflow) in
    // every build: a release build trades speed for nothing else.
    const untrusted_optimize: std.builtin.OptimizeMode = switch (optimize) {
        .fast, .small => .safe,
        else => optimize,
    };
    const raw = b.createModule(.{
        .root_source_file = b.path("src/raw/root.zig"),
        .target = target,
        .optimize = untrusted_optimize,
        .imports = &.{.{ .name = "bz_core", .module = core }},
    });
    // Runs in the helper on what it parsed, and in Bayerz on what the helper sent.
    const describe = b.createModule(.{
        .root_source_file = b.path("src/describe/root.zig"),
        .target = target,
        .optimize = untrusted_optimize,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_raw", .module = raw },
        },
    });
    const isolate = b.createModule(.{
        .root_source_file = b.path("src/isolate/root.zig"),
        .target = target,
        .optimize = untrusted_optimize,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_raw", .module = raw },
            .{ .name = "bz_describe", .module = describe },
        },
    });
    const kernels = b.createModule(.{
        .root_source_file = b.path("src/kernels/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_raw", .module = raw },
        },
    });
    // The SPIR-V build of the kernels needs the kernels, so it is made one level up only.
    if (with_spirv) kernels.addImport("bz_spirv", spirvModule(b));
    const codec = b.createModule(.{
        .root_source_file = b.path("src/codec/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "bz_core", .module = core }},
    });
    // The helper reads colour profiles with it; the tests write JPEGs.
    isolate.addImport("bz_codec", codec);
    // The WebP reader's tables are the writer's; its tests and others' write their files with it.
    raw.addImport("bz_codec", codec);
    // Vulkan: loaded at run time with the system's dlopen, which needs libc.
    const gpu = b.createModule(.{
        .root_source_file = b.path("src/gpu/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_raw", .module = raw },
            .{ .name = "bz_kernels", .module = kernels },
            .{ .name = "bz_codec", .module = codec },
        },
    });
    // What a module is, and the modules with the edit that uses them.
    const pipe = b.createModule(.{
        .root_source_file = b.path("src/pipe/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "bz_core", .module = core }},
    });
    const modules = b.createModule(.{
        .root_source_file = b.path("src/modules/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_kernels", .module = kernels },
            .{ .name = "bz_pipe", .module = pipe },
        },
    });
    // Sidecars: edits read back from files anyone may have written.
    const edit = b.createModule(.{
        .root_source_file = b.path("src/edit/root.zig"),
        .target = target,
        .optimize = untrusted_optimize,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_pipe", .module = pipe },
            .{ .name = "bz_modules", .module = modules },
        },
    });
    // Measurements of pictures: tones, clipping, differences.
    const analysis = b.createModule(.{
        .root_source_file = b.path("src/analysis/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_raw", .module = raw },
            .{ .name = "bz_codec", .module = codec },
        },
    });
    // Releases: signatures and checksums of files downloaded from the network. The release
    // key is built in when src/dist/bayerz.pub exists (`zig build sign -- keygen`).
    const dist_options = b.addOptions();
    // Configuring again when the key appears (the folder) or changes (the file).
    b.dependOnDirectoryContents(b.path("src/dist"));
    const key_path = std.Io.Dir.path.join(b.allocator, &.{ b.root.sub_path, "src/dist/bayerz.pub" }) catch @panic("OOM");
    const release_key = b.root.root_dir.handle.readFileAlloc(b.graph.io, key_path, b.allocator, .limited(4096)) catch |e| switch (e) {
        error.FileNotFound => "",
        else => std.debug.panic("src/dist/bayerz.pub: {t}", .{e}),
    };
    if (release_key.len != 0) b.dependOnFileContents(b.path("src/dist/bayerz.pub"));
    dist_options.addOption([]const u8, "release_key", release_key);
    const dist = b.createModule(.{
        .root_source_file = b.path("src/dist/root.zig"),
        .target = target,
        .optimize = untrusted_optimize,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "dist_options", .module = dist_options.createModule() },
        },
    });
    dist.addAnonymousImport("logo_svg", .{ .root_source_file = b.path("assets/logo.svg") });
    // Exports: recipes, presets read from a file anyone may have written, profiles, metadata,
    // the file written whole.
    const exporter = b.createModule(.{
        .root_source_file = b.path("src/export/root.zig"),
        .target = target,
        .optimize = untrusted_optimize,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_kernels", .module = kernels },
            .{ .name = "bz_codec", .module = codec },
            .{ .name = "bz_edit", .module = edit },
        },
    });
    // The Library's index: places, the photos under them, scans. Reads its own file back.
    const library = b.createModule(.{
        .root_source_file = b.path("src/library/root.zig"),
        .target = target,
        .optimize = untrusted_optimize,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_raw", .module = raw },
            .{ .name = "bz_describe", .module = describe },
        },
    });
    const cli = b.createModule(.{
        .root_source_file = b.path("src/cli/root.zig"),
        .target = target,
        .optimize = optimize,
        // The GPU backend opens Vulkan with the system's dlopen.
        .link_libc = true,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_raw", .module = raw },
            .{ .name = "bz_describe", .module = describe },
            .{ .name = "bz_isolate", .module = isolate },
            .{ .name = "bz_kernels", .module = kernels },
            .{ .name = "bz_codec", .module = codec },
            .{ .name = "bz_gpu", .module = gpu },
            .{ .name = "bz_pipe", .module = pipe },
            .{ .name = "bz_modules", .module = modules },
            .{ .name = "bz_edit", .module = edit },
            .{ .name = "bz_analysis", .module = analysis },
            .{ .name = "bz_dist", .module = dist },
            .{ .name = "bz_export", .module = exporter },
        },
    });
    // One window and its input per OS: what the window system sends is untrusted.
    const platform = b.createModule(.{
        .root_source_file = b.path("src/platform/root.zig"),
        .target = target,
        .optimize = untrusted_optimize,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_codec", .module = codec },
            .{ .name = "bz_kernels", .module = kernels },
        },
    });
    // Frames from the GPU into a window.
    const present = b.createModule(.{
        .root_source_file = b.path("src/present/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_gpu", .module = gpu },
            .{ .name = "bz_platform", .module = platform },
            .{ .name = "bz_kernels", .module = kernels },
        },
    });
    // Fonts and text for the interface: font files are untrusted bytes.
    const font = b.createModule(.{
        .root_source_file = b.path("src/font/root.zig"),
        .target = target,
        .optimize = untrusted_optimize,
        .imports = &.{.{ .name = "bz_core", .module = core }},
    });
    // The interface's frames from shapes, text and images, on the GPU or the CPU.
    const render = b.createModule(.{
        .root_source_file = b.path("src/render/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_font", .module = font },
            .{ .name = "bz_gpu", .module = gpu },
            .{ .name = "bz_kernels", .module = kernels },
        },
    });
    // The interface's immediate-mode core: layout, input, widget state, words.
    const ui = b.createModule(.{
        .root_source_file = b.path("src/ui/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_kernels", .module = kernels },
            .{ .name = "bz_font", .module = font },
            .{ .name = "bz_platform", .module = platform },
        },
    });
    // The darkroom: the canvas's views developed into the renderer's photos, the module
    // sidebar, the photo's edit kept in its sidecar.
    const darkroom = b.createModule(.{
        .root_source_file = b.path("src/darkroom/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{
            .{ .name = "bz_core", .module = core },
            .{ .name = "bz_raw", .module = raw },
            .{ .name = "bz_kernels", .module = kernels },
            .{ .name = "bz_gpu", .module = gpu },
            .{ .name = "bz_render", .module = render },
            .{ .name = "bz_ui", .module = ui },
            .{ .name = "bz_pipe", .module = pipe },
            .{ .name = "bz_modules", .module = modules },
            .{ .name = "bz_edit", .module = edit },
            .{ .name = "bz_font", .module = font },
            .{ .name = "bz_platform", .module = platform },
            .{ .name = "bz_isolate", .module = isolate },
            .{ .name = "bz_present", .module = present },
            .{ .name = "bz_codec", .module = codec },
            .{ .name = "bz_describe", .module = describe },
            .{ .name = "bz_export", .module = exporter },
            .{ .name = "bz_dist", .module = dist },
            .{ .name = "bz_library", .module = library },
        },
    });
    return .{ .core = core, .raw = raw, .describe = describe, .isolate = isolate, .kernels = kernels, .codec = codec, .gpu = gpu, .pipe = pipe, .modules = modules, .edit = edit, .analysis = analysis, .dist = dist, .cli = cli, .platform = platform, .present = present, .font = font, .render = render, .ui = ui, .darkroom = darkroom, .exporter = exporter, .library = library };
}

const Executables = struct { bayerz: *std.Build.Step.Compile, decode: *std.Build.Step.Compile };

fn executables(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, mods: EngineModules, strip: ?bool) Executables {
    // bayerz: CLI and GUI. Linked against the system libc because GPU drivers need it.
    const bayerz = b.addExecutable(.{
        .name = "bayerz",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .strip = strip,
            .imports = &.{
                .{ .name = "bz_core", .module = mods.core },
                .{ .name = "bz_cli", .module = mods.cli },
                .{ .name = "bz_darkroom", .module = mods.darkroom },
            },
        }),
    });
    // bayerz-decode: the sandboxed decoder. Static, no libc, only core + raw + isolate.
    const decode = b.addExecutable(.{
        .name = "bayerz-decode",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/decode_main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = false,
            .strip = strip,
            .imports = &.{
                .{ .name = "bz_core", .module = mods.core },
                .{ .name = "bz_isolate", .module = mods.isolate },
            },
        }),
    });
    return .{ .bayerz = bayerz, .decode = decode };
}

/// What the release ships: Linux on x86-64 with AVX2 (v3, as fast as a native build), and a
/// baseline build (v2) for processors without it, at half the CPU speed. glibc 2.28 or later.
const release_targets = [_]struct { name: []const u8, query: std.Target.Query.ParseOptions }{
    .{ .name = "linux-x86_64-v3", .query = .{ .arch_os_abi = "x86_64-linux-gnu.2.28", .cpu_features = "x86_64_v3" } },
    .{ .name = "linux-x86_64-v2", .query = .{ .arch_os_abi = "x86_64-linux-gnu.2.28", .cpu_features = "x86_64_v2" } },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const mods = engineModules(b, target, optimize, true);
    const core = mods.core;
    const raw = mods.raw;
    const cli = mods.cli;

    const exes = executables(b, target, optimize, mods, null);
    const bayerz = exes.bayerz;
    const decode = exes.decode;
    b.installArtifact(bayerz);
    b.installArtifact(decode);

    const run_cmd = b.addRunArtifact(bayerz);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();
    b.step("run", "Run bayerz").dependOn(&run_cmd.step);

    const test_step = b.step("test", "Run all unit tests");
    // test-module: one module's tests alone (`--fuzz=N` then fuzzes only its targets).
    const module_step = b.step("test-module", "Run some modules' unit tests (-Dmodule=A,B; with --fuzz, fuzz only them)");
    const only = b.option([]const u8, "module", "test-module step: modules, comma-separated (core, raw, describe, isolate, kernels, codec, gpu, pipe, modules, edit, analysis, dist, cli, platform, present, font, render, ui, darkroom, bayerz, decode, export, library)");
    var found: usize = 0;
    const tested = [_]struct { []const u8, *std.Build.Module }{
        .{ "core", core },              .{ "raw", raw },                   .{ "describe", mods.describe },
        .{ "isolate", mods.isolate },   .{ "kernels", mods.kernels },      .{ "codec", mods.codec },
        .{ "gpu", mods.gpu },           .{ "pipe", mods.pipe },            .{ "modules", mods.modules },
        .{ "edit", mods.edit },         .{ "analysis", mods.analysis },    .{ "dist", mods.dist },
        .{ "cli", cli },                .{ "platform", mods.platform },    .{ "present", mods.present },
        .{ "font", mods.font },         .{ "render", mods.render },        .{ "ui", mods.ui },
        .{ "darkroom", mods.darkroom }, .{ "bayerz", bayerz.root_module }, .{ "decode", decode.root_module },
        .{ "export", mods.exporter },   .{ "library", mods.library },
    };
    for (tested) |entry| {
        const run = b.addRunArtifact(b.addTest(.{ .root_module = entry[1] }));
        test_step.dependOn(&run.step);
        if (only) |names| {
            var it = std.mem.splitScalar(u8, names, ',');
            while (it.next()) |name| if (std.mem.eql(u8, name, entry[0])) {
                module_step.dependOn(&run.step);
                found += 1;
            };
        }
    }
    const asked = if (only) |names| std.mem.count(u8, names, ",") + 1 else 0;
    if (found != asked) module_step.dependOn(&b.addFail("-Dmodule names a module that has no tests here").step);

    // golden: the renders of fixed inputs must be the same bytes (the tests named golden).
    const golden_step = b.step("golden", "Run the golden tests: renders of fixed inputs match their stored hashes");
    golden_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = cli, .filters = &.{"golden"} })).step);

    // Only where the helper has a sandbox to run in.
    if (target.result.os.tag == .linux) {
        // The helper as a real process: its tests get the path of the binary just built.
        const fake_helper = b.addExecutable(.{
            .name = "fake-helper",
            .root_module = b.createModule(.{
                .root_source_file = b.path("tests/fake_helper.zig"),
                .target = target,
                .optimize = optimize,
                .link_libc = false,
                .imports = &.{
                    .{ .name = "bz_core", .module = core },
                    .{ .name = "bz_isolate", .module = mods.isolate },
                },
            }),
        });
        const helper_options = b.addOptions();
        helper_options.addOptionPath("helper", decode.getEmittedBin());
        helper_options.addOptionPath("fake_helper", fake_helper.getEmittedBin());
        const helper_test = b.addTest(.{ .root_module = b.createModule(.{
            .root_source_file = b.path("tests/helper_process_test.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "bz_core", .module = core },
                .{ .name = "bz_raw", .module = raw },
                .{ .name = "bz_isolate", .module = mods.isolate },
                .{ .name = "bz_describe", .module = mods.describe },
                .{ .name = "options", .module = helper_options.createModule() },
            },
        }) });
        test_step.dependOn(&b.addRunArtifact(helper_test).step);
    }

    // What the tools that run here are made of, whatever the target.
    const host_mods = engineModules(b, b.graph.host, .safe, false);

    // install.sh run for real on releases signed with a test key; a stand-in minisign checks
    // the signatures with bz_dist.
    const fake_minisign = b.addExecutable(.{
        .name = "minisign",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/fake_minisign.zig"),
            .target = b.graph.host,
            .optimize = .safe,
            .imports = &.{.{ .name = "bz_dist", .module = host_mods.dist }},
        }),
    });
    const install_sh_options = b.addOptions();
    install_sh_options.addOptionPath("fake_minisign", fake_minisign.getEmittedBin());
    const install_sh_module = b.createModule(.{
        .root_source_file = b.path("tests/install_sh_test.zig"),
        .target = b.graph.host,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "bz_dist", .module = host_mods.dist },
            .{ .name = "options", .module = install_sh_options.createModule() },
        },
    });
    install_sh_module.addAnonymousImport("install_sh", .{ .root_source_file = b.path("install.sh") });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = install_sh_module })).step);

    // What the sources may not name, for the other systems' sake. It reads them: run every time.
    const ports_test = b.addRunArtifact(b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("tests/ports_test.zig"),
        .target = b.graph.host,
        .optimize = optimize,
    }) }));
    ports_test.has_side_effects = true;
    test_step.dependOn(&ports_test.step);

    // The README's build steps follow build.zig.zon.
    const readme_options = b.addOptions();
    readme_options.addOption([]const u8, "version", manifest.version);
    readme_options.addOption([]const u8, "zig_version", manifest.minimum_zig_version);
    const readme_module = b.createModule(.{
        .root_source_file = b.path("tests/readme_test.zig"),
        .target = b.graph.host,
        .optimize = optimize,
        .imports = &.{.{ .name = "options", .module = readme_options.createModule() }},
    });
    readme_module.addAnonymousImport("readme", .{ .root_source_file = b.path("README.md") });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = readme_module })).step);

    // The wiki follows the program: shortcuts page and clone tag.
    const wiki_module = b.createModule(.{
        .root_source_file = b.path("tests/wiki_test.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "options", .module = readme_options.createModule() },
            .{ .name = "bz_ui", .module = mods.ui },
        },
    });
    wiki_module.addAnonymousImport("shortcuts_md", .{ .root_source_file = b.path("wiki/darkroom/shortcuts.md") });
    wiki_module.addAnonymousImport("install_md", .{ .root_source_file = b.path("wiki/getting-started/install.md") });
    wiki_module.addAnonymousImport("install_it_md", .{ .root_source_file = b.path("wiki/it/getting-started/install.md") });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = wiki_module })).step);

    // LICENSE carries the embedded font's licence too.
    const license_module = b.createModule(.{
        .root_source_file = b.path("tests/license_test.zig"),
        .target = b.graph.host,
        .optimize = optimize,
    });
    license_module.addAnonymousImport("license", .{ .root_source_file = b.path("LICENSE") });
    license_module.addAnonymousImport("ofl", .{ .root_source_file = b.path("src/font/plex/OFL.txt") });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = license_module })).step);

    // window-demo: a Wayland window to look at by hand (resize it, close it).
    const window_demo = b.addExecutable(.{
        .name = "window-demo",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/window_demo.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "bz_platform", .module = mods.platform }},
        }),
    });
    test_step.dependOn(&window_demo.step);
    const run_window_demo = b.addRunArtifact(window_demo);
    run_window_demo.addPassthruArgs();
    run_window_demo.stdio = .inherit;
    b.step("window-demo", "Open a Wayland window with a test pattern (-- --system-bar)").dependOn(&run_window_demo.step);

    // font-demo: the interface's font at its sizes, in a window or as a PNG.
    const font_demo = b.addExecutable(.{
        .name = "font-demo",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/font_demo.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "bz_font", .module = mods.font },
                .{ .name = "bz_codec", .module = mods.codec },
                .{ .name = "bz_platform", .module = mods.platform },
            },
        }),
    });
    test_step.dependOn(&font_demo.step);
    const run_font_demo = b.addRunArtifact(font_demo);
    run_font_demo.addPassthruArgs();
    run_font_demo.stdio = .inherit;
    b.step("font-demo", "Show the interface's font in a Wayland window (-- --png FILE writes it instead)").dependOn(&run_font_demo.step);

    // present-demo: GPU frames in a Wayland window, through dma-buf or shared memory, timed.
    const present_demo = b.addExecutable(.{
        .name = "present-demo",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/present_demo.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{
                .{ .name = "bz_platform", .module = mods.platform },
                .{ .name = "bz_gpu", .module = mods.gpu },
                .{ .name = "bz_kernels", .module = mods.kernels },
                .{ .name = "bz_present", .module = mods.present },
            },
        }),
    });
    test_step.dependOn(&present_demo.step);
    const run_present_demo = b.addRunArtifact(present_demo);
    run_present_demo.addPassthruArgs();
    run_present_demo.stdio = .inherit;
    b.step("present-demo", "Show GPU frames in a Wayland window, timed (-- --mode auto|dmabuf|shm --frames N)").dependOn(&run_present_demo.step);

    // render-demo: a mock of the darkroom drawn by the renderer, on the GPU or the CPU, timed.
    const render_demo = b.addExecutable(.{
        .name = "render-demo",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/render_demo.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{
                .{ .name = "bz_font", .module = mods.font },
                .{ .name = "bz_codec", .module = mods.codec },
                .{ .name = "bz_platform", .module = mods.platform },
                .{ .name = "bz_gpu", .module = mods.gpu },
                .{ .name = "bz_present", .module = mods.present },
                .{ .name = "bz_render", .module = mods.render },
            },
        }),
    });
    test_step.dependOn(&render_demo.step);
    const run_render_demo = b.addRunArtifact(render_demo);
    run_render_demo.addPassthruArgs();
    run_render_demo.stdio = .inherit;
    b.step("render-demo", "Draw a mock of the darkroom with the renderer, in a window (-- --cpu --frames N --png FILE --light)").dependOn(&run_render_demo.step);

    // ui-demo: the immediate-mode core to try by hand, drawn by the renderer.
    const ui_demo = b.addExecutable(.{
        .name = "ui-demo",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/ui_demo.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{
                .{ .name = "bz_core", .module = mods.core },
                .{ .name = "bz_font", .module = mods.font },
                .{ .name = "bz_codec", .module = mods.codec },
                .{ .name = "bz_platform", .module = mods.platform },
                .{ .name = "bz_gpu", .module = mods.gpu },
                .{ .name = "bz_present", .module = mods.present },
                .{ .name = "bz_render", .module = mods.render },
                .{ .name = "bz_ui", .module = mods.ui },
            },
        }),
    });
    test_step.dependOn(&ui_demo.step);
    const run_ui_demo = b.addRunArtifact(ui_demo);
    run_ui_demo.addPassthruArgs();
    run_ui_demo.stdio = .inherit;
    b.step("ui-demo", "Try the window shell and the widgets: click, drag, Tab, scroll (-- --cpu --png FILE --png-library FILE)").dependOn(&run_ui_demo.step);

    // darkroom: `bayerz darkroom` run from the build, the decoder named (not beside it here).
    const darkroom = b.addExecutable(.{
        .name = "darkroom",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/darkroom.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{.{ .name = "bz_darkroom", .module = mods.darkroom }},
        }),
    });
    test_step.dependOn(&darkroom.step);
    const run_darkroom = b.addRunArtifact(darkroom);
    run_darkroom.addArg("--helper");
    run_darkroom.addArtifactArg(decode);
    run_darkroom.addPassthruArgs();
    run_darkroom.stdio = .inherit;
    b.step("darkroom", "Open RAWs in the darkroom, as bayerz darkroom (-- [FILE...] [--cpu] [--timings] [--png OUT | --png-100 OUT | --png-library OUT])").dependOn(&run_darkroom.step);

    // corpus: every RAW file under -Dcorpus=PATH goes through the reading code, leak-checked.
    const corpus_step = b.step("corpus", "Run the reading code on a RAW corpus (-Dcorpus=PATH)");
    const corpus_limit = b.option(u32, "corpus-limit", "Corpus step: check at most this many files");
    const corpus_exe = b.addExecutable(.{
        .name = "corpus",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/corpus.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "bz_core", .module = core },
                .{ .name = "bz_raw", .module = raw },
                .{ .name = "bz_kernels", .module = mods.kernels },
                .{ .name = "bz_isolate", .module = mods.isolate },
                .{ .name = "bz_describe", .module = mods.describe },
            },
        }),
    });
    // Built (not run) with the tests: an engine change must not break it unseen until a close.
    test_step.dependOn(&corpus_exe.step);
    if (b.option([]const u8, "corpus", "Directory of RAW files for the corpus step")) |corpus_path| {
        const run_corpus = b.addRunArtifact(corpus_exe);
        run_corpus.addArg(corpus_path);
        run_corpus.addArg("--helper");
        run_corpus.addArtifactArg(decode);
        if (corpus_limit) |limit| {
            run_corpus.addArgs(&.{ "--limit", b.fmt("{d}", .{limit}) });
        }
        if (b.option([]const u8, "corpus-part", "Corpus step: only the Kth of every N files (K/N)")) |part| run_corpus.addArgs(&.{ "--part", part });
        if (b.option(bool, "corpus-fingerprints", "Corpus step: print a fingerprint of each decoded sensor") orelse false) {
            run_corpus.addArg("--fingerprints");
        }
        run_corpus.has_side_effects = true;
        corpus_step.dependOn(&run_corpus.step);
    } else {
        corpus_step.dependOn(&b.addFail("corpus: pass -Dcorpus=PATH").step);
    }

    // cameras: the wiki's page of supported cameras, from what sample files give.
    const cameras_module = b.createModule(.{
        .root_source_file = b.path("tools/cameras.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{ .{ .name = "bz_raw", .module = raw }, .{ .name = "bz_kernels", .module = mods.kernels } },
    });
    cameras_module.addAnonymousImport("cameras_md", .{ .root_source_file = b.path("wiki/file-formats/supported-cameras.md") });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = cameras_module })).step);
    const cameras = b.addExecutable(.{ .name = "cameras", .root_module = cameras_module });
    b.step("cameras-install", "Build the supported cameras' tool in zig-out/tools").dependOn(&b.addInstallArtifact(cameras, .{ .dest_dir = .{ .override = .{ .custom = "tools" } } }).step);
    const run_cameras = b.addRunArtifact(cameras);
    run_cameras.addPassthruArgs();
    run_cameras.stdio = .inherit;
    b.step("cameras", "Supported cameras (-- survey [--reference FILE] DIR... | -- page)").dependOn(&run_cameras.step);

    // picture-read: the readers of finished pictures timed, and their pixels written to compare with another's.
    const picture_read = b.addExecutable(.{
        .name = "picture-read",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/picture_read.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{ .{ .name = "bz_raw", .module = raw }, .{ .name = "bz_isolate", .module = mods.isolate } },
        }),
    });
    b.step("picture-read-install", "Build the picture readers' tool in zig-out/tools").dependOn(&b.addInstallArtifact(picture_read, .{ .dest_dir = .{ .override = .{ .custom = "tools" } } }).step);
    const run_picture_read = b.addRunArtifact(picture_read);
    run_picture_read.addPassthruArgs();
    b.step("picture-read", "Time the readers of JPEG, PNG, WebP and TIFF (-- [--box N] [--srgb] [--out PPM] FILE...)").dependOn(&run_picture_read.step);

    // demosaic-eval: demosaicing quality on real photographs.
    const demosaic_eval = b.addExecutable(.{
        .name = "demosaic-eval",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/demosaic_eval.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "bz_core", .module = core },
                .{ .name = "bz_raw", .module = raw },
                .{ .name = "bz_kernels", .module = mods.kernels },
            },
        }),
    });
    const run_demosaic_eval = b.addRunArtifact(demosaic_eval);
    run_demosaic_eval.addPassthruArgs();
    b.step("demosaic-eval", "Measure demosaicing on real photos (-- FILE...)").dependOn(&run_demosaic_eval.step);

    // xtrans-fit: the filters of the X-Trans demosaic, made and measured.
    const xtrans_fit = b.addExecutable(.{
        .name = "xtrans-fit",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/xtrans_fit.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "bz_core", .module = core },
                .{ .name = "bz_raw", .module = raw },
                .{ .name = "bz_kernels", .module = mods.kernels },
            },
        }),
    });
    const run_xtrans_fit = b.addRunArtifact(xtrans_fit);
    run_xtrans_fit.addPassthruArgs();
    b.step("xtrans-fit", "The X-Trans demosaic's filters (-- fit OUT FACTOR:FILE... | check FACTOR:FILE...)").dependOn(&run_xtrans_fit.step);

    // denoise-eval: denoise on a series of the same frame at several ISOs.
    const denoise_eval = b.addExecutable(.{
        .name = "denoise-eval",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/denoise_eval.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "bz_core", .module = core },
                .{ .name = "bz_raw", .module = raw },
                .{ .name = "bz_kernels", .module = mods.kernels },
            },
        }),
    });
    const run_denoise_eval = b.addRunArtifact(denoise_eval);
    run_denoise_eval.addPassthruArgs();
    b.step("denoise-eval", "Measure denoise on an ISO series (-- REFERENCE FILE...)").dependOn(&run_denoise_eval.step);

    // decode-bench: the RAW decoder timed alone, as the comparison with other decoders needs.
    const decode_bench = b.addExecutable(.{
        .name = "decode-bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/decode_bench.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "bz_core", .module = core },
                .{ .name = "bz_raw", .module = raw },
            },
        }),
    });
    test_step.dependOn(&decode_bench.step);
    const run_decode_bench = b.addRunArtifact(decode_bench);
    run_decode_bench.addPassthruArgs();
    b.step("decode-bench", "Time the RAW decoder on files in memory (-- [--runs N] FILE...)").dependOn(&run_decode_bench.step);

    // encode-eval: the encoders' size and speed on a real picture.
    const encode_eval = b.addExecutable(.{
        .name = "encode-eval",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/encode_eval.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "bz_core", .module = core },
                .{ .name = "bz_codec", .module = mods.codec },
            },
        }),
    });
    const run_encode_eval = b.addRunArtifact(encode_eval);
    run_encode_eval.addPassthruArgs();
    b.step("encode-eval", "Measure the encoders on a PGM/PPM (-- IN.ppm OUTDIR)").dependOn(&run_encode_eval.step);

    // delta-e: the ΔE 2000 between two PPM pictures.
    const delta_e = b.addExecutable(.{
        .name = "delta-e",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/delta_e.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "bz_core", .module = core }},
        }),
    });
    const run_delta_e = b.addRunArtifact(delta_e);
    run_delta_e.addPassthruArgs();
    b.step("delta-e", "ΔE 2000 between two PPM pictures (-- A.ppm B.ppm)").dependOn(&run_delta_e.step);

    // camera-entry: the camera database entry of the camera that took a DNG.
    const camera_entry = b.addExecutable(.{
        .name = "camera-entry",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/camera_entry.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "bz_core", .module = core },
                .{ .name = "bz_raw", .module = raw },
            },
        }),
    });
    const run_camera_entry = b.addRunArtifact(camera_entry);
    run_camera_entry.addPassthruArgs();
    b.step("camera-entry", "Print the camera database entry of a DNG (-- FILE.dng)").dependOn(&run_camera_entry.step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = camera_entry.root_module })).step);

    // vk-gen: the Vulkan bindings (src/gpu/vk.zig) from the Khronos registry.
    const vk_gen = b.addExecutable(.{
        .name = "vk-gen",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/vk_gen.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const run_vk_gen = b.addRunArtifact(vk_gen);
    run_vk_gen.addPassthruArgs();
    b.step("vk-gen", "Generate the Vulkan bindings (-- VK.XML src/gpu/vk.zig [--c-check OUT.c])").dependOn(&run_vk_gen.step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = vk_gen.root_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("tools/spirv_fix.zig"),
        .target = target,
        .optimize = optimize,
    }) })).step);

    // strings-review: every word of the interface beside its translation, a Markdown table.
    const strings_review = b.addExecutable(.{
        .name = "strings-review",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/strings_review.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "bz_ui", .module = mods.ui }},
        }),
    });
    const run_strings_review = b.addRunArtifact(strings_review);
    run_strings_review.addPassthruArgs();
    b.step("strings-review", "Every word in English beside its Italian, a Markdown table (-- [it])").dependOn(&run_strings_review.step);

    // gpu-diff: the developing chain on the CPU and on the GPU, stage by stage, on one RAW file.
    const gpu_diff = b.addExecutable(.{
        .name = "gpu-diff",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/gpu_diff.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{
                .{ .name = "bz_core", .module = core },
                .{ .name = "bz_raw", .module = raw },
                .{ .name = "bz_kernels", .module = mods.kernels },
                .{ .name = "bz_codec", .module = mods.codec },
                .{ .name = "bz_gpu", .module = mods.gpu },
            },
        }),
    });
    const run_gpu_diff = b.addRunArtifact(gpu_diff);
    run_gpu_diff.addPassthruArgs();
    b.step("gpu-diff", "Compare the CPU and GPU chains stage by stage (-- FILE [--region X,Y,W,H] [--worst N] [--device N] [--ev STOPS])").dependOn(&run_gpu_diff.step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = gpu_diff.root_module })).step);

    // memcheck: the executables under valgrind; any error or leak fails (exit code 99). Renders
    // run on the CPU: the GPU driver's own code (Mesa) is not clean under valgrind.
    const memcheck_step = b.step("memcheck", "Run the executables under valgrind memcheck");
    const valgrind = b.findProgramLazy(.{ .names = &.{"valgrind"} });
    const MemcheckCase = struct {
        exe: *std.Build.Step.Compile,
        args: []const []const u8,
        /// Append a synthetic ORF's path after `args`: the OM-1 one (metadata and preview) or a
        /// small one with sensor data.
        fixture: enum { none, om1, sensor, dng } = .none,
        /// Then "-o" and a path in the cache, named so.
        output: ?[]const u8 = null,
        exit_code: u8 = 0,
        stderr_match: ?[]const u8 = null,
    };
    // A synthetic OM-1 ORF, written at build time, for the commands that read a file.
    const make_fixture = b.addExecutable(.{
        .name = "make-fixture",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/make_fixture.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "bz_raw", .module = raw }},
        }),
    });
    const make_fixtures = b.addRunArtifact(make_fixture);
    const fixture = make_fixtures.addOutputFileArg("om1.orf");
    const sensor_fixture = make_fixtures.addOutputFileArg("sensor.orf");
    const dng_fixture = make_fixtures.addOutputFileArg("shot.dng");
    const memcheck_cases = [_]MemcheckCase{
        .{ .exe = bayerz, .args = &.{"--version"} },
        .{ .exe = bayerz, .args = &.{"--help"} },
        .{ .exe = bayerz, .args = &.{ "--json", "help" } },
        .{ .exe = bayerz, .args = &.{ "version", "--json" } },
        .{ .exe = bayerz, .args = &.{"verison"}, .exit_code = 2, .stderr_match = "did you mean 'version'" },
        .{ .exe = bayerz, .args = &.{"info"}, .fixture = .om1 },
        .{ .exe = bayerz, .args = &.{ "--json", "info" }, .fixture = .om1 },
        .{ .exe = bayerz, .args = &.{ "info", "--structure" }, .fixture = .om1 },
        .{ .exe = bayerz, .args = &.{ "--json", "info", "--structure" }, .fixture = .om1 },
        .{ .exe = bayerz, .args = &.{ "info", "build.zig" }, .exit_code = 4, .stderr_match = "not supported yet" },
        .{ .exe = bayerz, .args = &.{ "info", "/nonexistent.orf" }, .exit_code = 1, .stderr_match = "no such file" },
        .{ .exe = bayerz, .args = &.{"dump"}, .fixture = .sensor, .output = "sensor.pgm" },
        .{ .exe = bayerz, .args = &.{ "--json", "dump", "--preview" }, .fixture = .om1, .output = "preview.jpg" },
        .{ .exe = bayerz, .args = &.{"dump"}, .fixture = .om1, .output = "none.pgm", .exit_code = 4, .stderr_match = "not supported yet" },
        .{ .exe = bayerz, .args = &.{ "render", "--backend", "cpu" }, .fixture = .dng, .output = "shot.png" },
        .{ .exe = bayerz, .args = &.{ "--json", "render", "--backend", "cpu", "--quality", "80" }, .fixture = .dng, .output = "shot.jpg" },
        .{ .exe = bayerz, .args = &.{ "render", "--backend", "cpu" }, .fixture = .om1, .output = "none.tif", .exit_code = 4, .stderr_match = "not supported yet" },
        .{ .exe = decode, .args = &.{"--version"} },
    };
    // Both executables in one directory, as installed: `bayerz` finds `bayerz-decode` there.
    const side_by_side = b.addWriteFiles();
    _ = side_by_side.addCopyFile(bayerz.getEmittedBin(), "bayerz");
    _ = side_by_side.addCopyFile(decode.getEmittedBin(), "bayerz-decode");
    for (memcheck_cases) |case| {
        const run = std.Build.Step.Run.create(b, b.fmt("memcheck {s} {s}", .{ case.exe.name, std.mem.join(b.allocator, " ", case.args) catch @panic("OOM") }));
        run.addFileArg(valgrind);
        run.addArgs(&.{ "--quiet", "--leak-check=full", "--show-leak-kinds=all", "--errors-for-leak-kinds=all", "--error-exitcode=99" });
        // Valgrind's own messages go to a file in the cache: a Run step fails on any stderr, and
        // the debug info reader warns about lines it cannot handle. Errors still end in exit code 99.
        _ = run.addPrefixedOutputFileArg("--log-file=", "valgrind.log");
        run.addPrefixedFileArg("--suppressions=", b.path("tests/valgrind.supp"));
        run.addFileArg(side_by_side.getDirectory().path(b, case.exe.name));
        run.addArgs(case.args);
        switch (case.fixture) {
            .none => {},
            .om1 => run.addFileArg(fixture),
            .sensor => run.addFileArg(sensor_fixture),
            .dng => run.addFileArg(dng_fixture),
        }
        if (case.output) |name| {
            run.addArg("-o");
            _ = run.addOutputFileArg(name);
        }
        run.expectExitCode(case.exit_code);
        if (case.stderr_match) |text| run.expectStdErrMatch(text);
        run.has_side_effects = true;
        memcheck_step.dependOn(&run.step);
    }

    // The leak check itself is checked: a program that leaks must exit with 70
    // (core.ProcessAllocator.exit_code_leak) whenever runtime safety is on.
    if (optimize == .debug or optimize == .safe) {
        const probe = b.addExecutable(.{
            .name = "leak-probe",
            .root_module = b.createModule(.{
                .root_source_file = b.path("tests/leak_probe.zig"),
                .target = target,
                .optimize = optimize,
                .imports = &.{.{ .name = "bz_core", .module = core }},
            }),
        });
        const run_probe = b.addRunArtifact(probe);
        run_probe.expectExitCode(70);
        run_probe.expectStdErrMatch("leaked");
        run_probe.has_side_effects = true;
        memcheck_step.dependOn(&run_probe.step);
    }

    // bench: always optimised; baselines per machine in bench/baselines/.
    const fast_mods = engineModules(b, target, .fast, true);
    // The helper as Bayerz ships it, for the pool case.
    const bench_helper = b.addExecutable(.{
        .name = "bayerz-decode",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/decode_main.zig"),
            .target = target,
            .optimize = .fast,
            .link_libc = false,
            .imports = &.{
                .{ .name = "bz_core", .module = fast_mods.core },
                .{ .name = "bz_isolate", .module = fast_mods.isolate },
            },
        }),
    });
    const bench_options = b.addOptions();
    bench_options.addOptionPath("helper", bench_helper.getEmittedBin());
    const bench_exe = b.addExecutable(.{
        .name = "bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/main.zig"),
            .target = target,
            .optimize = .fast,
            .link_libc = true,
            .imports = &.{
                .{ .name = "bz_core", .module = fast_mods.core },
                .{ .name = "bz_raw", .module = fast_mods.raw },
                .{ .name = "bz_kernels", .module = fast_mods.kernels },
                .{ .name = "bz_isolate", .module = fast_mods.isolate },
                .{ .name = "bz_codec", .module = fast_mods.codec },
                .{ .name = "bz_gpu", .module = fast_mods.gpu },
                .{ .name = "bz_analysis", .module = fast_mods.analysis },
                .{ .name = "bz_font", .module = fast_mods.font },
                .{ .name = "bz_render", .module = fast_mods.render },
                .{ .name = "bz_ui", .module = fast_mods.ui },
                .{ .name = "bench_options", .module = bench_options.createModule() },
            },
        }),
    });
    const run_bench = b.addRunArtifact(bench_exe);
    run_bench.addDirectoryArg(b.path("bench/baselines"));
    run_bench.addPassthruArgs();
    run_bench.has_side_effects = true;
    b.step("bench", "Run benchmarks against this machine's baseline (-- --save to store)").dependOn(&run_bench.step);
    // The benchmarks built (not run) with the tests, in the tests' mode: an engine change must
    // not break them unseen until a close.
    const bench_check_options = b.addOptions();
    bench_check_options.addOptionPath("helper", bench_helper.getEmittedBin());
    const bench_check = b.addExecutable(.{
        .name = "bench-check",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{
                .{ .name = "bz_core", .module = mods.core },
                .{ .name = "bz_raw", .module = mods.raw },
                .{ .name = "bz_kernels", .module = mods.kernels },
                .{ .name = "bz_isolate", .module = mods.isolate },
                .{ .name = "bz_codec", .module = mods.codec },
                .{ .name = "bz_gpu", .module = mods.gpu },
                .{ .name = "bz_analysis", .module = mods.analysis },
                .{ .name = "bz_font", .module = mods.font },
                .{ .name = "bz_render", .module = mods.render },
                .{ .name = "bz_ui", .module = mods.ui },
                .{ .name = "bench_options", .module = bench_check_options.createModule() },
            },
        }),
    });
    test_step.dependOn(&bench_check.step);

    // test-windows: the engine's tests built for Windows and run under Wine (`-fwine`), so no
    // module drifts into Linux-only code. The sandbox and what needs it (isolate, cli, the
    // executables) come with the Windows port.
    const windows_step = b.step("test-windows", "Run the engine's tests built for Windows, under Wine (needs -fwine)");
    const windows_mods = engineModules(b, b.resolveTargetQuery(.{ .cpu_arch = .x86_64, .os_tag = .windows }), optimize, true);
    for ([_]*std.Build.Module{ windows_mods.core, windows_mods.raw, windows_mods.describe, windows_mods.kernels, windows_mods.codec, windows_mods.gpu, windows_mods.pipe, windows_mods.modules, windows_mods.edit, windows_mods.analysis, windows_mods.dist, windows_mods.platform, windows_mods.font, windows_mods.ui }) |mod| {
        windows_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }

    // window-demo-windows: the same demo built for Windows, run under Wine (needs -fwine).
    const window_demo_win = b.addExecutable(.{
        .name = "window-demo",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/window_demo.zig"),
            .target = windows_mods.platform.resolved_target.?,
            .optimize = optimize,
            .imports = &.{.{ .name = "bz_platform", .module = windows_mods.platform }},
        }),
    });
    test_step.dependOn(&window_demo_win.step);
    const run_window_demo_win = b.addRunArtifact(window_demo_win);
    run_window_demo_win.addPassthruArgs();
    run_window_demo_win.stdio = .inherit;
    b.step("window-demo-windows", "Open the window demo as a Win32 window, under Wine (needs -fwine; -- --seconds N)").dependOn(&run_window_demo_win.step);

    // release: the archives and SHA256SUMS in zig-out/release/VERSION (one folder per version,
    // so an upload of it never carries another version's files), the same bytes from the same
    // commit on any machine. -Drelease-time is the archive's file time, the commit's
    // (git log -1 --format=%ct).
    const release_step = b.step("release", "Build the release archives and SHA256SUMS into zig-out/release/VERSION (-Drelease-time=SECONDS)");
    const release_tool = b.addExecutable(.{
        .name = "release",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/release.zig"),
            .target = b.graph.host,
            .optimize = .safe,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = release_tool.root_module })).step);
    // sign: minisign keys and signatures for the release (bayerz-sign keygen | sign | verify).
    const sign_tool = b.addExecutable(.{
        .name = "bayerz-sign",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/sign.zig"),
            .target = b.graph.host,
            .optimize = .safe,
            .link_libc = false,
            .imports = &.{
                .{ .name = "bz_core", .module = host_mods.core },
                .{ .name = "bz_dist", .module = host_mods.dist },
            },
        }),
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = sign_tool.root_module })).step);
    const run_sign = b.addRunArtifact(sign_tool);
    run_sign.addPassthruArgs();
    run_sign.stdio = .inherit;
    b.step("sign", "Make release keys and signatures (-- keygen SECRET PUBLIC | sign SECRET FILE | verify PUBLIC FILE)").dependOn(&run_sign.step);

    if (b.option(u64, "release-time", "Release step: the archives' file time, in seconds since 1970")) |time| {
        const pack = b.addRunArtifact(release_tool);
        const dist = pack.addOutputDirectoryArg("release");
        pack.addArgs(&.{ "--mtime", b.fmt("{d}", .{time}) });
        // What is new, for the window to show before an update: signed with the archives.
        pack.addArg("--file");
        pack.addPrefixedFileArg("CHANGELOG.md=", b.path("CHANGELOG.md"));
        for (release_targets) |rt| {
            const rt_target = b.resolveTargetQuery(std.Target.Query.parse(rt.query) catch @panic("bad release target"));
            const rt_mods = engineModules(b, rt_target, .fast, true);
            const decode_exe = executables(b, rt_target, .fast, rt_mods, true).decode;
            // Built once, with its symbols: what is shipped is it without them, and it is kept
            // here. A crash in a log gives addresses, `addr2line -Cfipe` on it their lines.
            const symbols = executables(b, rt_target, .fast, rt_mods, false).bayerz.getEmittedBin();
            const stripping = b.addRunArtifact(release_tool);
            stripping.addArg("--strip");
            stripping.addFileArg(symbols);
            const shipped = stripping.addOutputFileArg("bayerz");
            release_step.dependOn(&b.addInstallFile(symbols, b.fmt("release-symbols/{s}/bayerz-{s}", .{ manifest.version, rt.name })).step);
            pack.addArgs(&.{ "--archive", b.fmt("bayerz-{s}-{s}", .{ manifest.version, rt.name }) });
            pack.addArg("-x");
            pack.addPrefixedFileArg("bayerz=", shipped);
            pack.addArg("-x");
            pack.addPrefixedFileArg("bayerz-decode=", decode_exe.getEmittedBin());
            pack.addPrefixedFileArg("LICENSE=", b.path("LICENSE"));
        }
        release_step.dependOn(&b.addInstallDirectory(.{ .source_dir = dist, .install_dir = .prefix, .install_subdir = b.fmt("release/{s}", .{manifest.version}) }).step);
    } else {
        release_step.dependOn(&b.addFail("release: pass -Drelease-time=$(git log -1 --format=%ct)").step);
    }

    // check: everything `test` runs, built and not run, so for any -Dtarget. check-ports: that
    // for the systems Bayerz is being brought to, on any machine and with none of theirs.
    const check_step = b.step("check", "Build everything the tests run, for -Dtarget, running nothing");
    for (test_step.dependencies.items) |step| {
        const run = step.cast(std.Build.Step.Run) orelse {
            check_step.dependOn(step);
            continue;
        };
        if (run.producer) |exe| check_step.dependOn(&exe.step);
    }
    check_step.dependOn(&bayerz.step);
    check_step.dependOn(&decode.step);
    const ports_step = b.step("check-ports", "Build the programs and every test for macOS and Windows, running nothing");
    var last: ?*std.Build.Step = null;
    for ([_][]const u8{ "aarch64-macos", "x86_64-windows" }) |port| {
        const nested: *std.Build.Step.Run = .create(b, b.fmt("check {s}", .{port}));
        nested.addFileArg(.zig_exe);
        nested.addArgs(&.{ "build", "check", b.fmt("-Dtarget={s}", .{port}), "--summary", "line" });
        nested.setCwd(b.path("."));
        nested.stdio = .inherit;
        nested.has_side_effects = true;
        // One at a time: each is a whole build.
        if (last) |l| nested.step.dependOn(l);
        last = &nested.step;
        ports_step.dependOn(&nested.step);
    }

    const fmt_paths: []const std.Build.LazyPath = &.{ b.path("build.zig"), b.path("build.zig.zon"), b.path("src"), b.path("tools"), b.path("bench"), b.path("tests") };
    b.step("fmt", "Format all sources").dependOn(&b.addFmt(.{ .paths = fmt_paths }).step);
    b.step("fmt-check", "Check formatting").dependOn(&b.addFmt(.{ .paths = fmt_paths, .check = true }).step);
}
