# render

Develop RAW files to PNG, TIFF or JPEG: one, or a whole folder.

```console
bayerz render FILE... -o OUT [OPTIONS]
```

Develops the picture the camera meant (its crop), with the photo’s edit: white balance as shot, demosaic, camera colour to linear Rec. 2020, the edit’s modules, AgX tone mapping to the output colour space (sRGB unless `--profile` names another). Every file says which space it is in: an ICC profile embedded in TIFF and JPEG, and in PNG for spaces other than sRGB (PNG marks sRGB with its own chunk).

| Option | What it does |
| --- | --- |
| `-o OUT` | The file to write, or a directory (or a path ending in `/`) for several pictures. The format follows the extension: `.png`, `.tif`/`.tiff`, `.jpg`/`.jpeg`. |
| `--format png\|tiff\|jpeg` | The format, when the extension should not decide it. |
| `--depth 8\|16` | Bits per channel: 16 by default for TIFF, 8 otherwise. JPEG is always 8. |
| `--quality 1-100` | JPEG quality, 90 by default. |
| `--profile NAME\|FILE` | The colour space written, sRGB by default: `srgb`, `display-p3`, `adobe-rgb` (compatible with Adobe RGB (1998)), `prophoto` (ROMM RGB) or `rec2020`, each with Bayerz’s own profile embedded; or an ICC profile file of an RGB space made of a matrix and curves (most display and working-space profiles), embedded as it is. See [Output colour spaces](#output-colour-spaces). |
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
bayerz render photo.ORF -o detail.png --region 1000,1500,800,600
bayerz render photo.ORF -o bright.jpg --ev 1 --no-sidecar
bayerz render photo.ORF -o print.tif --profile adobe-rgb
bayerz render photo.ORF -o archive.tif --profile prophoto --depth 16
bayerz render photo.ORF -o screen.jpg --profile ~/my-display.icc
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

The built-in profiles are Bayerz’s own (ICC version 4, free to use). A profile file must describe an RGB space with three primaries and a curve per channel (version 2 or 4); profiles made of lookup tables, and CMYK, are not read yet and are refused with the reason.

## Metadata

What the RAW says about itself goes into the picture written: camera, serial number, owner (artist and copyright, when the camera has them), lens, date taken, exposure time, aperture, ISO, exposure bias, focal length, program, metering, flash and white balance. The software is written as `Bayerz` and its version, the orientation as upright (the picture is already turned), and the colour space as sRGB or, for any other profile, uncalibrated (the embedded profile says the rest). JPEG carries it in an EXIF segment, PNG in an `eXIf` chunk, TIFF in its own tags.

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
