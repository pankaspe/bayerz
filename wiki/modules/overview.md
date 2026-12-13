# How modules work

What a module is, the ones Bayerz has today, and how each page about them is laid out.

A **module** is one step of the [pipeline](../how-it-works/pipeline.md) that you can see and
set: exposure, white balance, AgX… In the darkroom, each is a row of the sidebar's layer stack:
the modules every photo needs in DEVELOP, what you add through a mask in ADJUSTMENTS above,
the last applied on top.

## The modules today

These pages come in the order the modules were made, newest last. New modules are added at
the end as they arrive. The order in which they **run** is the pipeline's, shown in the last
column; the category is the colour of its row in the sidebar. Hot pixels, highlights,
chromatic aberration and the demosaic share one row, **Sensor**.

| Module | Category | What it does | Runs |
| --- | --- | --- | --- |
| [Exposure](exposure.md) | Base | Brightens or darkens the light, in stops | 11th |
| [Highlights](highlights.md) | Raw | Gives clipped highlights a likely colour, not a pink cast | 2nd |
| [White balance](white-balance.md) | Base | Makes neutral what was neutral under the light of the scene | 9th |
| [AgX](agx.md) | Base | Forms the picture from the light and fits it to the screen | 18th |
| [Capture sharpening](capture-sharpening.md) | Detail | Takes back the softness of lens and sensor | 10th |
| [Demosaic](demosaic.md) | Raw | Turns the sensor's mosaic into full colour pixels, false colours out | 5th |
| [Raw denoise](denoise.md) | Raw | Takes the sensor's noise out, reading it from the photo | 4th |
| [Hot pixels](hot-pixels.md) | Raw | Fixes the sensor's hot pixels, lone coloured dots | 1st |
| [Sharpen](sharpen.md) | Detail | Adds bite to the formed picture's detail, on its brightness only | 19th, last |
| [Colour equalizer](colour-equalizer.md) | Colour | Changes the hue, saturation and brightness of each colour on its own | 15th |
| [Colour grading](colour-grading.md) | Colour | Gives shadows, midtones and highlights their own colour and intensity | 17th |
| [Local contrast](local-contrast.md) | Detail | Brings out texture and depth without changing the overall contrast | 14th |
| [Graduated density](graduated-density.md) | Effects | Darkens one side of the photo, eased across a line, like a graduated ND filter | 12th |
| [Vignette](vignette.md) | Effects | Darkens or lightens the edges, eased from an oval around the subject | 13th |
| [Chromatic aberration](chromatic-aberration.md) | Raw | Takes out the lens's colour fringes: lateral, read from the photo, and purple | 3rd |
| [Lens](lens.md) | Raw | Undoes the lens's distortion and darker corners, as the camera recorded them | 7th |
| [Crop](crop.md) | Base | Straightens the photo and cuts it to a rectangle | 8th |
| [Retouch](retouch.md) | Raw | Covers dust and small things with the picture from nearby | 6th |
| [Black and white](black-white.md) | Colour | Makes the photo grey, its colours deciding each part's light, finished as a print | 16th, finish after AgX |

Next to come: output colour profiles, then the export window. See the
[Introduction](../getting-started/introduction.md) for what works today.

## Every module page has the same parts

- **What it does**, in plain words.
- **When to use it**: the situations where it helps.
- **Controls**: a table of each control's name as the darkroom shows it, its key in the
  sidecar (in `code`), its range, its default and what it does. Controls marked
  **advanced** are folded under their own **Advanced** header in the darkroom.
- **With a mask**, for the modules that take one.
- **How it works**, for the curious.
- **Where it sits in the pipeline**: what comes just before and just after.
- **From the command line**: a few examples. The [Command line](../command-line/overview.md)
  section has the rest.

## Once or repeatable

- **Once**: hot pixels, highlights, chromatic aberration, demosaic, lens, crop, capture sharpening and AgX run once per
  photo.
- **Repeatable**: white balance, exposure, denoise (three more at most), sharpen, graduated
  density, vignette, local contrast, the colour equalizer, black and white and colour grading can be
  added again. The first of each is
  the module's own and never takes a mask (white balance's and exposure's are always there,
  with no switch). Each further copy (an **instance**, indented under its module) has its own
  values, its own switch and its own [mask](../editing/masks.md): a second exposure can darken
  only the sky. See [Edits and sidecars](../editing/edits.md).

## Defaults: a photo with no edit is not flat

Open a photo you have never edited, and every module already does its job:

- white balance is the camera's own (**As shot**);
- exposure starts from the camera's own exposure (+0.37 EV for the OM-1, read from the file);
- hot pixels are fixed;
- highlights are rebuilt;
- the lens's chromatic aberration is read and taken out, purple fringes too (Low);
- the demosaic's false colours are taken out (Low);
- the lens's distortion and darker corners are undone, as the camera recorded them;
- capture sharpening gives back the capture's softness;
- AgX forms the picture.

Hot pixels, highlights, chromatic aberration, purple fringe, false colours, the lens
corrections and capture sharpening can be turned off to compare (the first five in **Sensor**,
the lens in its own row).
Raw denoise is off until you choose a preset; Sharpen is added as an adjustment. **↺** in an
open module's row puts its values back to these defaults.

## Every parameter, from the command line

```console
bayerz modules --schema     # every module and parameter, with ranges and defaults
```
