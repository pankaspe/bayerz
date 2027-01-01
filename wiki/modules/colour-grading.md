# Colour grading

Gives shadows, midtones and highlights their own colour and intensity, using three wheels. You can
get teal shadows with warm highlights, the look of a cool film, a toned black and white, or simply
livelier colours.

**In the darkroom:** an adjustment (Colour) · **Key** `colour_grading` · repeatable · added
with "+ Add an adjustment mask"

## What it does

The photo is divided by brightness into three **zones**: shadows, midtones and highlights. For each
zone you can set:

- a **tint**, made of a hue and a **strength**, which is the point on its wheel. It colours the
  greys of the zone and pulls the other colours in the same direction. At the same strength, a dark
  grey and a light grey take the same tint.
- **Saturation**, which makes its colours stronger or weaker. At −100 % they turn grey.
- **Brilliance**, which changes its light: +100 % is one stop brighter and −100 % one stop darker,
  with the same colours.

**Vibrance** works on the whole photo. It lifts dull colours a lot and vivid ones only a little, and
it goes easy on skin tones.

The zones fade into one another, so a pixel halfway between shadows and midtones takes half of each,
and together they always cover the whole photo.

## When to use it

- To give the photo a **look**: teal and orange, warm shadows, a cool or faded film.
- For **toning**: midtones at −100 % saturation and a tint in the shadows give a toned black and
  white.
- To get **livelier colours without overdoing it**: use vibrance rather than saturation.
- On a part of the photo, with a mask: a warmer foreground, or a cooler sky.

If you want to change a single colour, such as the blue of the sky or the greens, use the [Colour
equalizer](colour-equalizer.md). For contrast, use [AgX](agx.md).

## The wheels

There are three wheels side by side: **Shadows**, **Midtones** and **Highlights**. The chosen one
has a ring in the accent colour, and a dot next to a zone's name means that the zone changes
something.

- **Drag the point** of the chosen wheel, or press anywhere on it. The angle sets the hue of the
  tint and the distance from the centre its strength. Pressing on another wheel chooses it (and if
  you press right on its point, you can drag it at once).
- **Hold Shift while dragging** to give the opposite zone (shadows ↔ highlights) the complementary
  hue at the same strength. If you drag the shadows towards teal with Shift, the highlights go
  orange.
- **Double click** a wheel to remove its tint.

Below the wheels you find the **Hue**, **Strength**, **Saturation** and **Brilliance** of the chosen
zone as sliders (turn the wheel over a knob to adjust it, double click for the default), followed by
**Vibrance**.

Each drag is one entry in the history ("Tint").

## Adjust on the photo

With **Adjust on the photo** you work directly on the picture. Press on a spot, and the zone with
that brightness is chosen (its wheel gets the ring). Then, keeping the button down:

- drag **up or down** to change its saturation;
- drag **left or right** to change its brilliance.

While you drag, a line under the button shows the zone and both values. Each drag is one entry in
the history ("Adjust on the photo"). To stop, press Esc or click the button again.

## Looks

The **Look** menu at the top has ready-made gradings, in three groups:

| Group | Look | What it does |
|---|---|---|
| Base | **Warm shadows** | Shadows a little orange and more colourful |
| | **Golden hour** | Amber over midtones and highlights, like late sun |
| | **Vivid landscape** | Livelier colours, the dull ones most |
| Cinema | **Teal & orange** | Teal shadows, warm highlights |
| | **Bleach bypass** | Little colour, dark shadows, bright highlights |
| | **Tungsten night** | Blue shadows, warm lights: streets and towns at night |
| | **Cinema print** | Blue-green shadows, cream highlights, full colours |
| | **Muted cinema** | Low colours, cool shadows |
| Film | **Cool film** | Cool shadows, highlights slightly yellow and held back |
| | **Soft portrait** | Peach highlights, gentle colours, lighter shadows |
| | **Vivid slide** | Deep shadows and strong colours |
| | **Vintage slide** | Dense, reddish shadows and warm highlights |
| | **Faded print** | Little colour, magenta shadows, yellowed highlights |

The film looks are inspired by known films; they are not measured copies of them. A grading works on
shadows, midtones and highlights, so it can't give you a film's grain, its contrast, or the way it
treats a single colour.

A look sets the zones and vibrance and keeps your zone edges. **Amount**, just below the menu, sets
how much of it you get: at 100 % all of it, at 40 % a hint. It works on a grading you made yourself
too. If you change any other value, the look becomes Custom. **None** removes it. The layer's row
shows the name of the look, or otherwise how many zones have changed.

## Match

**Match ▾**, next to the Look menu, measures the colours of another picture and sets this grading to
get close to them. You can choose:

- **Like the camera**, to start from the camera's own colours, such as the picture modes of an
  Olympus or OM System body. It uses the camera's JPEG if there is one with the same name next to
  the RAW (`P1010001.ORF` and `P1010001.JPG`), otherwise the preview stored inside the RAW. If there
  is neither, or the preview is too small to measure, the choice is greyed out and a tooltip tells
  you why. When a camera is set to Adobe RGB, its JPEG and preview are in Adobe RGB too; Match reads
  the setting from the RAW and measures them in that space.
- **Another photo** open in a tab, to take its colours as you edited them. A photo appears in the
  list after you have viewed it once.

Match measures the tint and saturation of each zone of the other picture in Oklab, and writes them
into the zone's **Hue**, **Strength** and **Saturation**. Since it is about colour and not light,
**brilliance, vibrance and the zone edges stay as they are**. Your photo is measured with all the
rest of the edit but without this grading. The result is approximate, and you can adjust it with the
sliders like any other values.

After a match, a line under the look shows where it came from (**Measured from the camera's JPEG**, or
**from another photo**), above the **Amount**. At 100 % you get the full match; lower it to take only
part (after a match it scales the strengths and saturations of all the zones, not the light). It is one entry in the
history ("Match: the camera", "Match: another photo"). If you then choose a look, it replaces the
match.

To do it all in one step, use **+ Add an adjustment mask → Colour grading · Like the camera**, which
adds a grading over the whole photo, already matched to the camera.

Match has the same limits as grading: it tints and saturates zones, but it can't turn one colour
into another. If the camera's sky is a different blue, the zones get close on average while your sky
stays its own blue. To move a single colour, use the [Colour equalizer](colour-equalizer.md).

## Zones

Under **Advanced**, the **ribbon** shows the brightness from black to white with two edges, one
where the shadows end and one where the highlights start. While you drag an edge, the zone it marks
is shown in yellow on the photo. Hold Shift to drag more precisely. **Softness** sets how gradually
each zone gives way to the next (the light band under each edge).

The brightness here is the same one that masks read: 0 is black, about 53 a middle grey and 100
white, as AgX will show it. By default the shadows end at 35 and the highlights start at 70, with a
softness of 12.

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
| Amount | 0 to 100 % | 100 | How much of the look or match applies (after a match, strengths and saturations only) |

Hues are Oklab's: 25 red, 95 yellow, 145 green, 200 cyan, 260 blue, 330 magenta.

## With a mask

Choose **+ Add an adjustment mask** → **Colour grading**, then where the mask starts from: **Whole
photo** to apply it everywhere, or Shadows, Midtones, Highlights, Sky. The zones work inside the
mask. See [Masks](../editing/masks.md).

## How it works

The brightness of each pixel gives its weight in each zone, through the two transitions (straight
ramps, so that the weights add up to one). The colour is changed in **Oklab**, Björn Ottosson's
perceptual colour space. First the chroma is scaled by the saturation of the zones and by vibrance,
which fades out towards vivid colours and acts less around the hue of skin. Then the tint is added
to a and b in proportion to the lightness, so it keeps the same strength relative to the light from
shadows to highlights. Finally the light is multiplied by 2 to the power of the zones' brilliance,
and the mask and the opacity are applied.

All this happens on the light of the scene, before AgX, which rolls off gently whatever you brighten
here. The same code runs for each pixel on the graphics card and on the processor. For a 20 MP photo
it takes about 4 ms on the graphics card and about 0.27 s on the processor.

To calculate a **Match**, Bayerz develops the photo small (400 pixels on the long side) without this
grading. It then measures each zone in both pictures: the mean of a and b per unit of lightness (the
tint) and the mean distance from it (how colourful the zone is), leaving out pixels that are almost
black or almost white. The camera's JPEG shows the same scene with different tones, so in that case
the zones are paired by rank and not by brightness: its darkest tenth with the photo's darkest
tenth, and so on.

The two measurements give a first guess. The photo is then developed three times with it, measured
again and corrected each time, and the closest result is kept. The camera's JPEG is read by the
sandboxed decoder at an eighth of its size (the mean of each 8 × 8 block, without decoding the
rest). On the graphics card a match takes about 0.15 s with the preview inside the RAW and 0.3 s
with a 20 MP JPEG next to it; on the processor, half a second.

## Where it sits in the pipeline

After the [Colour equalizer](colour-equalizer.md), so that you grade colours you have already
corrected, and just before [AgX](agx.md).

## From the command line

```console
$ bayerz edit photo.ORF set colour_grading:look.shadows_hue=215 colour_grading:look.shadows_strength=30
$ bayerz edit photo.ORF set colour_grading:look.highlights_hue=60 colour_grading:look.highlights_strength=22
$ bayerz render photo.ORF -o out.jpg --set colour_grading:a.midtones_saturation=-100 --set colour_grading:a.shadows_strength=20
```

`bayerz modules --schema` lists all the keys with their ranges.
