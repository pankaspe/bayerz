# Colour equalizer

Changes the hue, saturation and brightness of each colour separately. You can deepen a blue sky,
calm down the greens or warm up skin without touching the rest.

**In the darkroom:** an adjustment (Colour) · **Key** `colour_equalizer` · repeatable · added
with "+ Add an adjustment mask"

## What it does

The module has three curves that run across the colour wheel, from red through yellow, green, cyan,
blue and magenta and back to red:

- **Hue** shifts a colour towards its neighbour, for example a cyan sky towards blue, or a yellowish
  meadow towards green.
- **Saturation** makes a colour stronger or weaker. At −100 % it turns grey.
- **Brightness** makes a colour lighter or darker, in stops, without changing the colour itself.

Each curve is flat until you put **nodes** on it. A node acts on one colour and fades out over its
**width**: a narrow one touches a single shade of blue, a wide one all the blues and some cyan. You
can place up to six on each curve, anywhere you like.

Greys are protected automatically. Snow, clouds, a white wall and the noise in a grey sky stay as
they are whatever the curves do, and there is no threshold to set.

## When to use it

- **Skies**: pull down a node on blue in Brightness to deepen the sky, without the uneven band a
  polarizer can leave. In Hue, you can shift cyan slightly towards blue.
- **Foliage**: use Saturation and Hue to calm the acid yellow-green of spring leaves.
- **Skin**: make the oranges slightly lighter and less red.
- **A single colour that stands out**: lower the saturation of all the others.
- **Through a mask**: add a second equalizer that works only on the sky, or only on the subject.

## The graph

The graph shows the three curves over the colours: **Hue dashed, Saturation dotted, Brightness
solid**. With the Hue / Saturation / Brightness buttons above it you choose which one to edit. That
one is drawn bright and its nodes can be moved, while the other two are faint. The bar under the
graph shows the colours, and the middle line means "no change".

- **Click** anywhere on the graph to add a node, and keep the button down to drag it straight away.
- **Drag a node** sideways to change its colour, or up and down to change its value. Hold **Shift**
  for fine steps.
- **Turn the wheel** (or use two fingers on a trackpad) over a node to make it wider or narrower, 5°
  at a time (15° with Shift).
- **Double click** a node to remove it.

The line under the graph describes the chosen node, with its colour, its hue in degrees, its width
and, on the right, its value, as in "Blue · 250° · width 90°  −0.35 EV". The area it acts on is
shaded on the graph.

Each drag, and each turn of the wheel, is one entry in the history ("Curves"), and one `Ctrl+Z`
takes it back.

## Adjust on the photo

With **Adjust on the photo** you work directly on the picture. When the button is lit:

1. Press on a colour in the photo. The equalizer reads it in a small spot around the pointer, as the
   colour reaches this module, and marks it on the graph with a dashed line.
2. Without letting go, drag **up** to raise the chosen curve at that colour, or **down** to lower
   it. If there is already a node near that colour it moves, otherwise a new one is added.

Press on another colour to adjust that one. If you press on a grey, a message tells you that greys
don't change. To stop, click the button again or press **Esc**; closing the equalizer stops it too.

## Looks

The **Look** menu at the top sets all the nodes at once and gives you a starting point to adjust by
eye. Choosing one is a single entry in the history, and the menu changes to **Custom** when you move
a node. **None** removes all the nodes.

| Look | What it does |
| --- | --- |
| Deeper sky | Blue darker (−0.35 EV) and a little stronger, cyan turned towards blue. |
| Natural foliage | Yellow-green turned towards green, greens a little less saturated and lighter. |
| Skin | Oranges a touch lighter, less saturated, slightly towards yellow. |
| Autumn | Oranges and yellows stronger, yellows and greens turned towards orange, greens weaker. |
| Muted (film) | Every colour less saturated, greens and blues the most. |

We set these by eye on a few photos, and they may change as we use them more.

## Controls

The graph is the easiest way to set the equalizer. In the sidecar and on the command line, each node
has three values. The six nodes of a curve start on their own colours (red 25°, yellow 95°, green
145°, cyan 200°, blue 260°, magenta 330°) with a value of 0, and do nothing until you set one.

| Control | Key | Range | Default |
| --- | --- | --- | --- |
| Hue node N (N 1 to 6) | `hue_N` | −90 to +90° | 0 |
| Saturation node N | `saturation_N` | −100 to +100 % | 0 |
| Brightness node N | `brightness_N` | −2 to +2 EV | 0 |
| Its colour | `hue_N_at`, `saturation_N_at`, `brightness_N_at` | 0 to 360° | the node's own colour |
| Its width | `hue_N_width`, … | 10 to 180° | 60° |

Hues are Oklab's, in degrees: 25 red, 60 orange, 95 yellow, 145 green, 200 cyan, 260 blue, 300
purple, 330 magenta. Where nodes overlap, their values add up (within ±90° of hue, −100 to +200 % of
saturation, ±4 EV).

## With a mask

Choose **+ Add an adjustment mask** → **Colour equalizer**, then where the mask starts from: **Whole
photo** to apply it everywhere, or Shadows, Midtones, Highlights, Sky. The mask reads the photo with
all the exposures already applied. See [Masks](../editing/masks.md).

## How it works

Each pixel is read in **Oklab**, Björn Ottosson's perceptual colour space, as a lightness, a chroma
(how colourful it is) and a hue, which is an angle on the wheel. The value of the three curves at
that hue comes from a table with one entry per degree, prepared once per develop:

- the hue curve turns the colour of the pixel by that many degrees;
- the saturation curve scales its chroma;
- the brightness curve multiplies its light by 2 to the power of the stops, like an exposure, so the
  colour itself doesn't change.

A node is a smooth bump (a raised cosine), with its full effect on its own colour and none at half
its width on either side. To protect greys, the effect is zero below a small chroma and becomes
complete just above it. The mask and the opacity are applied last.

The equalizer works on the light of the scene, before AgX forms the picture, so AgX rolls off gently
whatever you brighten here. The graphics card and the processor use the same table and the same code
for each pixel, and agree to one step in 8 bits. For a 20 MP photo it takes about a millisecond on
the graphics card and about 0.1 s on the processor.

## Where it sits in the pipeline

After the [exposures](exposure.md) and [Local contrast](local-contrast.md), so that its mask and
Adjust on the photo see the photo as you have already brightened it, and before [Colour
grading](colour-grading.md) and [AgX](agx.md).

## From the command line

```console
$ bayerz edit photo.ORF set colour_equalizer:sky.brightness_5=-0.35
$ bayerz edit photo.ORF set colour_equalizer:sky.saturation_5=20 colour_equalizer:sky.saturation_5_width=90
$ bayerz edit photo.ORF set colour_equalizer:leaves.hue_2=8 colour_equalizer:leaves.hue_2_at=110
$ bayerz render photo.ORF -o out.jpg --set colour_equalizer:a.saturation_4=-40
```

`bayerz modules --schema` lists all the keys with their ranges.
