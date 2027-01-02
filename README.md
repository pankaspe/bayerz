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
  <img alt="Current version 0.16.11" src="https://img.shields.io/badge/version-0.16.11-8250df?style=flat-square">
</p>

<p align="center">
  <a href="https://bayerz.app"><img alt="Website" src="https://img.shields.io/badge/Website-bayerz.app-f7a41d?style=for-the-badge"></a>
  <a href="https://bayerz.app/wiki"><img alt="Wiki" src="https://img.shields.io/badge/Wiki-how_it_works-3a3a3a?style=for-the-badge"></a>
  <a href="https://bayerz.app/news"><img alt="News" src="https://img.shields.io/badge/News-what_is_happening-3a3a3a?style=for-the-badge"></a>
</p>

<p align="center">
  <img alt="The darkroom in Italian, before and after side by side: a small mountain shelter clad in grey metal, leaning beside a lake that mirrors it, under a blue sky; the after has a deeper sky and warmer grass. On the right the histogram and the layer stack, a colour grading layer open on its three wheels, other layers with their masks below it, then the modules every photo needs; below the photo the shooting data and a filmstrip with stars" src="assets/darkroom.jpg" width="100%">
</p>

> [!NOTE]
> Bayerz is pre-alpha. It works, and we use it on our own photos, but formats and commands can still
> change. It runs on Linux with Wayland. Ports to Windows and macOS have started.

Bayerz is a free RAW developer made by a photographer who loves darktable and wanted something
simpler, with the modules you really need to go from the camera to a finished picture. Your photos
are never modified. Every edit goes into a small text file beside the RAW, so you can always go back,
try another version or start again.

The name comes from the *Bayer filter*, the mosaic of red, green and blue that covers most camera
sensors.

## What you can do with it

- **Find your photos in the Library.** It shows your folders as they are on the disk, by place or by
  day, with stars, tags, galleries and filters. Nothing is imported or moved unless you ask.
- **Look at them in the image viewer.** Press Space to see a photo large, or select a few and compare
  them side by side.
- **Develop them in the darkroom.** Adjustments are layers, and a mask can limit each one to the
  part of the photo you want. History, snapshots and variants keep every attempt.
- **Export** to JPEG, WebP, TIFF or PNG while you keep working, one photo or a whole shoot.

The interface speaks English and Italian. Everything is explained in the [wiki](wiki/README.md).

## Which cameras

Bayerz grew up on Micro Four Thirds and still gives small sensors the most care, but it reads the RAW
files of Canon, Fujifilm (X-Trans too), Leica, Nikon, OM System and Olympus, Panasonic, Pentax,
Samsung and Sony, as well as DNG. [Supported cameras](wiki/file-formats/supported-cameras.md) lists
every model we have tried and how it went.

The main gap is Nikon's High Efficiency format, which is covered by patents. If your Nikon offers it,
choose Lossless compression instead.

## How it is made

Everything is written from scratch in Zig, from the RAW decoders to the window you see, without any
outside library. A few choices shape the rest.

- **It is careful with your files.** RAW files are opened by a separate program that the system keeps
  locked away from your documents and the network, so a damaged or malicious file has
  nothing within its reach.
- **It uses your graphics card.** Developing runs on Vulkan, and on the processor when there is no
  usable card. The picture is the same to within one step in 8 bits.
- **It works on the light of the scene.** Exposure and white balance behave as they would have when
  you took the photo, and AgX brings the result to your screen as gently as film did.
- **It can be scripted.** The command line edits and exports photos without the window, and an MCP
  server (`bayerz mcp`) lets AI agents do the same.

If you are curious about the details, start from [how Bayerz works](wiki/how-it-works/pipeline.md) or
from the [study diary](wiki/notes/project.md).

## Speed

A shoot of 100 photos from an OM-1 exports in 15 seconds on our desktop's graphics card. The chart
shows how long it takes just to read a RAW file, compared with the decoders used by darktable
(rawspeed), RapidRAW (rawler) and many other programs (LibRaw). Bayerz is often the fastest, though
not always. The method and all the numbers are in [`docs/benchmarks.md`](docs/benchmarks.md).

<p align="center">
  <img alt="Reading the RAW data, time per file and decoder (Bayerz, rawspeed, rawler, LibRaw): OM-1 ORF 165, 221, 308, 416 ms; OM-1 High Res 647, 897, 1132, 1569 ms; GH7 RW2 90, 146, 209, 151 ms; GH5 II RW2 16.1, 14.0, 39, 90 ms; Leica M240 DNG 120, 133, 213, 508 ms; DJI FC3170 DNG 10.5, 58, 9.7, 173 ms; Samsung GX20 DNG 3.8, 11.3, 4.1, 136 ms" src="assets/chart-decode.svg" width="100%">
</p>

## Install

On Linux, x86-64:

```sh
curl -fsSLO https://raw.githubusercontent.com/pankaspe/bayerz/main/install.sh
less install.sh      # read it first
sh install.sh
```

The script needs `minisign` to check that the release is really ours, and puts Bayerz in your applications menu. The [requirements](wiki/getting-started/requirements.md)
say what your computer needs, and [your first photo](wiki/getting-started/first-photo.md) takes you from there.

### Build from source

Requires **Zig 0.17.1** exactly ([download](https://ziglang.org/download/)) and nothing else.

```sh
git clone --branch v0.16.11 https://github.com/pankaspe/bayerz.git
cd bayerz
zig build -Doptimize=fast           # ~3 min the first time
./zig-out/bin/bayerz darkroom photo.ORF
```

`bayerz` and `bayerz-decode` must stay in the same folder. `zig build test` runs the tests.

## Community testing

On Linux, Bayerz has only been tested on two computers so far, a desktop with an AMD card and a laptop with Intel graphics.
We need to know how it behaves on yours, and you don't have to be a programmer to help.

| You have | What helps us |
| --- | --- |
| A camera that isn't listed, or whose colours look wrong | Give a RAW file to [raw.pixls.us](https://raw.pixls.us/) or [RawDB](https://rawdb.dnglab.org/upload), where it becomes public, then open an issue with its link |
| An NVIDIA card | Tell us if it works at all, because nobody has tried one yet |
| Any other distribution, desktop or screen scaling | Install it, open a few photos and tell us what looks wrong |
| Half an hour and some photos to develop | Tell us where you got stuck, or what you couldn't find |

The easiest way to report something is **Report a problem…** in the gear menu. It prepares the issue
with your version, system and graphics card, leaves out the names of your photos, and sends nothing
until you decide to. You can also [open an issue](https://github.com/pankaspe/bayerz/issues/new/choose)
by hand. If all went well, we would like to hear that too.

To help with the code, or to try Bayerz on macOS or Windows, start from [CONTRIBUTING.md](CONTRIBUTING.md).
[ARCHITECTURE.md](ARCHITECTURE.md) is a ten-minute map of the code.

## License

[AGPL-3.0-or-later](LICENSE). The interface's font, IBM Plex Sans, is under the SIL Open Font
License 1.1; its text follows the AGPL in the same file.

## Credits

Bayerz is designed, tried and reviewed by a photographer who also programs. Claude, the AI by Anthropic,
works as co-pilot on the code, the maths and the tests.
