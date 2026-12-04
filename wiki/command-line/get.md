# get

Show the values of a photo’s edit.

```console
bayerz get FILE [KEY...] [--variant NAME]
```

Prints every parameter of the edit, defaults included, one `key = value` line each in pipeline order: what `bayerz edit FILE set` takes back. Masks are `mask INSTANCE = …` and `named-mask NAME = …` lines, in the words `edit` takes.

```console
bayerz get photo.ORF
named-mask sky = add luminance 60 70 100 100 intersect hue 200 220 270 290
highlights.method = reconstruct
exposure.ev = 0.5
mask exposure:sky = add mask sky feather 20
exposure:sky.ev = -0.7
```

A KEY narrows it: a parameter (`exposure:sky.ev`), an instance (`exposure:sky`) or a named mask (`named-mask:sky`). With `--json`, values come typed.
