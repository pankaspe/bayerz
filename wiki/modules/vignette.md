# Vignette

Darkens (or lightens) the edges of the photo, eased from an oval around the subject, to draw
the eye in.

**In the darkroom:** an adjustment (Effects) · the **V** tool of the bar under the photo ·
**Key** `vignette` · repeatable · also added with "+ Add an adjustment mask"

## What it does

Old lenses gave darker corners; photographers have kept the look on purpose ever since: dark
edges hold the eye in the middle of the frame. This module lowers the light outside an oval by
a number of stops, leaves the light inside it as it is, and eases from one to the other.

It works on the light of the scene, before [AgX](agx.md) forms the picture. So the edges are
darkened the way less light would darken them: bright clouds in a corner stay bright clouds,
only less bright, and keep their colour. A positive amount lightens the edges instead (a white
vignette, a high-key portrait).

This is a creative vignette. The vignetting a lens leaves in the file is taken out by the lens
corrections, still to come.

## On the photo

Press **V**, or the vignette button in the bar under the photo (after the graduated density's).
The first time on a photo, a new layer is added on the whole photo and opened; afterwards V goes
back to the layer last added. **Shift+V** (or Shift and the button) adds another one. **G**
while it is on goes to the graduated density's tool instead.

While the tool is on, the photo shows its guide:

- a filled **handle** at the centre: drag it to move the oval (off centre, towards the
  subject);
- the **oval**, solid: where the effect is half done. Drag it in or out to set the **size**;
- two **dashed ovals**, inside and outside it: where the effect starts and where it is full.
  Drag either to set the **feather**: further apart is gentler.

A **strip** floats over the bottom of the photo with the layer's name, its Amount and its
Roundness, and **Done**. Done (or Enter, or Esc) puts the tool away: the layer stays, with
everything set. Opening the layer in the sidebar shows the guide again.

Each drag is one entry in the history ("Oval moved"), taken back by one `Ctrl+Z`. Elsewhere on
the photo a drag still pans, when zoomed in.

## When to use it

- **A subject in the middle**: −0.5 to −1 EV, the default size and feather; it should be felt
  more than seen.
- **A subject off centre**: move the centre onto it.
- **A portrait**: roundness towards 100 for a circle around the face.
- **A landscape that runs to the edges**: roundness below 0 keeps the long sides lit and darkens
  the corners.
- **High key**: a positive amount, white edges.

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Amount (`amount`) | −4 to 4 EV | −1 EV | Stops at the edges: −1 halves their light; positive lightens them. |
| Size (`size`) | 0 to 100 % | 50 % | Where it is half done: 0 close around the centre, 100 only the corners. |
| Feather (`feather`) | 0 to 100 % | 50 % | How gently it passes from the centre to the edges: 0 is a hard edge. |
| Roundness (`roundness`) | −100 to 100 % | 0 % | 0 follows the frame (an oval touching its four sides); 100 a circle; −100 a rounded rectangle. |
| Centre across (`x`), advanced | −50 to 150 % | 50 % | The centre, across the photo from its left edge. |
| Centre down (`y`), advanced | −50 to 150 % | 50 % | The centre, down the photo from its top edge. |

Distances are measured in units of the oval that touches the photo's four sides (1 on it, about
1.41 in the corners). The size puts the solid oval from 0.2 (size 0) to 1.3 (size 100) of it,
0.75 at 50 %; the feather spreads the ramp around it over up to 1.6 of it (0.8 at 50 %). The
circle at roundness 100 has the same area as that oval.

## With a mask

A vignette added by the tool or by **+ Add an adjustment mask** starts on the whole photo. Its
Mask panel narrows it like any other layer's: a range on Lightness keeps it off the bright sky
in the corners, for instance. See [Masks](../editing/masks.md).

## How it works

For each pixel the module reads its distance from the centre, measured against the oval (a
superellipse, |u|^p + |v|^p = 1: p = 2 an ellipse, up to 8 towards a rectangle as the roundness
goes below 0), and eases from 0 at the inner oval to 1 at the outer one (a smoothstep). It
multiplies red, green and blue alike by 2 to the power of amount × that share: the colour stays
the same, only the light changes. The oval is placed on the cropped photo (the whole one without a
[crop](crop.md)), so it follows the frame you chose, and a zoomed view or a smaller preview
shows it at the same spot. The graphics card and the processor give the same
picture; on a 20-megapixel photo it costs a few milliseconds on the graphics card (an RX
6650 XT), within the run-to-run noise on the processor.

## Where it sits in the pipeline

After the [exposures](exposure.md) and [graduated densities](graduated-density.md), before
[Local contrast](local-contrast.md), the [Colour equalizer](colour-equalizer.md) and
[Colour grading](colour-grading.md), which read the light it leaves. Before [AgX](agx.md), on
the light of the scene. See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF set vignette:edges.amount=-0.8 vignette:edges.x=40
bayerz edit photo.ORF set vignette:edges.roundness=100 vignette:edges.size=35
bayerz render photo.ORF -o out.jpg --set vignette.amount=-1
```
