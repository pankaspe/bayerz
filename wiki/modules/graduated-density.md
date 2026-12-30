# Graduated density

Darkens one side of the photo with a gradual transition, like a graduated ND filter in front of the
lens. Its typical use is bringing down a bright sky without touching the land.

**In the darkroom:** an adjustment (Effects) · the **G** tool of the bar under the photo ·
**Key** `graduated_density` · repeatable · also added with "+ Add an adjustment mask"

## What it does

A graduated neutral density filter is a piece of glass that is dark at the top and clear at the
bottom. In front of the lens, it lets the camera record detail both in a bright sky and in the
darker land below. This module does the same thing after the shot. It lowers the light on one side
of a line by a number of stops, leaves the other side as it is, and blends the two across a band
around the line.

It works on the light of the scene, before [AgX](agx.md) forms the picture. As with the real filter,
the sky is darkened before the tones are laid out, which leaves AgX more room for the land. With a
positive density it brightens instead.

## On the photo

Press **G**, or the graduated density button in the bar under the photo (after the zoom). The first
time you do this on a photo, a new layer covering the whole photo is added and opened. After that, G
takes you back to the last layer you added, and **Shift+G** (or Shift and the button) adds another.

While the tool is on, you see its guide on the photo:

- the **line** is solid, with a filled handle at its centre. Drag either to move it;
- the **round handle** along the line turns it. Hold **Shift** to turn in steps of 15°, which
  include level;
- the two dashed lines are the **edges** of the band. Drag one to make the band wider (softer) or
  narrower (harder).

A **strip** at the bottom of the photo shows the layer's name, its Density and Hardness, and
**Done**. When you press Done (or Enter, or Esc) the tool goes away and the layer stays, with
everything you set. To see the guide again, open the layer in the sidebar.

Each drag is one entry in the history ("Line moved"), and one `Ctrl+Z` takes it back. When you are
zoomed in, you can still pan by dragging anywhere else on the photo.

## When to use it

- **A bright sky over darker land.** This is the classic use: one or two stops of density, with the
  line on the horizon.
- **A tilted horizon or a slope.** Turn the line to follow it.
- **Light that falls off on one side.** Use a positive density on the darker side.
- **More than one.** You can add a second from the side, or a third with a mask, as explained below.

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Density (`density`) | −6 to 6 EV | −1 EV | Stops on the dense side: −1 halves its light, as a one-stop ND filter; positive lightens. |
| Hardness (`hardness`) | 0 to 100 % | 50 % | How sharply it passes from clear to dense: 0 eases across most of the photo, 100 is a hard edge. |
| Centre across (`x`), advanced | −50 to 150 % | 50 % | The line's centre, across the photo from its left edge. |
| Centre down (`y`), advanced | −50 to 150 % | 50 % | The line's centre, down the photo from its top edge. |
| Angle (`angle`), advanced | −180° to 180° | 0° | The line's angle, clockwise from level; at 0 the dense side is above it. |

The band, from no effect to full effect, is (100 % − hardness) × 0.6 of the photo's longer side, so
30 % of it at the default 50 %. You can place the centre outside the photo, so that only the edge of
the band falls inside it.

## With a mask

A graduated density starts on the whole photo, whether you add it with the tool or with **+ Add an
adjustment mask**. You can narrow it in its mask panel, as with any other layer. For example, a
range on Lightness can leave out a mountain that rises above the horizon, so that its peak isn't
darkened along with the sky. See [Masks](../editing/masks.md).

## How it works

For each pixel the module works out how far it is across the band, from 0 at the clear edge to 1 at
the dense one, with a soft start and end (a smoothstep). It then multiplies red, green and blue by 2
to the power of density × that value, so the light changes and the colour doesn't. The line is
placed on the whole photo, so you see it at the same spot in a zoomed view or a smaller preview.

The graphics card and the processor give the same picture. On a 20-megapixel photo it adds about 5
ms on the graphics card (an RX 6650 XT) and a few tens of milliseconds on the processor.

## Where it sits in the pipeline

After the [exposures](exposure.md) and before [Local contrast](local-contrast.md), the [Colour
equalizer](colour-equalizer.md) and [Colour grading](colour-grading.md), which read the light as
this module leaves it. It works on the light of the scene, before [AgX](agx.md). See [The
pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF set graduated_density:sky.density=-1.5 graduated_density:sky.y=40
bayerz edit photo.ORF set graduated_density:sky.angle=-4 graduated_density:sky.hardness=70
bayerz render photo.ORF -o out.jpg --set graduated_density:sky.density=-2
```
