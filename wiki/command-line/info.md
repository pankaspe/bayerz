# info

Show the information stored in a RAW file.

```console
bayerz info FILE [--structure]
```

You see the camera, the owner (artist and copyright), the lens, the exposure, the white balance as
shot, where the photo was taken if the camera recorded it, and the values from the maker note.

```console
Camera         OM Digital Solutions OM-1
Lens           OLYMPUS M.12-100mm F4.0
Exposure       1/2000 s, f/5.6, ISO 200, +0.7 EV, 25 mm
White balance  manual; as shot: red ×2.195, blue ×1.844
Orientation    rotated 270° CW
Image area     5184 × 3888 at (12, 12)
Previews       JPEG 3200 × 2400, 1025512 bytes at 0xcc00
```

If the camera made the photo from several exposures, or if it is one frame of a bracket or burst,
you also see the lines **Mode** and **Series**:

```console
Mode           Tripod High Res
Series         Exposure bracket, frame 6 of 7
```

These are the modes and series Bayerz recognises:

- **OM System and Olympus**: Tripod and Hand-held High Res, Live ND and Live GND (with their
  strength, e.g. `Live ND64 (6 EV)`), Live Composite and Live Time, the camera's HDR and focus
  stacking; brackets (exposure, white balance, flash, focus, ISO), sequential and SH1/SH2 bursts,
  Pro Capture.
- **Panasonic**: High Resolution mode, HDR, multiple exposure, bursts and brackets (exposure, focus,
  white balance, aperture).
- **Pentax**: Pixel Shift.
- **Fujifilm**: the two frames of the EXR bodies X10, X-S1 and XF1.

For Pixel Shift and the EXR bodies only the first frame is developed, and the line says so. With
`--json` you get all this in the `mode` object, for example
`"mode":{"series":{"kind":"bracket","varies":["exposure"],"shot":6,"of":7}}`.

If the photo has a position, there is also a line such as `Location       41.18962° N, 73.90039° W,
120.1 m`. With `--json` it is the `location` object, with decimal degrees and with the degrees,
minutes and seconds as they are stored.

| Option | What it does |
| --- | --- |
| `--structure` | Lists every directory (IFD) and entry of the file with its offset, and the anomalies found (loops, broken links). A tool to inspect a file, not to judge its safety. |
