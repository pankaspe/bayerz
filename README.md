<p align="center">
  <img alt="Bayerz logo" src="assets/logo.svg" width="96">
</p>

<h1 align="center">
  <img alt="Bayerz" src="assets/wordmark.svg" width="200">
</h1>

<p align="center">
  A native, independent RAW editor for Linux. Written from scratch.<br>
  <b>Fast. Safe. Light.</b>
</p>

<p align="center">
  <img alt="Linux Wayland" src="https://img.shields.io/badge/Linux-Wayland-ffbc00?style=flat-square&logo=wayland&logoColor=black">
  <img alt="Zig 0.17.1" src="https://img.shields.io/badge/Zig-0.17.1-f7a41d?style=flat-square&logo=zig&logoColor=white">
  <img alt="Vulkan" src="https://img.shields.io/badge/GPU-Vulkan-ac162c?style=flat-square&logo=vulkan&logoColor=white">
  <img alt="License AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-3a3a3a?style=flat-square">
  <img alt="Current version 0.11.8" src="https://img.shields.io/badge/version-0.11.8-8250df?style=flat-square">
</p>

<p align="center">
  <img alt="The darkroom: dewy grass at dawn split down the middle, before on the left, and on the right the highlights' mask shown in yellow over a grey photo; the sidebar lists three masked exposures (shadows, mid-tones, highlights) and the open one's mask, with its lightness, hue and chroma bars" src="assets/darkroom.jpg" width="100%">
</p>

> [!NOTE]
> Bayerz is pre-alpha. It is written on Linux, its first platform (native Wayland); ports to
> macOS and Windows have started. Current version: **`0.11.8`**.

Bayerz is a free RAW developer, born from a photographer and inspired by darktable. It is
non-destructive: it never touches your original file, and writes your edits in a small
sidecar file next to it (`photo.ORF.bz`), so you can undo, try a second version, or start
over at any time.

It is independent: it uses no outside library. The RAW decoder, the colour pipeline, the
graphics card code, the window and the font renderer are all in this repository, written
with modern, tested algorithms.

The idea came from wanting a modern, light program in the spirit of darktable, without the
complexity of its pipeline, however sound that pipeline is. Think of Bayerz as the set of
must-have modules you need to take a picture from the camera to a finished image. The name
comes from the *Bayer filter*, the red, green and blue mosaic over most camera sensors.

## What it is built on

**Safety.** A RAW file is untrusted input: anyone can send you one, and decoders written in C
have a long record of memory bugs that a crafted file can exploit. Bayerz never reads a RAW
inside the program you use. A separate small program, `bayerz-decode`, opens it, locked down
by the kernel (seccomp, landlock, resource limits): it can read that one file and hand back
the pixels, nothing else. A broken or hostile file can at worst crash that helper.

**An engine of its own.** The decoder was written from scratch rather than borrowed from
LibRaw, for that safety and for speed: it reads an OM-1 file in 160 ms where LibRaw takes
417 ms, with every sample identical to LibRaw's on 1 030 real files. Every part that reads
outside data is fuzzed (fed millions of random and broken inputs to find crashes first).

**Zig.** A young systems language, as fast as C but with bounds checks, no hidden memory
allocation and no hidden control flow. It makes low-level code that is easier to read and to
get right, and builds the whole program with nothing but its own compiler.

**The graphics card first.** Developing runs on the GPU through Vulkan; when there is none,
the same steps run on the processor, and the two agree to within one step in 8 bits.

**A scene-referred pipeline.** The picture is worked on in the light the scene had, not in
the brightness of a screen: exposure and white balance act as they would on the light itself,
and only at the end does AgX tone mapping fit that light to the display, softly, as film did.
Clipped highlights are rebuilt before demosaicing. The modules always run in the same order,
and each does one thing well: the result stays close to traditional photography.

**Made for agents too.** A full command line, with `--json` on every command, and an MCP
server (`bayerz mcp`) let AI agents such as Claude or Gemini develop photos with the same
tools you use.

## What it does today

