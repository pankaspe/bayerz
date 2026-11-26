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
  <img alt="Current version 0.5.11" src="https://img.shields.io/badge/version-0.5.11-8250df?style=flat-square">
</p>

> [!IMPORTANT]
> **Early days.** Bayerz already turns a RAW file into a JPEG, TIFF or PNG, from the terminal. It has
> no window yet, and the only adjustment so far is exposure. Below, ✅ means it works today and 🔜
> means it is planned.
>
> Current version: **`0.5.11`**.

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

On the CPU the same photo always gives the same picture, byte for byte, on any number of cores; the
graphics card's pictures agree with it to within one step of 8 bits. On a small laptop (Intel
i3-8145U, integrated UHD 620) the graphics card works too, but is only 14 % faster than that
laptop's own processor (2.5 s against 2.9 s for a 20 MP picture). Slider-to-screen latency and batch
export will be compared with darktable, LightCraft, RawTherapee, ansel and RapidRAW, same files and
same machine, including every case where Bayerz is slower.

## Engine

Bayerz is made of small modules, each written from scratch in this repository (no external
libraries, nothing to audit elsewhere) and each tested on its own.

- ✅ **RAW decoder.** OM System OM-1 (ORF) and DNG, decoded identically to LibRaw on 1 030 real
  files. Levels, crop, filter pattern, white balance and colour matrices are read from the file; a
  small camera database fills only what it does not state ([`THIRD_PARTY.md`](THIRD_PARTY.md)).
  More cameras follow, one format at a time.
- ✅ **Isolation.** A RAW file is untrusted input, and decoders are where photo software gets
  exploited. Files are parsed only in a separate static process caged by seccomp, landlock and
  resource limits (no filesystem, network or new processes); everything it returns is checked
  first. A broken file can at worst kill that helper; warm helpers make it free. Reviewed
  independently at `0.3.0`.
- ✅ **Developing pipeline.** White balance, demosaic (RCD), camera colour, exposure and AgX tone
  mapping, in one fixed order. It runs on the graphics card (Vulkan compute); the CPU is the
  fallback and the reference every GPU result is tested against. Each pixel kernel is written once,
  in Zig, for both.
- ✅ **Encoders.** Own JPEG, TIFF (8 and 16-bit) and PNG writers.
- ✅ **Edits.** The original is only ever read. Each photo gets one plain-text sidecar with every
  change and its time, undo and redo, named variants, adjustments switched off and on; presets
  carry part of an edit to a whole shoot.
- ✅ **Masks.** Ranges on brightness, R, G, B, hue, saturation; add, intersect, subtract; edges
  guided by the picture, blur, contrast, opacity; gradients and ellipses; named masks.
- 🔜 **Modules** (`0.8.0`): highlight reconstruction, colour calibration, colour equalizer, local
  contrast, denoise, sharpening, crop.
- ✅ **Checks stay on.** Release builds keep safety checks in every RAW parser (7 % on a 20 MP
  load); every test runs leak-checked, allocation failures are tested one by one, fuzzing and
  valgrind gate releases.
- 🔜 **Signed updates** (`0.7.0`): nothing installs unless its Ed25519 signature checks out; no
  silent auto-update, one-command rollback.

## Command line, for people and for agents

With `--json`, stdout carries exactly one JSON document (errors included) and exit codes are stable:
scripts never parse free text. `bayerz help --json` describes every command to a program, and
`bayerz mcp` serves them to AI agents (Model Context Protocol), the picture included.

```console
$ bayerz info _8310007.ORF          # what the file says: camera, lens, exposure, WB, levels, area...
$ bayerz dump _8310007.ORF -o sensor.pgm        # the sensor's samples; --preview: the embedded JPEG
$ bayerz render _8310007.ORF -o photo.jpg       # develop: white balance, demosaic, colour, AgX
photo.jpg: jpeg, 5184 × 3888, 8-bit, 1796931 bytes (gpu: AMD Radeon RX 6650 XT (RADV NAVI23))
$ bayerz render _8310007.ORF -o photo.jpg --backend cpu   # gpu | cpu | auto (the default)
$ bayerz render _8310007.ORF -o photo.tif --ev 0.7   # 16-bit TIFF, +0.7 stops
$ bayerz render _8310007.ORF -o photo.jpg --set exposure:sky.ev=-0.5   # over _8310007.ORF.bz, if present
$ bayerz edit _8310007.ORF set exposure.ev=0.7   # saved in _8310007.ORF.bz; undo, redo, remove
$ bayerz edit _8310007.ORF mask exposure:sky add luminance 45 55 100 100 feather 12
$ bayerz get _8310007.ORF                        # exposure.ev = 0.7
$ bayerz compare _8310007.ORF -o diff.png       # original → edit: ΔE 2000, where, clipping
$ bayerz preview _8310007.ORF -o look.jpg       # 1568 px, in a third of a second
```

`render` develops on the GPU when there is a suitable one (Vulkan) and on the CPU otherwise, or when
the GPU fails; the two pictures are the same to within a step of 8 bits, not the same bytes. The
sidecar next to the file is used when present (`--edit SIDECAR`, `--no-sidecar`). No lens correction yet; a file
with no known colour matrix is refused (exit code 4) with the reason.

## What's new in 0.5.11

**Presets.** Save the adjustments of one photo under a name (all of them, or only some modules)
and give them to a whole shoot in one command; each photo can still undo it like any other
change, and presets are files you can share. **On and off**: an adjustment can be switched off
and keeps its settings until you switch it back on. Earlier versions: [changelog](CHANGELOG.md).

## Build from source

Requires **Zig 0.17.1** exactly. Nothing else.

```sh
git clone --branch v0.5.11 https://github.com/pankaspe/bayerz.git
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

## Credits

Designed, photographed and directed by the author; written with [Claude Opus](https://www.anthropic.com/claude)
(Anthropic) as AI co-pilot, every change reviewed and tested before release.
