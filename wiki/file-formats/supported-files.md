# Supported files

The RAW files Bayerz reads and the pictures it writes.

## Read

| Format | Cameras | Notes |
| --- | --- | --- |
| ORF | OM System and Olympus | Tested every day on the OM-1; every sample identical to LibRaw’s on 1 030 real files. Also the OM-3, OM-5, OM-5 Mark II, E-M1 Mark II, E-M5 Mark II, E-M10, E-P5 and the old E-1, E-10, E-20, High Res files included (identical to LibRaw’s on one sample each) |
| RW2 | Panasonic Lumix | GH1, GF1, GH2, GH3, GH4, GH5, GH5S, GH5 Mark II, G9, and the current GH6, GH7 and G9 Mark II (High Res included), and the bodies of their years; the full-frame S1, S1R and S5 too: Panasonic's raw formats 4 to 8 at 12 and 14 bits; every sample identical to LibRaw's on 27 files. The crop of the aspect ratio set in the camera is kept, the lens distortion the camera records is undone, and dead sites (stored as zero) are filled from their neighbours |
| ARW | Sony | 98 models tried, from the A100 (2006) to the A1 II, FX2 and A9 III, the RX and ZV cameras and the R1's SR2: compressed (lossy), uncompressed and lossless; every sample identical to LibRaw's on 171 files. The aspect ratio set in the camera is kept and the lens distortion the camera records is undone. The smaller **lossless files (M and S)** are read too, on seven bodies tried ([Small raws](#small-raws)). Not read yet: the A7 V's new compressed files, the F828's SRF |
| CR2 | Canon | EOS bodies from the 20D and 350D to the 5D Mark IV and 1D X Mark II, the EOS M to M6, and the PowerShot G, S and SX that write CR2: every sample identical to LibRaw's, on the files of each model in [Supported cameras](supported-cameras.md). The aspect ratio set in the camera and Highlight Tone Priority are followed. The lens corrections the camera made are made too, on the compacts from the G16 and S120 on ([Lens](../modules/lens.md)). The smaller **sRAW and mRAW** are read too, from the 40D to the 5D Mark IV ([Small raws](#small-raws)). Not read yet: the raw dumps the CHDK firmware calls CR2 |
| CR3 | Canon | The EOS R bodies from the R and RP to the R5 Mark II and R6 Mark III, the 1D X Mark III, 90D, 250D and 850D, the EOS M50, M50 Mark II, M200 and M6 Mark II, the PowerShot G5 X Mark II, G7 X Mark III, SX70 HS and V1: RAW and C-RAW, whole sensor or 1.6 crop; every sample identical to LibRaw's on 110 files of 29 names. Highlight Tone Priority is followed. Of a Dual Pixel RAW the ordinary picture is developed. The lens corrections the camera made are made too ([Lens](../modules/lens.md)). A file shot in HDR PQ has no JPEG inside to look at before it is developed. The file of a whole RAW burst was not tried |
| NEF, NRW | Nikon | 86 models tried: the D series from the D1H to the D6, the 1 series, the Z bodies, and the Coolpix that write RAW: packed, lossless and lossy, at 12 and 14 bits; the values read are the ones LibRaw reads, on the files of each model in [Supported cameras](supported-cameras.md). The lens distortion a Z body records is undone. The **small raw** of the D4S and D810 is read too ([Small raws](#small-raws)). Not read: [**High Efficiency**](#nikon-high-efficiency), whose compression is covered by patents, the D1X, and the E5700, whose sensor has other colours than red, green and blue |
| PEF | Pentax | The *ist D, DL and DS, the K series from the K100D to the K-1 Mark II, K-3 Mark III and KF, the 645D and 645Z, and Samsung's GX-1L: compressed, packed and plain, at 12 and 14 bits; every sample identical to LibRaw's. Highlight Correction is followed. Of a Pixel Shift file the first frame is developed, and Bayerz says so. The lens is not named, and its distortion is not corrected. The K-3 Mark III Monochrome opens as a grey photo |
| SRW | Samsung | The NX bodies from the NX10 to the NX1 and NX500, the Galaxy NX, NX mini, EX1, EX2F and WB2000, at 12 and 14 bits, with and without loss; every sample identical to LibRaw's, or to Adobe's converter on the EX2F. Smart Range is followed. The distortion of the lens is not corrected |
| RWL, RAW | Leica, Panasonic | Panasonic's formats under another name: the Digilux 3, the D-Lux from the 3 to the 7, the V-Lux 4, 5 and Typ 114, the C and C-Lux, and Panasonic's own LX1 and FZ8; every sample identical to LibRaw's |
| RAF | Fujifilm | The X bodies with an X-Trans sensor, from the X-Pro1, X-E1 and X100S to the X-T50, X-E5 and X100VI, the X20, X30, X70, XQ1 and XQ2; and those with a Bayer sensor: the GFX from the 50S to the 100RF, the X-A series, X-T100 and X-T200, XF10, X100 (the first), X10, X-S1, XF1, and the FinePix F, HS, S and SL that write RAF: uncompressed, lossless and lossy compressed, at 12, 14 and 16 bits; every sample identical to LibRaw's, on the files of each model in [Supported cameras](supported-cameras.md). The camera's dynamic range at 200 or 400 % is followed: the photo opens as bright as its JPEG, with more in the highlights. The lens distortion and the darker corners the camera records are undone. The EXR bodies, X10, X-S1 and XF1 hold two frames: the first is developed. Every module works on X-Trans photos too, with a [demosaic of our own](../notes/x-trans.md). Not read: the Super CCD sensors (S2 Pro to S5 Pro, S5000 to S9600, S100FS) |
| DNG | Any camera, phone or converter writing Bayer, X-Trans, monochrome or linear DNG | The file's opcodes are made: bad pixels, gain maps, tables and curves when it is read; its distortion, vignetting and lens shading by the [Lens](../modules/lens.md) row (DJI's drones, phones). A white stated above the value where the photosites really stop is lowered to it, so burnt highlights stay white. A **linear DNG** holds pixels already demosaiced (Apple's ProRAW, Samsung's Expert RAW, Adobe's converter): what works on the sensor's mosaic (hot pixels, raw denoise, lateral chromatic aberration) is not used on it, and says so. The brightening a phone's DNG asks for area by area (its *profile gain table*) is not followed: such a photo opens darker and flatter than on the phone. Not read yet: DNGs compressed as **JPEG XL** (some recent phones write them), as lossy JPEG or in floating point, and those of colour sensors without a colour matrix |

Bayerz also reads what the camera made a file from: High Res, Live ND/GND, HDR, focus
stacking, and the bracket or burst a frame belongs to (see [info](../command-line/info.md));
the darkroom shows it on the photo's tab and in its Info tab.

Other RAW formats (Hasselblad 3FR, Sigma X3F…) are not
read yet. A file Bayerz cannot read is refused with a message saying why (exit code 4), never
half developed. In the darkroom its tab names the camera and offers to
[report it](../darkroom/opening-photos.md#a-camera-not-supported-yet). The cameras tried one by one
are in [Supported cameras](supported-cameras.md).

Every RAW is read by `bayerz-decode`, a small separate program locked down by the kernel: it
can read that one file and hand back the pixels, nothing else. So is a camera's own JPEG,
when a [Colour grading](../modules/colour-grading.md#match) is matched to the camera: the
helper reads it (or the preview inside the RAW) at an eighth of its size, baseline JPEGs
only.

Finished pictures are shown in the [Library](../library/overview.md#pictures-that-are-not-raw) and in the image viewer, not
developed. They too are read by `bayerz-decode`.

| Format | Read | Refused |
|---|---|---|
| **JPEG** (`.jpg`, `.jpeg`) | Baseline and progressive, 8 bits, grey or colour | CMYK, 12-bit, arithmetic-coded |
| **PNG** (`.png`) | Every kind, 1 to 16 bits, interlaced too | None |
| **TIFF** (`.tif`, `.tiff`) | Grey, RGB or with a palette, 1 to 32 bits, floating point too; plain, LZW, ZIP, PackBits or JPEG; the first page | CMYK, Lab, a sensor's data, rarer compressions |
| **WebP** (`.webp`) | Lossy and lossless; an animation's first frame | None |

What is see-through is laid on white. A file of more than 134 million pixels is refused.

### Small raws

Canon's **sRAW and mRAW**, Sony's lossless **M and S** and Nikon's **small raw** hold fewer, finished pixels: the camera
has already mixed the colours of its photosites, multiplied them for its own white balance, and stored the colour of
every two or four pixels once. Bayerz undoes that white balance, so white balance, its presets and
the colours work as on the full-size photo, and the exposure is the same. What works on the sensor's mosaic is not
used on them, and says so: hot pixels, raw denoise, lateral chromatic aberration, capture sharpening's auto radius.
The camera's choice cannot be taken back: burnt highlights hold less than in the full-size file.

### Nikon High Efficiency

The *High Efficiency* and *High Efficiency★* files of the Z 8, Z 9, Z f, Z6III, Z5II and Z50II are not read. Their
compression, TicoRAW by intoPIX, is covered by patents, and Bayerz leaves it out until it is clear that a free program
may include it. On those cameras choose *Lossless compression* for the RAW, which opens in full. Files already taken in
High Efficiency can be converted to DNG with Adobe's free DNG Converter.

## Write

| Format | Depth | Notes |
| --- | --- | --- |
| JPEG | 8 bit | `--quality 1-100` (90 by default); ICC profile embedded; RGB or CMYK |
| TIFF | 8 or 16 bit | `--depth 16` for more room to edit elsewhere; ICC profile embedded; RGB or CMYK |
| PNG | 8 or 16 bit | Marked sRGB, or the ICC profile of another space |
| WebP | 8 bit | Lossless, or with a quality (lossy, colour at half the size); ICC profile embedded; 16383 pixels a side at most |

Pictures are in sRGB unless `render --profile` names another space (Display P3, Adobe RGB, ProPhoto, Rec. 2020, CMYK for print, or an ICC profile file: see [render](../command-line/render.md#output-colour-spaces)). `render` picks the format from the file’s extension, or `--format`.
A picture is written whole or not at all: an interrupted export never leaves half a file.

## Bayerz’s own files

| File | Where | What |
| --- | --- | --- |
| `photo.ORF.bz` | Beside the photo | The [sidecar](sidecar.md): the edit, its history, snapshots and variants |
| `NAME.bzp` | Bayerz’s presets folder | A [preset](../editing/presets.md) |
| `settings.zon` | `~/.config/bayerz` | The darkroom’s [settings](settings.md) |
