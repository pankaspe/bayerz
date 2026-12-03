<p align="center">
  <img alt="Bayerz logo" src="assets/logo.svg" width="96">
</p>

<h1 align="center">
  <img alt="Bayerz" src="assets/wordmark.svg" width="200">
</h1>

<p align="center">
  A RAW photo developer for Linux, written from scratch in <a href="https://ziglang.org/">Zig</a>.<br>
  Free and open source, made by a photographer.
</p>

<p align="center">
  <img alt="Linux Wayland" src="https://img.shields.io/badge/Linux-Wayland-ffbc00?style=flat-square&logo=wayland&logoColor=black">
  <img alt="Zig 0.17.1" src="https://img.shields.io/badge/Zig-0.17.1-f7a41d?style=flat-square&logo=zig&logoColor=white">
  <img alt="Vulkan" src="https://img.shields.io/badge/GPU-Vulkan-ac162c?style=flat-square&logo=vulkan&logoColor=white">
  <img alt="License AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-3a3a3a?style=flat-square">
  <img alt="Current version 0.10.5" src="https://img.shields.io/badge/version-0.10.5-8250df?style=flat-square">
</p>

<p align="center">
  <img alt="The darkroom: a mountain photo split before and after, the module sidebar on the right with capture sharpening, white balance, exposure and AgX open" src="assets/darkroom.jpg" width="100%">
</p>

> [!NOTE]
> Bayerz is early. The engine and the command line work and are tested every day; the window
> (the darkroom) runs from source and gains a module at a time. Current version: **`0.10.5`**.

Bayerz turns the files your camera writes into finished pictures. It never touches the
original: your edits live in a small text file next to it, so you can undo, try a second
version, or start over at any time.

The name comes from the *Bayer filter*, the red, green and blue mosaic over most camera
sensors. Making a photograph out of what that mosaic recorded is the whole job.

## What it does today

- Reads OM System OM-1 (ORF) and DNG files, matching LibRaw on 1 030 real files.
- Develops them on the graphics card through Vulkan, or on the processor when there is none.
  The two agree to within one step in 8 bits.
- White balance (as shot, auto, the camera's presets, a picker), exposure, highlight
  reconstruction, contrast, saturation, capture sharpening and AgX tone mapping, always in
  the same order: scene-referred, in the spirit of darktable.
- Masks by brightness, colour, gradient or ellipse, combined and refined, and reusable by name.
- Presets that carry part of an edit across a whole shoot.
- Exports JPEG, 8 and 16-bit TIFF, and PNG.
- The darkroom window: the photo, zoom and pan, clipping, before and after, a sidebar with
  the modules, and the history with snapshots and variants (from source: `zig build darkroom
  -- FILE`).

Not yet: several photos open at once in tabs, as in a code editor (the tab bar is there, the
photos come with the library), the photo library, lens correction, more cameras, the darkroom
in the installed program.

## How it is built

Everything is in this repository: the RAW decoder, the colour pipeline, the GPU code, the
Wayland and Windows windows, the font renderer, the interface. No third-party library.

RAW files are untrusted input, so they are opened by a separate small program,
`bayerz-decode`, locked down with seccomp, landlock and resource limits. A broken or hostile
file can at worst crash that helper.

Releases are built twice to the same bytes and signed. `bayerz update` installs a new version
only when its signature checks out, and `bayerz update --rollback` goes back.

## Speed

Ryzen 7 5700G with a Radeon RX 6650 XT, same files for every program. Method and every
number: [`docs/benchmarks.md`](docs/benchmarks.md).

<p align="center">
  <img alt="A 20 MP RAW developed to a JPEG: Bayerz 0.44 s on the GPU, 0.82 s on the CPU, darktable-cli 3.6 s" src="assets/chart-render.svg" width="100%">
</p>
<p align="center">
  <img alt="Reading RAW data: Bayerz against LibRaw and exiv2" src="assets/chart-decode.svg" width="49%">
  <img alt="Writing a 20 MP picture: JPEG 22 ms, TIFF 81 ms, PNG 107 to 176 ms" src="assets/chart-export.svg" width="49%">
</p>

A shoot of 100 OM-1 files exports in 15 s on the graphics card. On a small laptop (Intel UHD
620) the GPU is slower than the processor for a plain develop (3.2 s against 2.2 s) and twice
as fast once masks are involved. Comparisons with darktable, RawTherapee and others will
follow, including the cases where Bayerz loses.

## Command line

Every command takes `--json` for scripts, and `bayerz mcp` serves the same commands to AI
agents.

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

## What's new in 0.10.5

The darkroom's History tab lists every change in words; a click goes back to one, Ctrl+Z and
Ctrl+Y undo and redo. A pin keeps a point of the history as a snapshot, which becomes the
"before" of the before/after and can start a variant; variants are made, named, switched and
deleted there too (`bayerz snapshot` and `bayerz variant rename` from the command line).
Older versions: [changelog](CHANGELOG.md).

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
git clone --branch v0.10.5 https://github.com/pankaspe/bayerz.git
cd bayerz
zig build -Doptimize=fast           # ~3 min the first time
./zig-out/bin/bayerz render photo.ORF -o photo.jpg
```

Keep `bayerz` and `bayerz-decode` side by side. `zig build test` runs the tests.

## License

[AGPL-3.0-or-later](LICENSE).

## Credits

Designed and directed by the author, a photographer; written with
[Claude Opus](https://www.anthropic.com/claude) (Anthropic), every change reviewed and tested
before release.
