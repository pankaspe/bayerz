# AgX

Forms the picture from the scene's light and fits it to the display; contrast and saturation
on top.

**Key** `agx` · runs once · always on · no mask

AgX is the last module: it takes the light of the scene, however bright, and maps it to what
a screen or a print can show, with soft highlights and colours that turn towards white as they
brighten, as film did, instead of clipping into flat patches. Its own look is deliberately
flat and natural; contrast and saturation shape it.

| Parameter | Values | Default |
| --- | --- | --- |
| `contrast` | −100 to 100: contrast of the mid tones, black and white kept; +100 twice AgX's own slope, −100 half of it | 0 |
| `saturation` | −100 to 100 %: −100 black and white, +100 twice the colour | 0 |
| `pivot` | −3 to 3 EV, advanced: where contrast turns around, in stops from a mid grey | 0 |

```console
bayerz edit photo.ORF set agx.contrast=30 agx.saturation=15
bayerz edit photo.ORF set agx.saturation=-100     # black and white
```
