# Chromatic aberration

Removes the coloured edges a lens leaves behind: red and blue ones towards the corners, and purple
ones on dark edges against bright light.

**In the darkroom:** DEVELOP, inside **Sensor** (Raw) · **Key** `chromatic_aberration` · runs
once · on by default · no mask

## What it does

A lens bends each colour of light slightly differently, and this causes two kinds of fringe:

- **Lateral** chromatic aberration appears because the lens draws the red and blue images slightly
  larger or smaller than the green one. You see nothing at the centre, but towards the corners every
  edge gets a coloured rim on one side (red, cyan) and the opposite colour on the other (blue,
  yellow). Bayerz measures how far red and blue have shifted **from the photo itself** and lines
  them up with green again, before the colours are filled in. There is nothing to set, and a photo
  without any shift is left as it is.
- **Purple fringe** (longitudinal chromatic aberration) appears because blue and red come into focus
  slightly in front of or behind green. Dark edges against bright light, such as branches against
  the sky or a window frame, get a violet or magenta rim, even at the centre of the frame and mostly
  at wide apertures. Since nothing has shifted here, there is nothing to line up, and Bayerz turns
  the rim grey instead.

## When to use it

Leave both on. **Chromatic aberration** takes almost no time, and does nothing if the lens doesn't
need it. Set **Purple fringe** to **High** if you still see rims on branches or backlit edges at 100
%. Turn it **Off** when purple belongs right next to a strong edge, as in a purple flower lit from
behind against a dark background.

## Controls

In the darkroom these are lines of the **Sensor** row in DEVELOP.

| Control | Key | Range | Default | What it does |
| --- | --- | --- | --- | --- |
| Chromatic aberration | `lateral` | on, off | on | Red and blue realigned with green, the shift read from the photo |
| Purple fringe | `fringe` | Off, Low, High | Low | Low greys purple and magenta rims on strong edges; High also takes the weaker edges and a wider range of hues |

Linear DNGs and the cameras' small raws are already demosaiced, so they have no separate red and
blue photosites to move and **Chromatic aberration** isn't used. **Purple fringe** works as usual.
On a monochrome sensor neither has anything to do. The lines in the panel tell you when this is the
case.

## How it works

**Measuring the shift.** Bayerz looks at 140 tiles of the raw sensor data, spread over the whole
photo. In each tile with enough detail, it compares the red pixels with the green around them and
looks for the small movement that makes the two match best (the tile's red may be brighter or darker
than its green, so coloured subjects work too). Then it does the same for blue.

Next it fits all the tiles with one smooth description of the frame: a small translation, plus a
magnification that changes from the centre to the corners, which is how a lens behaves. This takes
six rounds, and in each one the tiles that disagree with the rest (a coloured edge, something that
moved) count less. If fewer than ten tiles agree, or if the shift is under a tenth of a pixel
everywhere, nothing is corrected. A shift between 6 and 8 pixels is accepted only when a third of
the tiles agree, and a larger one never is. On a 20 MP photo this takes about 20 ms, once per photo.

**Lining up red and blue.** Each red and blue pixel then takes the value its colour has at the point
where the lens moved its light. That value is the green at that point (filled in along the edges)
plus the difference between the colour and green, which changes slowly and can be filled in between
pixels of the same colour. Green carries the detail and is never touched. All this happens before
the demosaic, which then works on aligned colours.

**Purple fringe.** After the demosaic, pixels with a hue between violet and magenta are turned grey,
keeping their brightness. How much depends on how purple they are and on the contrast around them,
which is the difference in stops between the brightest and the darkest pixel within a few pixels. A
purple object in even light doesn't have that contrast around it, so it keeps its colour, and the
blue of a sky isn't among the hues of the fringe. Low starts at 2 stops of contrast and reaches full
strength at 3.5; High goes from 1.2 to 2.5, over a slightly wider range of hues.

On the graphics card the two together take about 7 ms on a 20 MP photo (plus 20 ms to measure the
shift, once per photo). Without one they take about 0.17 s.

## Where it sits in the pipeline

The lateral correction runs on the raw data after [highlights](highlights.md), before
[raw denoise](denoise.md) and the [demosaic](demosaic.md); the purple fringe right after the
demosaic's false colours. See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```sh
bayerz analyze photo.orf            # "lens: red and blue shifted by 1.88 px at most …"
bayerz edit photo.orf set chromatic_aberration.fringe=high
bayerz render photo.orf -o photo.jpg --set chromatic_aberration.lateral=false
bayerz edit photo.orf set chromatic_aberration.enabled=false   # both off
```
