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

## AgX tone mapping constants — `src/kernels/agx.zig`

- **What:** the numbers of the analytic form of AgX: the inset and outset matrices (about
  Rec.2020), the 6th-degree polynomial that stands for AgX's sigmoid, and the exposure range
  (10 stops below and 6.5 above an 18 % grey: −12.47393 to 4.026069 EV).
- **From:** AgX, by Troy Sobotka, as published in its analytic approximation, e.g. in the
  `AgXToneMapping` of three.js (MIT licence). The values were typed from that published form;
  no code was copied. The tests check what can be checked of them: both matrices keep white
  white (rows sum to 1), the exposure range is exactly log2(0.18) − 10 to + 6.5, the
  polynomial runs from 0 to 1.
- **Not included:** the OpenColorIO configuration or LUTs that Blender ships, or any look
  (punchy, golden…). This is the default look only; it is an approximation of the LUT form.
- **Terms:** AgX is published under the MIT licence; three.js too.
