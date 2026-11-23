<p align="center">
  <img alt="Bayerz logo: a B in a rounded square open at the corner, with a small z" src="assets/logo.svg" width="112">
</p>

<h1 align="center">
  <img alt="Bayerz" src="assets/wordmark-light.svg#gh-light-mode-only" width="222">
  <img alt="Bayerz" src="assets/wordmark-dark.svg#gh-dark-mode-only" width="222">
</h1>

<p align="center">
  <b>A RAW developer built for speed, written in Zig from the bytes up.</b><br>
  Made in Italy 🇮🇹 by a photographer who writes low-level code, for photographers.
</p>

<p align="center">
  <img alt="Zig 0.17.1" src="https://img.shields.io/badge/Zig-0.17.1-f7a41d?style=flat-square&logo=zig&logoColor=white">
  <img alt="Vulkan compute" src="https://img.shields.io/badge/GPU-Vulkan%20compute-ac162c?style=flat-square&logo=vulkan&logoColor=white">
  <img alt="Wayland native" src="https://img.shields.io/badge/Linux-Wayland%20native-ffbc00?style=flat-square&logo=wayland&logoColor=black">
  <img alt="Zero dependencies" src="https://img.shields.io/badge/dependencies-zero-2ea44f?style=flat-square">
  <img alt="License AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-3a3a3a?style=flat-square">
</p>

> [!IMPORTANT]
> **Status: pre-alpha. Latest release: `v0.5.0` (Phase 4 closed: `bayerz render` develops on the GPU, or on the CPU when there is none). Next: edits as data (0.6.0).**
> Bayerz develops a RAW file to a PNG, TIFF or JPEG from the command line; it has no edits and no
> window yet. Every feature below is marked ✅ done or 🔜 planned (with its roadmap version).

## Why Bayerz

Most RAW developers grew for decades by stacking modules, libraries and options. Bayerz starts
again from zero:

- **Extreme performance.** The GPU is the primary engine (Vulkan compute) and the CPU the fallback
  *and* the reference every GPU result is tested against. Every pixel kernel is written once, in Zig.
- **Nothing you do not need.** A small set of modules in one fixed, correct order, each done in
  depth: scene-referred colour, AgX tone mapping, colour calibration, masks, denoise, sharpening.
- **Every line is ours, colour science included.** RAW decoders, colour, demosaic, tone mapping,
  encoders, and later Vulkan, Wayland and the GUI: pure Zig, zero external libraries, nothing to
  audit but this repository.

**The name**: the *Bayer filter*, the mosaic of colour filters in front of almost every camera
sensor (a RAW file is that mosaic; turning it into a photograph is what Bayerz does), plus a **z**
for **Zig**.

## Performance

Measured on a Ryzen 7 5700G (16 threads) and a Radeon RX 6650 XT (Vulkan), release build; method and
every number in [`docs/benchmarks.md`](docs/benchmarks.md). For someone who edits photos: opening and
exporting is where a RAW developer makes you wait, and on the CPU the same input always gives the same
output, byte for byte, on any number of cores (the GPU's pictures agree to within a step of 8 bits).

<p align="center">
  <img alt="A 20 MP RAW developed to a JPEG: Bayerz 0.44 s on the GPU, 0.82 s on the CPU, darktable-cli 3.6 s" src="assets/chart-render-light.svg#gh-light-mode-only" width="49%">
  <img alt="A 20 MP RAW developed to a JPEG: Bayerz 0.44 s on the GPU, 0.82 s on the CPU, darktable-cli 3.6 s" src="assets/chart-render-dark.svg#gh-dark-mode-only" width="49%">
  <img alt="The GPU backend on a 20 MP picture: the chain 111 ms against 481 ms on the CPU; upload 70 ms, download 81 ms, one kernel 3 ms" src="assets/chart-gpu-light.svg#gh-light-mode-only" width="49%">
  <img alt="The GPU backend on a 20 MP picture: the chain 111 ms against 481 ms on the CPU; upload 70 ms, download 81 ms, one kernel 3 ms" src="assets/chart-gpu-dark.svg#gh-dark-mode-only" width="49%">
</p>
<p align="center">
  <img alt="Reading RAW data: Bayerz against LibRaw and exiv2" src="assets/chart-decode-light.svg#gh-light-mode-only" width="49%">
  <img alt="Reading RAW data: Bayerz against LibRaw and exiv2" src="assets/chart-decode-dark.svg#gh-dark-mode-only" width="49%">
  <img alt="Writing a 20 MP picture: JPEG 22 ms, TIFF 81 ms, PNG 107 to 176 ms" src="assets/chart-export-light.svg#gh-light-mode-only" width="49%">
  <img alt="Writing a 20 MP picture: JPEG 22 ms, TIFF 81 ms, PNG 107 to 176 ms" src="assets/chart-export-dark.svg#gh-dark-mode-only" width="49%">
</p>

It is also tested on a second, much smaller machine, a Gentoo laptop (Intel i3-8145U, UHD 620
integrated graphics): the GPU backend works there too and agrees with the CPU path (0.001 % of the 8-bit
samples a step apart), but it is only 14 % faster than that laptop's four CPU threads (2.5 s against
2.9 s for the developing chain of a 20 MP picture); the picture's trips through memory cost more there.

