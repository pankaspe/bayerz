# Sharpen

Adds bite to the formed picture's detail, on its brightness only: no coloured fringes, and
halos kept under control.

**In the darkroom:** an adjustment (Detail) · **Key** `sharpen` · repeatable · added with
"+ Add an adjustment mask"

![A Sharpen layer named Shadows open in ADJUSTMENTS: Low, Medium and High with Medium chosen, Amount 100 %, Radius 1.00](../images/screens/sharpen-side.webp "A Sharpen layer, masked to the shadows.")

## What it does

[Capture sharpening](capture-sharpening.md) gives back what the lens and the sensor took away.
Sharpen goes further, on purpose: it makes edges and textures stand out more than they did
in front of the lens. It is the classic **unsharp mask**: the picture minus a blurred copy of
it is its detail, and some of that detail is added back.

It works on the picture after [AgX](agx.md), the one you see, and only on its brightness, so
an edge between two colours gets steeper without a coloured rim.

## When to use it

- **Landscapes and architecture**: a touch of bite on rock, bark, stone.
- **With "Edges only"** on portraits and skies: the edges sharpen, the skin and the sky stay
  smooth.
- **With a mask**, to sharpen the subject and leave the background soft: leave Sharpen off and
  add a masked one. Add more for different amounts in different places.
- **Not for the export size.** Sharpen's radius is in pixels of the full photo: a picture
  made smaller loses it. Sharpen for the final size at export (see below).

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Amount (`amount`) | 0 to 500 % | 100 % | How much detail is added: 100 % the detail once more, 300 % hard. |
| Radius (`radius`) | 0.3 to 3 px | 1 | The size of the detail sharpened: under 1 the finest texture, 2 to 3 larger shapes. |
| Threshold (`threshold`) | 0 to 5 % | 0.5 % | Differences smaller than this are not sharpened, so faint noise stays as it is. |
| Edges only (`edges`) | 0 to 100 % | 0 % | Spares flat areas (sky, skin): 0 sharpens everywhere, 100 % only strong edges. |
| Light halos (`halo_light`) | 0 to 100 % | 50 % | How much of the bright rim beside an edge is kept: 0 none, 100 % all. |
| Dark halos (`halo_dark`) | 0 to 100 % | 100 % | How much of the dark rim beside an edge is kept: 0 none, 100 % all. |
| Fine (`fine`), advanced | 0 to 200 % | 100 % | Detail of the radius' own size. |
| Medium (`medium`), advanced | 0 to 200 % | 0 % | Detail twice the radius: structure. |
| Coarse (`coarse`), advanced | 0 to 200 % | 0 % | Detail four times the radius: shapes, a touch of local contrast. |

## Presets

**Low**, **Medium** and **High** sit side by side at the top of the module. Medium is the
defaults. A click sets every control at once and switches the module on: one entry in the
history, taken back by one `Ctrl+Z`. Once a slider moves, none of the three is lit.

| Preset | Amount | Radius | Edges only | Other controls |
| --- | --- | --- | --- | --- |
| Low | 60 % | 0.8 | 0 % | as the defaults |
| Medium | 100 % | 1 | 0 % | the defaults |
| High | 180 % | 1.2 | 20 % | as the defaults |

Picked by eye on 100 % crops of OM System OM-1 photos at ISO 200. A masked Sharpen has the same
presets and keeps its mask.

## With a mask

**+ Add an adjustment mask** adds a Sharpen with its mask: **Whole photo** for all of it, a
start to refine for a part. An edit from before 0.11.13 may hold Sharpen's own instance, with no
mask: it is listed among the adjustments and works as before. The mask is read on the light of the scene, like every other mask, so it does
not move when other modules change the picture. See [Masks](../editing/masks.md).

## How it works

The brightness of each pixel (its luma) is blurred with a Gaussian of the Radius, then of
twice and four times it: the differences between those blurs are the fine, medium and coarse
detail, each weighted by its control. Differences under the Threshold are let go softly. With
Edges only, each pixel's share follows the strength of the edge it is on.

Halos are the rims an unsharp mask leaves along an edge: a light line on its bright side, a
dark one on its dark side. Where a pixel would end up brighter than all its eight neighbours,
only Light halos of that overshoot is kept; darker than all of them, Dark halos of it. A light
halo shows more than a dark one, which is why it starts at half.

The same amount of detail is added to red, green and blue, so the colour of each pixel stays
as it was. The graphics card and the processor give the same picture.

## Where it sits in the pipeline

After [AgX](agx.md), before the output. See [The pipeline](../how-it-works/pipeline.md).

## Sharpening for the export

`bayerz render --sharpen-for` sharpens the result after it was made smaller, at its own size:

- `screen`: a radius of half a pixel, for a picture seen on a screen;
- `print`: a radius of one pixel, stronger, for paper, which softens;
- `:low`, `:standard` (the default) or `:high` after either, for how much.

The darkroom's export will offer the same choice.

## From the command line

```console
bayerz edit photo.ORF on sharpen
bayerz edit photo.ORF set sharpen.amount=150 sharpen.edges=50
bayerz render photo.ORF -o web.jpg --size 2000 --sharpen-for screen
bayerz render photo.ORF -o print.tif --sharpen-for print:high
```
