# Presets

Save the adjustments of a photo under a name and use them on a whole shoot.

> [!TIP]
> To save and apply the values of a single module in the darkroom, see [Your
> presets](../darkroom/sidebar.md#your-presets).

A preset keeps the adjustments of a photo, with their masks, so that you can give them to other
photos. It can hold all of them or only those of some modules. When you apply it, each photo gets
one new entry in its history, which you can undo like any other.

```console
bayerz preset save dusk photo.ORF
bayerz preset apply dusk ~/Pictures/trip/*.ORF
bayerz preset list
bayerz preset show dusk
```

Applying a preset replaces the adjustments that have the same name and adds the others. The rest of
the photo's edit doesn't change. To keep only the adjustments of some modules when you save, use for
example `--modules exposure`.

Presets are files called `NAME.bzp`, in `~/.config/bayerz/presets`. You can send one to a friend,
who can apply it by its path: `bayerz preset apply ~/Downloads/dusk.bzp photo.ORF`. Bayerz checks a
preset that comes from elsewhere as carefully as it checks a sidecar.

> [!NOTE]
> Each photo's history keeps what the preset contained when you applied it. If you change or delete
> the preset later, those photos don't change.
