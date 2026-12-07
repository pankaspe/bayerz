# Denoise

Takes the sensor's noise out of the photo before the demosaic, reading how much noise there
is from the photo itself.

**In the darkroom:** Detail tab · **Key** `denoise` · repeatable (at most 3 with a mask) ·
off until you switch it on · masks in added instances

## What it does

Every photo carries some noise: the grain and the coloured speckles you see in dark areas,
and everywhere at high ISO. Denoise removes it while keeping edges and fine detail. It works
on the sensor's own data, before the [demosaic](demosaic.md), so the noise is never turned
into the coloured mazes a demosaic makes of it.

You do not have to tell it how noisy the photo is. Bayerz reads the noise from the photo
itself: in its flattest areas, at every level of light, it measures how much the pixels
scatter. It works for any camera.

Brightness noise and colour noise are handled apart. Colour noise (the coloured speckles)
looks wrong at any amount, so it is taken out fully. A little brightness noise looks like
film grain and keeps the photo's texture alive, so by default a fifth of it is left, as a
fine grey grain.

## When to use it

- **Switch it on** for photos taken at ISO 800 and above, or with dark areas you brighten a
  lot.
- **Start with the defaults**: they take out all the colour noise and most of the
  brightness noise.
- **Lower Luminance** if the photo looks too smooth, like plastic; **raise it** for a
  cleaner look.
- **Raise Strength** if some noise is left at very high ISO; **lower it** to keep more of the
  photo's fine texture.
- **Advanced:** raise **Detail** to keep more fine texture in the brightness; lower **Coarse
  noise** only if large, soft areas look too flat.

- **More in one part of the photo**: a smooth sky over a crisp landscape, quieter shadows.
  Add **Denoise with a mask** (below) instead of raising the whole photo's.

## Presets

**Low**, **Medium** and **High** sit side by side at the top of the module. Medium is the
defaults. A click sets every control at once and switches the module on: one entry in the
history, taken back by one `Ctrl+Z`. Then move the sliders to taste: once one moves, none of
the three is lit.

| Preset | Luminance | Colour | Strength | Detail | Coarse noise |
| --- | --- | --- | --- | --- | --- |
| Low | 60 % | 100 % | 75 % | 45 % | 100 % |
| Medium | 80 % | 100 % | 100 % | 30 % | 100 % |
| High | 90 % | 100 % | 140 % | 20 % | 100 % |

The noise is read from each photo, so the same preset follows the ISO and the sensor: Medium
on an ISO 800 photo takes out much less than on one at ISO 12800. The values were picked by
eye on 100 % crops of OM System OM-1 photos from ISO 800 to 12800. A masked Denoise has the
same presets and keeps its mask.

## Denoise with a mask

**+ Add a masked adjustment** (in the Detail or Masks tab) offers Denoise: choose a start
(Sky, Shadows, Mid-tones, Highlights, Empty) and refine its [mask](../editing/masks.md) as
usual: ranges, picker, the yellow view (**M**), a named mask. The added Denoise has its own
controls; where its mask is full, its result takes the place of the module's own denoise (or
of no denoise, when the module's own is off); where the mask fades, the two are mixed.

Its mask is read on a quick half-size picture of the raw **before any denoise**, balanced as
the photo is and at the photo's own exposure (the Exposure module's): an underexposed shot
brightened there is read brightened, so "Highlights" finds its highlights. Exposures added
with a mask, and AgX, come later in the chain and do not move it. A named mask used in it is
read on that same picture.

When the mask takes nothing of the photo, its Mask part says so: that Denoise then changes
nothing. Widen its ranges, or pick from the photo. The two results
are mixed on the raw, before the demosaic, so the photo never shows the demosaic's mazes of
the noise left.

Each Denoise with a mask is **one more denoise** when the photo is developed in full: about a
quarter of a second more on a desktop graphics card, much longer on a laptop's. Hence at most
three. While you move a range, the yellow view shows the mask over the photo before denoise;
the denoise runs again once you let go.

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Luminance (`luminance`) | 0 to 100 % | 80 % | How much of the brightness noise is taken out. What is left stays as a fine grey grain. |
| Colour (`colour`) | 0 to 100 % | 100 % | How much of the colour noise (the coloured speckles) is taken out. |
| Strength (`strength`) | 0 to 200 % | 100 % | How much noise is assumed: 100 % is what the photo shows; 200 % works as if the noise were twice as strong (smoother, less detail). |
| Detail (`detail`), advanced | 0 to 100 % | 30 % | How much fine texture is kept in the brightness: higher keeps more detail, and a little more noise. |
| Coarse noise (`coarse`), advanced | 0 to 100 % | 100 % | How much of the coarse noise is taken out: the soft blotches a few pixels wide that high ISO leaves. |

Sidecars written before 0.11.4 had a *Grain kept* control; they open with Luminance set to
100 % minus that value, which is the same picture.

## How it works

1. **The noise is measured.** In a sensor, noise grows with light (photon noise) on top of
   a fixed part (read noise). Bayerz measures both from the photo's flattest blocks and fits
   a line through them. On the OM-1 the measured noise grows with the ISO as it should: twice
   the ISO, twice the noise's variance.
2. **The sensor's pixels are taken in groups of four** (red, two greens, blue: one square of
   the colour filter) and turned into one brightness and three colour differences. Every
   step below treats the four together, with the same weights: the edges of the three colours
   stay in the same place, so the demosaic makes no jagged steps of them.
3. **Similar patches are averaged** (a *non-local* filter). For every group, Bayerz looks
   for places nearby whose small neighbourhood looks alike, and averages them, each weighed by
   how alike it is. Differences are read in units of the noise expected there, so dark and
   bright areas are treated alike. This gives a first, clean estimate.
4. **A second pass decides how much to clean each group** (a *Wiener* step, as in the
   NL-Bayes method). It looks for similar places again, now on the clean estimate, so it
   finds them more surely, and it only removes what is noise: where the neighbourhood varies
   more than the noise, the detail is kept. Detail lowers the noise this step assumes in the
   brightness.
5. **The same is done at half the size**, where the noise is half and a search reaches twice
   as far, and its change of the coarse shapes is added (Coarse noise): no blotches are left
   in flat areas.
6. **Luminance and Colour decide how much of the change is kept**, brightness and colour
   apart.

When the photo is shown at a quarter of its size or less (the whole photo in the darkroom),
only the half-size step runs: the finest noise is averaged away by showing it small, and it
costs a quarter of the work. The full chain runs when you zoom in and when you export.

On the graphics card it takes about 0.24 seconds for a 20-megapixel photo, and about 60 ms
for the whole photo shown on the screen.

## Where it sits in the pipeline

After the [hot pixels](hot-pixels.md) and the [highlights](highlights.md), before the
[demosaic](demosaic.md); the denoises with a mask right after the module's own. It is part of
the first, kept part of the chain: moving its slider, or a denoise's mask, develops the photo
again from the start. See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF on denoise                      # switch it on
bayerz edit photo.ORF set denoise.luminance=70        # leave more grain
bayerz render photo.ORF -o test.jpg --set denoise.strength=130   # try, not saved
bayerz edit photo.ORF set denoise:sky.strength=150    # a second denoise, named sky
bayerz edit photo.ORF mask denoise:sky add hue 200 215 265 285   # where it acts
```
