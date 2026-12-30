# analyze

Measure the clipping and the tones of a developed photo.

```console
bayerz analyze FILE [--variant NAME] [--set KEY=VALUE]... [--no-sidecar] [--backend auto|gpu|cpu] [--device N]
```

It gives you four groups of figures:

- **Sensor**: the share of photosites at the white level, for each colour. That light is lost,
  whatever you do in the edit.
- **Picture**, developed with its edit: the pixels with a channel near white (highlights, over 98 %
  of the scale) or near black (shadows, under 2 %), and those with all three.
- **Capture**: the blur radius that capture sharpening measures from the photo, and how many sharp
  points of light it used. It says "not read" when there are too few, and then the Radius setting is
  used.
- **Lightness** (CIE L*, where 0 is black and 100 is white): the mean, the median, the levels that 1
  % of the pixels are below and above, and the share of pixels in each tenth.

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

`--json` also gives you the histograms of R, G, B and L*, with 256 bins each.
