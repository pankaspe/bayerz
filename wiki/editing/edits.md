# Edits and sidecars

Where your edits are kept, how to name and repeat a module, how to switch things off, and how to try
a change without saving it.

Bayerz never changes your RAW files. The edit of `photo.ORF` is kept in `photo.ORF.bz`, its sidecar,
a short text file next to the photo that you can copy, back up or delete. If you delete it, the
photo goes back to its default look. The darkroom and the command line use the same file.

## Instances

A photo is developed by [modules](../modules/overview.md), always in the same order. Some of them,
such as the demosaic and AgX, run only once. Others can be repeated, such as white balance and
exposure, and each copy is called an instance. You give it a name after a colon. `exposure` without
a name is the photo's own: it is always there, runs first and has no mask. `exposure:sky` and
`exposure:face` are two more, each with its own [mask](masks.md). Added instances run in the order
in which you added them.

## Keys

To name a parameter, write the module, the instance if there is one, and the field: `exposure.ev`,
`exposure:sky.ev`. `bayerz modules --schema` lists all the fields with their ranges and defaults.

```console
bayerz edit photo.ORF set exposure.ev=0.5 exposure:sky.ev=-0.7
bayerz get photo.ORF
highlights.method = reconstruct
white_balance.preset = as_shot
…
exposure.ev = 0.5
mask exposure:sky = add luminance 60 70 100 100 intersect hue 200 220 270 290 feather 20
exposure:sky.ev = -0.7
…
```

You can paste what `get` prints straight into `edit … set`, because `KEY = VALUE` in three words
works just like `KEY=VALUE`.

## Switching off and resetting

`bayerz edit photo.ORF off exposure:sky` switches an instance off. It keeps its settings but has no
effect until you write `on exposure:sky`. In the darkroom, use the switch in the module's header.

Some modules can't be switched off. The demosaic and AgX are needed to form any picture, and the
photo's own white balance and exposure (`white_balance`, `exposure`) are always on; in the darkroom
their switch is locked. Hot pixels, highlights and capture sharpening are on until you switch them
off.

`bayerz edit photo.ORF reset exposure:sky` puts the values of an instance back to their defaults,
and leaves its mask and its on or off state alone (in the darkroom, ↺ in the header). `reset
exposure` and `reset white_balance` go back to the camera's values. To remove an instance
altogether, use `remove exposure:sky`.

## Every change is kept

Every change is saved at once and added to the [history](history.md) with its time. The changes of
one command are saved all together or not at all. In the darkroom, a drag counts as one change and
is saved when you let go.

You can also edit the sidecar by hand. Bayerz notices and records what you changed in the history,
so you can undo it like anything else. The format is described in [The
sidecar](../file-formats/sidecar.md).

## Trying without saving

`render`, `preview`, `analyze` and `compare` take `--set KEY=VALUE` (and `--ev`) to try a change
just once, without writing the sidecar. With `--no-sidecar` they ignore it completely.
