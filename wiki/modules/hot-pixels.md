# Hot pixels

Removes the single red, green or blue dots that appear in long exposures and at high ISO.

**In the darkroom:** DEVELOP, inside **Sensor** (Raw) · **Key** `hot_pixels` · runs once · on
until you switch it off · no mask

## What it does

A few of the millions of photosites on a sensor report far more light than they received, especially
when the sensor is warm, the exposure is long or the ISO is high. After the demosaic each of them
becomes a small red, green or blue dot. Hot pixels finds them and gives them the light of their
neighbours.

To count as hot, a pixel has to be far brighter than **every one** of its eight nearest neighbours
of the same colour, and has to be **alone**. A real point of light, such as a star or a reflection,
is always spread by the lens over the pixels around it, so stars, reflections and fine detail are
left alone. In an OM-1 photo at ISO 200 the module fixes a few dozen pixels out of 20 million; at
ISO 12 800, a few thousand.

## When to use it

- **Leave it on.** It takes about 3 ms on the graphics card and changes nothing else.
- **Switch it off** if you want to see the sensor's raw data as they are.
- Under **Advanced**, lower **Threshold** if some dots are left, or raise it if a tiny real detail
  is mistaken for a hot pixel.

It isn't used on files without a mosaic (linear DNGs, small raws, monochrome sensors), and its line
tells you so.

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
