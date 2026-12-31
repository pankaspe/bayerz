//! Benchmark harness.
//!
//! Usage: bench <baselines-dir> [--save | --only NAME-PREFIX] [--tolerance PERCENT]
//!              [--gpu-batch-us MICROSECONDS]
//!
//! Runs every case in cases.zig, reports the median time per run, and compares it with the
//! baseline stored for this machine (`<baselines-dir>/<hostname>.zon`). A case slower than
//! the baseline by more than the tolerance (default 5 %) fails the run. `--save` writes the
//! current results as the new baseline. Baselines are per machine: timings do not travel.
//! `--gpu-batch-us` sets the GPU cases' batch size (`Context.batch_ns`), to measure what the
//! batches cost; never with `--save`.

const std = @import("std");
const builtin = @import("builtin");
const cases = @import("cases.zig");

const warmup_runs = 3;
const max_runs = 31;
const min_runs = 5;
const time_budget_ns = 3 * std.time.ns_per_s;

const Result = struct {
    name: []const u8,
    median_ns: u64,
};

const Baseline = struct {
    results: []const Result,
};

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const gpa = init.gpa;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);

    var out_buf: [4096]u8 = undefined;
    var out_file: std.Io.File.Writer = .init(.stdout(), io, &out_buf);
    const out = &out_file.interface;
    defer out.flush() catch {};

    if (args.len < 2) return usage(out);
    var save = false;
    var tolerance: f64 = 5.0;
    var only: ?[]const u8 = null;
    var i: usize = 2;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--save")) {
            save = true;
        } else if (std.mem.eql(u8, args[i], "--tolerance") and i + 1 < args.len) {
            i += 1;
            tolerance = std.fmt.parseFloat(f64, args[i]) catch return usage(out);
            // NaN would turn every comparison false and silence the gate.
            if (!(tolerance >= 0 and tolerance <= 1000)) return usage(out);
        } else if (std.mem.eql(u8, args[i], "--only") and i + 1 < args.len) {
            i += 1;
            only = args[i];
        } else if (std.mem.eql(u8, args[i], "--gpu-batch-us") and i + 1 < args.len) {
            i += 1;
            const us = std.fmt.parseInt(u64, args[i], 10) catch return usage(out);
            if (us == 0 or us > 1_000_000) return usage(out);
            cases.gpu_batch_ns = us * std.time.ns_per_us;
        } else return usage(out);
    }
    // A baseline holds every case, measured as the program runs them.
    if (save and (only != null or cases.gpu_batch_ns != null)) return usage(out);

    var host_buf: [256]u8 = undefined;
    const host = try hostName(&host_buf);
    const baseline_name = try std.fmt.allocPrint(arena, "{s}.zon", .{host});

    var dir = try std.Io.Dir.cwd().createDirPathOpen(io, args[1], .{});
    defer dir.close(io);
    const baseline = loadBaseline(io, gpa, arena, dir, baseline_name) catch |err| switch (err) {
        error.FileNotFound => null,
        else => return err,
    };

    var results: [cases.all.len]Result = undefined;
    var regressions: u32 = 0;
    try out.print("{s:<32} {s:>12} {s:>12} {s:>8}\n", .{ "case", "median", "baseline", "delta" });
    inline for (cases.all, &results) |Case, *result| skip: {
        if (only) |prefix| if (!std.mem.startsWith(u8, Case.name, prefix)) break :skip;
        // A case that cannot run on this machine (a GPU case with no GPU) reads 0 and is left out.
        const median = measure(Case, io, gpa) catch |e| if (e == error.Unsupported) 0 else return e;
        result.* = .{ .name = Case.name, .median_ns = median };
        if (median == 0) {
            try out.print("{s:<32} {s:>12}\n", .{ Case.name, "unsupported" });
        } else {
            try out.print("{s:<32} {d:>9.3} ms", .{ Case.name, ms(result.median_ns) });
            if (findResult(baseline, Case.name)) |base| {
                const delta = (@as(f64, @floatFromInt(result.median_ns)) / @as(f64, @floatFromInt(base)) - 1.0) * 100.0;
                const regressed = delta > tolerance;
                if (regressed) regressions += 1;
                var delta_buf: [32]u8 = undefined;
                const delta_text = try std.fmt.bufPrint(&delta_buf, "{s}{d:.1}%", .{ if (delta >= 0) "+" else "-", @abs(delta) });
                try out.print(" {d:>9.3} ms {s:>8}{s}\n", .{ ms(base), delta_text, if (regressed) "  REGRESSION" else "" });
            } else {
                try out.writeAll("            —        —\n");
            }
        }
    }

    if (save) {
        var buf: std.Io.Writer.Allocating = .init(gpa);
        defer buf.deinit();
        try std.zon.stringify.serialize(Baseline{ .results = &results }, .{}, &buf.writer);
        try buf.writer.writeByte('\n');
        try dir.writeFile(io, .{ .sub_path = baseline_name, .data = buf.written() });
        try out.print("\nbaseline saved: {s}/{s}\n", .{ args[1], baseline_name });
        return 0;
    }
    if (baseline == null) {
        try out.print("\nno baseline for '{s}': run with --save to create one\n", .{host});
        return 0;
    }
    try out.print("\nresult: {s} ({d} regression(s) over {d:.1}%)\n", .{ if (regressions == 0) "OK" else "FAIL", regressions, tolerance });
    return if (regressions == 0) 0 else 1;
}

