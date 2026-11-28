//! bz_present: frames made on the GPU, shown in a window. Two ways: through shared memory (the
//! device writes host memory, the platform copies it into its own buffer: any platform, any
//! device) and, on Wayland when the compositor takes buffers from this GPU, through dma-buf
//! buffers the device writes and the compositor reads as they are, with no copy.

const std = @import("std");

pub const Presenter = @import("Presenter.zig");

test {
    std.testing.refAllDecls(@This());
    _ = @import("tests/presenter_test.zig");
}
