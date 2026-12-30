# Vignette

Darkens or lightens the edges of the photo, blending gradually from an oval around the subject, to
draw the eye towards it.

**In the darkroom:** an adjustment (Effects) · the **V** tool of the bar under the photo ·
**Key** `vignette` · repeatable · also added with "+ Add an adjustment mask"

## What it does

Old lenses used to leave the corners darker, and photographers have kept using the effect on
purpose, because dark edges hold the eye in the middle of the frame. This module lowers the light
outside an oval by a number of stops, leaves the inside as it is, and blends one into the other.

It works on the light of the scene, before [AgX](agx.md) forms the picture, so the edges darken as
they would with less light. Bright clouds in a corner keep their colour and still look like bright
clouds, only dimmer. With a positive amount the edges get lighter, for a white vignette or a
high-key portrait.

This vignette is a creative effect. The dark corners left by the lens are corrected in
[Lens](lens.md).

## On the photo

Press **V**, or the vignette button in the bar under the photo (after the graduated density's). The
first time you do this on a photo, a new layer covering the whole photo is added and opened. After
that, V takes you back to the last layer you added, and **Shift+V** (or Shift and the button) adds
another. If you press **G** while the tool is on, you switch to the graduated density.

While the tool is on, you see its guide on the photo:

- the filled **handle** at the centre moves the oval. Drag it towards the subject if it is off
  centre;
- the solid **oval** shows where the effect is half done. Drag it in or out to set the **size**;
- the two **dashed ovals**, one inside and one outside, show where the effect starts and where it is
  full. Drag either to set the **feather**: the further apart they are, the softer the transition.

A **strip** at the bottom of the photo shows the layer's name, its Amount and Roundness, and
**Done**. When you press Done (or Enter, or Esc) the tool goes away and the layer stays, with
everything you set. To see the guide again, open the layer in the sidebar.

Each drag is one entry in the history ("Oval moved"), and one `Ctrl+Z` takes it back. When you are
zoomed in, you can still pan by dragging anywhere else on the photo.

## When to use it

- **The subject is in the middle**: use −0.5 to −1 EV with the default size and feather. A good
  vignette is felt more than seen.
- **The subject is off centre**: move the centre onto it.
- **It's a portrait**: move roundness towards 100, for a circle around the face.
- **It's a landscape that runs to the edges**: with roundness below 0 the long sides stay bright and
  the corners darken.
- **You want a high-key look**: use a positive amount, for white edges.

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Amount (`amount`) | −4 to 4 EV | −1 EV | Stops at the edges: −1 halves their light; positive lightens them. |
| Size (`size`) | 0 to 100 % | 50 % | Where it is half done: 0 close around the centre, 100 only the corners. |
| Feather (`feather`) | 0 to 100 % | 50 % | How gently it passes from the centre to the edges: 0 is a hard edge. |
| Roundness (`roundness`) | −100 to 100 % | 0 % | 0 follows the frame (an oval touching its four sides); 100 a circle; −100 a rounded rectangle. |
| Centre across (`x`), advanced | −50 to 150 % | 50 % | The centre, across the photo from its left edge. |
| Centre down (`y`), advanced | −50 to 150 % | 50 % | The centre, down the photo from its top edge. |

Distances are measured relative to the oval that touches the photo's four sides, which is 1 (the
corners are at about 1.41). Size places the solid oval between 0.2 (size 0) and 1.3 (size 100), with
0.75 at 50 %. Feather spreads the transition around it over up to 1.6 (0.8 at 50 %). The circle at
roundness 100 has the same area as that oval.

## With a mask

A vignette starts on the whole photo, whether you add it with the tool or with **+ Add an adjustment
mask**. You can narrow it in its Mask panel, as with any other layer. For example, a range on
Lightness can leave out a bright sky in the corners. See [Masks](../editing/masks.md).

## How it works

For each pixel the module works out the distance from the centre, relative to the oval. The oval is
a superellipse, |u|^p + |v|^p = 1, where p = 2 is an ellipse and values up to 8 approach a rectangle
as roundness goes below 0. The effect goes from 0 at the inner oval to 1 at the outer one, with a
soft start and end (a smoothstep). Red, green and blue are multiplied by 2 to the power of amount ×
that value, so the light changes and the colour doesn't.

The oval is placed on the cropped photo (or on the whole one, without a [crop](crop.md)), so it
follows your framing, and you see it at the same spot in a zoomed view or a smaller preview.

The graphics card and the processor give the same picture. On a 20-megapixel photo it takes a few
milliseconds on the graphics card (an RX 6650 XT), while on the processor the time is smaller than
the normal variation between two runs.

## Where it sits in the pipeline

After the [exposures](exposure.md) and [graduated densities](graduated-density.md), and before
[Local contrast](local-contrast.md), the [Colour equalizer](colour-equalizer.md) and [Colour
grading](colour-grading.md), which read the light as this module leaves it. It works on the light of
the scene, before [AgX](agx.md). See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF set vignette:edges.amount=-0.8 vignette:edges.x=40
bayerz edit photo.ORF set vignette:edges.roundness=100 vignette:edges.size=35
bayerz render photo.ORF -o out.jpg --set vignette.amount=-1
```
