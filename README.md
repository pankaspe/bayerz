<p align="center">
  <img alt="Bayerz logo: a B in a rounded square open at the corner, with a small z" src="assets/logo.svg" width="112">
</p>

<h1 align="center">
  <img alt="Bayerz" src="assets/wordmark.svg" width="222">
</h1>

<p align="center">
  <b>Fast. Safe. Non-destructive RAW editor for photographers.</b><br>
  A free, open-source darkroom for Linux, made by a photographer.
</p>

<p align="center">
  <img alt="Linux Wayland" src="https://img.shields.io/badge/Linux-Wayland-ffbc00?style=flat-square&logo=wayland&logoColor=black">
  <img alt="Zig 0.17.1" src="https://img.shields.io/badge/Zig-0.17.1-f7a41d?style=flat-square&logo=zig&logoColor=white">
  <img alt="Vulkan" src="https://img.shields.io/badge/GPU-Vulkan-ac162c?style=flat-square&logo=vulkan&logoColor=white">
  <img alt="License AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-3a3a3a?style=flat-square">
  <img alt="Current version 0.7.0" src="https://img.shields.io/badge/version-0.7.0-8250df?style=flat-square">
</p>

> [!IMPORTANT]
> **Early days.** Bayerz already turns a RAW file into a JPEG, TIFF or PNG, from the terminal. It has
> no window yet; so far the adjustment is exposure, with masks and presets. ✅ works today, 🔜 is
> planned.
>
> Current version: **`0.7.0`**.

## Why Bayerz

- **No waiting.** Your graphics card develops the photo: a 20-megapixel RAW becomes a JPEG in under
  half a second on a mid-range card.
- **Only what you need.** The tools photographers actually reach for, each done well and always
  applied in the right order: white balance, exposure, tone, colour, masks, noise, sharpening.
- **Your computer stays safe.** A damaged or booby-trapped RAW file can't harm it: each file is
  opened in a sealed room with no access to anything else.
- **Non-destructive.** Your originals are never touched: every change is saved in a small file
  next to the photo, with its history, and you can keep several versions of the same picture.

**The name**: the *Bayer filter* is the grid of red, green and blue dots in front of almost every
camera sensor. Turning that grid into a photograph is what Bayerz does.

## Performance

Measured on a Ryzen 7 5700G and a Radeon RX 6650 XT, same files and same machine for every program;
method and every number in [`docs/benchmarks.md`](docs/benchmarks.md).

<p align="center">
  <img alt="A 20 MP RAW developed to a JPEG: Bayerz 0.44 s on the GPU, 0.82 s on the CPU, darktable-cli 3.6 s" src="assets/chart-render.svg" width="100%">
</p>
<p align="center">
  <img alt="Reading RAW data: Bayerz against LibRaw and exiv2" src="assets/chart-decode.svg" width="49%">
  <img alt="Writing a 20 MP picture: JPEG 22 ms, TIFF 81 ms, PNG 107 to 176 ms" src="assets/chart-export.svg" width="49%">
</p>

A whole shoot exports at 0.15 s per 20 MP photo on the graphics card (100 OM-1 files in 15 s). The
CPU gives the same picture byte for byte on any number of cores, the GPU to within one 8-bit step;
on a small laptop (Intel UHD 620) the GPU gives the same pictures but is slower than its processor
for a plain develop (3.2 s against 2.2 s), and twice as fast with masks (5.5 s against 10.2 s). Comparisons
with darktable, LightCraft, RawTherapee, ansel and RapidRAW will follow, slower cases included.

## Engine

Bayerz is made of small modules, each written from scratch in this repository (no external
libraries, nothing to audit elsewhere) and each tested on its own.

- ✅ **RAW decoder.** OM System OM-1 (ORF) and DNG, identical to LibRaw on 1 030 real files; what
  the file states comes from the file ([`THIRD_PARTY.md`](THIRD_PARTY.md)). More cameras follow.
- ✅ **Isolation.** RAW files are parsed only in a separate static process caged by seccomp,
  landlock and limits (no files, network or processes); all it returns is checked. A broken file
  can at worst kill that helper. Reviewed independently at `0.3.0`.
- ✅ **Developing pipeline.** White balance, demosaic (RCD), camera colour, your adjustments, AgX,
  in one fixed order, on the graphics card (Vulkan); the CPU is the fallback and the reference. Each
  pixel kernel is written once, in Zig, for both.
- ✅ **Encoders.** Own JPEG, TIFF (8 and 16-bit) and PNG writers.
- ✅ **Edits.** The original is only ever read. Each photo gets one plain-text sidecar with every
  change and its time, undo and redo, named variants, adjustments switched off and on; presets
  carry part of an edit to a whole shoot.
