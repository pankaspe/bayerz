//! Linux's system calls, on Linux only. The standard library's `os.linux` compiles for every
//! system, and there its calls would go to another kernel with Linux's numbers: here they do
//! not exist elsewhere, so code that would make one does not build. Always taken from here
//! (a test looks for the other name in the sources).

const std = @import("std");
const builtin = @import("builtin");

pub const linux = if (builtin.os.tag == .linux) std.os.linux else struct {};