fn measure(comptime Case: type, io: std.Io, gpa: std.mem.Allocator) !u64 {
    var c = try Case.init(gpa, io);
    defer c.deinit(gpa);
    for (0..warmup_runs) |_| c.run();

    var samples: [max_runs]u64 = undefined;
    var n: usize = 0;
    var spent: u64 = 0;
    while (n < max_runs and (n < min_runs or spent < time_budget_ns)) : (n += 1) {
        const t0 = std.Io.Timestamp.now(io, .awake);
        c.run();
        const dt: u64 = @intCast(t0.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds);
        samples[n] = dt;
        spent += dt;
    }
    std.mem.sort(u64, samples[0..n], {}, std.sort.asc(u64));
    return samples[n / 2];
}

fn loadBaseline(io: std.Io, gpa: std.mem.Allocator, arena: std.mem.Allocator, dir: std.Io.Dir, name: []const u8) !?Baseline {
    const source = try dir.readFileAllocOptions(io, name, arena, .limited(1 << 20), .of(u8), 0);
    var diagnostics: std.zon.parse.Diagnostics = undefined; // filled by fromSlice, in `arena`
    return std.zon.parse.fromSlice(Baseline, .{
        .gpa = gpa,
        .arena = arena,
        .source = source,
        .diagnostics = &diagnostics,
    }) catch |err| {
        if (err == error.ParseZon) diagnostics.log(name);
        return err;
    };
}

fn findResult(baseline: ?Baseline, name: []const u8) ?u64 {
    const b = baseline orelse return null;
    for (b.results) |r| {
        if (r.median_ns != 0 and std.mem.eql(u8, r.name, name)) return r.median_ns;
    }
    return null;
}

fn ms(ns: u64) f64 {
    return @as(f64, @floatFromInt(ns)) / std.time.ns_per_ms;
}

fn usage(out: *std.Io.Writer) !u8 {
    try out.writeAll("Usage: bench <baselines-dir> [--save | --only NAME-PREFIX] [--tolerance PERCENT] [--gpu-batch-us MICROSECONDS]\n");
    return 2;
}

/// This machine's name, for its baseline.
fn hostName(buf: *[256]u8) ![]const u8 {
    if (builtin.os.tag == .windows) return "windows";
    comptime std.debug.assert(std.posix.HOST_NAME_MAX <= 256);
    return std.posix.gethostname(buf[0..std.posix.HOST_NAME_MAX]);
}
