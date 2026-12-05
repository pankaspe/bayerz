# Demosaic

Turns the sensor's mosaic of single colours into pixels with full colour.

**In the darkroom:** not shown yet (it has no controls) · **Key** `demosaic` · runs once ·
always on · no mask

## What it does

Each pixel of the sensor records one colour only, red, green or blue, through the Bayer
filter over it. The demosaic estimates the two missing colours of every pixel from its
neighbours. Done naively, edges get jagged and fine detail gets colour fringes; done well, it
follows the edges in the photo, so detail stays sharp and clean. The drawing on
[From sensor to picture](../how-it-works/sensor-to-picture.md) shows the mosaic.

## When to use it

There is nothing to set yet: it always runs, with the method below.

> [!NOTE]
> On very fine, high-contrast detail (distant branches, fabric, fences) a few pixels can show
> false colour: small coloured speckles. A choice of methods and a false-colour cleanup will
> come in this module, with its own panel in the darkroom.

## How it works

Bayerz uses a method in the family of **RCD** (ratio corrected demosaicing, by Luis Sanz
Rodríguez). For each red or blue pixel it estimates green from the four directions, weights
each estimate by how smooth the photo is that way, and blends vertical and horizontal by
which way the edges run. Red and blue then follow as differences from green, first along the
diagonals, then across the green pixels. The weights and the direction test are Bayerz's
own.

When the photo is shown at half its size or smaller (a whole photo on a normal screen), the
demosaic is skipped: each 2 × 2 group of sensor pixels, which holds red, two greens and blue,
simply becomes one pixel. That is much faster and, at that size, looks the same.

## Where it sits in the pipeline

After [highlights](highlights.md), before the input colour and the
[white balance](white-balance.md). See [The pipeline](../how-it-works/pipeline.md).
