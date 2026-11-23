const std = @import("std");
const testing = std.testing;
const spirv = @import("bz_spirv");

const Op = enum(u16) {
    capability = 17,
    entry_point = 15,
    execution_mode = 16,
    decorate = 71,
    _,
};

/// What a blob declares, read by walking its instructions.
const Summary = struct {
    shader: bool = false,
    kernel: bool = false,
    entries: u32 = 0,
    compute_main: bool = false,
    local_size: [3]u32 = .{ 0, 0, 0 },
    binding_0_0: bool = false,
};

fn summarize(bytes: []align(4) const u8) !Summary {
    try testing.expect(bytes.len % 4 == 0 and bytes.len > 20);
    const words: []const u32 = @ptrCast(bytes);
    try testing.expectEqual(@as(u32, 0x07230203), words[0]);
    try testing.expect(words[1] >= 0x00010300 and words[1] <= 0x00010500); // 1.3 to 1.5: Vulkan 1.1 to 1.2
    var s: Summary = .{};
    var set: ?u32 = null;
    var binding: ?u32 = null;
    var i: usize = 5;
    while (i < words.len) {
        const count = words[i] >> 16;
        try testing.expect(count != 0 and i + count <= words.len);
        const args = words[i + 1 .. i + count];
        switch (@as(Op, @fromBackingInt(@intCast(words[i] & 0xffff)))) {
            .capability => {
                if (args[0] == 1) s.shader = true;
                if (args[0] == 6) s.kernel = true;
            },
            .entry_point => {
                s.entries += 1;
                // GLCompute, named "main" (little-endian "main\0").
                if (args[0] == 5 and args[2] == 0x6e69616d and args[3] == 0) s.compute_main = true;
            },
            .execution_mode => if (args[1] == 17) {
                s.local_size = .{ args[2], args[3], args[4] };
            },
            .decorate => switch (args[1]) {
                33 => binding = args[2],
                34 => set = args[2],
                else => {},
            },
            _ => {},
        }
        i += count;
    }
    s.binding_0_0 = set == 0 and binding == 0;
    return s;
}

test "the exposure kernel is a Vulkan compute shader" {
    const s = try summarize(spirv.exposure);
    try testing.expect(s.shader and !s.kernel);
    try testing.expectEqual(@as(u32, 1), s.entries);
    try testing.expect(s.compute_main);
    try testing.expectEqual([3]u32{ 64, 1, 1 }, s.local_size);
    try testing.expect(s.binding_0_0);
}
