# Chromatic aberration

Takes out the colour fringes a lens leaves: red and blue edges towards the corners, and purple
rims on dark edges against bright light.

**In the darkroom:** DEVELOP, inside **Sensor** (Raw) · **Key** `chromatic_aberration` · runs
once · on by default · no mask

## What it does

A lens bends each colour of light a little differently. Two kinds of fringe come of it:

- **Lateral** chromatic aberration: the lens draws the red and the blue picture a little
  larger or smaller than the green one. At the centre nothing shows; towards the corners every
  edge gets a coloured rim on one side (red, cyan) and its opposite on the other (blue,
  yellow). Bayerz reads how far red and blue are shifted **from the photo itself** and moves
  them back over the green, before the colours are filled in. Nothing to set: it is on, and a
  photo with no shift is left as it is.
- **Purple fringe** (longitudinal chromatic aberration): blue and red come into focus a little
  before or behind green, so dark edges against bright light (branches against the sky, a
  window frame) get a violet or magenta rim, at the centre of the frame too and mostly at wide
  apertures. It is not a shift, so it cannot be moved back: Bayerz greys the rim where it is.

## When to use it

Leave both on. **Chromatic aberration** costs almost nothing and does nothing where the lens
needs nothing. Raise **Purple fringe** to **High** when rims still show on branches or
backlit edges at 100 %; turn it **Off** for a photo whose purple sits right against strong
edges on purpose (a purple flower against a dark background, lit from behind).

## Controls

In the darkroom these are lines of the **Sensor** row in DEVELOP.

| Control | Key | Range | Default | What it does |
| --- | --- | --- | --- | --- |
| Chromatic aberration | `lateral` | on, off | on | Red and blue realigned with green, the shift read from the photo |
| Purple fringe | `fringe` | Off, Low, High | Low | Low greys purple and magenta rims on strong edges; High also takes the weaker edges and a wider range of hues |

On linear DNGs and the cameras' small raws, already demosaiced, **Chromatic aberration** is not used: there are no separate red and
blue photosites left to move. **Purple fringe** works as ever. On a monochrome sensor neither has
anything to do. The lines say so.

## How it works

**Reading the shift.** 140 tiles spread over the photo, from edge to edge, are read on the raw
sensor data. In each tile with enough detail, the red pixels are compared with the green
around them: which small move of the green makes it best match the red (allowing the tile's
red to be brighter or darker than its green, so coloured things work too)? The same for blue.
Then one smooth description of the whole frame is fitted to all the tiles: a small
translation plus a magnification that changes from the centre to the corners, which is what a
lens does. Tiles that disagree with the rest (a coloured edge, something that moved) count
less at each of six rounds. With fewer than ten tiles that agree, or a shift under a tenth of
a pixel everywhere, nothing is corrected. A shift between 6 and 8 pixels is believed only when a
third of the tiles agree; a larger one never. On a 20 MP photo the reading takes about 20 ms, once
per photo.

**Moving red and blue back.** Each red and blue pixel of the sensor then takes the value its
colour has where the lens moved its light to: the green there (filled in along the edges)
plus the colour's difference from green, which changes slowly and is filled in between the
colour's own pixels. Green, which holds the detail, is never touched. This runs before the
demosaic, so the demosaic works on aligned colours.

**Purple fringe.** After the demosaic, each pixel whose hue lies between violet and magenta is
greyed (its brightness kept) by how strongly purple it is and by the contrast around it: the
difference between the brightest and the darkest pixel within a few pixels, in stops. A
purple object in even light has no such contrast around it and keeps its colour; the blue of
a sky lies outside the fringe's hues. Low counts contrast from 2 stops, fully from 3.5; High
from 1.2 to 2.5, over a slightly wider range of hues.

On the graphics card both together cost about 7 ms on a 20 MP photo (plus 20 ms to read the shift, once per photo); without one about 0.17 s.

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