- ✅ **Masks.** Ranges on brightness, R, G, B, hue, saturation; add, intersect, subtract; edges
  guided by the picture, blur, contrast, opacity; gradients and ellipses; named masks.
- 🔜 **Modules** (`0.8.0`): highlight reconstruction, colour calibration, colour equalizer, local
  contrast, denoise, sharpening, crop.
- ✅ **Checks stay on.** Safety checks stay in every parser of untrusted bytes in release builds;
  tests run leak-checked, allocation failures one by one, fuzzing and valgrind gate releases.
- ✅ **Signed updates.** `bayerz update` installs a release only when its Ed25519 signature and
  checksum hold, switches both programs in one step and keeps the previous one for `--rollback`;
  never on its own.

## Command line, for people and for agents

With `--json`, stdout carries exactly one JSON document (errors included) and exit codes are stable:
scripts never parse free text. `bayerz help --json` describes every command to a program, and
`bayerz mcp` serves them to AI agents (Model Context Protocol), the picture included.

```console
$ bayerz info _8310007.ORF          # what the file says: camera, lens, exposure, WB, levels, area...
$ bayerz render _8310007.ORF -o photo.jpg       # develop: white balance, demosaic, colour, AgX
photo.jpg: jpeg, 5184 × 3888, 8-bit, 1796931 bytes (gpu: AMD Radeon RX 6650 XT (RADV NAVI23))
$ bayerz render _8310007.ORF -o photo.tif --ev 0.7   # 16-bit TIFF, +0.7 stops
$ bayerz render *.ORF -o jpeg/                  # a whole shoot, side by side
$ bayerz edit _8310007.ORF set exposure.ev=0.7   # saved in _8310007.ORF.bz; undo, redo, remove
$ bayerz edit _8310007.ORF mask exposure:sky add gradient 0.5 0.6 0.5 0.2 intersect luminance 45 55 100 100
$ bayerz preset apply dusk *.ORF                 # one look, a whole shoot
$ bayerz get _8310007.ORF                        # exposure.ev = 0.7
$ bayerz compare _8310007.ORF -o diff.png       # original → edit: ΔE 2000, where, clipping
$ bayerz preview _8310007.ORF -o look.jpg       # 1568 px, in a third of a second
```

`render` uses the GPU when it can (`--backend cpu` forces the processor) and the sidecar next to
the file when present. No lens correction yet; a file with no known colour matrix is refused (exit
code 4) with the reason.

## What's new in 0.7.0

**Distribution is complete, and reviewed.** An independent review of the installer and
`bayerz update` found that a failed clean-up could leave no current version, two updates at
once could undo each other, and a silent server could stall a download: all fixed, each with a
test. `install.sh` now stops when it cannot check the signature unless you pass
`--no-signature`. Earlier versions: [changelog](CHANGELOG.md).

## Install

Linux on x86-64:

```sh
curl -fsSLO https://raw.githubusercontent.com/pankaspe/bayerz/main/install.sh
less install.sh      # read it first: every step is explained at the top
sh install.sh
```

It needs `minisign` to check the release's signature (most distributions package it) and puts
Bayerz in `~/.local/share/bayerz` and `~/.local/bin/bayerz`; later versions come with
`bayerz update`. How releases are made and checked: [`docs/release.md`](docs/release.md).

## Build from source

Requires **Zig 0.17.1** exactly ([download](https://ziglang.org/download/)), nothing else: no
libraries, no other compilers. Any other Zig, older or newer, is refused with a message saying
which one to get. To run on the graphics card, Bayerz needs the Vulkan driver your system
already ships; without one it develops on the processor.

```sh
git clone --branch v0.7.0 https://github.com/pankaspe/bayerz.git
cd bayerz
zig build -Doptimize=fast           # bayerz and bayerz-decode in zig-out/bin/, ~3 min the first time
./zig-out/bin/bayerz render photo.ORF -o photo.jpg
```

Keep the two programs side by side: `bayerz` opens RAW files only through `bayerz-decode`. A
copy built this way is yours to manage, and `bayerz update` leaves it alone.

Gates: `zig build test` (also `-Doptimize=safe`), `golden`, `memcheck`; at each `0.x.0` also
`--fuzz=1M`, the corpus, `bench` and the engine's tests for Windows under Wine (`test-windows
-fwine`).

## Documentation

[Benchmarks](docs/benchmarks.md) · [Releases](docs/release.md) · [Changelog](CHANGELOG.md)

## License

[AGPL-3.0-or-later](LICENSE). Bayerz stays free: anyone who distributes it, or offers it as a
network service, must share their changes.

## Credits

Designed, photographed and directed by the author; written with [Claude Opus](https://www.anthropic.com/claude)
(Anthropic) as AI co-pilot, every change reviewed and tested before release.
