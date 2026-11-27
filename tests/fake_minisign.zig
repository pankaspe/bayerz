//! Stands in for `minisign` in the installer's tests, so they need no minisign installed:
//! `minisign -Vqm FILE -x SIG -P KEY` (the only call `install.sh` makes) checks the signature
//! with bz_dist's verifier and exits 0 when it holds, 1 otherwise. Never installed.

const std = @import("std");
const minisign = @import("bz_dist").minisign;

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    var file: ?[]const u8 = null;
    var sig: ?[]const u8 = null;
    var key: ?[]const u8 = null;
    var i: usize = 1;
    while (i + 1 < args.len) : (i += 2) {
        const value = args[i + 1];
        if (std.mem.eql(u8, args[i], "-Vqm")) file = value else if (std.mem.eql(u8, args[i], "-x")) sig = value else if (std.mem.eql(u8, args[i], "-P")) key = value else return 2;
    }
    if (i != args.len) return 2;
    const cwd = std.Io.Dir.cwd();
    const message = try cwd.readFileAlloc(io, file orelse return 2, arena, .limited(1 << 20));
    const sig_text = try cwd.readFileAlloc(io, sig orelse return 2, arena, .limited(minisign.max_signature_file));
    const pk = minisign.PublicKey.fromBase64(key orelse return 2) catch return 1;
    const signature = minisign.Signature.fromFile(sig_text) catch return 1;
    signature.verify(pk, message) catch return 1;
    return 0;
}
