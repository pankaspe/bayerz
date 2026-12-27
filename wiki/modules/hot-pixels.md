# Hot pixels

Fixes the sensor's hot pixels: the lone red, green or blue dots that long exposures and high
ISO leave.

**In the darkroom:** DEVELOP, inside **Sensor** (Raw) · **Key** `hot_pixels` · runs once · on
until you switch it off · no mask

## What it does

A few of the sensor's millions of photosites leak: they read far more light than they saw,
more so when the sensor is warm, the exposure long or the ISO high. After the demosaic each
one becomes a small red, green or blue dot. Hot pixels finds them and gives each the light of
its neighbours.

A pixel counts as hot only when it stands far above **every one** of its eight nearest
neighbours of its colour, and **alone**: a real point of light, a star or a glint, is always
spread by the lens over the pixels around it, which a hot pixel never is. So stars, glints
and fine detail are kept. On an OM-1 photo at ISO 200 it fixes a few dozen pixels out of 20
million; at ISO 12 800 a few thousand.

## When to use it

- **Leave it on.** It costs about 3 ms on the graphics card and changes nothing else.
- **Switch it off** only to see the sensor's raw data as it is.
- **Advanced:** lower **Threshold** if some dots are left; raise it if a tiny real detail is
  taken for a hot pixel.

On files without a mosaic (linear DNGs, small raws, monochrome sensors) it is not used, and its line says so.

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Threshold (`threshold`), advanced | 0.5 to 4 | 2 | How far above all its neighbours a pixel must stand to count as hot, in units of how much the neighbours differ among themselves. Lower finds more; 1 already takes the noise's own highest peaks. |

## Where it sits in the pipeline

First of all, right after the white balance of the sensor's data, before the
[highlights](highlights.md) and [denoise](denoise.md). It is part of the first, kept part of
the chain. See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF off hot_pixels                  # leave the sensor's data as it is
bayerz edit photo.ORF set hot_pixels.threshold=1.5
```
