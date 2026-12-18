# White balance

Makes neutral what was neutral under the light of the scene.

**In the darkroom:** DEVELOP (Base) · **Key** `white_balance` · the first always there · more can
be added as adjustments, each with its own mask (for mixed light)

![White balance open in DEVELOP: Light set to Custom, Temperature 5115 K, Tint +30.3, Advanced folded, and the Pick a neutral area button](../images/screens/white-balance-side.webp "White balance open, set by hand.")

## What it does

Every light has a colour. Candlelight is orange, shade under a blue sky is blue, an office
lamp may be green. Our eyes adapt and still see a white shirt as white; a sensor does not.
White balance tells Bayerz what light the scene was under, so that what was neutral (white,
grey) comes out neutral, and every other colour shifts with it.

## When to use it

- **The colours look too warm or too cold**: choose the light by name, or move Temperature.
- **There is something grey or white in the photo**: use **Pick a neutral area** on it. This
  is usually the most accurate way.
- **Two lights in one photo** (a window lit by tungsten in a blue evening, the shade side of a
  street): add a second white balance with a mask. See below.
- **On purpose**: a slightly warmer light for a sunset, a cooler one for snow. White balance is
  a creative choice too.

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Light (`preset`) | As shot, Auto, Daylight, Cloudy, Shade, Tungsten, Fluorescent, Flash, Custom | As shot | **As shot**: the camera's choice. **Auto**: found from the neutral parts of the photo. **Daylight** to **Flash**: the camera's own preset when the file has it, a standard light otherwise. **Custom**: your temperature and tint. |
| Temperature (`temperature`) | 2000 to 12000 K | 5500 | The light's colour temperature. Lower for a warmer light: the photo turns cooler to make up for it. |
| Tint (`tint`) | −150 to +150 | 0 | Above 0, a greener light (the photo turns magenta to make up for it); below 0, a more magenta one. |
| Adaptation (`adaptation`), advanced | 0 to 100 % | 100 % | How fully the eye adapts to the light. 100 % makes its white neutral; less keeps some of the light's colour, as the eye does in a warm room. |

While a light is chosen by name, Temperature and Tint show that light. Moving either makes
the light **Custom**, starting from there.

**Pick a neutral area**: click on, or drag over, something in the photo that should be grey or
white (not a clipped white: it has no colour left to read). The light is set so that it is
neutral. `Esc` gives up.

## With a mask: two lights

**+ Add an adjustment mask** → White balance adds another white balance, a layer of
ADJUSTMENTS, that acts only where its mask says: for example the shade side of a street, picked by its lightness.
Set its light like the first one's. See [Masks](../editing/masks.md).

## How it works

Bayerz does not simply scale red and blue, as older developers do. It works out the light's
white from the temperature and tint (or from the camera), then adapts the colours to it the
way the eye adapts, with a model called **CAT16**. This is folded into the step that turns the
camera's colours into Bayerz's working colour space, so it costs nothing extra.

A masked white balance re-adapts its part of the photo from the first one's light to its own,
weighted by its mask.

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
