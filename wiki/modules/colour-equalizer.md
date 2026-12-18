# Colour equalizer

Changes the hue, saturation and brightness of each colour on its own: a deeper blue sky, calmer
greens, warmer skin, without touching the rest.

**In the darkroom:** an adjustment (Colour) · **Key** `colour_equalizer` · repeatable · added
with "+ Add an adjustment mask"

![A colour equalizer layer open in ADJUSTMENTS: the Look menu on Deeper sky, the Hue, Saturation and Brightness tabs with Saturation chosen, and its curve across the colours](../images/screens/colour-equalizer-side.webp "A colour equalizer layer with the Deeper sky look.")

## What it does

Three curves run across the colour wheel, from red through yellow, green, cyan, blue and
magenta back to red:

- **Hue** turns a colour towards its neighbour: a cyan sky towards blue, a yellow-green
  meadow towards green.
- **Saturation** makes a colour stronger or weaker: −100 % turns it grey.
- **Brightness** makes a colour lighter or darker, in stops, keeping it the same colour.

Each curve is flat until you put **nodes** on it. A node acts at one colour and fades out
over its **width**: a narrow node touches only one shade of blue, a wide one every blue and
some cyan. Up to six nodes on each curve, placed anywhere.

Greys are left alone on their own: snow, clouds, a white wall and the noise in a grey sky keep
their colour whatever the curves say. There is no threshold to set.

## When to use it

- **Skies**: a node on blue in Brightness, pulled down, deepens the sky without a
  polarizer's uneven band; in Hue, cyan turned slightly towards blue.
- **Foliage**: the acid yellow-green of spring leaves made calmer, in Saturation and Hue.
- **Skin**: oranges a touch lighter and less red.
- **One colour standing out**: every other colour's saturation down.
- **Through a mask**: a second equalizer only on the sky, or only on the subject.

## The graph

The graph shows the three curves over the colours: **Hue dashed, Saturation dotted, Brightness
solid**. Hue / Saturation / Brightness above it chooses the curve you edit: it is drawn
bright, the other two faint, and only its nodes can be taken. The bar under the graph shows
the colours; the middle line is "no change".

- **Click** anywhere on the graph: a node appears there. Keep the button down and drag.
- **Drag a node** sideways to change its colour, up or down to change its value. Hold
  **Shift** for fine steps.
- **The wheel** (or two fingers on a trackpad) over a node makes it wider or narrower, 5° a
  step (Shift: 15°).
- **Double click** a node to take it away.

The line under the graph names the chosen node: its colour, its hue in degrees, its width,
and its value on the right, as in "Blue · 250° · width 90°  −0.35 EV". The chosen node's
reach is shaded on the graph.

Every drag, and every wheel gesture, is one entry in the history ("Curves"), taken back by
one `Ctrl+Z`.

## Adjust on the photo

**Adjust on the photo** lets you work on the photo itself. Once it is lit:

1. Press on a colour in the photo: the equalizer reads that colour (as it reaches the
   equalizer, a small spot round the pointer) and marks it on the graph with a dashed line.
2. Without letting go, drag **up** to raise the chosen curve at that colour, **down** to
   lower it. A node already near that colour is the one that moves; else a new one is placed
   there.

Press on another colour to adjust that one. Click the button again, or press **Esc**, to stop.
Pressing on a grey says so: greys are not changed. It stops by itself when the equalizer is
closed.

## Looks

**Look** at the top sets every node at once, a starting point to adjust by eye. One entry in
the history; once a node moves, the menu says **Custom**. **None** takes every node away.

| Look | What it does |
| --- | --- |
| Deeper sky | Blue darker (−0.35 EV) and a little stronger, cyan turned towards blue. |
| Natural foliage | Yellow-green turned towards green, greens a little less saturated and lighter. |
| Skin | Oranges a touch lighter, less saturated, slightly towards yellow. |
| Autumn | Oranges and yellows stronger, yellows and greens turned towards orange, greens weaker. |
| Muted (film) | Every colour less saturated, greens and blues the most. |

These were set by eye on a few photos and may change after more use.

## Controls

The graph is the way to set it. In the sidecar and on the command line each node is three
values; the six nodes of a curve wait at their own colours (red 25°, yellow 95°, green 145°,
cyan 200°, blue 260°, magenta 330°) with a value of 0, doing nothing, until one is set.

| Control | Key | Range | Default |
| --- | --- | --- | --- |
| Hue node N (N 1 to 6) | `hue_N` | −90 to +90° | 0 |
| Saturation node N | `saturation_N` | −100 to +100 % | 0 |
| Brightness node N | `brightness_N` | −2 to +2 EV | 0 |
| Its colour | `hue_N_at`, `saturation_N_at`, `brightness_N_at` | 0 to 360° | the node's own colour |
| Its width | `hue_N_width`, … | 10 to 180° | 60° |

Hues are Oklab's, in degrees: 25 red, 60 orange, 95 yellow, 145 green, 200 cyan, 260 blue,
300 purple, 330 magenta. Where nodes overlap their values add up (kept within ±90° of hue,
−100 to +200 % of saturation, ±4 EV).

## With a mask

**+ Add an adjustment mask** → **Colour equalizer** → where its mask starts: **Whole photo**
for all of it, or Shadows, Midtones, Highlights, Sky. Its mask reads the photo with every
exposure in. See [Masks](../editing/masks.md).

## How it works

Each pixel is read in **Oklab** (Björn Ottosson's perceptual colour space): its lightness, its
chroma (how colourful it is) and its hue, an angle round the wheel. The three curves are read
at that hue from a table of one entry per degree, made once per develop:

- the hue curve turns the pixel's colour round the wheel by that many degrees;
- the saturation curve scales its chroma;
- the brightness curve multiplies its light by 2 to the power of the stops, the same as an
  exposure, so the colour stays the same colour.

A node is a smooth bump (a raised cosine), full at its colour and none at half its width on
either side. How much a pixel takes fades from nothing below a small chroma to everything
a little above it: that is how greys are spared. Then the mask and the opacity weigh it.

It works on the light of the scene, before AgX forms the picture, so AgX rolls off whatever
the equalizer brightened. The same table and the same pixel code run on the graphics card and
on the processor; the two agree to one step in 8 bits. On the graphics card it costs about a
millisecond for a 20 MP photo, on the processor about 0.1 s.

## Where it sits in the pipeline

After the [exposures](exposure.md) and [Local contrast](local-contrast.md) (so its mask,
and Adjust on the photo, read the photo brightened as you brightened it), before
[Colour grading](colour-grading.md) and [AgX](agx.md).

## From the command line

```console
$ bayerz edit photo.ORF set colour_equalizer:sky.brightness_5=-0.35
$ bayerz edit photo.ORF set colour_equalizer:sky.saturation_5=20 colour_equalizer:sky.saturation_5_width=90
$ bayerz edit photo.ORF set colour_equalizer:leaves.hue_2=8 colour_equalizer:leaves.hue_2_at=110
$ bayerz render photo.ORF -o out.jpg --set colour_equalizer:a.saturation_4=-40
```

`bayerz modules --schema` lists every key with its range.
