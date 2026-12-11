# render

Develop RAW files to PNG, TIFF or JPEG: one, or a whole folder.

```console
bayerz render FILE... -o OUT [OPTIONS]
```

Develops the picture the camera meant (its crop), with the photo’s edit: white balance as shot, demosaic, camera colour to linear Rec. 2020, the edit’s modules, AgX tone mapping to sRGB. PNG files are marked sRGB.

| Option | What it does |
| --- | --- |
| `-o OUT` | The file to write, or a directory (or a path ending in `/`) for several pictures. The format follows the extension: `.png`, `.tif`/`.tiff`, `.jpg`/`.jpeg`. |
| `--format png\|tiff\|jpeg` | The format, when the extension should not decide it. |
| `--depth 8\|16` | Bits per channel: 16 by default for TIFF, 8 otherwise. JPEG is always 8. |
| `--quality 1-100` | JPEG quality, 90 by default. |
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
```

## Many files at once

With several files, or when `-o` is a directory, each picture goes into it under its own name with the format’s extension (JPEG unless `--format` says otherwise), each with its own sidecar. Files are read, developed and written side by side, as many at once as the machine allows: the first line says how many.

```console
bayerz render ~/Pictures/trip/*.ORF -o ~/Pictures/trip/jpeg/
```

A file that fails does not stop the others. Ctrl-C stops starting new files, keeps the finished ones (each written whole or not at all) and lists the rest; a second Ctrl-C ends at once. The exit code is 1 if any file failed.

> [!NOTE]
> The graphics card and the processor give the same picture to within one 8-bit step, not the same bytes.
