# Exposure

Brightens or darkens the light before tone mapping, in stops.

**Key** `exposure` · repeatable · switchable · takes a mask

| Parameter | Values | Default |
| --- | --- | --- |
| `ev` | −10 to 10 EV: +1 doubles the light, −1 halves it | 0 |

The picture starts at the camera's default exposure (the file's own, +0.37 EV for the OM-1),
and `ev` is added to it. Because it works on the scene's light, before AgX, a brighter
exposure rolls off into the highlights instead of clipping.

```console
bayerz edit photo.ORF set exposure.ev=0.5
bayerz render photo.ORF -o bright.jpg --ev 1      # try, not saved
```

## Local exposure

More instances, each with a mask, dodge and burn parts of the picture:

```console
bayerz edit photo.ORF mask exposure:sky add gradient 0.5 0.6 0.5 0.2
bayerz edit photo.ORF set exposure:sky.ev=-1
bayerz edit photo.ORF mask exposure:face add ellipse 0.45 0.35 0.08 0.11 soft 0.8
bayerz edit photo.ORF set exposure:face.ev=0.5
```

See [Masks](../editing/masks.md).
