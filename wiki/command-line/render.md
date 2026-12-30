# render

Develop RAW files to PNG, TIFF, JPEG or WebP, one at a time or a whole folder.

```console
bayerz render FILE... -o OUT [OPTIONS]
```

Bayerz develops the picture with the camera's crop and the photo’s edit. It starts from the white
balance as shot, goes through the demosaic, converts the camera's colours to linear Rec. 2020, runs
the edit’s modules and ends with AgX, which fits the tones to the output colour space (sRGB unless
you choose another with `--profile`). Every file says which space it is in. TIFF, JPEG and WebP
contain an ICC profile, and so does PNG for spaces other than sRGB (for sRGB it has its own chunk).

| Option | What it does |
| --- | --- |
| `-o OUT` | The file to write, or a directory (or a path ending in `/`) for several pictures. The format follows the extension: `.png`, `.tif`/`.tiff`, `.jpg`/`.jpeg`. |
| `--format png\|tiff\|jpeg` | The format, when the extension should not decide it. |
| `--depth 8\|16` | Bits per channel: 16 by default for TIFF, and for PNG in `prophoto` or `rec2020`; 8 otherwise. JPEG and WebP are always 8 (in those wide spaces a note says it may band). |
| `--quality 1-100` | JPEG quality, 90 by default, and WebP quality: without it a WebP is lossless. |
| `--profile NAME\|FILE` | The colour space written, sRGB by default: `srgb`, `display-p3`, `adobe-rgb` (compatible with Adobe RGB (1998)), `prophoto` (ROMM RGB) or `rec2020`, each with Bayerz’s own profile embedded; `cmyk` (a generic coated press, TIFF or JPEG); or an ICC profile file, embedded as it is: an RGB space made of a matrix and curves (most display and working-space profiles), or an RGB or CMYK profile made of lookup tables (a print shop’s). See [Output colour spaces](#output-colour-spaces). |
| `--export-preset NAME` | Size, format, quality, bits, colour space, sharpening and metadata from an export preset, as the darkroom’s [export window](../darkroom/export.md) has them: `web`, `instagram`, `full`, `print`, or one saved in the window (by its name). An option given beside it wins, and `-o`’s extension wins over the preset’s format. Where the window would use Settings’ colour profile, sRGB is used unless `--profile` says otherwise. |
| `--gps` | Keeps where the photo was taken (its GPS position), left out by default. See [Metadata](#metadata). |
| `--no-metadata` | Writes none of the RAW's metadata, not even Bayerz's name. |
| `--size N` | The longest side, in pixels (never larger than the picture). Each pixel is the mean of the area it covers. |
| `--sharpen-for screen\|print[:low\|standard\|high]` | Sharpens the result at its own size, after `--size`: `screen` with a radius of half a pixel, `print` of one pixel and stronger; `standard` unless said. See [Sharpen](../modules/sharpen.md). |
| `--region X,Y,W,H` | Develops only that part of the upright picture (of the cropped one, when the edit has a crop): the same pixels it has in the whole one. |
| `--ev STOPS` | The picture's exposure in stops (-10 to 10; without it, the camera's own: +0.37 on the OM-1), for this run only. The same as `--set exposure.ev=STOPS`. |
| `--set KEY=VALUE` | Sets a parameter for this run only, over the sidecar’s edit; may repeat. `exposure:sky.ev=-0.5` adds an instance. |
| `--edit SIDECAR` | Uses another sidecar instead of the one next to the file. |
| `--no-sidecar` | Ignores the sidecar: the default look. |
| `--variant NAME` | Uses that variant of the edit instead of the current one. |
| `--backend auto\|gpu\|cpu` | Where the picture is developed. `auto` (the default) uses the graphics card when there is a suitable one, and the processor when there is not or when the card fails. |
| `--device N` | The N-th graphics device Vulkan lists, instead of the best one. |
| `--jobs N` | Several files only: how many are read at once. |
| `--memory-limit SIZE` | Several files only: the memory the batch may use, such as `4G`. Half the free memory by default. |

## Examples

```console
bayerz render photo.ORF -o photo.jpg
bayerz render photo.ORF -o photo.tif --depth 16
bayerz render photo.ORF -o small.jpg --size 2000 --quality 85
bayerz render photo.ORF -o web.jpg --size 2000 --sharpen-for screen
bayerz render photo.ORF -o insta.jpg --export-preset instagram
bayerz render photo.ORF -o detail.png --region 1000,1500,800,600
bayerz render photo.ORF -o bright.jpg --ev 1 --no-sidecar
bayerz render photo.ORF -o print.tif --profile adobe-rgb
bayerz render photo.ORF -o archive.tif --profile prophoto --depth 16
bayerz render photo.ORF -o screen.jpg --profile ~/my-display.icc
bayerz render photo.ORF -o press.tif --profile cmyk --depth 8
bayerz render photo.ORF -o press.tif --profile ~/PrintShop_Coated.icc
```

## Output colour spaces

AgX works directly in the space you choose, so only the colours that space can't hold are clipped.
Which one to use depends on where the picture is going:

- **sRGB** is what the web and most screens expect. Use it for anything you share.
- **Display P3** suits recent phones, tablets and Macs.
- **Adobe RGB** is accepted by many print shops.
- **ProPhoto** and **Rec. 2020** are wide spaces, for a 16-bit TIFF that you want to edit further.
  In 8 bits they show steps in smooth skies.

| Name | Space | Curve |
| --- | --- | --- |
| `srgb` | sRGB (IEC 61966-2-1) | sRGB |
| `display-p3` | Display P3 | sRGB |
| `adobe-rgb` | Adobe RGB (1998) compatible | power 2.2 (563/256) |
| `prophoto` | ProPhoto RGB (ROMM) | power 1.8, straight near black |
| `rec2020` | ITU-R BT.2020 | BT.2020 |

The built-in profiles are made by Bayerz (ICC version 4, free to use). A profile file of your own
can describe an RGB space with three primaries and a curve per channel (version 2 or 4), or be made
of lookup tables (lut8, lut16, lutAtoB/BtoA), RGB or CMYK. Grey, multi-ink, input and link profiles
are refused, with the reason.

### CMYK for print

`--profile cmyk` writes CMYK for a generic offset press on coated paper. It uses Bayerz’s own model,
with paper and inks at the aims of ISO 12647-2 for coated paper, at most 300 % of ink, and grey
replaced by black as a medium GCR does. It is a sensible choice when a print shop asks for “CMYK”
without giving you a profile. If they do give you one, use that file (`--profile shop.icc`) and the
picture is converted with it. In both cases:

- only TIFF (8 or 16 bits) and JPEG can hold CMYK, while PNG and WebP are refused;
- the picture goes through the profile’s **perceptual** table with **black point compensation**. The
  deepest black of the photo becomes the darkest the press can print, and colours it can't print
  move to the nearest one it can, keeping their hue;
- the profile is embedded (about 0.5 MB for Bayerz’s own), so that the print shop and other programs
  read the file correctly;
- the darkroom still shows sRGB. You can't yet preview what the print will look like, with the white
  of the paper and its lighter blacks.

Bayerz’s generic profile is not FOGRA39 and doesn't claim to match it. It is free to use (CC0).

## Metadata

The picture keeps the information from the RAW: camera, serial number, owner (artist and copyright,
when the camera has them), lens, date taken, exposure time, aperture, ISO, exposure bias, focal
length, program, metering, flash and white balance. The software is written as `Bayerz` with its
version, and the orientation as upright, because the picture is already turned. The colour space is
written as sRGB or, for any other profile, as uncalibrated, and the embedded profile gives the
details. JPEG stores all this in an EXIF segment, PNG in an `eXIf` chunk, WebP in an `EXIF` one and
TIFF in its own tags.

The place where you took the photo is left out unless you add `--gps`, because anyone who receives
the photo could see where you were. With `--no-metadata` nothing at all is written.

```console
bayerz render photo.ORF -o photo.jpg                # camera, lens, date, exposure; no position
bayerz render photo.ORF -o map.jpg --gps            # the position too
bayerz render photo.ORF -o bare.png --no-metadata   # nothing
```

## Many files at once

If you give several files, or if `-o` is a directory, each picture is written there under its own
name with the extension of the format (JPEG unless `--format` says otherwise), and each uses its own
sidecar. Bayerz works on as many files at once as the computer allows, and the first line tells you
how many.

```console
bayerz render ~/Pictures/trip/*.ORF -o ~/Pictures/trip/jpeg/
```

If a file fails, the others continue. Press Ctrl-C to stop: no new files are started, the finished
ones are kept (always whole), and the rest are listed. Press it again to quit at once. The exit code
is 1 if any file failed.

> [!NOTE]
> The graphics card and the processor give the same picture to within one 8-bit step, so the files
> may not be identical byte for byte.
