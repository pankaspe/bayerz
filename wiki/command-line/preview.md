# preview

Quickly develop a small picture from a RAW file.

```console
bayerz preview FILE... -o OUT [OPTIONS]
```

`preview` works like `render`, but the longest side is 1568 pixels by default (use `--size N` to
change it) and the JPEG quality is 85. When the picture is half the photo’s size or smaller, each 2
× 2 cell of the sensor becomes one pixel, without the full demosaic. This is much faster, and just
as sharp at that size.

All the options of `render` work here too.

```console
bayerz preview photo.ORF -o look.jpg
look.jpg: jpeg, 1176 × 1568, 8-bit, 106186 bytes (gpu: AMD Radeon RX 6650 XT (RADV NAVI23)), edit from photo.ORF.bz (default)
```