- Reads OM System OM-1 (ORF) and DNG files.
- White balance (as shot, auto, the camera's presets, a picker), exposure, hot pixels,
  highlight reconstruction, denoise on the raw (the noise read from the photo itself,
  luminance and colour apart), capture sharpening (its radius read from the photo), AgX tone
  mapping with its range (set by hand or read from the photo), curve and look, and a Sharpen
  module on the luminance with its halos under control.
- Masks by brightness, colour, gradient or ellipse, combined, refined and reusable by name;
  in the darkroom, range bars for lightness, hue and chroma, a picker, and the mask shown
  over the photo.
- Presets that carry part of an edit across a whole shoot; one photo's whole edit copied and
  pasted on another.
- Exports JPEG, 8 and 16-bit TIFF, and PNG, sharpened for screen or print at their size if
  asked.
- The darkroom window (`bayerz darkroom`): photos in tabs, opened with your desktop's own file
  dialog or from a folder list; zoom and pan, clipping, before and after, a colour assessment
  view, a sidebar with a scope (histogram, waveform, RGB parade or vectorscope) and the
  modules in tabs by task, the history with snapshots and variants, and what the file says about the shot.

Not yet: the photo library with thumbnails, comparing shots side by side, lens correction,
more cameras.

Releases are built twice to the same bytes and signed. `bayerz update` installs a new version
only when its signature checks out, and `bayerz update --rollback` goes back.

## Speed

How long it takes to read a RAW file, against the decoders inside darktable (rawspeed),
dnglab and RapidRAW (rawler) and many others (LibRaw); Ryzen 7 5700G, same files for every
decoder. Bayerz is the fastest on the OM-1's ORF; on DNG it is behind rawspeed on all six
files measured and behind rawler on three. Method and every number:
[`docs/benchmarks.md`](docs/benchmarks.md).

<p align="center">
  <img alt="Reading the RAW data: OM-1 ORF, Bayerz 160 ms, rawspeed 220 ms, rawler 283 ms, LibRaw 417 ms; Leica M240 DNG, Bayerz 161 ms, rawspeed 133 ms, rawler 210 ms, LibRaw 506 ms" src="assets/chart-decode.svg" width="100%">
</p>
<p align="center">
  <img alt="A 20 MP RAW developed to a JPEG: Bayerz 0.44 s on the GPU, 0.82 s on the CPU, darktable-cli 3.6 s" src="assets/chart-render.svg" width="49%">
  <img alt="Writing a 20 MP picture: JPEG 22 ms, TIFF 81 ms, PNG 107 to 176 ms" src="assets/chart-export.svg" width="49%">
</p>

A shoot of 100 OM-1 files exports in 15 s on the graphics card. On a small laptop (Intel UHD
620) the GPU is slower than the processor for a plain develop (3.2 s against 2.2 s) and twice
as fast once masks are involved.

## Command line

Every command takes `--json` for scripts, and `bayerz mcp` serves the same commands to AI
agents. Every command, the darkroom's keys and the file formats are explained in the
[wiki](wiki/README.md).

```console
$ bayerz info _8310007.ORF                       # camera, lens, exposure, white balance...
$ bayerz render _8310007.ORF -o photo.jpg
photo.jpg: jpeg, 5184 × 3888, 8-bit, 1796931 bytes (gpu: AMD Radeon RX 6650 XT (RADV NAVI23))
$ bayerz render *.ORF -o jpeg/                   # a whole shoot
$ bayerz edit _8310007.ORF set exposure.ev=0.7   # saved in _8310007.ORF.bz
$ bayerz edit _8310007.ORF set white_balance.preset=cloudy
$ bayerz preset apply dusk *.ORF
$ bayerz compare _8310007.ORF -o diff.png        # what the edit changed, and where
```

## What's new in 0.11.8

The darkroom's modules are grouped by task in tabs: Base (white balance, exposure, highlights,
AgX), Detail (hot pixels, denoise, sharpening) and Active, which gathers everything changed.
Every module's header now looks the same: a switch always there (locked on where a module
cannot go off), a mask icon that shows whether it takes a mask or has one, and three small
red, green and blue dots on the modules that work on the raw. One "+ Add a masked adjustment"
per tab adds a masked instance of any module. Highlights can be switched off.

## Install

Linux on x86-64:

```sh
curl -fsSLO https://raw.githubusercontent.com/pankaspe/bayerz/main/install.sh
less install.sh      # read it first
sh install.sh
```

It needs `minisign` to check the signature and installs to `~/.local/share/bayerz` and
`~/.local/bin/bayerz`. How releases are made: [`docs/release.md`](docs/release.md).

## Build from source

Requires **Zig 0.17.1** exactly ([download](https://ziglang.org/download/)) and nothing else.
For the graphics card, the Vulkan driver your system already has.

```sh
git clone --branch v0.11.8 https://github.com/pankaspe/bayerz.git
cd bayerz
zig build -Doptimize=fast           # ~3 min the first time
./zig-out/bin/bayerz render photo.ORF -o photo.jpg
```

Keep `bayerz` and `bayerz-decode` side by side. `zig build test` runs the tests.

## License

[AGPL-3.0-or-later](LICENSE). The interface's font, IBM Plex Sans, is under the SIL Open Font
License 1.1; its text follows the AGPL in the same file.

## Credits

The author is a photographer and a low-level programmer. The co-pilot is
[Claude](https://www.anthropic.com/claude) (Anthropic's Opus model), which wrote the
mathematical algorithms and the fuzz testing; the code design was decided and the whole
project reviewed by a human.
