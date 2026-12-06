# modules

List the processing modules and their parameters.

```console
bayerz modules [--schema]
```

The modules in the order the pipeline runs them: name, section, whether it can repeat, whether it takes a mask, and how it is there: *always on* (the base of every picture), *first always* (the first instance is the picture's own, with no switch and no mask; further ones switch), *on, switch* (it runs until switched off).

```console
highlights          base           once       no masks on, switch   Gives clipped highlights a likely colour instead of a pink cast
demosaic            base           once       no masks always on    Turns the sensor's colour mosaic into full colour pixels
white_balance       base           repeatable masks    first always Makes neutral what was neutral under the light of the scene: …
capture_sharpening  base           once       masks    on, switch   Undoes the softness the lens and the sensor give every picture, …
exposure            base           repeatable masks    first always Brightens or darkens the light before tone mapping, in stops
agx                 tone           once       no masks always on    Forms the picture from the scene's light and fits it to the display: …
```

| Option | What it does |
| --- | --- |
| `--schema` | Adds every parameter: type, range or choices, unit, default, and the key `edit set` takes. With `--json` the schema is always complete. |
