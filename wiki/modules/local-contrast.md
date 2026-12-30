# Local contrast

Brings out texture and depth without changing the overall contrast of the photo and without creating
halos. You can strengthen or soften detail at three different sizes.

**In the darkroom:** an adjustment (Detail) · **Key** `local_contrast` · repeatable · added
with "+ Add an adjustment mask"

## What it does

Contrast is the distance between light and dark. Global contrast, the one in AgX, changes it across
the whole photo at once. Local contrast changes it only within small areas, such as the grain of a
stone, a ridge against its slope or the folds of a cloud, and leaves the darkest and brightest parts
of the photo where they were.

There is a slider for each of three sizes of detail:

- **Fine · texture** is the finest detail, a few pixels across in the whole photo: the grain of
  rock, bark, fabric, grass.
- **Medium** covers tens of pixels: shapes within the subject, the panels of a wall, the folds of a
  cloud.
- **Coarse · clarity** covers hundreds of pixels: large areas of light against their surroundings,
  which give depth to a landscape.

Move a slider to the right to strengthen the detail of that size (at +100 % it is twice as strong),
or to the left to soften it (at −100 % it is smoothed away, which is useful for skin). Changes of
light larger than the **Edge threshold** are treated as edges and left alone, so the sky next to a
roof doesn't get a light or dark rim.

## When to use it

- **Landscapes**: more depth in mountains and clouds with Coarse, more texture in rock and grass
  with Fine.
- **Architecture**: crisp lines and surfaces with Medium, and a lower edge threshold.
- **Portraits**: softer skin with Fine to the left, using a mask on the face that leaves out eyes
  and hair.
- **Haze and flat light**: Coarse brings back the shape of the land.

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Fine · texture (`fine`) | −100 to 100 % | 25 % | Detail of a few pixels: from −100 smoothed away to +100 twice as strong. |
| Medium (`medium`) | −100 to 100 % | 35 % | Detail of tens of pixels: shapes within the subject. |
| Coarse · clarity (`coarse`) | −100 to 100 % | 20 % | Detail of hundreds of pixels: large areas against their surroundings, depth. |
| Shadows (`shadows`) | 0 to 100 % | 100 % | How much it acts in the shadows: lower it to leave their noise alone. |
| Highlights (`highlights`) | 0 to 100 % | 70 % | How much it acts in the highlights: lower it to keep clouds and skin soft. |
| Edge threshold (`threshold`), advanced | 0.5 to 4 EV | 1.5 EV | Steps of light larger than this are edges, kept as they are: lower for no halos at all, higher for more depth. |

The sizes refer to the whole photo, so a fitted view shows the same detail, in proportion, as the
photo at 100 %.

## Looks

The **Look** menu at the top of the module sets all the values at once. It has four strengths, from
Subtle to Dramatic, followed by looks for different kinds of photo. A new Local contrast starts at
**Natural**. Choosing a look is one entry in the history, so a single `Ctrl+Z` takes it back. When
you move a slider, the menu and the layer's row change to **Custom**.

| Look | Fine | Medium | Coarse | Shadows | Highlights | Edge threshold |
| --- | --- | --- | --- | --- | --- | --- |
| Subtle | 10 % | 15 % | 10 % | 100 % | 70 % | 1.5 EV |
| Natural (the defaults) | 25 % | 35 % | 20 % | 100 % | 70 % | 1.5 EV |
| Strong | 45 % | 60 % | 40 % | 100 % | 60 % | 1.5 EV |
| Dramatic | 70 % | 90 % | 75 % | 90 % | 50 % | 2 EV |
| Texture | 50 % | 15 % | 0 % | 100 % | 70 % | 1.5 EV |
| Clarity | 0 % | 25 % | 50 % | 100 % | 70 % | 1.5 EV |
| Landscape | 35 % | 40 % | 40 % | 80 % | 60 % | 1.5 EV |
| Soft skin | −40 % | −10 % | 10 % | 100 % | 100 % | 1.5 EV |
| Architecture | 30 % | 45 % | 20 % | 100 % | 80 % | 1 EV |

## With a mask

**+ Add an adjustment mask** adds a Local contrast with its own mask. Choose **Whole photo** to
apply it everywhere, or a starting point to refine if you want only a part, such as more clarity in
the sky or softer skin on a face. You can add as many as you need, with different amounts in
different places. See [Masks](../editing/masks.md).

## How it works

Local contrast works on the brightness of each pixel in stops (the logarithm of its light), so the
same detail counts equally in the shadows and in the highlights. It is a **local Laplacian filter**
(Paris, Hasinoff and Kautz, 2011, in the fast form of Aubry and others, 2014):

1. The brightness of the photo is separated into a **pyramid**, which holds the detail of each size
   from the finest to the coarsest. Each level is half the size of the one before.
2. For a pixel of a given brightness, differences smaller than the edge threshold count as detail,
   and larger ones as edges. To do this for all pixels at once, the photo is remapped around a
   series of brightnesses, spaced a third of the threshold apart, and a pyramid is made from each
   remapped photo. At every level, each pixel then takes its value from the two brightnesses closest
   to its own.
3. The detail at each level is multiplied by the slider for its size (the three blend smoothly into
   one another), and by Shadows or Highlights where the pixel is dark or bright. Putting the pyramid
   back together gives the change in brightness for every pixel.
4. The red, green and blue of the pixel are all scaled by that change, so its colour stays the same.

The graphics card and the processor give the same picture. On a 20-megapixel photo it adds about 90
ms on the graphics card (an RX 6650 XT) and 0.8 s on the processor.

## Where it sits in the pipeline

After the [exposures](exposure.md) and before the [Colour equalizer](colour-equalizer.md) and
[Colour grading](colour-grading.md), which therefore see shadows, midtones and highlights as this
module leaves them. It works on the light of the scene, before [AgX](agx.md). See [The
pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF set local_contrast:depth.coarse=50
bayerz edit photo.ORF set local_contrast:skin.fine=-40 local_contrast:skin.highlights=100
bayerz render photo.ORF -o out.jpg --set local_contrast:a.enabled=true
```
