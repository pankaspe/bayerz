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
> **Status: pre-alpha. Latest release: `v0.3.7` (Phase 3 complete: `bayerz render` develops a RAW to PNG, TIFF or JPEG on the CPU). Next: image orientation (`0.3.8`), then the GPU backend (Phase 4).**
> Bayerz cannot develop photos yet. This page says plainly what exists today and what is planned:
> every feature below is marked ✅ done or 🔜 planned (with its roadmap version).

---

## Why Bayerz

Most RAW developers grew for decades by stacking modules, libraries and options. Bayerz starts
again from zero with three goals:

- **Extreme performance.** The GPU is the primary engine (Vulkan compute): your photo stays in
  video memory for the whole pipeline. The CPU is the fallback for older machines *and* the
  reference every GPU result is tested against. Every pixel kernel is written once, in Zig, and
  compiled for both.
- **Nothing you do not need.** A small set of modules, in one fixed and correct order, each done
  in depth: scene-referred colour, AgX tone mapping, colour calibration, colour equalizer,
  parametric masks, denoise, sharpening. Powerful does not have to mean complicated.
- **Every line is ours, colour science included.** Camera colour matrices, chromatic
  adaptation, AgX, colour equalizer: implemented in Zig from the published science, not
  wrapped from someone else's library. What you see is exactly what our code computed.

**The name**: the *Bayer filter*, the mosaic of colour filters in front of almost every camera
sensor (a RAW file is that mosaic, and turning it into a photograph is what Bayerz does), plus
a **z** for **Zig**.

> [!NOTE]
> **Zero external libraries. Every line is pure Zig, written to modern standards.**
> RAW decoders, colour science, demosaicing, tone mapping, image encoders, the Vulkan
> bindings, the Wayland client and the GUI toolkit are all our own code. Below Bayerz there is
> only the operating system and your GPU driver: nothing to audit but this repository.

## Performance first

Measured on the reference machine (Ryzen 7 5700G, Radeon RX 6650 XT, Linux), version `0.3.7`
(release build; RAW parsers keep their safety checks).
Full method and history: [`design_doc/benchmarks.md`](design_doc/benchmarks.md).

**What this means if you edit photos.** Opening and exporting is where a RAW developer makes
you wait. Today Bayerz develops a 20 MP file to a finished JPEG in under a second on the CPU
alone, before any GPU work, and it reads RAW data several times faster than the library most
tools use. The same input always gives the same output, byte for byte, whatever the number of
cores. What it cannot do yet (edits, a window, most cameras) is listed further down, plainly.

<p align="center">
  <img alt="A 20 MP RAW developed to a JPEG: Bayerz 0.78 s, darktable-cli 3.6 s" src="assets/chart-render-light.svg#gh-light-mode-only" width="720">
  <img alt="A 20 MP RAW developed to a JPEG: Bayerz 0.78 s, darktable-cli 3.6 s" src="assets/chart-render-dark.svg#gh-dark-mode-only" width="720">
</p>
<p align="center">
  <img alt="Reading RAW data: Bayerz against LibRaw and exiv2" src="assets/chart-decode-light.svg#gh-light-mode-only" width="720">
  <img alt="Reading RAW data: Bayerz against LibRaw and exiv2" src="assets/chart-decode-dark.svg#gh-dark-mode-only" width="720">
</p>
<p align="center">
  <img alt="Writing a 20 MP picture: JPEG 22 ms, TIFF 81 ms, PNG 107 to 176 ms" src="assets/chart-export-light.svg#gh-light-mode-only" width="720">
  <img alt="Writing a 20 MP picture: JPEG 22 ms, TIFF 81 ms, PNG 107 to 176 ms" src="assets/chart-export-dark.svg#gh-dark-mode-only" width="720">
</p>
<p align="center">
  <img alt="Where 20 MP spends its time, stage by stage" src="assets/chart-stages-light.svg#gh-light-mode-only" width="720">
  <img alt="Where 20 MP spends its time, stage by stage" src="assets/chart-stages-dark.svg#gh-dark-mode-only" width="720">
</p>

The full table, for the numbers behind the charts and the rest:

