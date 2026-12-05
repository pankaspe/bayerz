# Denoise

Takes the sensor's noise out of the photo before the demosaic, reading how much noise there
is from the photo itself.

**In the darkroom:** Raw section · **Key** `denoise` · runs once · off until you switch it
on · no mask

## What it does

Every photo carries some noise: the grain and the coloured speckles you see in dark areas,
and everywhere at high ISO. Denoise removes it while keeping edges and fine detail. It works
on the sensor's own data, before the [demosaic](demosaic.md), so the noise is never turned
into the coloured mazes a demosaic makes of it.

You do not have to tell it how noisy the photo is. Bayerz reads the noise from the photo
itself: in its flattest areas, at every level of light, it measures how much the pixels
scatter. It works for any camera.

## When to use it

- **Switch it on** for photos taken at ISO 800 and above, or with dark areas you brighten a
  lot.
- **Leave Strength at 100 %** at first: it takes out the noise the photo has, no more.
- **Raise Strength** if some noise is left at very high ISO; **lower it** to keep more of the
  photo's texture.
- **Raise Grain kept** if smooth surfaces look too clean, like plastic.

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Strength (`strength`) | 0 to 200 % | 100 % | How much of the noise read from the photo is taken out. 100 % is all of it; 200 % works as if the noise were twice as strong. |
| Grain kept (`grain`), advanced | 0 to 100 % | 15 % | How much of the finest noise in the brightness is left, so texture never turns to plastic. Colour noise is never put back. |

## How it works

1. **The noise is measured.** In a sensor, noise grows with light (photon noise) on top of
   a fixed part (read noise). Bayerz measures both from the photo's flattest blocks and fits
   a line through them. On the OM-1 the measured noise grows with the ISO as it should: twice
   the ISO, twice the noise's variance.
2. **Similar patches are averaged** (a *non-local* filter). For every pixel, Bayerz looks for
   places nearby whose small neighbourhood looks alike, and averages them, each weighed by how
   alike it is. Differences are read in units of the noise expected there, so dark and bright
   areas are treated alike. This gives a first, clean estimate.
3. **A second pass decides how much to clean each pixel** (a *Wiener* step, as in the
   NL-Bayes method). It looks for similar places again, now on the clean estimate, so it
   finds them more surely, and it only removes from each pixel what is noise: where the
   neighbourhood varies more than the noise, the detail is kept.
4. **The same is done at half the size**, where the noise is half and a search reaches twice
   as far, and its change of the coarse shapes is added: no blotches are left in flat areas.
5. **A little grain is put back**, of brightness only.

When the photo is shown at half its size or less (the whole photo in the darkroom), only
step 4 runs: the finest noise is averaged away by showing it small, and it costs a quarter of
the work. The full chain runs when you zoom in and when you export.

On the graphics card it takes about 0.3 seconds for a 20-megapixel photo, and about 70 ms
for the whole photo shown on the screen. Measured on the OM-1's ISO series (the same frame
from ISO 200 to 25 600), with the noise of each ISO added to the clean ISO 200 frame, the
picture comes 7 dB closer to the clean one at ISO 1600 and 12 dB at ISO 12 800.

## Where it sits in the pipeline

After the [highlights](highlights.md), before the [demosaic](demosaic.md). It is part of the
first, kept part of the chain: moving its slider develops the photo again from the start.
See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF on denoise                      # switch it on
bayerz edit photo.ORF set denoise.strength=130
bayerz render photo.ORF -o test.jpg --set denoise.strength=100   # try, not saved
```
