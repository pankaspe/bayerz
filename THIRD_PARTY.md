# Third-party data

Bayerz contains no third-party code. It does contain some third-party **data**, listed here
with where it comes from and under what terms.

## Camera colour matrices — `src/raw/cameras.zon`

- **What:** per camera model, the colour matrices (XYZ → camera) for the calibration
  illuminants, the DNG `ColorMatrix1` and `ColorMatrix2` values. Nothing else: no forward
  matrices or other parts of the converter's profiles, and no per-unit camera calibration.
- **From:** DNG files written by **Adobe DNG Converter** from RAW files taken by the author.
  The `source` field of each entry names the converter's version (today:
  `Adobe DNG Converter 19.0 (Windows)`, run under Wine). The values are extracted by
  `zig build camera-entry -- FILE.dng`; nothing is typed by hand.
- **Not included:** any Adobe code, program or file. The DNGs are made locally and never
  committed.
- **Terms:** Adobe states no licence for these values. They are numeric calibration data,
  the same values that dcraw, LibRaw, RawTherapee and darktable have distributed for years.
  An entry will be removed if its rights holder asks.
- **Way out:** a calibration of our own (a colour target shot with the camera) would
  replace an entry with data that is entirely ours.

| Camera | Source |
|---|---|
| OM Digital Solutions OM-1 | Adobe DNG Converter 19.0 (Windows) |
