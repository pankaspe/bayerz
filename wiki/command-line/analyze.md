# analyze

Measure clipping and tones of a photo as developed.

```console
bayerz analyze FILE [--variant NAME] [--set KEY=VALUE]... [--no-sidecar] [--backend auto|gpu|cpu] [--device N]
```

- The sensor: the share of photosites at the white level, per colour. That light is lost whatever the edit.
- The picture, developed with its edit: pixels with a channel near white (highlights, over 98 % of the scale) or near black (shadows, under 2 %), and those with all three.
- The capture: the blur radius capture sharpening reads from the photo, and from how many
  sharp points of light; "not read" when there are too few (Radius is used then).
- Lightness (CIE L*, 0 black, 100 white): mean, median, the levels 1 % of the pixels are under and over, and the share of pixels in each tenth.

```console
sensor:     0.16 % of photosites clipped (red 0.00 %, green 0.32 %, blue 0.01 %)
capture:    blur radius 0.88 px, read from 205 points
highlights: 0.00 % of pixels with a channel near white, 0.00 % all three
shadows:    50.1 % of pixels with a channel near black, 44.6 % all three
lightness:  L* mean 14.6, median 3.7; 1 % under 0.0, 1 % over 75.5
```

| Option | What it does |
| --- | --- |
| `--set KEY=VALUE` | Measures with a change, without saving it. |
| `--backend auto\|gpu\|cpu` | Where the picture is developed: the graphics card, the processor, or `auto` (the default). |
| `--device N` | The N-th graphics device Vulkan lists, instead of the best one. |

`--json` adds the histograms of R, G, B and L*, 256 bins each.
