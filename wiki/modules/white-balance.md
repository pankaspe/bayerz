# White balance

Removes the colour cast of the light, so that whites and greys look neutral.

**In the darkroom:** DEVELOP (Base) · **Key** `white_balance` · the first always there · more can
be added as adjustments, each with its own mask (for mixed light)

## What it does

Every light has a colour. Candlelight is orange, shade under a blue sky is blue, and an office lamp
may be greenish. Our eyes adapt and still see a white shirt as white, but a sensor doesn't. With
white balance you tell Bayerz what light the scene was in, and it makes whites and greys neutral
again, shifting all the other colours to match.

## When to use it

- **The colours look too warm or too cold.** Choose the light by name, or move Temperature.
- **There is something grey or white in the photo.** Use **Pick a neutral area** on it, which is
  usually the most accurate way.
- **There are two lights in the photo**, such as a window lit by tungsten on a blue evening, or a
  street half in the shade. Add a second white balance with a mask, as explained below.
- **You want a mood**: a little warmer for a sunset, cooler for snow. White balance can be a
  creative choice too.

Photos from a **monochrome sensor** have no white balance, because the sensor records how much light
there is but not its colour. To tone them, add [Colour grading](colour-grading.md).

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Light (`preset`) | As shot, Auto, Daylight, Cloudy, Shade, Tungsten, Fluorescent, Flash, Custom | As shot | **As shot**: the camera's choice. **Auto**: found from the neutral parts of the photo. **Daylight** to **Flash**: the camera's own preset when the file has it, a standard light otherwise. **Custom**: your temperature and tint. |
| Temperature (`temperature`) | 2000 to 12000 K | 5500 | The light's colour temperature. Lower for a warmer light: the photo turns cooler to make up for it. |
| Tint (`tint`) | −150 to +150 | 0 | Above 0, a greener light (the photo turns magenta to make up for it); below 0, a more magenta one. |
| Adaptation (`adaptation`), advanced | 0 to 100 % | 100 % | How fully the eye adapts to the light. 100 % makes its white neutral; less keeps some of the light's colour, as the eye does in a warm room. |

When you choose a light by name, Temperature and Tint show its values. If you move either of them,
the light becomes **Custom**, starting from there.

With **Pick a neutral area** you click, or drag over, something that should be grey or white, and
Bayerz sets the light to make it neutral. Avoid clipped whites, which have no colour left to read.
`Esc` gives up.

## With a mask: two lights

**+ Add an adjustment mask** → White balance adds another white balance as a layer in ADJUSTMENTS.
It acts only inside its mask, for example on the shaded side of a street selected by its lightness,
and you set its light just as you do for the first one. See [Masks](../editing/masks.md).

## How it works

Older developers simply scale red and blue. Bayerz works out the white of the light from the
temperature and tint (or from the camera), then adapts the colours to it in the way our eyes do,
using a model called **CAT16**. This is part of the step that converts the camera's colours into
Bayerz's working colour space, so it takes no extra time.

A masked white balance takes its part of the photo from the light of the first one to its own, in
proportion to its mask.

## Where it sits in the pipeline

The first white balance is part of the input colour, right after the
[demosaic](demosaic.md). Masked ones follow it, before
[capture sharpening](capture-sharpening.md). See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF set white_balance.preset=cloudy
bayerz edit photo.ORF set white_balance.temperature=4800 white_balance.tint=10
bayerz edit photo.ORF pick-white 0.42 0.61 0.05 0.04   # an area taken as grey
bayerz edit photo.ORF mask white_balance:shade add luminance 0 0 30 45 feather 30
bayerz edit photo.ORF set white_balance:shade.preset=shade
```

In `pick-white`, the four numbers are the area's left, top, width and height, as fractions
of the photo (0 to 1).
