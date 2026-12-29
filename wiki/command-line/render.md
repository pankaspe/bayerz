# render

Develop RAW files to PNG, TIFF, JPEG or WebP: one, or a whole folder.

```console
bayerz render FILE... -o OUT [OPTIONS]
```

Develops the picture the camera meant (its crop), with the photo’s edit: white balance as shot, demosaic, camera colour to linear Rec. 2020, the edit’s modules, AgX tone mapping to the output colour space (sRGB unless `--profile` names another). Every file says which space it is in: an ICC profile embedded in TIFF, JPEG and WebP, and in PNG for spaces other than sRGB (PNG marks sRGB with its own chunk).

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

The tone mapping ends in the space chosen: its colours are encoded straight into it, and only the colours that space cannot hold are clipped. sRGB is what the web and most screens expect: keep it for anything shared. Display P3 suits recent phones, tablets and Macs. Adobe RGB is what many print shops take. ProPhoto and Rec. 2020 are wide spaces for keeping a 16-bit TIFF to edit further; in 8 bits they show steps in smooth skies.

| Name | Space | Curve |
| --- | --- | --- |
| `srgb` | sRGB (IEC 61966-2-1) | sRGB |
| `display-p3` | Display P3 | sRGB |
| `adobe-rgb` | Adobe RGB (1998) compatible | power 2.2 (563/256) |
| `prophoto` | ProPhoto RGB (ROMM) | power 1.8, straight near black |
| `rec2020` | ITU-R BT.2020 | BT.2020 |

The built-in profiles are Bayerz’s own (ICC version 4, free to use). A profile file may describe an RGB space with three primaries and a curve per channel (version 2 or 4), or be made of lookup tables (lut8, lut16, lutAtoB/BtoA), RGB or CMYK; grey, multi-ink, input and link profiles are refused with the reason.

### CMYK for print

`--profile cmyk` writes CMYK for a generic coated offset press: Bayerz’s own model, its paper and inks at the aims of ISO 12647-2 for coated paper, at most 300 % of ink, grey replaced by black as a medium GCR does. It is a sensible default when a print shop asks for “CMYK” without a profile; when it gives you its own profile, use that file instead (`--profile shop.icc`): the picture then goes through that profile. Either way:

- only TIFF (8 or 16 bits) and JPEG hold CMYK; PNG and WebP are refused;
- the picture goes through the profile’s **perceptual** table with **black point compensation**: the photo’s deepest black lands on the darkest the press prints, and colours the press cannot print are moved toward the nearest it can, keeping their hue;
- the profile is embedded (about 0.5 MB for Bayerz’s own), so the print shop and other programs read the file right;
- the darkroom still shows sRGB: what the print will look like (paper white, lighter blacks) is not previewed yet.

Bayerz’s generic profile is not FOGRA39 and does not claim to match it; it is free to use (CC0).

## Metadata

What the RAW says about itself goes into the picture written: camera, serial number, owner (artist and copyright, when the camera has them), lens, date taken, exposure time, aperture, ISO, exposure bias, focal length, program, metering, flash and white balance. The software is written as `Bayerz` and its version, the orientation as upright (the picture is already turned), and the colour space as sRGB or, for any other profile, uncalibrated (the embedded profile says the rest). JPEG carries it in an EXIF segment, PNG in an `eXIf` chunk, WebP in an `EXIF` one, TIFF in its own tags.

Where the photo was taken is left out unless `--gps` is given: a photo shared with its position tells where you were. `--no-metadata` writes nothing of this at all.

```console
bayerz render photo.ORF -o photo.jpg                # camera, lens, date, exposure; no position
bayerz render photo.ORF -o map.jpg --gps            # the position too
bayerz render photo.ORF -o bare.png --no-metadata   # nothing
```

## Many files at once

With several files, or when `-o` is a directory, each picture goes into it under its own name with the format’s extension (JPEG unless `--format` says otherwise), each with its own sidecar. Files are read, developed and written side by side, as many at once as the machine allows: the first line says how many.

```console
bayerz render ~/Pictures/trip/*.ORF -o ~/Pictures/trip/jpeg/
```

A file that fails does not stop the others. Ctrl-C stops starting new files, keeps the finished ones (each written whole or not at all) and lists the rest; a second Ctrl-C ends at once. The exit code is 1 if any file failed.

> [!NOTE]
> The graphics card and the processor give the same picture to within one 8-bit step, not the same bytes.
