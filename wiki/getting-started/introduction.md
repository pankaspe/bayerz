# Introduction

What Bayerz is, what it can do today, and what it cannot do yet.

Bayerz is a RAW developer for Linux: it turns the data your camera recorded into a finished
picture. It is non-destructive: the original file is never written to, and your changes live
in a small text file beside it, the sidecar (`photo.ORF.bz`).

Its window (`bayerz darkroom`) does three things:

- **[The Library](../library/overview.md)** finds your photos: folders, dates, stars, filters,
  galleries.
- **[The image viewer](../viewer/viewing.md)** shows one large, or several side by side.
- **[The darkroom](../darkroom/window.md)** develops them, the photo in the middle and the modules
  at the side.

There is also a **command line**, one command per task (`bayerz render`, `bayerz edit`…), with
`--json` for scripts and an MCP server for AI agents. A change made in one is seen by the other:
both read and write the same sidecar.

> [!NOTE]
> Bayerz is pre-alpha. What these pages describe works today, but formats and commands may
> still change between versions. The cameras tried, one by one, are in
> [Supported cameras](../file-formats/supported-cameras.md).

## What works today

- Reading OM System / Olympus ORF, Panasonic RW2 (GH1 to GH7, G9 and G9 Mark II, S1, S1R, S5), Sony ARW,
  Canon CR2 and CR3, Nikon NEF and NRW, Pentax PEF, Samsung SRW, Leica RWL,
  Fujifilm RAF (X-Trans and Bayer sensors) and DNG files,
  inside a sealed helper program.
- Developing on the graphics card (Vulkan), with the processor as fallback: the two give the
  same picture to within one 8-bit step.
- Modules: hot pixels, highlight reconstruction, chromatic aberration and purple fringe, raw
  denoise, lens corrections read from the file, crop and straighten,
  white balance (as shot, auto, the camera's presets, temperature and tint, a picker), capture
  sharpening,
  exposure, graduated density, vignette, local contrast, colour equalizer, black and white,
  colour grading, AgX tone mapping and sharpen; retouching (heal and clone).
- Masks by brightness, colour, gradient, ellipse or path, combined, refined and reusable by name.
- History with undo and redo, snapshots, variants, presets, and one photo's edit copied onto
  another.
- The darkroom: photos in tabs, the desktop's own file dialog, zoom, clipping marks, before
  and after, a colour assessment view, three neutral themes.
- The Library with thumbnails developed by Bayerz, JPEGs, PNGs, TIFFs and WebPs shown beside the RAWs, and photos compared side by side.
- Exporting from a window or in the background, with output colour profiles, to JPEG, PNG and TIFF (8 or 16 bit) and WebP, lossless or with a quality, one photo or a whole folder at once.

## What does not work yet

- Nikon's High Efficiency RAW: its compression is covered by patents
  ([why](../file-formats/supported-files.md#nikon-high-efficiency)).
- Other RAW formats (Hasselblad…).
- Selecting the subject or the sky by itself.
- Windows and macOS (ports have started).

## How to read these pages

The pages follow the order of the list at the side:

1. **Getting started**: [Install](install.md), then [Your first photo](first-photo.md).
2. **How Bayerz works**: what a RAW file is, why Bayerz works on the
   [light of the scene](../how-it-works/scene-referred.md), and
   [the pipeline](../how-it-works/pipeline.md) a photo goes through. Unfamiliar words are in
   the [Glossary](../how-it-works/glossary.md).
3. **The Library**, **The image viewer** and **The darkroom**, the three things Bayerz does. The
   darkroom's part also has [how changes are kept](../editing/edits.md), masks, and
   [what each module does](../modules/overview.md).
4. **Study diary**: [how Bayerz is made](../notes/project.md) and what we learn on the way.
5. **File formats** and **Help**.
6. **Command line**, last: you never need it to edit, but it can develop a whole folder at
   once. [Reading this section](../command-line/reading.md) starts from zero.

On the website, the list of pages can be used with the keyboard: `Tab` moves between entries,
`Enter` opens or closes a part, `→` opens it and `←` closes it. A **Skip to the page** link
comes first, to jump straight to the text.
