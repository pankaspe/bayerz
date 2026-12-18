# Colour grading

Gives shadows, midtones and highlights their own colour and intensity: teal shadows and warm
highlights, a cool film, a toned black and white, livelier colours, with three wheels.

**In the darkroom:** an adjustment (Colour) · **Key** `colour_grading` · repeatable · added
with "+ Add an adjustment mask"

![A colour grading layer named Highlights open in ADJUSTMENTS: the Look menu on Custom, the Match menu, and the three wheels for shadows, midtones and highlights](../images/screens/colour-grading-side.webp "A colour grading layer, masked to the highlights.")

## What it does

The photo is split by brightness into three **zones**: shadows, midtones and highlights. Each
zone has:

- a **tint**: a hue and a **strength**, the point on its wheel. The tint colours the zone's
  greys and leans its colours that way; at the same strength a dark grey and a light grey
  take the same tint.
- **Saturation**: its colours stronger or weaker, −100 % grey.
- **Brilliance**: its light, +100 % one stop brighter, −100 % one stop darker, the colours
  kept.

Over the whole photo, **Vibrance** brings up dull colours much and vivid ones little, and
spares skin tones.

The zones fade into each other: a pixel halfway between shadows and midtones takes half of
each. They always add up to the whole photo.

## When to use it

- A **look**: teal and orange, warm shadows, a cool or faded film.
- **Toning**: midtones at −100 % saturation and a tint in the shadows makes a toned black and
  white.
- **Livelier colours without overdoing them**: vibrance, rather than saturation.
- On part of the photo, with a mask: a warmer foreground, a cooler sky.

