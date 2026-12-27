# Demosaic

Turns the sensor's mosaic of single colours into pixels with full colour, and takes out the
false colours it leaves on very fine detail.

**In the darkroom:** DEVELOP, inside **Sensor** (Raw) · **Key** `demosaic` · runs once ·
always on · no mask

## What it does

Each pixel of the sensor records one colour only, red, green or blue, through the Bayer
filter over it. The demosaic estimates the two missing colours of every pixel from its
neighbours. Done naively, edges get jagged and fine detail gets colour fringes; done well, it
follows the edges in the photo, so detail stays sharp and clean. The drawing on
[From sensor to picture](../how-it-works/sensor-to-picture.md) shows the mosaic.

Even done well, detail finer than the mosaic can tell apart (distant rocks and snow,
branches, fabric, fences) leaves a few **false colours**: small red and blue dots that were
not in the scene. Sensors without a low-pass filter, such as the OM-1's, make more of them.
**False colours** takes them out.

Some files hold no mosaic. A **linear DNG**, as phones and some converters write, has its pixels
already in full colour, and so has a camera's [small raw](../file-formats/supported-files.md#small-raws)
(sRAW, mRAW, M, S): the demosaic was done by whoever made the file, and only False colours still
works here. A **monochrome sensor** (Leica's Monochrom, the Pentax K-3 Mark III Monochrome) has no
filters at all: every photosite is a pixel of grey. The row then says *Already done* or *Monochrome*.

## When to use it

Leave **False colours** on **Low**, the default. Choose **High** if you still see red or blue
dots at 100 % on a photo full of fine detail; choose **Off** to see what the demosaic alone
gives, or on a photo where a thin line of real colour (a red thread, a coloured wire one
pixel wide) should keep all its colour.

## Controls

In the darkroom these are lines of the **Sensor** row in DEVELOP.

| Control | Key | Range | Default | What it does |
| --- | --- | --- | --- | --- |
| False colours | `false_colour` | Off, Low, High | Low | Low takes out the red and blue dots in one pass; High in three, for the stubborn ones; Off leaves the demosaic as it is |
| Demosaic | — | RCD, X-Trans, Already done, Monochrome | from the photo | The method, shown only: the photo's sensor decides it |

## How it works

Bayerz uses a method in the family of **RCD** (ratio corrected demosaicing, by Luis Sanz
Rodríguez). For each red or blue pixel it estimates green from the four directions, weights
each estimate by how smooth the photo is that way, and blends vertical and horizontal by
which way the edges run. Red and blue then follow as differences from green, first along the
diagonals, then across the green pixels. The weights and the direction test are Bayerz's
own.

**Fujifilm's X-Trans sensors** arrange their filters in a pattern of 6 × 6 instead of 2 × 2, and
have a method of their own. Bayerz first estimates how light each photosite's surroundings are,
and reads from that which way the detail runs, how strong it is and how clearly it has one
direction. For each of the 96 cases it has a set of weights, and the two missing colours are
the weighted sum of the 81 photosites around. The weights were not chosen by hand: they are the
ones that best rebuild a set of photographs whose true colours are known. How it was made and how
it measures is told in [A demosaic for X-Trans](../notes/x-trans.md).

False colours are then taken out in the same light: for every pixel, the colour differences
red − green and blue − green are replaced by their **median** over the 3 × 3 pixels around it.
A lone dot of wrong colour is an odd one out among its neighbours and goes; a colour that a
region shares, or the edge between two colours, is what most neighbours have and stays.
Green, which holds the detail, is never touched, so the photo is exactly as sharp. Low runs
this once, High three times. A colour detail one pixel thin is the price: it fades like a
dot would. On a 20 MP photo it costs about 5 ms (Low) or 16 ms (High) on the graphics card,
0.1 or 0.25 s without one.

When the photo is shown at half its size or smaller (a whole photo on a normal screen), the
demosaic is skipped: each 2 × 2 group of sensor pixels, which holds red, two greens and blue,
simply becomes one pixel (on X-Trans, from a few more photosites around, with weights of their
own). That is much faster, has no false colours, and at that size looks
the same. False colours act when you zoom in and when you export.

## Where it sits in the pipeline

After [raw denoise](denoise.md), before the [purple fringe](chromatic-aberration.md),
[capture sharpening](capture-sharpening.md) and the input colour. See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```sh
bayerz edit photo.orf set demosaic.false_colour=high
bayerz render photo.orf -o photo.jpg --set demosaic.false_colour=off
```
