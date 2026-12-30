# dump

Save a RAW file’s sensor data, or the preview that the camera put in it, as a separate file.

```console
bayerz dump FILE -o OUT [--preview]
```

The sensor data is written as it was recorded, over the whole area of the sensor and without any
processing, as a 16-bit PGM (or a PPM for a linear DNG). Full scale is the smallest 2^k − 1 that
holds every sample.

| Option | What it does |
| --- | --- |
| `--preview` | Writes the largest JPEG the camera embedded instead, byte for byte. |

```console
bayerz dump photo.ORF -o sensor.pgm
bayerz dump photo.ORF -o camera.jpg --preview
```
