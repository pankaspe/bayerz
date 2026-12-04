# Highlights

Gives blown highlights a likely colour instead of a pink cast.

**Key** `highlights` · runs once · always on · no mask

When the sensor saturates, the centre of a light or a white sky used to turn pink: one colour
of the mosaic stopped while the others went on. Each saturated point is rebuilt from the
neighbouring colours that did not saturate, with a colour correction measured once on the
whole photo: a burnt sky becomes a creamy white, the sun against the light a warm white, and
lit strands of hair lose their pink fringes.

| Parameter | Values | Default |
| --- | --- | --- |
| `method` | `reconstruct`: rebuilt from the colours that did not clip; `clip`: a plain neutral white, no detail | `reconstruct` |

```console
bayerz edit photo.ORF set highlights.method=clip
```

It runs first, on the sensor's data, before the demosaic.
