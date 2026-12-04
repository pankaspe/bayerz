# Introduction

What Bayerz is, what it can do today, and what it cannot do yet.

Bayerz is a RAW developer for Linux: it turns the data your camera recorded into a finished
picture. It is non-destructive: the original file is never written to, and your changes live
in a small text file beside it, the sidecar (`photo.ORF.bz`).

You can work in two ways, and they share everything:

- **The darkroom**, a window with the photo in the middle and the modules at the side
  (`bayerz darkroom`).
- **The command line**, one command per task (`bayerz render`, `bayerz edit`…), with `--json`
  for scripts and an MCP server for AI agents.

A change made in one is seen by the other: both read and write the same sidecar.

> [!NOTE]
> Bayerz is pre-alpha. What these pages describe works today, but formats and commands may
> still change between versions, and only a few cameras are read.

## What works today

- Reading OM System / Olympus ORF and DNG files, inside a sealed helper program.
- Developing on the graphics card (Vulkan), with the processor as fallback: the two give the
  same picture to within one 8-bit step.
- Modules: highlight reconstruction, white balance (as shot, auto, the camera's presets,
  temperature and tint, a picker), capture sharpening, exposure and AgX tone mapping with
  contrast and saturation.
- Masks by brightness, colour, gradient or ellipse, combined, refined and reusable by name.
- History with undo and redo, snapshots, variants, presets, and one photo's edit copied onto
  another.
- The darkroom: photos in tabs, the desktop's own file dialog, zoom, clipping marks, before
  and after, a colour assessment view, three neutral themes.
- Exporting to JPEG, PNG and TIFF (8 or 16 bit), one photo or a whole folder at once.

## What does not work yet

- Other RAW formats (Canon, Nikon, Sony, Fujifilm, Panasonic…).
- The photo library with thumbnails, and comparing shots side by side.
- Lens correction, crop, noise reduction and most colour tools.
- Windows and macOS (ports have started).

## How to read these pages

Start with [Install](install.md) and [Your first photo](first-photo.md).
[The darkroom](../darkroom/window.md) explains the window, [Edits](../editing/edits.md) how
changes are kept, [Modules](../modules/overview.md) what each module does, and
[Command line](../command-line/overview.md) is the reference of every command, one page each.
The same text is always one command away: `bayerz help COMMAND`.
