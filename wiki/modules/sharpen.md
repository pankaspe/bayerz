# Sharpen

Makes the detail of the finished picture crisper. It works on brightness only, so it leaves no
coloured fringes, and it keeps halos under control.

**In the darkroom:** an adjustment (Detail) · **Key** `sharpen` · repeatable · added with
"+ Add an adjustment mask"

## What it does

[Capture sharpening](capture-sharpening.md) gives back the sharpness that the lens and the sensor
took away. Sharpen deliberately goes further and makes edges and textures stand out more than they
did in reality. It uses the classic **unsharp mask**: subtracting a blurred copy from the picture
gives its detail, and some of that detail is added back.

It works after [AgX](agx.md), on the picture as you see it, and only on its brightness. The edge
between two colours therefore gets steeper without a coloured rim.

## When to use it

- **Landscapes and architecture**, to make rock, bark and stone a little crisper.
- **Portraits and skies, with "Edges only"**: the edges get sharper while skin and sky stay smooth.
- **With a mask**, to sharpen the subject and leave the background soft. Leave Sharpen off and add
  one with a mask, or several, with different amounts in different places.
- **Not for the export size.** Sharpen's radius is in pixels of the full photo, and its effect is
  lost when the picture is made smaller. Sharpen for the final size when you export, as explained
  below.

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

**Low**, **Medium** and **High** are side by side at the top of the module, and Medium matches the
defaults. One click sets every control and switches the module on. It counts as one entry in the
history, so a single `Ctrl+Z` takes it back. As soon as you move a slider, none of the three is lit.

| Preset | Amount | Radius | Edges only | Other controls |
| --- | --- | --- | --- | --- |
| Low | 60 % | 0.8 | 0 % | as the defaults |
| Medium | 100 % | 1 | 0 % | the defaults |
| High | 180 % | 1.2 | 20 % | as the defaults |

We chose them by eye, on 100 % crops of OM System OM-1 photos at ISO 200. A masked Sharpen has the
same presets, and keeps its mask when you choose one.

## With a mask

**+ Add an adjustment mask** adds a Sharpen with its own mask. Choose **Whole photo** to apply it
everywhere, or a starting point to refine for a part. An edit from before 0.11.13 may contain the
module's own Sharpen, without a mask; you find it among the adjustments and it works as before.

Like all the others, the mask is read on the light of the scene, so it doesn't move when other
modules change the picture. See [Masks](../editing/masks.md).

## How it works

The brightness of each pixel (its luma) is blurred with a Gaussian the size of the Radius, then with
one twice and one four times as large. The differences between these blurs are the fine, medium and
coarse detail, each weighted by its own control. Differences below the Threshold are gradually left
out. With Edges only, how much each pixel is sharpened depends on the strength of the edge it is on.

Halos are the rims an unsharp mask leaves along an edge, a light line on the bright side and a dark
one on the dark side. When a pixel would become brighter than all its eight neighbours, only the
part of the excess set by Light halos is kept. When it would become darker than all of them, Dark
halos decides. Light halos are easier to notice, which is why they start at half.

Red, green and blue all receive the same amount of detail, so the colour of each pixel doesn't
change. The graphics card and the processor give the same picture.

## Where it sits in the pipeline

After [AgX](agx.md), before the output. See [The pipeline](../how-it-works/pipeline.md).

## Sharpening for the export

`bayerz render --sharpen-for` sharpens the picture after it has been made smaller, at its final
size:

- `screen`: a radius of half a pixel, for viewing on a screen;
- `print`: a radius of one pixel, stronger, because paper softens the picture;
- add `:low`, `:standard` (the default) or `:high` to either to choose how much.

You find the same choice in the darkroom's [export window](../darkroom/export.md).

## From the command line

```console
bayerz edit photo.ORF on sharpen
bayerz edit photo.ORF set sharpen.amount=150 sharpen.edges=50
bayerz render photo.ORF -o web.jpg --size 2000 --sharpen-for screen
bayerz render photo.ORF -o print.tif --sharpen-for print:high
```
