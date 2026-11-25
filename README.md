<p align="center">
  <img alt="Bayerz logo: a B in a rounded square open at the corner, with a small z" src="assets/logo.svg" width="112">
</p>

<h1 align="center">
  <img alt="Bayerz" src="assets/wordmark.svg" width="222">
</h1>

<p align="center">
  <b>A fast and safe RAW developer for photographers.</b><br>
  A free, open-source darkroom for Linux, made by a photographer.
</p>

<p align="center">
  <img alt="Runs on Linux" src="https://img.shields.io/badge/runs%20on-Linux-c78a12?style=flat-square&logo=linux&logoColor=white">
  <img alt="Free and open source" src="https://img.shields.io/badge/price-free%2C%20open%20source-2ea44f?style=flat-square">
  <img alt="Uses your graphics card" src="https://img.shields.io/badge/speed-uses%20your%20graphics%20card-ac162c?style=flat-square">
</p>

> [!IMPORTANT]
> **Early days.** Bayerz already turns a RAW file into a JPEG, TIFF or PNG, from the terminal. It has
> no window yet, and the only adjustment so far is exposure. Below, ✅ means it works today and 🔜
> means it is planned.
>
> Current version: **`0.5.3`**.

## Why Bayerz

- **No waiting.** Your graphics card develops the photo: a 20-megapixel RAW becomes a JPEG in under
  half a second on a mid-range card.
- **Only what you need.** The tools photographers actually reach for, each done well and always
  applied in the right order: white balance, exposure, tone, colour, masks, noise, sharpening.
- **Your computer stays safe.** A damaged or booby-trapped RAW file can't harm it: each file is
  opened in a sealed room with no access to anything else.
- **Your originals are never touched.** Every change is saved in a small file next to the photo,
  with its history, and you can keep several versions of the same picture.

**The name**: the *Bayer filter* is the grid of red, green and blue dots in front of almost every
camera sensor. Turning that grid into a photograph is what Bayerz does.

## Performance

Measured on a Ryzen 7 5700G (16 threads) and a Radeon RX 6650 XT (Vulkan), release build; method and
every number in [`docs/benchmarks.md`](docs/benchmarks.md). For someone who edits photos: opening and
exporting is where a RAW developer makes you wait, and on the CPU the same input always gives the same
output, byte for byte, on any number of cores (the GPU's pictures agree to within a step of 8 bits).

<p align="center">
  <img alt="A 20 MP RAW developed to a JPEG: Bayerz 0.44 s on the GPU, 0.82 s on the CPU, darktable-cli 3.6 s" src="assets/chart-render.svg" width="49%">
  <img alt="The GPU backend on a 20 MP picture: the chain 111 ms against 481 ms on the CPU; upload 70 ms, download 81 ms, one kernel 3 ms" src="assets/chart-gpu.svg" width="49%">
</p>
<p align="center">
  <img alt="Reading RAW data: Bayerz against LibRaw and exiv2" src="assets/chart-decode.svg" width="49%">
  <img alt="Writing a 20 MP picture: JPEG 22 ms, TIFF 81 ms, PNG 107 to 176 ms" src="assets/chart-export.svg" width="49%">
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
- ✅ **Edits as plain text**: one readable, diffable sidecar per photo, with its history and
  named variants. 🔜 Comparing them (`0.6.0`). 🔜 **Batch export tuned to your machine** (`0.6.0`).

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
$ bayerz render _8310007.ORF -o photo.jpg --set exposure:sky.ev=-0.5   # over _8310007.ORF.bz, if present
```

`render` develops on the GPU when there is a suitable one (Vulkan) and on the CPU otherwise, or when
the GPU fails; the two pictures are the same to within a step of 8 bits, not the same bytes. The
sidecar next to the file is used when present (`--edit SIDECAR`, `--no-sidecar`). No lens correction yet; a file
with no known colour matrix is refused (exit code 4) with the reason. 🔜 Coming: `edit`, `analyze`,
`compare`, `preview` and an MCP server (`0.6.0`).

## What's new in 0.5.3

**Variants.** One photo, several edits: `bayerz variant IMG.ORF create punchy` copies the current
edit (with its history) into a new named variant in the sidecar; `switch` and `delete` do what
they say, and `render --variant natural` develops any of them. The sidecar (0.5.2) is plain text
next to the photo, with every change and its time. Earlier versions: [changelog](CHANGELOG.md).

## Build from source

Requires **Zig 0.17.1** exactly. Nothing else.

```sh
git clone --branch v0.5.3 https://github.com/pankaspe/bayerz.git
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
