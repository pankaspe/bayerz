# Local contrast

Brings out texture and depth without changing the photo's overall contrast: the detail of
the light grows (or softens) at three sizes, while large steps of light, the edges, stay as
they are, so no halos.

**In the darkroom:** an adjustment (Detail) · **Key** `local_contrast` · repeatable · added
with "+ Add an adjustment mask"

![A local contrast layer named Midtones open on a photo of a chameleon: the Look menu on Texture and, under Detail by size, Fine · texture at +50 %](../images/screens/local-contrast-side.webp "A local contrast layer with the Texture look, masked to the mid-tones.")

## What it does

Contrast is how far apart light and dark are. Global contrast (AgX's) moves the whole photo's
light apart at once. Local contrast does it only within small neighbourhoods: a stone's grain
against the stone around it, a ridge against its slope, the clouds' folds. The photo's darkest
and brightest parts stay where they were.

It works on three sizes of detail, each with its slider:

- **Fine · texture**: the finest detail, a few pixels across in the whole photo: grain of
  rock, bark, fabric, grass.
- **Medium**: tens of pixels: shapes within the subject, the panels of a wall, the folds of
  a cloud.
- **Coarse · clarity**: hundreds of pixels: large areas of light against their surroundings,
  what gives a landscape depth.

Moved to the right, the detail of that size grows (+100 % twice as strong); to the left it
softens (−100 % smoothed away, as for skin). Steps of light larger than the **Edge
threshold** are edges: they are left as they are, so the sky beside a roof gets no light or
dark rim.

## When to use it

- **Landscapes**: depth in mountains and clouds (Coarse), texture in rock and grass (Fine).
- **Architecture**: crisp lines and surfaces (Medium), with a lower edge threshold.
- **Portraits**: skin softened with Fine to the left, through a mask on the face, the eyes
  and hair untouched.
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

The sizes are those of the whole photo: the fitted view shows the same detail, at its own
size, as the photo at 100 %.

## Looks

The **Look** menu at the top of the module sets every value at once: four strengths, from
Subtle to Dramatic, then looks for kinds of photo. A new Local contrast starts at
**Natural**. Choosing a look is one entry in the history, taken back by one `Ctrl+Z`; once a
slider moves, the menu (and the layer's row) says **Custom**.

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

**+ Add an adjustment mask** adds a Local contrast with its mask: **Whole photo** for all of
it, a start to refine for a part: clarity on the sky only, soft skin on a face. Add more for
different amounts in different places. See [Masks](../editing/masks.md).

## How it works

Local contrast works on the brightness of each pixel in stops (the logarithm of its light),
so a detail in the shadows and the same detail in the highlights count alike. It is a **local
Laplacian filter** (Paris, Hasinoff and Kautz, 2011, in the fast form of Aubry and others,
2014):

1. The photo's brightness is taken apart into a **pyramid**: the detail of each size, from
   the finest to the coarsest, each level half the size of the one before.
2. For a pixel of a given brightness, only differences smaller than the edge threshold count
   as detail; larger ones are edges. To do this for every pixel at once, the photo is remapped
   around a series of brightnesses (a step of a third of the threshold apart) and each
   remapped photo taken apart in its own pyramid; every pixel takes, level by level, what the
   two brightnesses around its own give.
3. Each level's detail is weighed by its size's slider (the three sliders blend smoothly from
   one size to the next) and by Shadows or Highlights where the pixel is dark or bright, then
   the pyramid is put back together: a change of brightness for every pixel.
4. The pixel's red, green and blue are scaled alike by that change, so its colour stays the
   same.

The graphics card and the processor give the same picture. On a 20-megapixel photo it adds
about 90 ms on the graphics card (an RX 6650 XT) and 0.8 s on the processor.

## Where it sits in the pipeline

After the [exposures](exposure.md), before the [Colour equalizer](colour-equalizer.md) and
[Colour grading](colour-grading.md): their shadows, midtones and highlights are read on the
light it leaves. Before [AgX](agx.md), on the light of the scene. See
[The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF set local_contrast:depth.coarse=50
bayerz edit photo.ORF set local_contrast:skin.fine=-40 local_contrast:skin.highlights=100
bayerz render photo.ORF -o out.jpg --set local_contrast:a.enabled=true
```
