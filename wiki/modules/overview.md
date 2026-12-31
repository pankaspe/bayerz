# How modules work

What a module is, which ones Bayerz has today, and how to read the pages about them.

A **module** is a step of the [pipeline](../how-it-works/pipeline.md) that you can see and adjust:
exposure, white balance, AgX… In the darkroom each one is a row in the sidebar. The modules every
photo needs are in DEVELOP. What you add through a mask goes in ADJUSTMENTS, above it, with the last
one applied on top.

## The modules today

These pages are grouped by category (base, raw, detail, colour and effects), which is also the
colour of each module's row in the sidebar. Within a group they follow the order they run in, and
the last column gives their place in the whole pipeline. Hot pixels, highlights, chromatic
aberration and the demosaic share a single row, **Sensor**.

| Module | Category | What it does | Runs |
| --- | --- | --- | --- |
| [Crop](crop.md) | Base | Straightens the photo and cuts it to a rectangle | 8th |
| [White balance](white-balance.md) | Base | Makes neutral what was neutral under the light of the scene | 9th |
| [Exposure](exposure.md) | Base | Brightens or darkens the photo, in stops | 11th |
| [AgX](agx.md) | Base | Forms the picture from the light and fits it to the screen | 18th |
| [Hot pixels](hot-pixels.md) | Raw | Fixes the sensor's hot pixels, lone coloured dots | 1st |
| [Highlights](highlights.md) | Raw | Gives clipped highlights a plausible colour, instead of a pink cast | 2nd |
| [Chromatic aberration](chromatic-aberration.md) | Raw | Takes out the lens's colour fringes: lateral, read from the photo, and purple | 3rd |
| [Raw denoise](denoise.md) | Raw | Takes the sensor's noise out, reading it from the photo | 4th |
| [Demosaic](demosaic.md) | Raw | Turns the sensor's mosaic into full colour pixels, false colours out | 5th |
| [Retouch](retouch.md) | Raw | Covers dust and small things with the picture from nearby | 6th |
| [Lens](lens.md) | Raw | Undoes the lens's distortion and darker corners, as the camera recorded them | 7th |
| [Capture sharpening](capture-sharpening.md) | Detail | Takes back the softness of lens and sensor | 10th |
| [Local contrast](local-contrast.md) | Detail | Brings out texture and depth without changing the overall contrast | 14th |
| [Sharpen](sharpen.md) | Detail | Adds bite to the formed picture's detail, on its brightness only | 19th, last |
| [Colour equalizer](colour-equalizer.md) | Colour | Changes the hue, saturation and brightness of each colour on its own | 15th |
| [Black and white](black-white.md) | Colour | Makes the photo grey, its colours deciding each part's light, finished as a print | 16th, finish after AgX |
| [Colour grading](colour-grading.md) | Colour | Gives shadows, midtones and highlights their own colour and intensity | 17th |
| [Graduated density](graduated-density.md) | Effects | Darkens one side of the photo, eased across a line, like a graduated ND filter | 12th |
| [Vignette](vignette.md) | Effects | Darkens or lightens the edges, eased from an oval around the subject | 13th |

The [Introduction](../getting-started/introduction.md) lists what works today.

## How the module pages are laid out

- **What it does**, in plain words.
- **When to use it**, with the situations where it helps.
- **Controls**: a table with the name of each control in the darkroom, its key in the sidecar (in
  `code`), its range, its default and what it does. The ones marked **advanced** are folded under
  **Advanced** in the darkroom.
- **With a mask**, if the module takes one.
- **How it works**, for the curious.
- **Where it sits in the pipeline**: what comes just before it, and what comes just after.
- **From the command line**: a few examples. There is more in the [Command
  line](../command-line/overview.md) section.

## Once or repeatable

- **Once per photo**: hot pixels, highlights, chromatic aberration, demosaic, lens, crop, capture
  sharpening and AgX.
- **As many times as you need**: white balance, exposure, denoise (up to three more), sharpen,
  graduated density, vignette, local contrast, the colour equalizer, black and white and colour
  grading. The first of each belongs to the module and never takes a mask (for white balance and
  exposure it is always there, and can't be switched off). Each further copy, called an
  **instance**, has its own values, its own switch and its own [mask](../editing/masks.md), so a
  second exposure can darken just the sky. See [Edits and sidecars](../editing/edits.md).

## Where a new photo starts from

A photo you have never edited doesn't look flat, because the modules are already at work:

- white balance is the camera's own (**As shot**);
- exposure starts from the camera's own (+0.37 EV for the OM-1, read from the file);
- hot pixels are fixed;
- highlights are rebuilt;
- the lens's chromatic aberration is measured and removed, along with purple fringes (Low);
- the demosaic's false colours are removed (Low);
- the lens's distortion and dark corners are corrected, using what the camera recorded;
- capture sharpening makes up for the softness of the shot;
- AgX forms the picture.

You can switch off hot pixels, highlights, chromatic aberration, purple fringe, false colours, the
lens corrections and capture sharpening to see what they do (the first five are in **Sensor**, the
lens has its own row). Raw denoise is off until you choose a preset, and Sharpen is added as an
adjustment. To go back to these defaults, press **↺** in the open module's row.

## Every parameter, from the command line

```console
bayerz modules --schema     # every module and parameter, with ranges and defaults
```
