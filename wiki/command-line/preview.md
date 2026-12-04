# preview

Develop a small picture of a RAW file, quickly.

```console
bayerz preview FILE... -o OUT [OPTIONS]
```

`render` with a longest side of 1568 pixels by default (`--size N` for another) and JPEG quality 85. At half the photo’s size or less, each 2 × 2 cell of the sensor becomes one pixel instead of going through the full demosaic: far quicker, and as sharp as the size can show.

Every option of `render` works the same way.

```console
bayerz preview photo.ORF -o look.jpg
look.jpg: jpeg, 1176 × 1568, 8-bit, 106186 bytes (gpu: AMD Radeon RX 6650 XT (RADV NAVI23)), edit from photo.ORF.bz (default)
```