To change one colour (the sky's blue, the greens) use the
[Colour equalizer](colour-equalizer.md) instead; to change contrast, [AgX](agx.md).

## The wheels

Three wheels side by side: **Shadows**, **Midtones**, **Highlights**. The chosen one is ringed
in the accent; a dot by a zone's name means it changes something.

- **Drag the point** of the chosen wheel, or press anywhere on it: the angle is the tint's
  hue, the distance from the centre its strength. A press on another wheel chooses it (and
  drags its point if you press right on it).
- **Shift while dragging**: the opposite zone (shadows ↔ highlights) takes the
  complementary hue at the same strength. Drag the shadows towards teal with Shift, and the
  highlights go orange.
- **Double click** a wheel: its tint goes away.

Under the wheels, the chosen zone's **Hue**, **Strength**, **Saturation** and **Brilliance**
as sliders (wheel on a knob, double click for the default), then **Vibrance**.

One history entry per drag ("Tint").

## Grade on the photo

**Grade on the photo** lets you work on the picture itself. Press on a spot: the zone of that
brightness is chosen (its wheel rings). Then, still pressing:

- drag **up or down** for its saturation;
- drag **left or right** for its brilliance.

A line under the button says the zone and both values while you drag. One history entry per
drag ("Grade on the photo"). Esc or the button again stops it.

## Looks

The **Look** menu at the top: **Teal & orange**, **Warm shadows**, **Cool film**, **Bleach
bypass**, **Vivid landscape**, or **None**. A look sets the zones and vibrance (your zone
edges are kept); any change afterwards makes it Custom. The layer's row names the look, else
how many zones change.

## Match

**Match ▾**, beside the Look menu, measures the colours of another picture and sets this
grading to come close to them:

- **Like the camera**: the camera's own JPEG, when one with the same name sits beside the RAW
  (`P1010001.ORF` and `P1010001.JPG`), else the preview the camera stored inside the RAW. The
  camera's colours (an Olympus' or OM System's picture modes, for one) as a starting point.
  Greyed, with a tooltip saying why, when there is neither, or the preview is too small to
  measure. A camera set to Adobe RGB makes its JPEG and preview in Adobe RGB: Match reads the
  setting from the RAW and measures them in that space.
- **Another photo** open in a tab: its colours as you edited them (a photo shows up in the
  list once it has been shown).

For each zone, the tint and the saturation of the other picture are measured in Oklab and
filled into the zone's **Hue**, **Strength** and **Saturation**; **brilliance, vibrance and
the zone edges are kept** (Match is about colour, not light). The photo is measured as it is
before this grading, with everything else in the edit. The result is approximate and yours
to change: the sliders hold it like any other values.

After a match, a line under the look says where it came from (**Measured from the camera**,
or **from another photo**), with an **Amount**: 100 % all of the match, less to take only part
of it (it scales the zones' strengths and saturations together). One history entry
("Match: the camera", "Match: another photo"). A look chosen afterwards replaces the match.

**+ Add an adjustment mask → Colour grading · Like the camera** adds a grading over the whole
photo already matched to the camera, in one step.

What a grading cannot do, Match cannot either: it tints and saturates zones, it does not turn
one colour into another. When the camera's sky is a different blue, the zones come close on
average and the sky stays its own; the [Colour equalizer](colour-equalizer.md) moves a single
colour.

## Zones

In **Advanced**, the **ribbon** shows the brightness from black to white with two edges:
where the shadows end and where the highlights start. Drag an edge: while you hold it, the
zone it bounds is shown in yellow over the photo. Shift drags finely. **Softness** sets how
gradually one zone gives way to the next (the light band under each edge).

The brightness is the one masks read: 0 black, about 53 a middle grey, 100 white, as AgX
will show it. By default shadows end at 35, highlights start at 70, softness 12.

## Controls

| Control | Range | Default | |
|---|---|---|---|
| Shadows / Midtones / Highlights hue | 0 to 360° | 220 / 40 / 60 | The tint's hue |
| … strength | 0 to 100 % | 0 | How strongly the zone takes it |
| … saturation | −100 to +100 % | 0 | The zone's colours |
| … brilliance | −100 to +100 % | 0 | The zone's light, ±1 stop |
| Vibrance | −100 to +100 % | 0 | Dull colours of the whole photo |
| Shadows end | 5 to 95 | 35 | Advanced: an edge of the ribbon |
| Highlights start | 5 to 95 | 70 | Advanced: the other edge |
| Softness | 1 to 30 | 12 | Advanced: how wide each fade is |
| Amount | 0 to 100 % | 100 | After a match: how much of it (strengths and saturations) |

Hues are Oklab's: 25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta.

## With a mask

**+ Add an adjustment mask** → **Colour grading** → where its mask starts: **Whole photo**
for all of it, or Shadows, Midtones, Highlights, Sky. The zones work inside the mask. See
[Masks](../editing/masks.md).

## How it works

Each pixel's zone weights come from its brightness through the two fades (straight ramps, so
they add up to one). In **Oklab** (Björn Ottosson's perceptual colour space) its chroma is
scaled by the zones' saturation and by vibrance (fading out towards vivid colours, less
around skin's hue), then the tint is added to its a and b in proportion to its lightness, so
the tint keeps the same strength relative to the light from shadow to highlight. Its light is
then multiplied by 2 to the power of the zones' brilliance. The mask and the opacity weigh the
result.

It works on the light of the scene, before AgX, so AgX rolls off whatever it brightened. The
same pixel code runs on the graphics card and on the processor. For a 20 MP photo it costs
about 4 ms on the graphics card and about 0.27 s on the processor.

**Match** develops the photo small (400 pixels on the long side) without this grading and
measures each zone of it and of the other picture: the mean a and b per unit of lightness
(the tint) and the mean distance from it (how colourful), near-black and near-white pixels
left out. For the camera's JPEG, which shows the same scene with other tones, the zones are
paired by rank (its darkest tenth with the photo's darkest tenth, and so on), not by brightness. A first
guess follows from the two; then the photo is developed three times with the guess, measured
again and corrected, and the closest is kept. The camera's JPEG is read by the sandboxed
decoder, at an eighth of its size (each 8 × 8 block's mean, without decoding the rest). About
0.15 s with the preview inside the RAW and 0.3 s with a 20 MP JPEG beside it (graphics card),
half a second on the processor.

## Where it sits in the pipeline

After the [Colour equalizer](colour-equalizer.md) (so a grade goes over colours already
corrected), just before [AgX](agx.md).

## From the command line

```console
$ bayerz edit photo.ORF set colour_grading:look.shadows_hue=215 colour_grading:look.shadows_strength=30
$ bayerz edit photo.ORF set colour_grading:look.highlights_hue=60 colour_grading:look.highlights_strength=22
$ bayerz render photo.ORF -o out.jpg --set colour_grading:a.midtones_saturation=-100 --set colour_grading:a.shadows_strength=20
```

`bayerz modules --schema` lists every key with its range.
