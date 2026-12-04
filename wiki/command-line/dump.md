# dump

Write a RAW file’s sensor data, or the preview the camera embedded, to a file.

```console
bayerz dump FILE -o OUT [--preview]
```

Writes the sensor’s samples as recorded, the whole sensor area with no processing, as a 16-bit PGM (PPM for a linear DNG). Full scale is the smallest 2^k − 1 that holds every sample.

| Option | What it does |
| --- | --- |
| `--preview` | Writes the largest JPEG the camera embedded instead, byte for byte. |

```console
bayerz dump photo.ORF -o sensor.pgm
bayerz dump photo.ORF -o camera.jpg --preview
```
