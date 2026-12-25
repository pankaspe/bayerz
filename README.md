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
  <img alt="Current version 0.14.9" src="https://img.shields.io/badge/version-0.14.9-8250df?style=flat-square">
</p>

<p align="center">
  <img alt="The darkroom in Italian, before and after side by side: a stream running through a snowy valley, firs and larches, a wooden chalet and white peaks under clouds, the after with a deeper sky and warmer slopes. On the right the histogram and the layer stack, a colour grading layer open on its three wheels, other layers with their masks above and below it, and the modules every photo needs under them; below the photo the shooting data and a filmstrip" src="assets/darkroom.jpg" width="100%">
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

Every adjustment can be limited to part of the photo with a mask, drawn on it or read from its
light and colour, named and shared by several layers. The export window writes a photo for the
web, Instagram, full size or print, and the command line uses the same presets.

<p align="center">
  <img alt="A mask being edited: the parts it selects, the snow and rocks along the stream, in yellow over the photo in grey; its panel with a gradient and the lightness, hue and chroma ranges, beside the local contrast layer it belongs to" src="assets/masks.jpg" width="50%">
  <img alt="The Masks tab: each layer's own mask with a small picture of what it selects" src="assets/mask-list.jpg" width="27%">
  <img alt="The export window: presets, size, JPEG, TIFF or PNG with quality, colour profile, sharpening for screen or print, which metadata to keep, file name and folder" src="assets/export.jpg" width="20%">
</p>

The Library keeps an index of the folders you add, on the internal disk or an external one,
and never copies or moves a file by itself. It shows the photos as Bayerz develops them, by
folder or by date in outings, and it handles them as a file manager does. You rate with the
keys 1 to 5, mark photos to come back to, gather them in galleries and narrow them with filters
by stars, camera mode, camera, lens, day, ISO and focal length. Space shows a photo large over
the grid, and with several selected it compares them side by side with the values that differ
in orange. Exports run in the background while you keep working.

<p align="center">
  <img alt="The Library in Italian, all photos by date: the filter bar with stars, camera modes, cameras, lenses, days, ISO speeds and the focal lengths as a small histogram; below, a day on a glacier in rows of photos; on the right the galleries and the chosen photo with its histogram and stars" src="assets/library.jpg" width="49%">
  <img alt="Three photos of the same snowy peak compared side by side on near black, each with its name, stars and shooting values, the shutter speeds and focal lengths that differ in orange" src="assets/compare.jpg" width="49%">
</p>

The window speaks English and Italian. Settings have a tab of their own, with a
sample photo that shows what each choice does. On a touchpad lists and photos follow your
fingers and glide on when you lift them.

<p align="center">
  <img alt="Settings in a tab, on the darkroom's: what lies behind the photo, the space around it, the assessment frame, the clipping marks, with a sample photo beside them that follows each choice" src="assets/settings.jpg" width="60%">
</p>

## Philosophy

**Micro Four Thirds first.** Bayerz is shaped around the small sensor, starting with the OM System
OM-1. Noise at high ISO and fine detail from small pixels get the most care. It reads the ORF files
of every OM System and Olympus body tried so far, back to the E-1, Panasonic's RW2 from the GH1 to
the GH7 with their recorded lens distortion undone, Sony's ARW from the A100 to the A1 II, Canon's
CR2 and CR3 from the 20D to the R5 Mark II, Nikon's NEF from the D1H to the Z 7II (the newest bodies' High
Efficiency files not yet), Fujifilm's RAF from the GFX and the other bodies with a Bayer sensor (X-Trans not
yet), Pentax's PEF, Samsung's SRW, Leica's RWL, and DNG with the corrections the file asks for. It knows what the camera did, High Res, Live ND, a bracket or a burst. Other formats
are not second class, and more are added along the way. Every camera tried, and how it went, is in
[Supported cameras](wiki/file-formats/supported-cameras.md).

**Safety.** Decoders written in C have a long record of memory bugs a crafted file can exploit.
Bayerz never reads a RAW inside the program you use. A small separate program,
`bayerz-decode`, opens it, locked down by the kernel (seccomp, landlock, resource limits), and
can only hand back the pixels. Every part that reads outside data is fuzzed.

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
git clone --branch v0.14.9 https://github.com/pankaspe/bayerz.git
cd bayerz
zig build -Doptimize=fast           # ~3 min the first time
./zig-out/bin/bayerz render photo.ORF -o photo.jpg
```

Keep `bayerz` and `bayerz-decode` side by side. `zig build test` runs the tests.

## License

[AGPL-3.0-or-later](LICENSE). The interface's font, IBM Plex Sans, is under the SIL Open Font
License 1.1; its text follows the AGPL in the same file.