Slider-to-screen latency and batch export come with the GPU backend; they will be compared, same
files and same machine, with darktable, LightCraft, RawTherapee, ansel and RapidRAW, including every
case where Bayerz is slower.

## Made for your RAW files

- ✅ **OM System OM-1 (ORF) and DNG**, decoded identically to LibRaw on 1 030 real files. More
  cameras follow, one format at a time, each tested on real files.
- ✅ **What the file says comes first**: levels, areas, filter pattern, white balance and colour
  matrices are read from the file; a small camera database fills only what it does not state
  ([`THIRD_PARTY.md`](THIRD_PARTY.md)).
- 🔜 **The modules photographers use** (`0.8.0`): highlight reconstruction, colour calibration,
  colour equalizer, local contrast, denoise, sharpening, crop, parametric and drawn masks.
- 🔜 **Edits as plain text** (`0.6.0`): one readable, diffable sidecar per photo, with named
  variants you can compare. 🔜 **Batch export tuned to your machine** (`0.6.0`).

## Security by design

A RAW file is untrusted input; decoders are where photo software gets exploited.

- ✅ **Sandboxed decoding.** RAW files are parsed only in a separate static process caged by
  seccomp, landlock and resource limits (no filesystem, network or new processes); everything it
  returns is checked first. A broken file can at worst kill that helper. Warm helpers make it free:
  a 20 MP file loads as fast as in process. Reviewed independently at `0.3.0`.
- ✅ **Safety checks stay on** in release builds for every RAW parser (7 % on a 20 MP load); every
  test runs leak-checked, allocation failures are tested one by one, fuzzing and valgrind gate releases.
- 🔜 **Signed updates** (`0.7.0`): nothing installs unless its Ed25519 signature checks out; no
  silent auto-update, one-command rollback.

## Command line, for people and for agents

With `--json`, stdout carries exactly one JSON document (errors included) and exit codes are stable:
scripts never parse free text. `bayerz help --json` describes every command to a program.

```console
$ bayerz info _8310007.ORF          # what the file says: camera, lens, exposure, WB, levels, area...
$ bayerz dump _8310007.ORF -o sensor.pgm        # the sensor's samples; --preview: the embedded JPEG
$ bayerz render _8310007.ORF -o photo.jpg       # develop: white balance, demosaic, colour, AgX
photo.jpg: jpeg, 5184 × 3888, 8-bit, 1796931 bytes (gpu: AMD Radeon RX 6650 XT (RADV NAVI23))
$ bayerz render _8310007.ORF -o photo.jpg --backend cpu   # gpu | cpu | auto (the default)
$ bayerz render _8310007.ORF -o photo.tif --ev 0.7   # 16-bit TIFF, +0.7 stops
```

`render` develops on the GPU when there is a suitable one (Vulkan) and on the CPU otherwise, or when
the GPU fails; the two pictures are the same to within a step of 8 bits, not the same bytes. No edits
and no lens correction yet; a file
with no known colour matrix is refused (exit code 4) with the reason. 🔜 Coming: `edit`, `analyze`,
`compare`, `preview` and an MCP server (`0.6.0`).

## What's new in 0.5.0

**Phase 4 closed: the GPU backend.** `bayerz render` develops on the graphics card (Vulkan) when there
is one and on the CPU when there is not, or when the card fails; a 20 MP OM-1 file to a JPEG takes
0.44 s on the GPU and 0.82 s on the CPU, with no visible difference in the picture. An independent
review of the phase found, and this release fixes, a wrong picture from the GPU for files over 67
million pixels (now sent to the CPU), a double free after a failed submit, and device limits that
were not checked. Earlier versions: [changelog](CHANGELOG.md).

## Build from source

Requires **Zig 0.17.1** exactly. Nothing else.

```sh
git clone --branch v0.4.5 https://github.com/pankaspe/bayerz.git
cd bayerz
zig build -Doptimize=fast           # binaries in zig-out/bin/
./zig-out/bin/bayerz render photo.ORF -o photo.jpg
```

Quality gates before every release: `zig build test` (also `-Doptimize=safe`, and `--fuzz=1M`),
`zig build golden`, `zig build memcheck`, `zig build bench`. Signed binaries for Linux, Windows and
macOS come with the distribution phase (`0.7.0`).

## Documentation

[Architecture](docs/architecture.md) · [Roadmap](docs/roadmap.md) ·
[Benchmarks](docs/benchmarks.md) · [Changelog](CHANGELOG.md)

## License

[AGPL-3.0-or-later](LICENSE). Bayerz stays free: anyone who distributes it, or offers it as a
network service, must share their changes.
