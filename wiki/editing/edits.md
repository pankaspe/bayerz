# Edits and sidecars

How changes are kept: the sidecar, instances, keys, switching off and trying without saving.

Bayerz never changes your RAW file. The edit of `photo.ORF` lives in `photo.ORF.bz`, its
sidecar: a short text file you can copy, back up or delete. Delete it and the photo is back
to its default look. The darkroom and the command line read and write the same sidecar.

## Instances

A photo is developed by [modules](../modules/overview.md), always in the same order. Some run
once, such as the demosaic and AgX. Others can repeat: white balance and exposure. Each copy
is an instance, with a name of your choice after a colon: `exposure` is the unnamed one, the
picture's own (always there, first, with no mask), and `exposure:sky` and `exposure:face`
are two more, each with its own [mask](masks.md). Further instances of a module run in the
order they were added.

## Keys

A parameter is named by its module, an optional instance and the field: `exposure.ev`,
`exposure:sky.ev`. `bayerz modules --schema` lists every field with its range and default.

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

What `get` prints can be pasted back into `edit … set`: `KEY = VALUE` as three words works as
well as `KEY=VALUE`.

## Switching off and resetting

`bayerz edit photo.ORF off exposure:sky` switches an instance off: it keeps its settings and
does nothing until `on exposure:sky` (in the darkroom, the switch in the module's header).
The demosaic and AgX form every picture and are always on, and so are the picture's own
white balance and exposure (`white_balance`, `exposure`); in the darkroom their switch is
locked on. Hot pixels, highlights and capture sharpening are on until switched off.

`bayerz edit photo.ORF reset exposure:sky` puts an instance's values back to their defaults,
keeping it on or off and keeping its mask (in the darkroom, ↺ in the header); `reset
exposure` and `reset white_balance` go back to the camera's.
`remove exposure:sky` takes an instance out altogether.

## Every change is kept

Each change is one entry of the [history](history.md), with its time, and is saved at once.
All the changes of one command are saved together, or not at all; a drag in the darkroom is
one change, saved when you let go.

You may edit the sidecar by hand: Bayerz notices, records your hand edit in the history, and
it can be undone like any other change. Its format is described in
[The sidecar](../file-formats/sidecar.md).

## Trying without saving

`render`, `preview`, `analyze` and `compare` take `--set KEY=VALUE` (and `--ev`) to try a
change for one run, without writing the sidecar. `--no-sidecar` ignores it entirely.
