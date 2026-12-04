# AgX

Forms the picture from the scene's light and fits it to the display: the range of light it
takes, its curve, and a look on top.

**Key** `agx` · runs once · always on · no mask

AgX is the last module: it takes the light of the scene, however bright, and maps it to what
a screen or a print can show, with soft highlights and colours that turn towards white as they
brighten, as film did, instead of clipping into flat patches. Its own look is deliberately
flat and natural; the three groups below shape it. With every parameter at its default AgX's
own curve is used, exactly.

## Input range

Which light of the scene becomes white and which black. A narrower range moves the ends, not
the mid tones: a mid grey keeps its brightness.

| Parameter | Values | Default |
| --- | --- | --- |
| `white` | 0.5 to 20 EV: the light shown as white, in stops above a mid grey; lower brings the highlights up and lets more of them clip | 6.5 |
| `black` | −20 to −0.5 EV: the light shown as black, in stops below a mid grey; higher deepens the shadows | −10 |
| `range_scaling` | −50 to 100 %, advanced: widens (or narrows) white and black together | 0 |

**Auto range** (the button under the range, or `bayerz edit FILE auto-range`) reads the
picture, developed at half size with its edit so far, and sets white and black so that its
brightest light (but for 0.05 % of the pixels) lands near white and its darkest (but for
0.1 %) near black, on the curve as it is set. Shadows deeper than the curve can lift keep
black at −20; a picture whose brightest light is under a mid grey keeps white at 0.5 (that is
exposure's job).

## Curve

| Parameter | Values | Default |
| --- | --- | --- |
| `contrast` | −100 to 100: the slope at the pivot; +100 twice AgX's own, −100 half of it | 0 |
| `pivot` | −3 to 3 EV: the tone the curve turns around, in stops from a mid grey | 0 |
| `toe` | 0.5 to 10: how the shadows roll into black; higher bends later, harder | 2.65 |
| `shoulder` | 0.5 to 10: how the highlights roll into white; higher bends later, harder | 2.54 |
| `pivot_output` | −2 to 2 EV, advanced: where the pivot lands on the display, from where AgX puts it | 0 |
| `toe_start` | 0 to 100 %, advanced: how much of the way from the pivot to black stays straight | 0 |
| `shoulder_start` | 0 to 100 %, advanced: likewise from the pivot to white | 0 |
| `target_black` | 0 to 15 %, advanced: the darkest the display shows; above 0 a faded look | 0 |
| `target_white` | 20 to 100 %, advanced: the brightest the display shows | 100 |

## Look

| Parameter | Values | Default |
| --- | --- | --- |
| `saturation` | −100 to 100 %: −100 black and white, +100 twice the colour | 0 |
| `brightness` | −100 to 100: the picture as formed brighter or darker, black and white kept | 0 |
| `preserve_hue` | 0 to 100 %: how much of the scene's hue is kept where the curve shifts it (skies drifting to cyan, fire to yellow) | 0 |

The darkroom shows, in AgX's panel, the method Highlights reconstructs with; a click on it
opens that module.

```console
bayerz edit photo.ORF auto-range
bayerz edit photo.ORF set agx.contrast=30 agx.saturation=15
bayerz edit photo.ORF set agx.black=-7 agx.toe=1.8       # deeper, softer shadows
bayerz edit photo.ORF set agx.saturation=-100            # black and white
```
