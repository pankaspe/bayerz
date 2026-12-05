# get

Show the values of a photo’s edit.

```console
bayerz get FILE [KEY...] [--variant NAME]
```

Prints every parameter of the edit, defaults included, one `key = value` line each in pipeline order: what `bayerz edit FILE set` takes back. What runs without the edit naming it shows too: the highlights, the picture's own white balance and exposure (the camera's, read from the RAW while the edit leaves it alone), capture sharpening and AgX. A white balance following a preset leaves out its temperature and tint (the preset's light is its own). Masks are `mask INSTANCE = …` and `named-mask NAME = …` lines, in the words `edit` takes.

```console
bayerz get photo.ORF
named-mask sky = add luminance 60 70 100 100 intersect hue 200 220 270 290
highlights.method = reconstruct
white_balance.preset = as_shot
white_balance.adaptation = 100
capture_sharpening.amount = 100
capture_sharpening.radius = 0.7
capture_sharpening.threshold = 1
exposure.ev = 0.5
mask exposure:sky = add mask sky feather 20
exposure:sky.ev = -0.7
agx.white = 6.5
…
```

A KEY narrows it: a parameter (`exposure:sky.ev`), an instance (`exposure:sky`) or a named mask (`named-mask:sky`). With `--json`, values come typed.
