# Colour grading

Gives shadows, midtones and highlights their own colour and intensity: teal shadows and warm
highlights, a cool film, a toned black and white, livelier colours, with three wheels.

**In the darkroom:** an adjustment (Colour) · **Key** `colour_grading` · repeatable · added
with "+ Add an adjustment mask"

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
