# Exposure

Brightens or darkens the light before tone mapping, in stops.

**Key** `exposure` · repeatable · the first always on · further ones switchable and masked

| Parameter | Values | Default |
| --- | --- | --- |
| `ev` | −10 to 10 EV: +1 doubles the light, −1 halves it | the camera's (first), 0 (others) |

The first exposure (`exposure`, the unnamed instance) is the picture's own exposure, and it
is always there: no switch, no mask. It starts from the camera's own exposure, the
brightening its maker gives every picture (the file's BaselineExposure, +0.37 EV for the
OM-1), so the slider shows +0.37 on an unedited OM-1 photo and ↺ (or `edit reset exposure`)
brings it back there. `exposure.ev=1` means the picture at +1 EV, whatever the camera. Because
it works on the scene's light, before AgX, a brighter exposure rolls off into the highlights
instead of clipping.

`bayerz get` shows the camera's value while the edit leaves it alone (it reads the RAW for it,
a quarter of a second).

```console
bayerz edit photo.ORF set exposure.ev=0.5
bayerz render photo.ORF -o bright.jpg --ev 1      # try, not saved
```

## Local exposure

More instances, each with a mask, dodge and burn parts of the picture; each adds its stops to
the first one's:

```console
bayerz edit photo.ORF mask exposure:sky add gradient 0.5 0.6 0.5 0.2
bayerz edit photo.ORF set exposure:sky.ev=-1
bayerz edit photo.ORF mask exposure:face add ellipse 0.45 0.35 0.08 0.11 soft 0.8
bayerz edit photo.ORF set exposure:face.ev=0.5
```

In the darkroom: **+ Exposure with a mask** under the exposures. See [Masks](../editing/masks.md).
