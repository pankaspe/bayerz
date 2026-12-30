# Demosaic

Gives every pixel its full colour, starting from the single one the sensor recorded, and removes the
false colours this can leave in very fine detail.

**In the darkroom:** DEVELOP, inside **Sensor** (Raw) · **Key** `demosaic` · runs once ·
always on · no mask

## What it does

Because of the Bayer filter in front of the sensor, each pixel records only one colour: red, green
or blue. The demosaic looks at the neighbours of each pixel and estimates the two that are missing.
A crude estimate gives jagged edges and coloured fringes in fine detail, while a good one follows
the edges in the photo and keeps the detail sharp and clean. You can see the mosaic in the drawing
on [From sensor to picture](../how-it-works/sensor-to-picture.md).

Even with a good demosaic, detail too fine for the mosaic to resolve (distant rocks and snow,
branches, fabric, fences) can leave a few **false colours**, small red and blue dots that weren't in
the scene. They are more common with sensors that have no low-pass filter, like the OM-1's. The
**False colours** control removes them.

Some files have no mosaic. In a **linear DNG**, which phones and some converters write, and in a
camera's [small raw](../file-formats/supported-files.md#small-raws) (sRAW, mRAW, M, S), the pixels
already have all their colours, because whoever made the file did the demosaic. Only False colours
still works on these. A **monochrome sensor** (Leica's Monochrom, the Pentax K-3 Mark III
Monochrome) has no filters at all, and each photosite is a grey pixel. In these cases the row says
*Already done* or *Monochrome*.

## When to use it

Leave **False colours** on **Low**, the default. Choose **High** if you still see red or blue dots
at 100 % in a photo full of fine detail. Choose **Off** to see what the demosaic gives on its own,
or to protect a very thin line of real colour, such as a red thread or a wire one pixel wide.

## Controls

In the darkroom these are lines of the **Sensor** row in DEVELOP.

| Control | Key | Range | Default | What it does |
| --- | --- | --- | --- | --- |
| False colours | `false_colour` | Off, Low, High | Low | Low takes out the red and blue dots in one pass; High in three, for the stubborn ones; Off leaves the demosaic as it is |
| Demosaic | — | RCD, X-Trans, Already done, Monochrome | from the photo | The method, shown only: the photo's sensor decides it |

## How it works

Bayerz uses a method from the **RCD** family (ratio corrected demosaicing, by Luis Sanz Rodríguez).
At each red or blue pixel it estimates green from four directions, gives more weight to the
directions where the photo is smoother, and blends vertical and horizontal according to how the
edges run. Red and blue are then worked out as differences from green, first along the diagonals and
then across the green pixels. The weights and the way the direction is detected are Bayerz's own.

**Fujifilm's X-Trans sensors** arrange their filters in a pattern of 6 × 6 instead of 2 × 2, and
need a different method. Bayerz first estimates how bright the surroundings of each photosite are,
and from that it finds which way the detail runs, how strong it is and how clear its direction is.
This gives 96 possible cases, each with its own set of weights, and the two missing colours are the
weighted sum of the 81 photosites around. We didn't choose the weights by hand: they are the ones
that best rebuild a set of photographs whose true colours are known. You can read how we made it,
and how it measures up, in [A demosaic for X-Trans](../notes/x-trans.md).

False colours are removed next. For each pixel, the differences red − green and blue − green are
replaced by their **median** over the 3 × 3 pixels around it. A lone dot of the wrong colour differs
from all its neighbours, so it disappears, while a colour shared by an area, or the edge between two
colours, stays. Green carries the detail and isn't touched, so the photo stays just as sharp. Low
does this once, High three times. The drawback is that real colour detail only one pixel wide fades
too. On a 20 MP photo it takes about 5 ms (Low) or 16 ms (High) on the graphics card, 0.1 or 0.25 s
without one.

When you view a photo at half its size or smaller, as when a whole photo is fitted to a normal
screen, the demosaic is skipped. Each 2 × 2 group of sensor pixels, which contains red, two greens
and blue, simply becomes one pixel (on X-Trans, from a few more photosites around, with weights of
their own). This is much faster, has no false colours, and looks the same at that size. The False
colours control matters when you zoom in and when you export.

## Where it sits in the pipeline

After [raw denoise](denoise.md), before the [purple fringe](chromatic-aberration.md),
[capture sharpening](capture-sharpening.md) and the input colour. See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```sh
bayerz edit photo.orf set demosaic.false_colour=high
bayerz render photo.orf -o photo.jpg --set demosaic.false_colour=off
```
