# modules

List the processing modules and their parameters.

```console
bayerz modules [--schema]
```

The modules in the order the pipeline runs them: name, section, whether it can repeat, whether it takes a mask.

```console
highlights  base  once        no masks  always on   Gives clipped highlights a likely colour instead of a pink cast
demosaic    base  once        no masks  always on   Turns the sensor’s colour mosaic into full colour pixels
exposure    base  repeatable  masks     switchable  Brightens or darkens the light before tone mapping, in stops
agx         base  once        no masks  always on   Forms the picture from the scene’s light and fits it to the display
```

| Option | What it does |
| --- | --- |
| `--schema` | Adds every parameter: type, range or choices, unit, default, and the key `edit set` takes. With `--json` the schema is always complete. |
