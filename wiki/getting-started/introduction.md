# Introduction

What Bayerz is, what you can do with it today, and what is still missing.

Bayerz is a RAW developer for Linux: you give it the data your camera recorded, and it helps you
turn them into a finished picture. Your original file is never modified. Everything you change is
written to a small text file next to the photo, called the sidecar (`photo.ORF.bz`).

The window (`bayerz darkroom`) has three parts:

- **[The Library](../library/overview.md)** is where you find your photos, by folder, date, stars,
  filters or galleries.
- **[The image viewer](../viewer/viewing.md)** shows a photo large, or several side by side.
- **[The darkroom](../darkroom/window.md)** is where you develop them, with the photo in the middle
  and the modules at the side.

There is also a **command line**, with one command per task (`bayerz render`, `bayerz edit`…),
`--json` output for scripts and an MCP server for AI agents. It reads and writes the same sidecar as
the window, so a change made in one shows up in the other.

> [!NOTE]
> Bayerz is pre-alpha. Everything described in these pages works today, but file formats and
> commands may still change from one version to the next. The cameras we have tried are listed one
> by one in [Supported cameras](../file-formats/supported-cameras.md).

## What works today

- Reading OM System / Olympus ORF, Panasonic RW2 (GH1 to GH7, G9 and G9 Mark II, S1, S1R, S5), Sony
  ARW, Canon CR2 and CR3, Nikon NEF and NRW, Pentax PEF, Samsung SRW, Leica RWL, Fujifilm RAF
  (X-Trans and Bayer sensors) and DNG files, inside an isolated helper program.
- Developing on the graphics card (Vulkan), or on the processor when there isn't a usable one. The
  two pictures are the same to within one 8-bit step.
- Modules: hot pixels, highlight reconstruction, chromatic aberration and purple fringe, raw
  denoise, lens corrections read from the file, crop and straighten, white balance (as shot, auto,
  the camera's presets, temperature and tint, a picker), capture sharpening, exposure, graduated
  density, vignette, local contrast, colour equalizer, black and white, colour grading, AgX tone
  mapping and sharpen, plus retouching (heal and clone).
- Masks by brightness, colour, gradient, ellipse or path, which you can combine, refine and reuse by
  name.
- History with undo and redo, snapshots, variants, presets, and copying the edit of one photo onto
  another.
- The darkroom: photos in tabs, your desktop's own file dialog, zoom, clipping marks, before and
  after, a colour assessment view and three neutral themes.
- The Library: thumbnails developed by Bayerz, JPEGs, PNGs, TIFFs and WebPs shown beside the RAWs,
  and photos compared side by side.
- Exporting one photo or a whole folder, from a window or in the background, with output colour
  profiles, to JPEG, PNG and TIFF (8 or 16 bit) and to WebP, lossless or with a quality.

## What does not work yet

- Nikon's High Efficiency RAW, because its compression is covered by patents ([the
  details](../file-formats/supported-files.md#nikon-high-efficiency)).
- Other RAW formats (Hasselblad…).
- Selecting the subject or the sky automatically.
- Windows and macOS, although work on both has started.

## How to read these pages

The pages follow the order of the list at the side:

1. **Getting started**: [Install](install.md), then [Your first photo](first-photo.md).
2. **How Bayerz works**: what a RAW file is, why Bayerz works on the [light of the
   scene](../how-it-works/scene-referred.md), and [the pipeline](../how-it-works/pipeline.md) every
   photo goes through. If you meet a word you don't know, look it up in the
   [Glossary](../how-it-works/glossary.md).
3. **The Library**, **The image viewer** and **The darkroom**, the three parts of the program. The
   darkroom's chapter also covers [how your changes are kept](../editing/edits.md), masks, and [what
   each module does](../modules/overview.md).
4. **Study diary**: [how Bayerz is made](../notes/project.md), and what we learn along the way.
5. **File formats** and **Help**.
6. **Command line**, at the end. You never need it for editing, but it can develop a whole folder in
   one go. If you have never used a terminal, [Reading this section](../command-line/reading.md)
   starts from zero.

On the website you can also move through the list of pages with the keyboard: `Tab` goes from one
entry to the next, `Enter` opens or closes a part, `→` opens it and `←` closes it. The first link
you reach, **Skip to the page**, takes you straight to the text.
