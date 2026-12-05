# Capture sharpening

Undoes the softness the lens and the sensor give every picture, without halos or sharpened
noise.

**Key** `capture_sharpening` · runs once · switchable · takes a mask · on until switched off

Every picture comes out of the camera a little soft: the lens, the sensor's anti-aliasing and
the demosaic each blur it slightly. Capture sharpening models that blur and takes it back
(deconvolution), only where the picture has detail, so flat areas such as a sky keep their
noise as it is.

| Parameter | Values | Default |
| --- | --- | --- |
| `amount` | 0 to 200 %: how much of the lost sharpness is given back (100 all the model says) | 100 |
| `radius` | 0.3 to 1.5 px: how soft the capture is (0.5 to 0.8 for most cameras) | 0.7 |
| `threshold` | 0 to 10, advanced: local contrast under which nothing is sharpened; 0 sharpens everything | 1 |

```console
bayerz edit photo.ORF off capture_sharpening       # without it
bayerz render photo.ORF -o test.jpg --set capture_sharpening.amount=150   # try, not saved
```

It costs about 37 ms per photo on the graphics card.
