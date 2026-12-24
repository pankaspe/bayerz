# Presets

Save the adjustments of one photo under a name and give them to a whole shoot.

> [!TIP]
> For the values of a single module, saved and applied in the darkroom, see [Your presets](../darkroom/sidebar.md#your-presets).

A preset keeps the adjustments of a photo (all of them, or those of some modules) with their masks, so other photos can have them. Applying it to a photo is one change of its history: undo takes it back like any other.

```console
bayerz preset save dusk photo.ORF
bayerz preset apply dusk ~/Pictures/trip/*.ORF
bayerz preset list
bayerz preset show dusk
```

Applying a preset replaces the adjustments of the same name and adds the others; the rest of the photo’s edit stays as it was. `--modules exposure` keeps only the adjustments of those modules when saving.

Presets are files, `NAME.bzp`, in `~/.config/bayerz/presets`. Send one to a friend and they apply it by its path: `bayerz preset apply ~/Downloads/dusk.bzp photo.ORF`. Bayerz checks a preset from elsewhere as carefully as a sidecar.

> [!NOTE]
> The history of each photo keeps what the preset held when it was applied: changing or deleting the preset later does not change the photos it was given to.
