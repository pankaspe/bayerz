# Raw denoise

Removes the sensor's noise before the demosaic, measuring how much there is from the photo itself.

**In the darkroom:** DEVELOP (Raw) · **Key** `denoise` · off until you choose a preset · no
mask

## What it does

Every photo has some noise. You see it as grain and coloured speckles in the dark areas, and
everywhere at high ISO. This module removes it and keeps edges and fine detail. It works on the
sensor data, before the [demosaic](demosaic.md), which would otherwise turn the noise into small
coloured mazes.

You don't have to say how noisy the photo is. Bayerz looks at its flattest areas and measures how
much the pixels vary at each level of light, so it works with any camera.

Brightness noise and colour noise are treated separately. Colour noise, the coloured speckles, is
unpleasant in any amount and is removed completely. A little brightness noise, on the other hand,
looks like film grain and keeps the photo from looking artificial, so by default a fifth of it
stays, as a fine grey grain.

It also works on Fujifilm's **X-Trans** sensors, in blocks of 3 × 3 photosites instead of 2 × 2, and
takes about twice as long there for the same number of megapixels.

On files without a mosaic (linear DNGs, the cameras' small raws, monochrome sensors) it isn't used,
because their noise no longer has the form this module can measure. The row tells you so.

## When to use it

- **Switch it on** for photos taken at ISO 800 and above, or when you brighten dark areas a lot.
- **Start with the defaults**, which remove all the colour noise and most of the brightness noise.
- **Lower Luminance** if the photo looks too smooth, like plastic, or **raise it** for a cleaner
  look.
- **Raise Strength** if some noise is left at very high ISO, or **lower it** to keep more of the
  fine texture.
- Under **Advanced**, raise **Detail** to keep more fine texture in the brightness. Lower **Coarse
  noise** only if large, soft areas look too flat.

## Presets

At the top of the module you find **Off**, **Low**, **Medium** and **High** side by side. Off is the
default and takes no time, and Medium matches the default values of the controls. Click Low, Medium
or High to set every control at once and switch the module on. It counts as one entry in the
history, so a single `Ctrl+Z` takes it back. From there you can move the sliders as you like; as
soon as one moves, none of the three is lit.

| Preset | Luminance | Colour | Strength | Detail | Coarse noise |
| --- | --- | --- | --- | --- | --- |
| Low | 60 % | 100 % | 75 % | 45 % | 100 % |
| Medium | 80 % | 100 % | 100 % | 30 % | 100 % |
| High | 90 % | 100 % | 140 % | 20 % | 100 % |

Since the noise is measured on each photo, a preset adapts to the ISO and to the sensor: Medium
removes much less from an ISO 800 photo than from one at ISO 12800. We chose the values by eye, on
100 % crops of OM System OM-1 photos from ISO 800 to 12800.

## Older edits with a masked denoise

From 0.11.6 to 0.11.12 you could add a Denoise with a mask. Raw denoise now works only on the whole
photo, in DEVELOP, but an edit with a masked one still develops as it did (each is an extra denoise,
whose result replaces the main one inside its mask). You find it among the adjustments, with a note,
and **×** in its row removes it. You can still set them from the command line (`bayerz edit … mask
denoise:NAME …`).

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

1. **Measuring the noise.** The noise of a sensor has a fixed part (read noise) and a part that
   grows with light (photon noise). Bayerz measures both in the flattest blocks of the photo and
   fits a line through them. On the OM-1 the noise grows with the ISO as it should: at twice the
   ISO, its variance doubles.
2. **Grouping the pixels in fours.** Each square of the colour filter (red, two greens, blue) is
   turned into one brightness and three colour differences. All the following steps treat the four
   together, with the same weights, so the edges of the three colours stay in the same place and the
   demosaic doesn't turn them into jagged steps.
3. **Averaging similar patches** (a *non-local* filter). For every group Bayerz looks nearby for
   places whose surroundings look alike, and averages them, giving more weight to the most similar.
   Differences are compared with the noise expected at that point, so dark and bright areas are
   treated in the same way. This gives a first clean estimate.
4. **Deciding how much to clean each group** (a *Wiener* step, as in the NL-Bayes method). A second
   pass looks for similar places again, this time on the clean estimate, where they are easier to
   recognise. It removes only the noise: where the surroundings vary more than the noise would, the
   detail is kept. The Detail control lowers the noise this step assumes in the brightness.
5. **Repeating at half the size.** Here the noise is half as strong and the search reaches twice as
   far. What changes in the coarse shapes is added to the result (Coarse noise), so no blotches are
   left in flat areas.
6. **Applying Luminance and Colour**, which decide how much of the change to keep, separately for
   brightness and colour.

When you see the photo at a quarter of its size or less, as when the darkroom shows all of it, only
the half-size step runs. Reducing the photo already averages out the finest noise, and the work is a
quarter. The full chain runs when you zoom in and when you export.

On the graphics card a 20-megapixel photo takes about 0.24 seconds, and about 60 ms when the whole
photo is shown on the screen.

## Where it sits in the pipeline

After the [hot pixels](hot-pixels.md), the [highlights](highlights.md) and the [chromatic
aberration](chromatic-aberration.md), and before the [demosaic](demosaic.md). Masked denoises come
right after the module's own. It belongs to the early part of the chain, the one kept ready while
you edit, so moving one of its sliders, or a denoise's mask, develops the photo again from the
start. See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF on denoise                      # switch it on
bayerz edit photo.ORF set denoise.luminance=70        # leave more grain
bayerz render photo.ORF -o test.jpg --set denoise.strength=130   # try, not saved
bayerz edit photo.ORF set denoise:sky.strength=150    # a second denoise, named sky
bayerz edit photo.ORF mask denoise:sky add hue 200 215 265 285   # where it acts
```
