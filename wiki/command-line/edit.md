# edit

Change a photo’s edit, with its parameters, masks and instances. You can also paste another photo's
edit, undo and redo.

```console
bayerz edit FILE [--variant NAME] ACTION ...
```

The edit is kept in the photo’s sidecar, `FILE.bz`, which Bayerz creates when it is needed. The
command changes its current variant, or the one you name with `--variant NAME`.

| Option | What it does |
| --- | --- |
| `set KEY=VALUE...` | Sets parameters: `module.field` or `module:instance.field`. An instance the edit lacks is added. `KEY = VALUE` in three words, as `get` prints it, works too. A named instance takes a label shown in the darkroom in place of its name: `module:instance.label=WORDS` (1 to 32 characters of any script, accented letters too, but quotes and backslashes; empty takes it away); its key keeps the name. `module:*.enabled=false` (or `true`) switches every instance of a module that can be, as one change. |
| `remove INSTANCE...` | Takes out `module:instance`, or a module’s unnamed one (a module that runs once goes back to its defaults). `remove named-mask:NAME` deletes a named mask no instance uses. |
| `reset INSTANCE...` | Puts an instance’s values back to its module’s defaults; it stays where it is, on or off, with its mask. The picture’s own white balance and exposure go back to the camera’s. |
| `off INSTANCE... / on INSTANCE...` | Switches instances off (they keep their values and do nothing) or back on. Always on: the demosaic, AgX, and the picture's own white balance and exposure (`white_balance`, `exposure`). Hot pixels, highlights and capture sharpening are on until switched off (`off hot_pixels`, `off highlights`, `off capture_sharpening`); denoise is off until switched on (`on denoise`). |
| `mask INSTANCE [PART...] [SETTING...]` | Gives an instance a mask (ranges, shapes, named masks), replacing the one it had; adds the instance when needed, and says so. See Masks. |
| `named-mask NAME [PART...] [SETTING...]` | Defines a mask any instance may use (no opacity). |
| `rename-mask NAME TO` | Renames a named mask; the instances using it follow. |
| `delete-mask NAME` | Takes out a named mask; each instance using it first gets a copy of its own (`NAME_2`, `NAME_3`…), so the picture does not change. |
| `detach INSTANCE NAME` | Gives an instance a copy of named mask NAME of its own (`NAME_2`…) in place of NAME: the picture does not change, and later changes to NAME no longer reach it. |
| `retouch add SPOT` / `retouch remove N` | Covers something small (sensor dust, a twig, a trail in the sky) with the picture from nearby, or takes spot N (from 1, as `get` lists them) away. SPOT is a shape then its settings: `circle X Y R`, or `path X Y [in DX DY] [out DX DY] X Y ...` (a closed path through three points or more); then `from DX DY` (where its picture comes from; left out, the best place nearby is read from the RAW file), `soft S` (how far it fades out, 0.002 of the longer side by default), `heal` (the default) or `clone`, `opacity O`. Positions are fractions of the picture as the sensor records it, before it is turned upright, its lens corrected and cropped (`bayerz info` prints the orientation): dust lies at the same place on every photo of a shoot. See [Retouch](../modules/retouch.md). |
| `pick-white [INSTANCE] X Y [W H]` | Balances the picture for the light of something that should be neutral: the area of the upright picture at X Y, W wide and H high (fractions; a point by default), read from the RAW file and taken as grey. Sets the temperature and tint of INSTANCE (`white_balance` by default), which makes it custom. |
| `auto-range` | Sets AgX’s white and black to hold the picture’s light: developed at half size with its edit so far and read, its brightest light (but for a few highlights) lands near white and its darkest (but for a few shadows) near black. With `--json`, the range found. |
| `paste OTHER` | The edit becomes the one of picture OTHER (its current variant; unedited when it has no sidecar), all of it, as one change: the darkroom’s `Ctrl+Shift+C` and `Ctrl+Shift+V`. |
| `undo [N]` | Takes back the last N changes (1 by default). |
| `redo [N]` | Brings back what was undone. A new change drops what is left to redo. |

```console
bayerz edit photo.ORF set exposure.ev=0.5
bayerz edit photo.ORF mask exposure:shadows add luminance 0 0 25 35 feather 20
bayerz edit photo.ORF set exposure:shadows.ev=0.8
bayerz edit photo.ORF undo 2
bayerz edit photo.ORF remove exposure:shadows
bayerz edit photo.ORF reset white_balance
bayerz edit photo.ORF paste other.ORF
bayerz edit photo.ORF retouch add circle 0.42 0.31 0.004
bayerz edit photo.ORF retouch remove 1
```

Each change is one entry in the history. All the changes of one command are saved together, or not
at all.
