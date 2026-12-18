# Graduated density

Darkens one side of the photo, eased across a line, like a graduated ND filter in front of the
lens: a bright sky brought down towards the land, without touching the land.

**In the darkroom:** an adjustment (Effects) · the **G** tool of the bar under the photo ·
**Key** `graduated_density` · repeatable · also added with "+ Add an adjustment mask"

![Graduated density on a photo of a chameleon on a branch: a line across the upper part with its handles, dashed lines where the change starts and ends, and the tool bar under the photo with Density −1.00 EV, Hardness 50 % and Done](../images/screens/graduated-density.webp "A graduated density layer being placed.")

## What it does

A graduated neutral density filter is a piece of glass, dark at the top and clear at the
bottom. Held in front of the lens, it lets the camera keep detail in a bright sky and in the
darker land below it in the same shot. This module does the same to the photo afterwards: the
light on one side of a line is lowered by a number of stops, the light on the other side is
left as it is, and a band around the line eases from one to the other.

It works on the light of the scene, before [AgX](agx.md) forms the picture. So it is like
the real filter: the sky's light is lowered before the tones are laid out, and AgX then has
more room for the land. A positive density lightens instead.

## On the photo

Press **G**, or the graduated density button in the bar under the photo (after the zoom). The
first time on a photo, a new layer is added on the whole photo and opened; afterwards G goes
back to the layer last added. **Shift+G** (or Shift and the button) adds another one.

While the tool is on, the photo shows its guide:

- the **line**, solid, with a filled handle at its centre: drag the line or the handle to move
  it;
- a **round handle** along the line: drag it to turn the line. With **Shift** it turns in
  steps of 15°, level among them;
- the band's two **edges**, dashed: drag either to make the band wider (softer) or narrower
  (harder).

A **strip** floats over the bottom of the photo with the layer's name, its Density and its
Hardness, and **Done**. Done (or Enter, or Esc) puts the tool away: the layer stays, with
everything set. Opening the layer in the sidebar shows the guide again.

Each drag is one entry in the history ("Line moved"), taken back by one `Ctrl+Z`. Elsewhere on
the photo a drag still pans, when zoomed in.

## When to use it

- **A bright sky over darker land**: the classic use, a stop or two of density, the line on
  the horizon.
- **A tilted horizon or a slope**: turn the line along it.
- **Light falling off at one side**: a positive density on the darker side.
- **Several**: a second one from the side, a third with a mask (below).

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Density (`density`) | −6 to 6 EV | −1 EV | Stops on the dense side: −1 halves its light, as a one-stop ND filter; positive lightens. |
| Hardness (`hardness`) | 0 to 100 % | 50 % | How sharply it passes from clear to dense: 0 eases across most of the photo, 100 is a hard edge. |
| Centre across (`x`), advanced | −50 to 150 % | 50 % | The line's centre, across the photo from its left edge. |
| Centre down (`y`), advanced | −50 to 150 % | 50 % | The line's centre, down the photo from its top edge. |
| Angle (`angle`), advanced | −180° to 180° | 0° | The line's angle, clockwise from level; at 0 the dense side is above it. |

The band from no effect to full is (100 % − hardness) × 0.6 of the photo's longer side: 30 %
at the default 50 %. The centre may lie outside the photo, so that only the band's edge
reaches into it.

## With a mask

A graduated density added by the tool or by **+ Add an adjustment mask** starts on the whole
photo. Its mask panel narrows it like any other layer's: a range on Lightness keeps it off a
mountain that rises above the horizon, so the peak is not darkened with the sky. See
[Masks](../editing/masks.md).

## How it works

For each pixel the module reads how far it lies across the band, from 0 on the clear edge to
1 on the dense edge, eased at both ends (a smoothstep), and multiplies its red, green and blue
alike by 2 to the power of density × that share. Its colour stays the same; only its light
changes. The line is placed on the whole photo, so a zoomed view or a smaller preview shows it
at the same spot. The graphics card and the processor give the same picture; on a 20-megapixel
photo it adds about 5 ms on the graphics card (an RX 6650 XT) and a few tens of milliseconds on
the processor.

## Where it sits in the pipeline

After the [exposures](exposure.md), before [Local contrast](local-contrast.md), the
[Colour equalizer](colour-equalizer.md) and [Colour grading](colour-grading.md), which read
the light it leaves. Before [AgX](agx.md), on the light of the scene. See
[The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF set graduated_density:sky.density=-1.5 graduated_density:sky.y=40
bayerz edit photo.ORF set graduated_density:sky.angle=-4 graduated_density:sky.hardness=70
bayerz render photo.ORF -o out.jpg --set graduated_density:sky.density=-2
```
