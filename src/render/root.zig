//! bz_render: the interface's frames drawn from a list of shapes, text and images, on the GPU
//! or on the CPU (the reference), with the same pixel function (`bz_kernels.ui`).

const std = @import("std");

pub const Renderer = @import("Renderer.zig");

test {
    std.testing.refAllDecls(@This());
    _ = @import("tests/renderer_test.zig");
}
