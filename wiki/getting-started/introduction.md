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

- Reading OM System / Olympus ORF, Panasonic RW2 (GH1 to GH7, G9 and G9 Mark II, S1, S1R, S5), Sony ARW,
  Canon CR2 and CR3, Nikon NEF and NRW, Pentax PEF, Samsung SRW, Leica RWL,
  Fujifilm RAF (not the X-Trans sensors yet) and DNG files,
  inside a sealed helper program.
- Developing on the graphics card (Vulkan), with the processor as fallback: the two give the
  same picture to within one 8-bit step.
- Modules: hot pixels, highlight reconstruction, chromatic aberration and purple fringe, raw
  denoise, lens corrections read from the file, crop and straighten,
  white balance (as shot, auto, the camera's presets, temperature and tint, a picker), capture
  sharpening,
  exposure, graduated density, vignette, local contrast, colour equalizer, black and white,
  colour grading, AgX tone mapping and sharpen; retouching (heal and clone).
- Masks by brightness, colour, gradient or ellipse, combined, refined and reusable by name.
- History with undo and redo, snapshots, variants, presets, and one photo's edit copied onto
  another.
- The darkroom: photos in tabs, the desktop's own file dialog, zoom, clipping marks, before
  and after, a colour assessment view, three neutral themes.
- Exporting to JPEG, PNG and TIFF (8 or 16 bit), one photo or a whole folder at once.

## What does not work yet

- Other RAW formats (Nikon High Efficiency, Hasselblad…) and Fujifilm's X-Trans sensors.
- The photo library with thumbnails, and comparing shots side by side.
- Subject and sky selection, output colour profiles, an export window.
- Windows and macOS (ports have started).

## How to read these pages

The pages follow the order of the list at the side:

1. **Getting started**: [Install](install.md), then [Your first photo](first-photo.md).
2. **How Bayerz works**: what a RAW file is, why Bayerz works on the
   [light of the scene](../how-it-works/scene-referred.md), and
   [the pipeline](../how-it-works/pipeline.md) a photo goes through. Unfamiliar words are in
   the [Glossary](../how-it-works/glossary.md).
3. **The darkroom**: the [window](../darkroom/window.md) and how to work in it.
4. **Edits**: how [changes are kept](../editing/edits.md), history, variants, masks.
5. **Modules**: [what each module does](../modules/overview.md), and when to use it.
6. **File formats** and **Help**.
7. **Command line**, last: you never need it to edit, but it can develop a whole folder at
   once. [Reading this section](../command-line/reading.md) starts from zero.

On the website, the list of pages can be used with the keyboard: `Tab` moves between entries,
`Enter` opens or closes a part, `→` opens it and `←` closes it. A **Skip to the page** link
comes first, to jump straight to the text.
