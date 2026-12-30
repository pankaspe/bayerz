# get

Print the values of a photo’s edit.

```console
bayerz get FILE [KEY...] [--variant NAME]
```

`get` prints every parameter of the edit, defaults included, as one `key = value` line each, in
pipeline order. You can give these lines back to `bayerz edit FILE set`.

You also see the modules that run even if the edit doesn't mention them: the highlights, the photo's
own white balance and exposure (with the camera's values, read from the RAW, until you change them),
capture sharpening and AgX. When white balance follows a preset, its temperature and tint are not
listed, because the preset sets its own light. Masks are printed as `mask INSTANCE = …` and
`named-mask NAME = …`, in the words that `edit` accepts.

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

Add a KEY to see only a parameter (`exposure:sky.ev`), an instance (`exposure:sky`) or a named mask
(`named-mask:sky`). With `--json`, each value has its own type.
