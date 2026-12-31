# Crop

Straightens the photo and cuts it to a rectangle, with free or fixed proportions.

**In the darkroom:** DEVELOP, row **Crop** (Base) · tools **C** and **R** in the bar under the
photo · **Key** `crop` · runs once · on · no mask

## What it does

- **Crop** keeps a rectangle of the photo and leaves out the rest. If you choose a shape (3:2, 1:1…)
  its proportions are kept while you drag; with Free, you can move each side on its own.
- **Straighten** turns the photo by up to 45° either way, to level a tilted horizon. The rectangle
  always stays inside the turned photo, so you never get empty corners.

You can always go back. The sidecar keeps the rectangle and the angle, the RAW isn't touched, and
**Whole photo** (or the row's eye) shows everything again.

## On the photo

Press **C**, choose **Crop on the photo** in the row, or click the crop icon in the bar under the
photo. You see the whole photo, turned by the angle, with the rectangle upright on top of it and the
rest dimmed:

- drag a **side** or a **corner** to resize. The pointer turns into arrows there, and with a shape
  chosen the corners keep its proportions;
- drag **inside** the rectangle to move it;
- use the grid to place the subject. It shows the **thirds** (or the **golden** ratio, which you
  choose in the strip), and gets brighter while you drag.

The strip over the photo has **Shape**, **Swap** (the same shape turned the other way), **Angle**,
the grid, **Whole photo** and **Done**. **Enter** or **Esc** finish too, and you see the cropped
photo. Each drag is one entry in the history ("Crop changed").

With **Straighten** (**R**) you draw a line along the horizon, or along something that should be
vertical. When you let go, the photo turns until the line is level (or upright) and the crop becomes
as large as its shape allows. You are then back on the crop, in case you want to refine it
("Straightened" in the history).

## When to use it

- The horizon is tilted: press **R** and draw a line along it.
- You need a format for print or for social media: choose its shape (4:5 for a portrait post, 16:9
  for a screen).
- You want a tighter framing: drag a corner inwards, then move the rectangle over the subject.

## Controls

| Control | Key | Range | Default | What it does |
| --- | --- | --- | --- | --- |
| Angle | `angle` | −45° to 45° | 0° | Turns the photo; positive turns it clockwise |
| Shape | `aspect` | `free`, `original`, `square`, `four_five`, `three_two`, `four_three`, `sixteen_nine` | `original` | The proportions the rectangle keeps |
| X, Y (advanced) | `x`, `y` | 0 to 100 % | 50 % | The rectangle's centre, across and down the photo |
| Width, Height (advanced) | `width`, `height` | 1 to 100 % | 100 % | Its sides, as parts of the photo's |

When you change the angle, the rectangle is refitted inside the turned photo. If it was as large as
its shape allows, it stays that way. When you change the shape, the rectangle keeps its centre and
fills as much of the photo as it can.

## How it works

**The photo is resampled only once.** Turning and cutting happen in the same step that corrects the
[lens](lens.md) and scales the photo to its size on screen, so each pixel of the result is read once
from the demosaiced picture. If you don't turn the photo, the crop has exactly the same pixels as
the whole. On the graphics card the cost is too small to measure (the entire step takes a few
milliseconds on a 20 MP photo), and a smaller crop leaves less to develop.

**Masks don't move when you crop.** Masks, graduated lines and colour pickers belong to the whole
photo, so cropping or straightening leaves them where they are. The [vignette](vignette.md) is
different: it follows the cropped photo, so that it frames what you kept. AgX's **Auto range** reads
only the part you kept.

## Where it sits in the pipeline

Right after the [lens](lens.md), in the same step, before [white balance](white-balance.md).
See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```sh
bayerz edit photo.orf set crop.angle=-1.5
bayerz edit photo.orf set crop.width=80 crop.height=80 crop.x=45
bayerz render photo.orf -o photo.jpg --set crop.enabled=false   # the whole photo, this once
```
