# Crop

Straightens the photo and cuts it to a rectangle, freely or at a fixed shape.

**In the darkroom:** DEVELOP, row **Crop** (Base) · tools **C** and **R** in the bar under the
photo · **Key** `crop` · runs once · on · no mask

![The crop tool on a photo of a snowy stream: thirds lines over the photo, and the tool bar under it with the aspect menu on Original, Flip, the Angle slider at 0.0°, the Thirds and Golden guides, Whole photo and Done](../images/screens/crop.webp "The crop tool, with the thirds shown.")

## What it does

- **Crop**: keeps a rectangle of the photo and drops the rest. A shape (3:2, 1:1…) keeps the
  rectangle's proportions while you drag; Free lets each side go its own way.
- **Straighten**: turns the photo by up to 45° either way, so a tilted horizon becomes level.
  The kept rectangle is always inside the turned photo: no empty corners ever reach the result.

Nothing is thrown away: the sidecar keeps the rectangle and the angle, the RAW is untouched,
and **Whole photo** (or the row's eye) brings everything back.

## On the photo

Press **C**, or **Crop on the photo** in the row, or the crop icon in the bar under the photo.
The photo is shown whole, turned by the angle, with the kept rectangle upright over it and the
rest dimmed:

- drag a **side** or a **corner** to cut; with a shape, a corner keeps it (the pointer turns
  into arrows over them);
- drag **inside** the rectangle to move it;
- a grid of **thirds** (or the **golden** ratio, chosen in the strip) helps place the subject:
  faint while the tool is on, brighter while you drag.

A strip over the photo holds **Shape**, **Flip** (the same shape the other way round),
**Angle**, the grid, **Whole photo** and **Done**. **Enter** or **Esc** ends too, and the photo
is shown cropped. Each drag is one entry in the history ("Crop changed").

**Straighten** (**R**): draw a line along the horizon, or along something that should stand
upright. Let go, and the photo turns so the line is level (or plumb), the crop as large as its
shape allows; you are back on the crop, to refine it ("Straightened" in the history).

## When to use it

- A tilted horizon: **R**, one line along it.
- A print or a social format: choose its shape (4:5 for a portrait post, 16:9 for a screen).
- Tighter framing: drag a corner in, then move the rectangle onto the subject.

## Controls

| Control | Key | Range | Default | What it does |
| --- | --- | --- | --- | --- |
| Angle | `angle` | −45° to 45° | 0° | Turns the photo; positive turns it clockwise |
| Shape | `aspect` | `free`, `original`, `square`, `four_five`, `three_two`, `four_three`, `sixteen_nine` | `original` | The proportions the rectangle keeps |
| X, Y (advanced) | `x`, `y` | 0 to 100 % | 50 % | The rectangle's centre, across and down the photo |
| Width, Height (advanced) | `width`, `height` | 1 to 100 % | 100 % | Its sides, as parts of the photo's |

Changing the angle refits the rectangle inside the turned photo; one that was as large as its
shape allows stays so. A new shape keeps the centre and fills as much as it can.

## How it works

**One resampling.** The photo is turned and cut in the step that already undoes the
[lens](lens.md) and scales it to the size on screen: each pixel of the result is read once from
the demosaiced picture, where the turn and the lens put it. Without a turn, the crop keeps the
very pixels the whole photo has. It costs nothing measurable on the graphics card (a few
milliseconds for the whole step on a 20 MP photo), and the smaller the crop, the less there is
to develop.

**What stays put.** Masks, graduated lines and the colour pickers belong to the whole photo,
before any crop: cropping or straightening never moves them. The [vignette](vignette.md) is
the exception: it is placed on the cropped photo, so it frames what you kept. AgX's
**Auto range** reads only the kept part.

## Where it sits in the pipeline

Right after the [lens](lens.md), in the same step, before [white balance](white-balance.md).
See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```sh
bayerz edit photo.orf set crop.angle=-1.5
bayerz edit photo.orf set crop.width=80 crop.height=80 crop.x=45
bayerz render photo.orf -o photo.jpg --set crop.enabled=false   # the whole photo, this once
```
