# info

Show what a RAW file says about itself.

```console
bayerz info FILE [--structure]
```

Camera, owner (artist, copyright), lens, exposure, white balance as shot, where the photo was taken (when the camera recorded it) and the maker note’s values.

```console
Camera         OM Digital Solutions OM-1
Lens           OLYMPUS M.12-100mm F4.0
Exposure       1/2000 s, f/5.6, ISO 200, +0.7 EV, 25 mm
White balance  manual; as shot: red ×2.195, blue ×1.844
Orientation    rotated 270° CW
Image area     5184 × 3888 at (12, 12)
Previews       JPEG 3200 × 2400, 1025512 bytes at 0xcc00
```

A photo with a position adds a line such as `Location       41.18962° N, 73.90039° W, 120.1 m`; with `--json` it is the `location` object (decimal degrees, and the degrees, minutes and seconds as stored).

| Option | What it does |
| --- | --- |
| `--structure` | Lists every directory (IFD) and entry of the file with its offset, and the anomalies found (loops, broken links). A tool to inspect a file, not to judge its safety. |
