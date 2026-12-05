# The GPU backend today, and what Metal must provide

## How a kernel is written (one source, every backend)

```
src/kernels/NAME.zig        the pixel math: plain Zig on @Vector(4, f32), plus its Push struct
├── CPU: compiled natively, run over tiles on a thread pool          (the reference)
└── GPU: src/kernels/gpu/NAME.zig, an entry point that calls the same functions,
         compiled by Zig's own SPIR-V backend, embedded in `bayerz` with @embedFile
```

An entry point, the whole of `src/kernels/gpu/exposure.zig`:

```zig
const Buffer = extern struct { pixels: [k.gpu_max_pixels]core.Pixel };

const push = @extern(*addrspace(.push_constant) const k.exposure.Push, .{ .name = "push" });
const image = @extern(*addrspace(.storage_buffer) Buffer, .{
    .name = "image",
    .decoration = .{ .descriptor = .{ .set = 0, .binding = 0 } },
});

export fn main() callconv(.{ .spirv_kernel = .{ .x = k.workgroup, .y = 1, .z = 1 } }) void {
    const i = @workGroupId(0) * k.workgroup + @workItemId(0);
    if (i < push.count) image.pixels[i] = k.exposure.pixel(image.pixels[i], push.factor);
}
```

The model every kernel follows (`src/kernels/gpu/common.zig`):

- **Bindings**: descriptor set 0 only, bindings `0..n-1`, all storage buffers. A buffer is
  declared as a large fixed array (run-time-sized arrays cannot be indexed on this target); the
  kernel guards every index with counts from its push constants.
- **Push constants**: one `extern struct` per kernel, defined beside the CPU kernel, at most a
  few hundred bytes.
- **Dispatch**: one-dimensional, workgroups of `k.workgroup` (64) invocations, up to 2^20
  workgroups in x. No shared (threadgroup) memory, no atomics, no images or samplers today.
