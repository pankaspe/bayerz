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
  <img alt="Current version 0.12.23" src="https://img.shields.io/badge/version-0.12.23-8250df?style=flat-square">
</p>

<p align="center">
  <img alt="The darkroom, before and after side by side: a mountain stream in snow, a valley of larches and firs, a wooden chalet and snowy peaks under clouds, the after warmer on the slopes with a deeper sky. Beside the photo a mask panel picks the highlights by lightness; the sidebar is one layer stack: adjustments on top (sharpen, colour grading, a colour equalizer for the sky, local contrast, exposure and a masked white balance open on Cloudy), the modules every photo needs in DEVELOP below" src="assets/darkroom.jpg" width="100%">
</p>

> [!NOTE]
> Bayerz is pre-alpha. It is written on Linux, its first platform (native Wayland); ports to
> macOS and Windows have started.

Bayerz is a free, non-destructive RAW developer, born from a photographer and inspired by darktable.
It writes your edits to a small sidecar file next to the photo (`photo.ORF.bz`), so you can undo,
try a second version, or start over at any time.

It is independent because it uses no outside libraries. The RAW decoder, the colour pipeline, the
graphics card code, the window and the font renderer are all in this repository, written
with modern, tested algorithms.

The idea came from wanting a modern, light program in the spirit of darktable's modules, without the
complexity of its pipeline, however sound that pipeline is. Think of Bayerz as the set of
must-have modules you need to take a picture from the camera to a finished image. The name
comes from the *Bayer filter*, the red, green and blue mosaic over most camera sensors.

Every adjustment can be limited to part of the photo with a mask: shapes drawn on it (paths,
gradients, ellipses) and ranges of light and colour read from it, kept under a name and shared
by several layers. When a photo is ready, the export window writes it for the web, Instagram,
full size or print, or with presets of your own, and the command line uses the same presets.
Photos selected in the Library export the same way, in the background, while you keep working.

The Library keeps an index of the folders you add to its Folders, on the internal disk or an
external one: what each photo says about itself, read once and kept up to date as files come
and go. It never copies or moves a file by itself, and a folder on a disk that is unplugged stays listed. It looks like
the darkroom, the photos on the same grey, laid out in rows where each keeps its own shape, in
columns, or in a grid. It shows each photo as Bayerz develops it, with its edit, the camera's preview standing in until
then; kept in a cache, a folder of 163 photos comes back in under a fifth of a second. It is
used from the keyboard: the arrows choose, Space shows the photo large over the grid with its
histogram, shooting data and stars, made at the screen's size, with the photos beside it made
meanwhile so that ← and → go through a folder at once; with several selected, Space compares
them side by side, the values that differ marked, at 100 % moved together.
It selects and handles files as a file manager does: rename, copy or move to a folder (each
copy read back and compared, nothing ever overwritten), the desktop's trash, the photo's edit
always going with it. Its timeline shows the photos of all those folders together by date, grouped into
outings (Yesterday, Saturday 23 April), with the years and months beside them. Photos are
rated with the keys 1 to 5 and rejected with X, in the grid or shown large; the rating is kept
in the photo's sidecar, beside its edit. A filter bar narrows a folder or the timeline by stars,
rejected or edited, the camera's mode (High Res, Live ND, brackets…), camera, lens, day, ISO and
focal length ranges and words typed, each choice saying how many photos it would show; filters
can be saved under a name. The frames of a bracket or a burst sit together as one stack, opened
in place with a click. An Info tab in the sidebar shows the chosen photo's scopes, shooting
data and where its file is, its disk connected or not. In the darkroom, a filmstrip under the
photo (its pictures made as tall as you like) and the ← and → keys go through the Library's photos as it shows them, in the same tab.

<p align="center">
  <img alt="The Library in Italian on a folder of winter OM-1 shots: a filter bar over the photos (stars, rejected or edited, the camera's modes with High Res, Live ND and Bracketing counted, camera, lens, days, ISO and focal length ranges), the photos laid out in rows each keeping its shape, misty snowy forests and a village at night; four focus brackets stacked as one photo each with its frame count; on the right the sidebar lists all photos, marked, by date, four places and a gallery" src="assets/library.jpg" width="100%">
</p>

<p align="center">
  <img alt="Three photos compared side by side: a woman's silhouette on a rock against a blue evening sky, each with its name, stars and shooting values, the shutter speeds and focal lengths that differ shown in orange; the third, in focus, outlined, its full Info in a column on the right (histogram, date, camera, lens, exposure, file, place and disk)" src="assets/compare.jpg" width="100%">
</p>

The window speaks English and Italian, following the system's language or the one chosen in
Settings.

<p align="center">
  <img alt="A mask being edited: a lizard on a branch, the parts the mask selects shown in yellow over a darkened photo. Beside the sidebar the mask's panel lists three drawn paths and the lightness, hue and chroma ranges; the mask, named Iguana ok, is used by two layers" src="assets/masks.jpg" width="100%">
