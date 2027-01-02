# Third-party data

Bayerz contains no third-party code. It does contain some third-party **data**, listed here
with where it comes from and under what terms.

## Camera colour matrices — `src/raw/cameras.zon`

- **What:** per camera model, the colour matrices (XYZ → camera) for the calibration
  illuminants, the DNG `ColorMatrix1` and `ColorMatrix2` values, and the default exposure
  (`BaselineExposure`). Nothing else: no forward matrices or other parts of the converter's
  profiles, and no per-unit camera calibration. The clipping level (`white`) is the DNG's
  `WhiteLevel`, except the OM-1's, measured by us on the author's files.
- **From:** DNG files written by **Adobe DNG Converter** from RAW files: the author's own
  (OM-1) and, for the other models, sample files from **raw.pixls.us**
  (<https://raw.pixls.us>), the community archive of RAW samples, and **RawDB**
  (<https://rawdb.dnglab.org>), dnglab's; only files released under CC0 1.0 (public domain) are
  taken from either. The samples are never committed.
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
| OM Digital Solutions OM-3, OM-5, OM-5 Mark II | Adobe DNG Converter 19.0 (Windows) |
| Olympus E-M1 Mark II, E-M5 Mark II, E-M10, E-P5 | Adobe DNG Converter 19.0 (Windows) |
| Olympus E-1, E-10, E-20 | Adobe DNG Converter 19.0 (Windows) |
| Olympus PEN-F, E-M, E-P, E-PL, E-PM and E-3 to E-620, OM System OM-1 Mark II and PEN (37 more models) | Adobe DNG Converter 19.0 (Windows); E-M5 and OM-1 Mark II white measured |
| Panasonic DMC-G, GF, GM, GX and DC-G, GF, GX (21 more models) | Adobe DNG Converter 19.0 (Windows); levels under ISO 200 by changing the samples' ISO |
| Panasonic DMC-GH1, GF1, GH2, GH3, GH4, GX7, LX7 | Adobe DNG Converter 19.0 (Windows); GH1 white measured |
| Panasonic DC-GH5, GH5S, GH5M2, G9, G9M2, GH6, GH7 | Adobe DNG Converter 19.0 (Windows); GH5M2 white measured, GH5S's left out |
| Panasonic DC-S1, S1R, S5 | Adobe DNG Converter 19.0 (Windows); S1 white measured |
| Panasonic S bodies after the S5 and S1H, compacts DMC-LX, FZ, TZ, FX, CM, DC-LX, FZ, TZ, L10 (31 models) | Adobe DNG Converter 19.0 (Windows); levels under ISO 200 by changing the samples' ISO; FZ28, and TZ200 at ISO 100, white measured |
| Panasonic DMC-LX2, LX3, LX5, FZ200, L1 | As the Leica D-LUX 3, D-LUX 4, D-LUX 5, V-LUX 4 and Digilux 3, the same cameras; checked with Adobe DNG Converter 19.0 (Windows); L1 and Digilux 3 white measured on the Leica's file |
| Sony DSLR, SLT, NEX, ILCE, ILCA, ILME, ZV, DSC-RX, DSC-HX, DSC-R1, UMC-R10C (98 models) | Adobe DNG Converter 19.0 (Windows); white by the file's layout, in code |
| Canon EOS, EOS M and PowerShot writing CR2 (71 models) | Adobe DNG Converter 19.0 (Windows); white per class of ISO read from its DNGs; EOS 40D white measured; 1D Mark II and S90 without a sample of their own |
| Canon EOS R, EOS, EOS M and PowerShot writing CR3 (26 models) | Adobe DNG Converter 19.0 (Windows); 90D, M200, M50 Mark II, R100 and V1 white by that of a body with the same sensor |
| Nikon D, 1, Z and Coolpix writing NEF or NRW (89 models) | Adobe DNG Converter 19.0 (Windows); borders by sensor size from its DNGs; D700, D1H, D2X, D2Xs, A1000, P950, P1000 and P1100 white by the files; 1 S1, V1 and V2 white as the J1's; D1, 1 S2 and P340 without a sample of their own |
| Pentax *ist, K, 645 writing PEF (30 models) | Adobe DNG Converter 19.0 (Windows); borders by sensor size from its DNGs; *ist DL2 and K-m without a sample of their own |
| Samsung NX, EX and WB writing SRW, GX-1L and GX-1S (24 models) | Adobe DNG Converter 19.0 (Windows); borders, and the colour pattern of six models, by sensor size from its DNGs; GX-1S, NX100 and NX300M without a sample of their own |
| Leica D-LUX, V-LUX, C, C-Lux and Digilux 3 (12 models), Panasonic DMC-LX1 and DMC-FZ8 | Adobe DNG Converter 19.0 (Windows) |
| Fujifilm bodies with an X-Trans sensor (37 models) | Adobe DNG Converter 19.0 (Windows); default exposure at the sensor's own sensitivity; white measured on the files |
| Fujifilm GFX, X-A, X-T100, X-T200, XF, X-S1, X10, X100 and FinePix writing RAF from a Bayer sensor (30 models) | Adobe DNG Converter 19.0 (Windows); default exposure without the stops its DNGs add for the camera's dynamic range; white measured on the S1, X-A, X-T, XF10 and GFX files, or by a body with the same sensor |

## Fujifilm's RAF and its compression — `src/raw/Raf.zig`, `src/raw/fuji.zig`, `src/raw/fuji_codec.zig`

- **What:** where the parts of the file are and what its records and tags mean, how the samples are packed, and how the
  compressed data is laid out and predicted, with its constants.
- **From:** ExifTool by Phil Harvey (`FujiFilm.pm`) for the records and tags, and the decoder of LibRaw, by Alexey
  Danilchenko, read to learn the format. The meaning of the lens tables was worked out against Adobe's DNGs and the
  cameras' JPEGs. Facts about a file format, no code was copied.

## Names of lenses — `src/raw/lens_names.zig`

- **What:** which lens a number stands for, in the files of Pentax, Ricoh GR and Samsung NX cameras: 249 and 17 numbers with the
  names of their lenses. Numbers that several lenses share are left out.
- **From:** the lists of ExifTool by Phil Harvey (`Pentax.pm`, `Samsung.pm`), collected over the years by its users. ExifTool is
  free software, under the same terms as Perl (GPL or Artistic License). Only numbers and names were taken, no code.
- The places and the key of Samsung's distortion fields were learnt there too; what their numbers mean was worked out against
  Adobe's DNGs and the cameras' JPEGs.

## The photographs the X-Trans demosaic was fitted on — `src/kernels/xtrans.bin`

- **What:** a table of weights, made by `zig build xtrans-fit` from 24 photographs of high-resolution cameras, made smaller.
  No picture is in it.
- **From:** raw.pixls.us, whose files are CC0 1.0 (public domain):
  - `EOS R50 - RAW (3_2) cbc0.CR3`
  - `EOS R50 V - RAW (3_2) 955f.CR3`
  - `EOS R5 - 3_2 d52f.CR3`
  - `EOS R5 Mark II - RAW (3_2) d6e6.CR3`
  - `7177 Fujifilm - GFX100 II - 16bit 16bit compressed (4:3).RAF`
  - `Fujifilm - GFX100RF - 14bit compressed (4:3).RAF`
  - `Fujifilm - GFX100RF - 16bit compressed (4:3).RAF`
  - `Fujifilm - GFX100S - 16bit 16bit compressed (4:3).RAF`
  - `7776 Fujifilm - GFX100S II - 14bit compressed (4:3).RAF`
  - `Fujifilm - GFX 50R - 14bit 14bit compressed (3:2).raf`
  - `Fujifilm - GFX 50S - 14bit 14bit compressed (3:2).RAF`
  - `Fujifilm - GFX50S II - 14bit 14bit compressed (4:3).RAF`
  - `M10-R 16bit compressed _3_2_ 7853.DNG`
  - `Q2 14bit 14bit uncompressed _3_2_ 3204.DNG`
  - `SL2 14bit uncompressed _3_2_ 7872.DNG`
  - `Z 7_2 14bit 14bit compressed _Lossless_ _3_2 4213.NEF`
  - `Z 7 12bit 12bit compressed _3_2 2788.NEF`
  - `Z 8 8bit 8bit compressed _3_2 6617.NEF`
  - `ILCE-7CR 14bit 14bit uncompressed _3_2 7031.ARW`
  - `ILCE-7RM3A 14bit 14bit uncompressed _3_2 5075.ARW`
  - `ILCE-7RM3 14bit 14bit uncompressed _3_2 3251.ARW`
  - `ILCE-7RM4A 14bit 14bit uncompressed _3_2 4825.ARW`
  - `ILCE-7RM4 14bit 14bit uncompressed _3_2 3481.ARW`
  - `ILCE-7RM5 14bit 14bit compressed _3_2 6239.ARW`

## Canon's CR3 and its compression — `src/raw/Cr3.zig`, `src/raw/crx.zig`

- **What:** the boxes of the file, the layout of the compressed data, how its codes, predictions, steps and wavelet work, and
  their constants (the six quantizer steps; the run lengths, those of JPEG-LS).
- **From:** the description by Laurent Clévy (<https://github.com/lclevy/canon_cr3>) and the decoder of LibRaw, by Alexey
  Danilchenko, read to learn the format; the places in Canon's colour tables from ExifTool (`Canon.pm`). Facts about a file
  format, no code was copied.

## Nikon's cipher table — `src/raw/nikon.zig`

- **What:** the 256 bytes that turn the number of shots into the key of the D50's white balance, and how they are used.
- **From:** ExifTool by Phil Harvey (`Nikon.pm`), which credits those who worked it out; facts about a file format, no
  code was copied.

## Vulkan registry — `src/gpu/vk.zig`, `src/gpu/tests/layout.zon`

- **What:** the Vulkan API description (`vk.xml`, Vulkan-Headers tag `v1.4.363`) is read by
  `tools/vk_gen.zig`, which writes the bindings; the sizes and offsets in `layout.zon` were
  made by compiling a generated C program against the official `vulkan_core.h` of the same
  tag. The registry and the headers are not in the repository; only what the generator wrote.
- **From:** the Khronos Group, <https://github.com/KhronosGroup/Vulkan-Headers>.
- **Terms:** `vk.xml` is licensed Apache-2.0 OR MIT (stated in its header). No code of the
  headers or of any binding library was copied.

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

## Oklab — `src/kernels/mask.zig`, `src/kernels/colour_equalizer.zig`, `src/kernels/colour_grading.zig`, `src/ui/ranges.zig`

- **What:** the two matrices of the Oklab perceptual colour space (linear light to cone
  responses, `M1`; their cube roots to L, a, b, `M2`), with the cube root between them. The
  masks read hue and chroma with them, the colour equalizer changes hue, chroma and
  brightness in their L, chroma, hue form (and goes back through their inverses, worked out
  by the program), the mask bars draw their hue scale from them.
- **From:** Björn Ottosson, "A perceptual color space for image processing" (2020),
  <https://bottosson.github.io/posts/oklab/>. The values were typed from that post; no code
  was copied. `M1` is applied after Rec.2020 to XYZ (both D65), as the post's XYZ form allows.
- **Terms:** the post places Oklab and its reference code in the public domain.

## Coated offset aims — `src/core/press.zig`

- **What:** nine CIELAB colours (D50, 2°) of the generic press Bayerz models for `--profile
  cmyk`: the paper (95, 0, −2), the solids cyan (55, −37, −50), magenta (48, 74, −3), yellow
  (89, −5, 93), black (16, 0, 0), the overprints red (47, 68, 48), green (50, −65, 27), blue
  (24, 22, −46), and a three-colour black (23, 0, 0); a mid-tone dot gain of 14 % for C, M, Y
  and 17 % for K.
- **From:** the aims ISO 12647-2 states for coated paper (white backing), as rounded figures
  widely published in printing guides; the dot gains are typical of coated offset. These are
  measurements of a printing condition (facts), typed in. No characterization data set
  (FOGRA, IDEAlliance) and no ICC profile of anyone was used or copied: the model between
  these points, the separation and the profile are Bayerz's own. The profile is not FOGRA39 and
  does not claim to match it.
- **Terms:** facts are not subject to copyright; the profile Bayerz writes is CC0.

## Colour temperature and standard lights — `src/core/color.zig`

- **What:** the coefficients of Krystek's rational approximation of the black-body locus in
  CIE 1960 uv (1000 K to 15000 K); the CIE daylight locus formula; the chromaticities of CIE
  illuminants A (incandescent) and F2 (cool white fluorescent). Used for white balance:
  temperature and tint, and the presets of files that carry none of their own.
- **From:** M. Krystek, "An algorithm to calculate correlated colour temperature", *Color
  Research & Application* 10 (1985); CIE 15:2004 *Colorimetry* (daylight locus, A, F2). Typed
  from the published values; the tests check them against the standard illuminants (A on the
  black body at 2856 K, D50 and D65 at their temperatures).
- **Terms:** published scientific constants; no code was copied.

## JPEG example tables — `src/codec/jpeg_tables.zig`

- **What:** the two example quantization tables and the four example Huffman tables of baseline
  JPEG (ITU-T T.81, Annex K), and the zigzag order. The tables are the starting point every
  JPEG encoder scales or replaces; with the standard Huffman tables off (the default makes
  tables for the image) they are what the file carries.
- **From:** read out of a JPEG file made by libjpeg at quality 50, where the quantization
  tables are the unscaled ones, with a script; the Huffman tables are the same ones every
  libjpeg file carries. No code was copied. The quality scaling is the published formula.
- **Terms:** the tables are published in the standard and are in every JPEG file; no licence
  is stated for them.

## VP8's constants — `src/codec/vp8_tables.zig`

- **What:** the tables of the lossy WebP bitstream: the quantizer's steps, the probabilities coefficients start from, those of
  their being changed, and those of the 4 × 4 prediction modes. Every reader has the same ones.
- **From:** the text of RFC 6386 (IETF, 2011), read with a script. The encoder is our own, written from the RFC's description of
  how a frame is decoded; no code was copied.
- **Terms:** constants of a published format; the RFC's own code is under a BSD licence. Google grants everyone a royalty-free
  licence on its patents for implementations of VP8, which ends for whoever sues over them (WebM Bitstream Specification
  License, webmproject.org/license/bitstream; RFC 6386, section 20.27, says the same of its own code).

## sRGB chromaticities in PNG — `src/codec/png.zig`

- **What:** the `gAMA` (45455) and `cHRM` values the PNG specification gives next to an `sRGB`
  chunk, for readers that know the one and not the other.
- **From:** the PNG specification (W3C), which lists them as the values to write with sRGB.
- **Terms:** published constants of a standard.

## IBM Plex Sans — `src/font/plex/`

- **What:** the font files `IBMPlexSans-Regular.ttf` and `IBMPlexSans-SemiBold.ttf`, version
  3.006, and their licence text (`OFL.txt`), the interface's font. Embedded in the programs
  that draw text (`bz_font.plex`).
- **From:** IBM, release `@ibm/plex-sans@1.3.6` of <https://github.com/IBM/plex>
  (`ibm-plex-sans.zip`, `fonts/complete/ttf/`). SHA-256: Regular
  `b47ebd72b5ce53b60f909033ff84d6fc12358cc147e2981f8c321ad3f36246b6`, SemiBold
  `c51119b25f4a296da2b66edf3201b9aa1735091ed7efc1fca0313346f3851a4d`.
- **Not changed:** the files are as IBM publishes them: never subset, renamed or otherwise
  modified, which the licence's Reserved Font Name ("Plex") would forbid under that name.
  Copyright © 2017 IBM Corp., with Reserved Font Name "Plex"; the copyright and licence also
  sit in each font's own name table.
- **Terms:** SIL Open Font License 1.1: the fonts may be used, embedded and redistributed with
  any software, the licence travelling with them; they may not be sold by themselves. The
  licence travels with `bayerz` twice: its text follows the GNU AGPL in `LICENSE`, the file
  every release archive carries (a test keeps it word for word equal to `OFL.txt`), and the
  program shows it (About → Licences).

## The settings' sample photo — `src/ui/sample/grignetta.png`

- **What:** a 480 × 360 picture shown in the darkroom's settings, embedded in `bayerz`.
- **From:** a photo by Bayerz's author, developed with Bayerz; no metadata in it.
- **Terms:** the author's own, distributed with Bayerz under its licence.
