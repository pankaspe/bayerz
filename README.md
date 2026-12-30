<p align="center">
  <img alt="Bayerz logo" src="assets/logo.svg" width="96">
</p>

<h1 align="center">
  <img alt="Bayerz" src="assets/wordmark.svg" width="200">
</h1>

<p align="center">
  A native, independent RAW editor for Linux. Written from scratch.<br>
  <b>Fast. Safe. Modern.</b>
</p>

<p align="center">
  <img alt="Linux Wayland" src="https://img.shields.io/badge/Linux-Wayland-ffbc00?style=flat-square&logo=wayland&logoColor=black">
  <img alt="Zig 0.17.1" src="https://img.shields.io/badge/Zig-0.17.1-f7a41d?style=flat-square&logo=zig&logoColor=white">
  <img alt="Vulkan" src="https://img.shields.io/badge/GPU-Vulkan-ac162c?style=flat-square&logo=vulkan&logoColor=white">
  <img alt="License AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-3a3a3a?style=flat-square">
  <img alt="Current version 0.15.6" src="https://img.shields.io/badge/version-0.15.6-8250df?style=flat-square">
</p>

<p align="center">
  <img alt="The darkroom in Italian, before and after side by side: a small mountain shelter clad in grey metal, leaning beside a lake that mirrors it, under a blue sky; the after has a deeper sky and warmer grass. On the right the histogram and the layer stack, a colour grading layer open on its three wheels, other layers with their masks below it, then the modules every photo needs; below the photo the shooting data and a filmstrip with stars" src="assets/darkroom.jpg" width="100%">
</p>

> [!NOTE]
> Bayerz is pre-alpha. It is written on Linux, its first platform (native Wayland). Ports to
> macOS and Windows have started.

Bayerz is a free, non-destructive RAW developer, born from a photographer and inspired by
darktable. Your edits go into a small sidecar file next to the photo (`photo.ORF.bz`), so you
can undo, try a second version or start over at any time. The name comes from the *Bayer
filter*, the red, green and blue mosaic over most camera sensors.

It is independent. The RAW decoder, the colour pipeline, the graphics card code, the window
and the font renderer are all in this repository, with no outside library. Think of it as the
must-have modules that take a picture from the camera to a finished image, in the spirit of
darktable without the complexity of its pipeline.

It does three things. **The Library** finds your photos, **the image viewer** shows them large or
side by side, and **the darkroom** develops them.

Every adjustment can be limited to part of the photo with a mask, drawn on it or read from its
light and colour, named and shared by several layers. The export window writes a photo for the
web, Instagram, full size or print, and the command line uses the same presets.

The Library keeps an index of the folders you add, on the internal disk or an external one,
and never copies or moves a file by itself. It shows the photos as Bayerz develops them, by
folder or by date in outings, with JPEGs, PNGs, TIFFs and WebPs beside the RAWs to look at (a RAW and the JPEG of its shot are one photo), and it handles them as a file manager does. You rate with the
keys 1 to 5, tag photos with words of your own, mark the ones to come back to, gather them in galleries and narrow them with filters
by stars, camera mode, camera, lens, day, ISO, focal length and tag. Space shows a photo large over
the grid, and with several selected it compares them side by side with the values that differ
in orange. Exports run in the background while you keep working.

The window speaks English and Italian. Settings have a tab of their own, with a
sample photo that shows what each choice does. On a touchpad lists and photos follow your
fingers and glide on when you lift them.

## Philosophy

**Micro Four Thirds first.** Bayerz is shaped around the small sensor, starting with the OM System
OM-1. Noise at high ISO and fine detail from small pixels get the most care. It reads the ORF files
of every OM System and Olympus body tried so far, back to the E-1, Panasonic's RW2 from the GH1 to
the GH7 with their recorded lens distortion undone, Sony's ARW from the A100 to the A1 II, Canon's
CR2 and CR3 from the 20D to the R5 Mark II with the lens corrections the camera made, Nikon's NEF from the D1H to the Z 7II, the small raws of all three (sRAW, mRAW, M and S), Fujifilm's RAF, X-Trans and Bayer sensors alike, from the X-Pro1 to the X-T50 and the GFX, Pentax's PEF, Samsung's SRW, Leica's RWL, and DNG, linear ones and monochrome sensors included, with the corrections the file asks for. It knows what the camera did, High Res, Live ND, a bracket or a burst. Nikon's High Efficiency files are not read,
because their compression (TicoRAW) is covered by patents. On those cameras choose Lossless compression. Other formats
are not second class, and more are added along the way. Every camera tried, and how it went, is in
[Supported cameras](wiki/file-formats/supported-cameras.md).