</p>

## Philosophy

**Micro Four Thirds first.** Bayerz is shaped around the small sensor. Its files are the ones
tested first and most, starting with the OM System OM-1, and what matters most for them, noise at
high ISO and fine detail from small pixels, gets the most care. Today it reads the ORF files of
every OM System and Olympus body tried so far, back to the E-1, Panasonic's RW2 from the GH1 to
the GH7 and the G9 Mark II with the lens distortion they record undone, and DNG with the corrections the
file asks for (a drone's vignetting and distortion); the 80-megapixel High
Res files develop on the graphics card like the rest (2.7 s for an OM-1 export, 6.2 s on the
processor). It also reads what the camera did: High Res, Live ND, a bracket or burst and
which frame, shown on the photo's tab. Other formats are not second
class. Every camera that works keeps working, and more are added along the way. Micro Four Thirds
is simply where Bayerz wants to be the best tool there is.

**Safety.** Older decoders written in C have a long record of memory bugs that a crafted file can exploit.
Bayerz never reads a RAW inside the program you use. A separate small program, `bayerz-decode`,
opens it, locked down by the kernel (seccomp, landlock, resource limits). It can read that one
file and hand back the pixels, nothing else. The camera's own JPEG, read to match its colours,
goes through it too. A broken or hostile file can at worst crash that helper.

**An engine of its own.** The decoder was written from scratch rather than borrowed from
LibRaw or any other library, for that safety and for speed. Every part that reads
outside data is fuzzed (fed millions of random and broken inputs to find crashes first).

**GPU by default.** Developing runs on the GPU through Vulkan. When there is none,
the same steps run on the processor, and the two agree to within one step in 8 bits.

**A scene-referred pipeline.** Exposure and white balance act as they would on the light itself,
and only at the end does AgX tone mapping fit that light to the display, softly, as film did.
Clipped highlights are rebuilt before demosaicing. The modules always run in the same order,
and each does one thing well. The result stays close to traditional photography.

**Made for agents too.** A full command line, with `--json` on every command, and an MCP
server (`bayerz mcp`) let AI agents such as Claude or Gemini develop photos with the same
tools you use.

## Speed

How long it takes to read a RAW file, against the decoders inside darktable (rawspeed),
dnglab and RapidRAW (rawler) and many other programs (LibRaw), measured on a Ryzen 7 5700G with
the same files for every decoder. Bayerz is the fastest on the OM-1's ORF, on Panasonic's newest
RW2 (GH6, GH7, G9 II), on lossless JPEG DNG in one strip (Leica M240: 120 ms against rawspeed's
133) and on packed DNG; within 2 ms of the fastest on the older RW2 and on uncompressed DNG.
rawspeed stays ahead on tiled lossless JPEG (a converted Canon 350D: 3.7 ms against 7.2). The method and
every number are in [`docs/benchmarks.md`](docs/benchmarks.md).

<p align="center">
  <img alt="Reading the RAW data, time per file and decoder (Bayerz, rawspeed, rawler, LibRaw): OM-1 ORF 165, 221, 308, 416 ms; OM-1 High Res 647, 897, 1132, 1569 ms; GH7 RW2 90, 146, 209, 151 ms; GH5 II RW2 16.1, 14.0, 39, 90 ms; Leica M240 DNG 120, 133, 213, 508 ms; DJI FC3170 DNG 10.5, 58, 9.7, 173 ms; Samsung GX20 DNG 3.8, 11.3, 4.1, 136 ms" src="assets/chart-decode.svg" width="100%">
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
photo.jpg: jpeg, 5184 × 3888, 8-bit, srgb, 1797505 bytes (gpu: AMD Radeon RX 6650 XT (RADV NAVI23))
$ bayerz render *.ORF -o jpeg/                   # a whole shoot
$ bayerz render _8310007.ORF -o print.tif --profile adobe-rgb   # or display-p3, prophoto, an .icc
$ bayerz render _8310007.ORF -o press.tif --profile cmyk        # CMYK for print, or the shop's .icc
$ bayerz render _8310007.ORF -o map.jpg --gps    # camera, lens, date go along; the place only if asked
$ bayerz edit _8310007.ORF set exposure.ev=0.7   # saved in _8310007.ORF.bz
$ bayerz edit _8310007.ORF set white_balance.preset=cloudy
$ bayerz preset apply dusk *.ORF
$ bayerz compare _8310007.ORF -o diff.png        # what the edit changed, and where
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
git clone --branch v0.12.23 https://github.com/pankaspe/bayerz.git
cd bayerz
zig build -Doptimize=fast           # ~3 min the first time
./zig-out/bin/bayerz render photo.ORF -o photo.jpg
```

Keep `bayerz` and `bayerz-decode` side by side. `zig build test` runs the tests.

## License

[AGPL-3.0-or-later](LICENSE). The interface's font, IBM Plex Sans, is under the SIL Open Font
License 1.1; its text follows the AGPL in the same file.