| | Bayerz today |
|---|---|
| Executable size (stripped) | **843 KiB** (`bayerz`) + **795 KiB** (`bayerz-decode`, the sandboxed decoder) |
| Startup (`bayerz --version`) | **0.79 ms** |
| 20 MP colour matrix + log encode, CPU, 16 threads | **63.9 ms** (7.4× over 1 thread) |
| 20 MP colour matrix + sRGB curve (the output stage), CPU, 16 threads | **38 ms** (277 ms on 1 thread) |
| 20 MP sensor to normalised light (black and white levels), CPU, bound by memory | **6.1 ms** (into a kept buffer; 18.9 ms with fresh memory) |
| 20 MP Bayer demosaic to RGB, CPU, 16 threads | **66 ms** (487 ms on 1 thread) |
| 20 MP AgX tone mapping to sRGB (CPU reference), 16 threads | **138 ms** (1.2 s on 1 thread: it is arithmetic) |
| **A whole OM-1 RAW (20 MP) developed to a JPEG**, process and all, CPU, 16 threads | **784 ms** (PNG 894 ms, 16-bit TIFF 1.02 s; darktable-cli 5.6 at its defaults: 3.6 s, a different pipeline) |
| 20 MP 16-bit RGB written as PNG (own deflate), 16 threads | **107 ms** (ImageMagick's libpng: seconds, one thread) |
| 20 MP 16-bit RGB written as TIFF (Deflate), 16 threads | **81 ms** |
| 20 MP RGB written as JPEG (q90, tables made for the image), 16 threads | **21.6 ms** (110 ms on 1 thread) |
| log2 on a 20 MP image, vectorised vs the compiler's per-lane `@log2` | **3.2× faster** (148 vs 475 ms, with the matrix) |
| 20 MP per-pixel pass, CPU, 1 thread | **22.8 ms** (≈ 28 GB/s: RAM-bound) |
| 20 MP of 12-bit sensor fields, bit-level read | **15.1 ms** (1.3 G reads/s) |
| 20 M lossless-JPEG Huffman differences | **64-79 ms** |
| TIFF container: open + read a whole IFD tree (118 entries) | **1.6 µs** |
| OM-1 metadata: EXIF + maker note, parsed | **1.0 µs** |
| OM-1 sensor data (20 MP, Olympus compressed), decoded, one core | **148 ms** (LibRaw: 370 ms) |
| A whole 20 MP OM-1 file loaded through the sandboxed decoder | **167 ms**, as fast as without the sandbox (170 ms) |
| DNG sensor data, 6 real files from 4 makers, decoded | **2.8× to 18× faster than LibRaw** |
| OM-1 photo as an Adobe DNG (20 MP, tiled), decoded | **16.9 ms** (LibRaw: 435 ms) |
| `bayerz info` on a 17 MB OM-1 ORF, whole process, file parsed in the sandbox | **2.1 ms**, reading 64 KiB of it (exiv2: 9.4 ms) |
| Third-party dependencies | **0** |

The numbers that matter most to photographers (time to open a RAW, slider-to-screen latency,
full-size export, batch export) come with the first end-to-end render (`0.4.0`). They will be
compared, same files and same machine, against **darktable**, **LightCraft**, **RawTherapee**,
**ansel** and **RapidRAW**, and published here, including any case where Bayerz is slower.

## Made for your RAW files

- ✅ **OM System OM-1 (ORF) and DNG** decoded by our own code, identical pixel by pixel to
  LibRaw on 1 030 real files. More cameras follow, one format at a time, each one tested on
  real files.
- ✅ **What the file says comes first.** Black and white levels, image area, colour filter
  pattern, white balance and colour matrices are read from the file itself; a small built-in
  camera database fills only what the file does not state (for the OM-1: its colour
  matrices). Every source is listed in [`THIRD_PARTY.md`](THIRD_PARTY.md).
- 🔜 **Scene-referred, linear float pipeline** in a wide gamut (linear Rec.2020), with **AgX**
  tone mapping (`0.4.0`).
- 🔜 **The modules photographers actually use** (`0.8.0`): highlight reconstruction, colour
  calibration (CAT16), colour equalizer, local contrast, denoise, sharpening, crop, parametric
  and drawn masks.
- 🔜 **Edits are plain text** (`0.6.0`): one readable, diffable sidecar per photo
  (`IMG.ORF.bz`), with named variants ("natural", "punchy") you can compare.
- 🔜 **Batch export tuned to your machine** (`0.6.0`): many files develop at once, with
  concurrency sized to your CPU cores, RAM and GPU so no stage becomes the bottleneck.

## Security by design

A RAW file is untrusted input: decoders are where photo software gets crashed or exploited.

- ✅ **Memory discipline enforced by the build.** Every test runs on a leak-checking
  allocator; parsers are tested failing each allocation in turn; executables built with safety
  checks exit with code 70 on any leak; fuzzing and valgrind are release gates.
- ✅ **A strict CLI contract.** With `--json`, stdout carries exactly one JSON document (errors
  included), exit codes are stable and documented: scripts and agents never parse free text.
- ✅ **Parsers keep their safety checks in release builds.** Every read of a RAW file is
  bounds- and overflow-checked even in the fastest build; it costs 7 % on a 20 MP load.
- ✅ **Sandboxed decoding.** RAW files are parsed only in a separate, static, libc-free
  process (`bayerz-decode`) caged by seccomp, landlock and resource limits: no filesystem, no
  network, no new processes, no executable memory, any other system call kills it (the tests
  prove each). A malicious or broken file can at worst kill that helper, never the
  application or your system. Everything it sends back is checked first: images against
  every promise of their type, text and JSON for terminal escapes, preview ranges against the
  file. Warm helpers make it free for images (a 20 MP file: as fast as in process); `bayerz
  info` pays ≈ 1.3 ms to start one. The code was reviewed independently at `0.3.0`, every finding fixed with a test.
- 🔜 **Signed updates** (`0.7.0`). `bayerz update` and `install.sh` install nothing unless its
  Ed25519 signature checks out against the key built into Bayerz (minisign-compatible, so you
  can verify releases yourself). No silent auto-update, atomic replacement, one-command
  rollback.

## Built for AI agents too

Everything the GUI will do, the CLI does. Bayerz describes itself to programs:

```console
$ bayerz help --json        # every command, option and exit code, as JSON
$ bayerz version --json
{"version":"0.3.7","zig":"0.17.1"}
$ bayerz --json frobnicate
{"error":{"code":"usage","message":"unknown command 'frobnicate' (bayerz help)"}}
```

✅ **`bayerz info`** tells what a RAW file says about itself, for people or (with `--json`) for
programs, with exact fractions and coded values named:

```console
$ bayerz info _8310007.ORF
Camera         OM Digital Solutions OM-1, serial BJM000001
Lens           OLYMPUS M.12-100mm F4.0, serial ACC000001
Exposure       1/2000 s, f/5.6, ISO 200, +0.7 EV, 25 mm
White balance  manual; as shot: red ×2.195, blue ×1.844
Black levels   255 254 254 255
Image area     5184 × 3888 at (12, 12)
...
```

`bayerz info --structure` lists every IFD and entry of the file and of its maker note, with
offsets and the anomalies found: a tool to look inside a RAW file.

✅ **`bayerz dump`** writes what is inside a RAW file to a file you can open anywhere: the
sensor's samples as a 16-bit PGM, untouched, or with `--preview` the largest JPEG the camera
embedded, byte for byte. The output appears only once complete, and never over the RAW file.

```console
$ bayerz dump _8310007.ORF -o sensor.pgm
sensor.pgm: PGM, 5220 × 3912, 1 channel, 16-bit, full scale 4095
$ bayerz dump _8310007.ORF --preview -o preview.jpg
preview.jpg: JPEG, 3200 × 2400, 1025512 bytes
```

✅ **`bayerz render`** develops a RAW file with the default look (white balance as shot, our
demosaic, camera colour to linear Rec.2020, AgX to sRGB) into a PNG, TIFF or JPEG, in the
format of the file name you give it:

```console
$ bayerz render _8310007.ORF -o photo.jpg
photo.jpg: jpeg, 5184 × 3888, 8-bit, 1796931 bytes
$ bayerz render _8310007.ORF -o photo.tif --ev 0.7
photo.tif: tiff, 5184 × 3888, 16-bit, 88769260 bytes
```

It is the CPU reference chain: no edits yet, no orientation (`0.3.8`), no lens correction, and files
the camera database knows no matrix for are refused (exit code 4) with the reason.

🔜 Coming: `edit`, `analyze`, `compare` (ΔE 2000 and clipping between variants),
`preview`, and an MCP server (`bayerz mcp`, `0.6.0`).

## What's new in 0.3.7

**The first photo.** `bayerz render` runs everything built so far, end to end:

- A 20 MP OM-1 RAW becomes a JPEG in **0.78 s** (process and all, 16 threads, CPU only); the
  same file takes 3.6 s in darktable-cli at its defaults, a different pipeline we do not
  claim to equal (benchmarks file).
- Against the camera's own JPEG of the shot: median ΔE 2000 of 1.8, 3.9 on average, a little
  darker (L* -3.5). Clipped lights still turn pink: highlight reconstruction (`0.7.1`).
- The output is the same bytes in debug, safe and fast builds (golden tests), and all 1029
  Bayer files of the corpus that have a colour matrix develop to values in range.
- Not yet: image orientation (the OM-1 test shot comes out sideways: `0.3.8`), edits, GPU.

### 0.3.6

**Writing pictures: PNG, TIFF and JPEG, all our own code.**

- ✅ PNG (8 and 16 bits, grey and RGB) with our own deflate, TIFF (16-bit, optionally
  compressed) and baseline JPEG (4:4:4 or 4:2:0, tables made for each image). Every encoder
  writes every format; sRGB or an ICC profile can be embedded.
- Pictures are cut into bands coded on all cores, and the file is **the same bytes on one
  thread and on sixteen**. A 20 MP 16-bit PNG takes 107 ms; a 20 MP JPEG 22 ms.
- Checked against other programs: ImageMagick reads our PNG and TIFF back pixel for pixel,
  libjpeg-turbo decodes our JPEG, and the sizes are close to theirs (PNG 15.4 against
  15.1 MB at their level 6, in 150 ms against 5.2 s; JPEG 1.90 against 1.93 MB).
- Nothing to call yet from the command line: `bayerz render` (`0.3.7`) joins it all.

### 0.3.5

**Tone mapping: scene light to a picture.** AgX, in its analytic form, then the output transform
to sRGB:

- Bright saturated lights go toward white instead of clipping into flat yellow or green,
  and the shadows open, from 16.5 stops of range around an 18 % grey. This is AgX's base look,
  flat by design; looks that add contrast are not part of this version.
- The constants are the published AgX ones (see `THIRD_PARTY.md`); we check what can be checked
  (the range, white staying white, the sigmoid's ends), and the fast pixel form stays within
  1.5e-5 of an f64 reference in the sRGB value: a sixth of a 16-bit step, 260 times under an
  8-bit one.
- 138 ms for 20 MP on 16 threads (the CPU reference; arithmetic-bound, a job for the GPU).
- Lamps with a pink centre are the sensor's clipped light multiplied by the white balance:
  highlight reconstruction (`0.7.1`) will deal with it.

### 0.3.4

**From the camera's colours to a working space.** The camera is described as DNG describes
it, and Bayerz turns that into one matrix to linear Rec.2020:

- With two calibration illuminants the matrices are blended by the colour temperature of the
  shot's own white, found from the shot's neutral by iterating, as the DNG model prescribes.
  The file's forward matrices are used when it has them; else its colour matrices (or the
  camera database's).
- A file that gives only a white point gets its white balance from its matrices.
- A grey the sensor records at level *v* comes out as *v*: exposure does not depend on a
  matrix's arbitrary scale. Nothing is clipped, so out-of-gamut colours stay (negative) for
  later stages.
- An exposure stage (2^EV). The matrix on a 20 MP image costs 26 ms, bound by memory.
- Checked on the author's archive: every file with a calibration gives a colour matrix and
  finite values. Not yet compared with another program's colour (that is `0.3.7`).

### 0.3.3

**Demosaicing**: the mosaic becomes an RGB image.

- A demosaic in the manner of ratio corrected demosaicing: green from neighbours put at the
  right level by a ratio of low-passes, weighted by their gradients; red and blue as colour
  differences from green, each neighbour counting as much as its green resembles the site's.
  Written from the published description, with our own direction statistic and weights: it is
  not that program's output bit for bit.
- **66 ms for 20 MP** on 16 threads (487 ms on one), in tiles that stay in cache.
- **Better than bilinear where there is detail**: on real photographs (an OM-1 file and DNGs
  from 5 makers), 34.2 dB against 30.5 dB over the pixels with detail, ΔE 2000 3.5 against 4.5.
  Over all pixels the gap is smaller (40.8 against 38.1 dB), and on one noisy file it is a
  tenth of a dB the other way. Not yet compared with other programs' demosaicers.
- A half-size **superpixel** path for thumbnails: 8.4 ms for 20 MP.
- `zig build demosaic-eval` measures it on your own photographs and can save crops to look at.

### 0.3.2

**The first pixel stages: from the sensor's numbers to light.** A new module, `bz_kernels`,
holds the pixel math as plain functions, with a CPU driver that is the reference for the GPU
later.

- **Raw prepare**: the sensor's integer samples become linear light, 0 at the black level
  and 1 at the white level, honouring the per-colour black pattern, its row and column
  corrections and the white level. Nothing is clipped, so the highlights that the sensor
  clipped stay recognisable for later stages. 6.1 ms for a 20 MP sensor, bound by memory.
- **White balance**: the multipliers that make the shot's neutral grey come out grey, applied
  to each site by its colour, whatever the pattern's phase.
- Run on the author's archive: all 1029 Bayer files are normalised and balanced (every one
  gives as-shot multipliers), every value finite.

### 0.3.1

**The colour math the pipeline will stand on**, in the dependency-free core, each piece
tested against the standards' own numbers:

- RGB↔XYZ matrices derived from primaries (sRGB, Rec.2020, Display P3, Adobe RGB, ProPhoto),
  checked against IEC 61966-2-1, BT.2020 and BT.2407.
- Chromatic adaptation: CAT16 (the one Bayerz uses) and Bradford, with a degree of adaptation.
- CIE Lab and **ΔE 2000**, checked against the published test pairs (for `compare`, later).
- Vectorised `log2`/`exp2`/`pow`: **3.2× faster** than the compiler's per-lane `@log2` on a
  matrix + log pass over 20 MP, within 1.003 ulp (`log2`) and 7e-8 relative (`exp2`) of the
  exact function over the whole range.
- sRGB, BT.709/2020 and power transfer curves, within 2.4e-7 of the exact ones.

### 0.3.0

**Phase 2 is closed: the sandbox code was reviewed independently, and every finding fixed
with a test.** What the review found and is now closed:

- A descriptor a hostile helper sent could be closed twice, hitting another thread's file.
- A helper that closed its channel but stayed alive could hang Bayerz past the timeout; now
  it is killed.
- A helper killed while idle no longer makes the next file look damaged, and a machine whose
  kernel cannot sandbox the helper says so instead of blaming the file.
- Text that reorders what a terminal shows (bidirectional overrides, line separators) is
  refused in descriptions, as control codes already were.
- Cost: none measured on `bayerz info` (2.1 ms before and after).

### 0.2.4

**Bayerz no longer parses a RAW file itself.** `bayerz info` (summary and `--structure`, text
and JSON) and `bayerz dump --preview` now run in the sandboxed helper too, like `dump`:

- The helper writes the description; Bayerz prints it only after checking it: valid UTF-8,
  no control character (so no terminal escape, even one hidden in a JSON `\u001b`), valid
  JSON. The file's name is added by Bayerz: the helper never sees it.
- For a preview the helper only says where the JPEG lies; Bayerz checks the range and the JPEG
  marker and copies the bytes as they are.
- On the author's archive every description and preview through the helper is byte for byte
  the one computed in process.
- Cost: `bayerz info` takes 2.1 ms instead of 0.81 ms (starting the sandboxed helper), still
  4.5× faster than exiv2.

### 0.2.3

**Sandboxed decoding costs nothing.** `bayerz dump` now decodes every file in a sandboxed
helper process, kept warm by a pool:

- **As fast as in process**: a 20 MP OM-1 file takes 166 ms through the sandbox, 168 ms
  without it (it was +27 % at 0.2.1). The helper decodes straight into the shared memory
  it hands back, and prepares the next one while it waits.
- **A hostile file costs its own request, nothing else**: a helper that crashes, is killed
  by its sandbox, hangs (timeout) or talks nonsense is replaced, and the next file decodes
  normally. Tested with a helper that does each of these on purpose.
- **Shared by threads**: several helpers decode several files at once (ready for batch
  export).

Full history: [`CHANGELOG.md`](CHANGELOG.md).

## Build from source

Requires **Zig 0.17.1** exactly (enforced by `build.zig.zon`). Nothing else.

```sh
git clone --branch v0.3.7 https://github.com/pankaspe/bayerz.git
cd bayerz
zig build -Doptimize=fast           # binaries in zig-out/bin/
./zig-out/bin/bayerz --version
```

Quality gates, as run before every release:

```sh
zig build test                      # unit tests, leak-checked
zig build test -Doptimize=safe      # same, optimised with safety checks
zig build memcheck                  # executables under valgrind
zig build test -Doptimize=safe --fuzz=1M
zig build bench                     # against this machine's baseline
```

Prebuilt, signed binaries for Linux, Windows and macOS come with the distribution phase (`0.7.0`).

## Documentation

[Architecture](design_doc/architecture.md) · [Roadmap](design_doc/roadmap.md) ·
[Benchmarks](design_doc/benchmarks.md) · [Changelog](CHANGELOG.md)

## License

[AGPL-3.0-or-later](LICENSE). Bayerz stays free: anyone who distributes it, or offers it as a
network service, must share their changes.
