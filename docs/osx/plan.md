# Plan: Metal on macOS

State: `[ ]` not started · `[~]` in progress · `[x]` merged (with the pull request number).
Mark a step `[~]` in the first pull request of that step, `[x]` in its last. Each step ends
with every gate green on the Mac and on Linux.

## M0 — Native build and tests on a Mac `[ ]`

- `zig build`, `zig build test`, `zig build test -Doptimize=safe`, `zig build golden` natively
  on `aarch64-macos`. Record every failure in `buglog.md` with its cause.
- They build from Linux already (`zig build check-ports`); nobody has run them on a Mac.
- Fix what is a real portability bug (wrong assumption about the OS, page size 16 KiB on Apple
  Silicon, `std` API that behaves differently on Darwin); make tests that cannot apply on macOS
  (Linux sandbox, Wayland, dma-buf, valgrind) skip with a notice, never pass silently. Those that
  need the sandbox, the trash or the session bus skip already.
- The GPU tests should already skip (no Vulkan loader): check they say so.
- Golden tests are exact hashes of CPU renders: on `aarch64` they may differ. If they do, do
  not change the hashes: report the worst ΔE (`zig build delta-e`) in `buglog.md` and ask.
- `zig build bench` once, `--save` your baseline, first table in `benchmarks.md` (CPU only).

## M1 — Design of the Metal backend `[ ]` (a pull request of documents only)

- Read `gpu.md` and `src/gpu/` whole. Propose, in a new section of `gpu.md`: the module layout
  (e.g. `src/gpu/metal/` behind the same `Context`/`Buffer`/`Image`/`Kernel`/`Recording`
  names, chosen at compile time by the OS), what changes in the shared API to stop leaking
  Vulkan types (`Buffer.init` takes `vk.BufferUsageFlags` today), memory modes, error sets,
  how `--backend gpu` and the fallback behave on macOS.
- The maintainer reviews and agrees before code. Changes to the shared API are small pull
  requests of their own, done first, so the Linux side keeps working at every step.

## M2 — Objective-C runtime and Metal bindings `[ ]`

- Hand-written bindings: runtime (classes, selectors, typed `objc_msgSend`, retain/release,
  autorelease pools, `NSString`, `NSError` → our error with its message), then the Metal
  classes and methods we need and nothing more.
- Tests: device found, a buffer written and read back, an error from a bad MSL source turned
  into our error with its text, no leaked object (count retains in tests where possible).

## M3 — Spike: one kernel end to end, and the route decision `[ ]`

- `exposure` on Metal: MSL written by hand (route B, spike only), dispatched through the new
  `Kernel`/`Recording`, compared with the CPU kernel.
- Then measure the route A prototype on `exposure` and one harder kernel (`demosaic` or
  `mask_refine`): how much of the SPIR-V Zig emits it must cover, how long a translation takes,
  how long MSL compiles at run time.
- Write the numbers and a recommendation in `gpu.md`; the maintainer decides. The hand-written
  MSL is deleted when the chosen route lands.

## M4 — Every kernel, the whole chain `[ ]`

- The chosen route for all of `gpu_kernels` used by the developing chain (`ui` and `window`
  wait for the interface).
- `Pipeline.zig` runs on Metal unchanged; every Metal ≡ CPU test passes with Vulkan's
  tolerances, or the difference is in `buglog.md`.
- `bayerz render --backend gpu` works on the Mac from a decoded picture (see M5 for reading
  RAW files), with the CPU fallback on a Metal failure.
- Benchmarks: the chain on Metal against the CPU on the same Mac, cold and warm; in `benchmarks.md`
  and in the bench suite if the maintainer agrees.

## M5 — Reading RAW files on macOS `[ ]` (decide with the maintainer first)

- Today every RAW is parsed only by `bayerz-decode` in a Linux sandbox. On macOS no helper is
  started and the file is refused (`src/isolate/unsupported.zig`).
- What a system must provide is written in `src/isolate/system.zig`: a channel that carries whole
  packets and an open file, memory that cannot change once handed over, the sandbox, and the end of
  a helper's process. Linux's are in `src/isolate/linux/`; macOS's go in a folder beside it.
- Options to weigh: macOS's own sandbox for the helper process, or another isolation the OS
  offers. The isolation is a security boundary: design first, review by the maintainer, no
  "development only" bypass merged.

## Later (not planned yet)

- The Cocoa platform layer (window, input, presentation) so the interface runs on macOS: a file in
  `src/platform/desktop/` beside Linux's and Windows'.
- Renderer and presenter on Metal.
- macOS release archives, signing and `bayerz update` for macOS.
