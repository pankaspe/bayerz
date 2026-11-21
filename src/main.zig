//! `bayerz` entry point: CLI now, GUI later (design_doc/architecture.md §3).

const std = @import("std");
const core = @import("bz_core");
const cli = @import("bz_cli");

pub fn main(init: std.process.Init) !u8 {
    var process_allocator: core.ProcessAllocator = .init(init.gpa);
    defer process_allocator.finish();
    const gpa = process_allocator.allocator();

    const args = try init.minimal.args.toSlice(init.arena.allocator());

    var out_buf: [4096]u8 = undefined;
    var err_buf: [1024]u8 = undefined;
    var out_file: std.Io.File.Writer = .init(.stdout(), init.io, &out_buf);
    var err_file: std.Io.File.Writer = .init(.stderr(), init.io, &err_buf);

    // A closed stdout or stderr (e.g. `bayerz ... | head`) is a plain failure: no stack trace,
    // nothing written to stderr behind the back of a `--json` caller.
    const failure = @backingInt(cli.ExitCode.failure);
    const code = cli.run(gpa, args[1..], &out_file.interface, &err_file.interface) catch return failure;
    out_file.interface.flush() catch return failure;
    err_file.interface.flush() catch return failure;
    return @backingInt(code);
}