- The list of entry points is `gpu_kernels` in `build.zig` (20 today, including the
  interface's `ui` and `window`, and `display`, which turns a developed picture into the
  screen's words for the darkroom). `ui` has six bindings since 0.10.1: the sixth is the
  photos, a device buffer the darkroom's develops write and the interface reads.

What Zig 0.17.1's SPIR-V backend emits, worth knowing before translating it: SPIR-V 1.0 that
uses the `StorageBuffer` class (`tools/spirv_fix.zig` raises the version word to 1.3); the
capabilities `Shader`, `Int64` and `PhysicalStorageBufferAddresses` with the
`PhysicalStorageBuffer64` addressing model even when no physical pointer is used; built in
**Debug only** (every release mode crashes the backend). Read "GPU surprises" in
`docs/buglog.md` before writing or changing any kernel: run-time indexing of push constants,
no whole-struct copies out of push constants, `@bitCast` not `@intCast` between `u32` and `i32`, no `@max(i32, 0)` (narrows to `u31`: clamp with branches),
no vectors in `extern struct`, no exact division on the device.

## The host side (`bz_gpu`, `src/gpu`)

| File | Role | Vulkan objects |
|---|---|---|
| `Context.zig` | device and compute queue; `upload`/`download` through a 32 MiB staging buffer; `Locks` (queue, memory, transfer) so two threads can share it | instance, device, queue, fence |
| `Memory.zig` | 128 MiB blocks cut by a best-fit allocator (`block_allocator.zig`) | `VkDeviceMemory` |
| `Buffer.zig` | `host` (mapped, coherent), `readback` (cached, for reading), `device` | `VkBuffer` |
| `Image.zig` | a picture: a device buffer of RGBA `f32` | |
| `Kernel.zig` | a compute pipeline from SPIR-V, its descriptor sets, push size | shader module, layouts, pipeline, pool |
| `Recording.zig` | dispatches, copies, fills; a barrier after each; `submit` waits (the queue taken only for the submit) | its own command pool and buffer |
| `Pipeline.zig` | **the developing chain**: buffers, which kernels in which order, the cached bases (up to two), the last image's raw samples and highlight survey | none (one `vk` import) |

**Two threads at once** (since 0.10.7): the darkroom draws on its window's thread while a
picture develops on another, both on one `Context`. Everything a context shares must be safe
for that: the Metal backend takes the same locks (an `MTLCommandQueue` is thread-safe, but the
staging buffers and the memory blocks are ours), and the test "two threads use one context at
once" in `src/gpu/tests/compute_test.zig` must pass on it.

`Pipeline.zig` (≈ 640 lines, and growing with every module) speaks almost only through
`Context`, `Buffer`, `Kernel` and `Recording`. That is the seam: **Metal provides those four
(plus `Image` and memory) with the same names and the same behaviour, and `Pipeline.zig` stays
one file shared by both backends.** The maintainer keeps adding stages to it; a Metal fork of
it would drift within weeks.

Other users of `bz_gpu`: `src/cli/developing.zig` (picks the backend, falls back to the CPU),
`src/render/Renderer.zig` and `src/present/Presenter.zig` (the interface: later, with the
Cocoa platform layer), and `src/darkroom/Developer.zig` (the canvas's develops, through
`Pipeline.display`, into the renderer's photos). Since 0.10.6 the darkroom program itself is
`src/darkroom/app.zig` (`bayerz darkroom`): it opens the Wayland window directly today, where a
Cocoa window will plug in; its file dialog goes through `bz_platform.chooser` (the portal on
Linux, `IFileOpenDialog` on Windows; `NSOpenPanel` would be the Mac's).

## Metal, mapped

| Vulkan (ours) | Metal |
|---|---|
| instance + physical device selection | `MTLCreateSystemDefaultDevice()` |
| compute queue | `MTLCommandQueue` |
| `Memory` blocks + `Buffer` | `MTLBuffer`, or `MTLHeap` + buffers; unified memory: `storageModeShared` makes `host`/`readback`/`device` and the staging copies largely moot (measure `Private` against `Shared` before deciding) |
| `Kernel` (shader module + pipeline) | `MTLLibrary` → `MTLFunction` → `MTLComputePipelineState` |
| descriptor set 0, binding n | `setBuffer:offset:atIndex:` n |
| push constants | `setBytes:length:atIndex:` (≤ 4 KiB) at an index after the buffers |
| `Recording` + barrier after each command | `MTLCommandBuffer` + one `MTLComputeCommandEncoder` (serial dispatch: tracked resources order the dispatches; check it holds, or end/begin encoders) and `MTLBlitCommandEncoder` for copies and fills |
| fence wait in `submit` | `commit` + `waitUntilCompleted` |
| validation layer | `MTL_DEBUG_LAYER=1`, `MTL_SHADER_VALIDATION=1` |
| `@workGroupId`, `@workItemId`, workgroup 64 | `threadgroup_position_in_grid`, `thread_position_in_threadgroup`, 64 threads per threadgroup |

Everything is reached through the Objective-C runtime from Zig: `objc_getClass`,
`sel_registerName`, and `objc_msgSend` cast to the exact function type of each method (on
`arm64` there is no `objc_msgSend_stret`; every call goes through `objc_msgSend`). Metal's C
entry point `MTLCreateSystemDefaultDevice` is a plain `extern` from the Metal framework. Link
`libobjc`, `Foundation` and `Metal` as system frameworks; nothing else. Ownership: objects from
`new…`/`alloc`/`copy` are ours to `release`; wrap blocks of temporary objects in an autorelease
pool (`objc_autoreleasePoolPush`/`Pop`).

## The open decision: how kernel code reaches Metal

Metal runs Metal Shading Language (MSL, compiled at run time by
`newLibraryWithSource:options:error:`, part of the OS) or precompiled `.metallib`s (made by
Xcode's tools, which would be a build dependency: not allowed). Zig cannot emit either. The
routes:

| Route | One source per kernel? | Cost | Verdict |
|---|---|---|---|
| **A. Our own SPIR-V → MSL translator**, a Zig tool run by the build, covering only what Zig emits for our kernels; the MSL text embedded like the SPIR-V is today | yes | a translator to write and keep (structured control flow, types, the instructions used, the bindings) | **preferred**, if the spike shows the subset is small |
| B. MSL written by hand for each kernel | **no**: every kernel twice, kept in step by tests only | small per kernel, forever | only as a spike, to prove the host side |
| C. Zig's C backend (`-ofmt=c`) on the pixel functions, adapted to MSL | partly | unknown; MSL is C++14 with address spaces Zig's C does not write | look only if A turns out large |
| D. MoltenVK / SPIRV-Cross | yes | third-party code | **not allowed** |

The translator, if chosen: input is the SPIR-V blobs the build already makes (after
`spirv_fix`); output one MSL source per kernel; failure to translate is a **build error** naming
the instruction, never a silent wrong kernel. Tested: unit tests per construct, a fuzz target
(the input is bytes), and every kernel's Metal ≡ CPU test end to end. Run-time compilation of
MSL costs time at start-up: measure it, and cache (`MTLBinaryArchive`) only if it matters.

The decision is taken **with the maintainer**, from the numbers of the spike (plan step M3).

## Equivalence and tolerance

Every kernel on Metal is tested against its CPU kernel with the tolerance the Vulkan test of
that kernel already states (`src/gpu/tests/kernels_test.zig`, `pipeline_test.zig`): float
kernels to a few ulps, kernels that round to integers within one step. A kernel that needs a
looser tolerance on Apple GPUs is a `buglog.md` entry with the measured worst case, not a
silent widening. Things to check early on Apple GPUs: fused multiply-add and reassociation
(MSL's fast math is **on by default**: compile with `fastMathEnabled = NO` /
`mathMode = .safe` first, then measure what relaxing it costs and changes), `min`/`max` with NaN,
division, `exp2`/`log2` precision.

The CPU stays the reference: when Metal and the CPU disagree, the CPU is right until proven
otherwise.
