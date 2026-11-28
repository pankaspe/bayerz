//! A moving test picture for showing frames: greys across, a band travelling with the frame
//! number, a checker in the top-left corner. Integer arithmetic only: the device and the CPU
//! make the same bits.

/// The picture is `width` × `height`, written at pixel `offset` of the buffer in rows of
/// `stride` pixels, as `0xAARRGGBB` (opaque).
pub const Push = extern struct {
    width: u32,
    height: u32,
    offset: u32,
    stride: u32,
    frame: u32,
};

pub fn pixel(x: u32, y: u32, width: u32, height: u32, frame: u32) u32 {
    var r: u32 = if (width > 1) x * 255 / (width - 1) else 0;
    var g = r;
    var b: u32 = if (height > 1) y * 255 / (height - 1) else 0;
    const band = @max(width / 16, 1);
    const at = (frame % (1 << 24)) * 8 % (width + band);
    if (x < at and x + band >= at) {
        r = 230;
        g = 180;
        b = 40;
    } else if (x < 128 and y < 128 and (x / 16 + y / 16) % 2 == 0) {
        r = 255 - r;
        g = 255 - g;
        b = 255 - b;
    }
    return 0xff000000 | r << 16 | g << 8 | b;
}

/// The whole picture into `out`.
pub fn fill(out: []u32, p: Push) void {
    for (0..p.height) |y| {
        const row = out[p.offset + y * p.stride ..][0..p.width];
        for (row, 0..) |*v, x| v.* = pixel(@intCast(x), @intCast(y), p.width, p.height, p.frame);
    }
}