**Safety.** Decoders written in C have a long record of memory bugs a crafted file can exploit.
Bayerz never reads a RAW inside the program you use. A small separate program,
`bayerz-decode`, opens it, locked down by the kernel (seccomp, landlock, resource limits), and
can only hand back the pixels. Every part that reads outside data is fuzzed.

**A demosaic of our own for X-Trans.** Fujifilm's X-Trans sensors have a method written for them, with
weights fitted on public photos. On photos of known colours it comes 1.1 dB closer to the truth than
Markesteijn's in three passes. How it was made is in the
[study diary](wiki/notes/x-trans.md).

**GPU by default.** Developing runs on the graphics card through Vulkan, and on the processor
when there is none. The two agree to within one step in 8 bits.

**A scene-referred pipeline.** Exposure and white balance act as they would on the light itself,
and only at the end does AgX tone mapping fit that light to the display, softly, as film did.

**Made for agents too.** A full command line with `--json` and an MCP server (`bayerz mcp`) let
AI agents develop photos with the same tools you use.

## Speed

Reading a RAW file, against the decoders inside darktable (rawspeed), dnglab and RapidRAW
(rawler) and many other programs (LibRaw), on a Ryzen 7 5700G with the same files for each.
Bayerz is the fastest on the OM-1's ORF, on Panasonic's newest RW2 and on most DNG, and close
to the fastest on the rest. The method and every number are in
[`docs/benchmarks.md`](docs/benchmarks.md).

<p align="center">
  <img alt="Reading the RAW data, time per file and decoder (Bayerz, rawspeed, rawler, LibRaw): OM-1 ORF 165, 221, 308, 416 ms; OM-1 High Res 647, 897, 1132, 1569 ms; GH7 RW2 90, 146, 209, 151 ms; GH5 II RW2 16.1, 14.0, 39, 90 ms; Leica M240 DNG 120, 133, 213, 508 ms; DJI FC3170 DNG 10.5, 58, 9.7, 173 ms; Samsung GX20 DNG 3.8, 11.3, 4.1, 136 ms" src="assets/chart-decode.svg" width="100%">
</p>

A shoot of 100 OM-1 files exports in 15 s on the graphics card.

## Command line

Every command, the darkroom's keys and the file formats are explained in the
[wiki](wiki/README.md).

```console
$ bayerz info _8310007.ORF                       # camera, lens, exposure, white balance...
$ bayerz render *.ORF -o jpeg/                   # a whole shoot, on the graphics card
$ bayerz render _8310007.ORF -o print.tif --profile adobe-rgb
$ bayerz edit _8310007.ORF set exposure.ev=0.7   # saved in _8310007.ORF.bz
$ bayerz preset apply dusk *.ORF
```

## Install

Linux on x86-64:

```sh
curl -fsSLO https://raw.githubusercontent.com/pankaspe/bayerz/main/install.sh
less install.sh      # read it first
sh install.sh
```

It needs `minisign` to check the signature and installs to `~/.local/share/bayerz` and
`~/.local/bin/bayerz`. How releases are made is explained in [`docs/release.md`](docs/release.md).

## Build from source

Requires **Zig 0.17.1** exactly ([download](https://ziglang.org/download/)) and nothing else.
For the graphics card, the Vulkan driver your system already has.

```sh
git clone --branch v0.15.6 https://github.com/pankaspe/bayerz.git
cd bayerz
zig build -Doptimize=fast           # ~3 min the first time
./zig-out/bin/bayerz render photo.ORF -o photo.jpg
```

Keep `bayerz` and `bayerz-decode` side by side. `zig build test` runs the tests.

## Trying it and reporting

Bayerz has been tried on few computers so far, so every report helps, above all from other
distributions, desktops and graphics cards (NVIDIA has never been tried). It needs Wayland.

- **A camera is missing or looks wrong.** Look in [Supported cameras](wiki/file-formats/supported-cameras.md),
  give a sample to [raw.pixls.us](https://raw.pixls.us/) and [open an issue](https://github.com/pankaspe/bayerz/issues/new/choose).
- **Something breaks.** Choose *Report a problem…* in the gear menu. It fills in the issue for you,
  without the names of your photos, and nothing is sent until you send it.

## License

[AGPL-3.0-or-later](LICENSE). The interface's font, IBM Plex Sans, is under the SIL Open Font
License 1.1; its text follows the AGPL in the same file.
