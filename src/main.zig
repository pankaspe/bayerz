//! `bayerz` entry point: CLI now, GUI later (design_doc/architecture.md §3).

const std = @import("std");
const cli = @import("bz_cli");

pub fn main(init: std.process.Init) !u8 {
    const args = try init.minimal.args.toSlice(init.arena.allocator());

    var out_buf: [4096]u8 = undefined;
    var err_buf: [1024]u8 = undefined;
    var out_file: std.Io.File.Writer = .init(.stdout(), init.io, &out_buf);
    var err_file: std.Io.File.Writer = .init(.stderr(), init.io, &err_buf);

    const code = try cli.run(args[1..], &out_file.interface, &err_file.interface);
    try out_file.interface.flush();
    try err_file.interface.flush();
    return @backingInt(code);
}
