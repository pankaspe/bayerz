# AgX

Forms the picture from the light of the scene and fits it to your screen: the range of light
it keeps, its curve, and a look on top.

**In the darkroom:** DEVELOP (Base) · **Key** `agx` · runs once · always on · no mask

![AgX open in the sidebar: the highlight reconstruction method (Reconstruct) with an arrow to its module, White exposure 2.72 EV, Black exposure −15.60 EV, the Auto range button, Advanced folded, and the curve’s Contrast at +14.4](../images/screens/agx-side.webp "AgX open in DEVELOP, on a Live ND shot.")

## What it does

Up to AgX, Bayerz works on the light of the scene, which has no upper limit. A screen does: it
has a black and a brightest white. AgX decides how the scene's light is laid between them:

- which light becomes **white** and which **black** (the input range);
- how the tones roll softly into black and white, and how much contrast the mid tones get
  (the curve);
- how colourful and bright the result is (the look).

Very bright, saturated colours turn towards white as they brighten, as on film, instead of
becoming flat patches. AgX's own result is deliberately soft and natural: a starting point to
shape, not a finished look. With every control at its default, AgX's own curve is used,
exactly. Why this is done at the end is explained in
[Scene-referred](../how-it-works/scene-referred.md).

## When to use it

- **Highlights look grey or dull, or shadows too lifted**: narrow the range with
  **Auto range**, or by hand with White exposure and Black exposure.
- **A bright sky clips**: raise White exposure, so more light fits under white.
- **The photo looks flat**: raise Contrast.
- **Colours too strong or too weak**: Saturation. At −100 the photo is black and white.
- **Brighter or darker overall without touching the ends**: Brightness. For the subject's
  brightness, use [exposure](exposure.md) first.

## Input range

Which light of the scene becomes white and which black, in stops from a mid grey. Narrowing
the range moves the ends, not the mid tones: a mid grey keeps its brightness.

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| White exposure (`white`) | 0.5 to 20 EV | 6.5 | The light shown as white, in stops above a mid grey. Lower brings the highlights up and lets more of them clip. |
| Black exposure (`black`) | −20 to −0.5 EV | −10 | The light shown as black, in stops below a mid grey. Higher deepens the shadows. |
| Range scaling (`range_scaling`), advanced | −50 to +100 % | 0 | Widens (or narrows) white and black together. |

**Auto range** (the button under the range) reads the photo, developed at half size with your
edit so far, and sets white and black so that its brightest light lands near white and its
darkest near black. It ignores the brightest 0.05 % and the darkest 0.1 % of the pixels, so a
few specular glints or dead-black pixels do not decide the range. Shadows too deep for the
curve to lift keep black at −20; a photo whose brightest light is below a mid grey keeps white
at 0.5 (brighten it with exposure instead). It runs on the graphics card beside the photo's views (about 0.2 s
for 20 megapixels); "Reading the photo…" shows under the button until it is done. With the
mask view on, it still reads the whole edit, not the yellow picture.

## Curve

The curve is an S: a straight middle part around a **pivot** tone, a **toe** that bends the
shadows into black, a **shoulder** that bends the highlights into white.

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Contrast (`contrast`) | −100 to +100 | 0 | The slope of the mid tones. +100 is twice AgX's own, −100 half of it. |
| Pivot (`pivot`) | −3 to +3 EV | 0 | The tone the curve turns around, in stops from a mid grey. It keeps its brightness while darker and lighter tones move apart. |
| Toe (`toe`) | 0.5 to 10 | 2.65 | How the shadows roll into black. Higher keeps them straight longer and bends later, harder. |
| Shoulder (`shoulder`) | 0.5 to 10 | 2.54 | How the highlights roll into white. Higher keeps them straight longer and bends later, harder. |
| Pivot output (`pivot_output`), advanced | −2 to +2 EV | 0 | Where the pivot lands on the screen: brighter or darker mid tones, the ends kept. |
| Toe start (`toe_start`), advanced | 0 to 100 % | 0 | How much of the way from the pivot down to black stays straight before the toe bends. |
| Shoulder start (`shoulder_start`), advanced | 0 to 100 % | 0 | Likewise, from the pivot up to white. |
| Target black (`target_black`), advanced | 0 to 15 % | 0 | The darkest the screen shows. Above 0 lifts the blacks: a faded look. |
| Target white (`target_white`), advanced | 20 to 100 % | 100 % | The brightest the screen shows. Below 100 keeps the whites under full. |

## Look

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Saturation (`saturation`) | −100 to +100 % | 0 | Colour on top of AgX's own. −100 is black and white, +100 twice the colour. |
| Brightness (`brightness`) | −100 to +100 | 0 | The formed picture brighter or darker, black and white kept. |
| Preserve hue (`preserve_hue`) | 0 to 100 % | 0 | How much of the scene's own hue is kept where the curve shifts it: bright skies drifting to cyan, fire to yellow. |

AgX's panel also shows the method [Highlights](highlights.md) rebuilds clipped light with,
and a click on it opens that module.

## How it works

AgX reads the light on a logarithmic scale, in stops, from Black exposure to White exposure.
Before the curve, the most saturated colours are drawn slightly inwards; this is what lets a
bright, saturated light turn towards white instead of clipping into one flat colour. Then the
curve, then the colours are pushed back out, and the result is turned into sRGB for the
screen.

AgX is Troy Sobotka's work, best known from Blender. Bayerz uses the numbers of its published
analytic form (see the project's `THIRD_PARTY.md`) and a parametric curve of its own for the
controls above.

## Where it sits in the pipeline

Last: after the masked [exposures](exposure.md), and before the picture is encoded for your
screen or a file. See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF auto-range
bayerz edit photo.ORF set agx.contrast=30 agx.saturation=15
bayerz edit photo.ORF set agx.black=-7 agx.toe=1.8       # deeper, softer shadows
bayerz edit photo.ORF set agx.saturation=-100            # black and white
```
