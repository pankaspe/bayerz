# AgX

Turns the light of the scene into a picture for your screen: how much of the light to keep, how
tones run from black to white, and the final look.

**In the darkroom:** DEVELOP (Base) · **Key** `agx` · runs once · always on · no mask

## What it does

Up to this point Bayerz works on the light of the scene, which has no upper limit. A screen, on the
other hand, goes from a black to a brightest white and no further. AgX decides how to fit one into
the other:

- which light becomes **white** and which **black** (the input range);
- how gradually the tones reach black and white, and how much contrast the mid tones have (the
  curve);
- how colourful and bright the result is (the look).

Very bright, saturated colours drift towards white as they get brighter, as they do on film, instead
of turning into flat patches. AgX on its own gives a soft, natural picture on purpose, so that you
have a good starting point to shape. With every control at its default, you get exactly AgX's own
curve. [Scene-referred](../how-it-works/scene-referred.md) explains why this step comes last.

## When to use it

- **The highlights look grey or dull, or the shadows too light**: narrow the range with **Auto
  range**, or by hand with White exposure and Black exposure.
- **A bright sky clips**: raise White exposure, so that more light fits below white.
- **The photo looks flat**: raise Contrast.
- **The colours are too strong or too weak**: use Saturation. At −100 the photo is black and white.
- **You want everything brighter or darker without moving the ends**: use Brightness. If it is the
  subject that is too dark or too bright, start with [exposure](exposure.md).

## Input range

The input range sets which light of the scene becomes white and which becomes black, in stops from a
mid grey. Narrowing it moves the two ends and leaves mid grey as bright as it was.

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| White exposure (`white`) | 0.5 to 20 EV | 6.5 | The light shown as white, in stops above a mid grey. Lower brings the highlights up and lets more of them clip. |
| Black exposure (`black`) | −20 to −0.5 EV | −10 | The light shown as black, in stops below a mid grey. Higher deepens the shadows. |
| Range scaling (`range_scaling`), advanced | −50 to +100 % | 0 | Widens (or narrows) white and black together. |

**Auto range**, the button under the range, reads the photo with your edit so far, developed at half
size, and sets white and black so that the brightest light lands near white and the darkest near
black. It leaves out the brightest 0.05 % and the darkest 0.1 % of the pixels, so a few reflections
or dead-black pixels don't decide the range.

There are two special cases. If the shadows are too deep for the curve to lift, black stays at −20.
If the brightest light in the photo is below a mid grey, white stays at 0.5, and it is better to
brighten the photo with exposure.

It runs on the graphics card alongside the photo's views and takes about 0.2 s for 20 megapixels;
meanwhile "Reading the photo…" appears under the button. If you are viewing a mask, it still reads
the edited photo and not the yellow overlay.

## Curve

The curve is shaped like an S. The middle part is straight and passes through a tone called the
**pivot**; below it, the **toe** bends the shadows into black, and above it the **shoulder** bends
the highlights into white.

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

AgX's panel also shows which method [Highlights](highlights.md) uses to rebuild clipped light. Click
it to open that module.

## How it works

AgX reads the light on a logarithmic scale, in stops, from Black exposure to White exposure. Before
the curve, it draws the most saturated colours slightly inwards, which is what lets a bright,
saturated light fade towards white instead of getting stuck on one flat colour. After the curve the
colours are pushed back out, and the result is converted to sRGB for the screen.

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
