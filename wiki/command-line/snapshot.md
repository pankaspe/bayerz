# snapshot

List, pin, name or unpin the snapshots of a photo’s edit, or turn one into a variant.

```console
bayerz snapshot FILE [list | pin [STEP] | rename N [NAME] | unpin N | variant N NAME] [--variant VARIANT]
```

A snapshot pins a point in the history of a variant and keeps the edit as it was there, even if you
later undo or change it. The darkroom can show a snapshot as “before”. See [History and
snapshots](../editing/history.md).

| Action | What it does |
| --- | --- |
| `list` | The default: the current variant’s snapshots (or `--variant VARIANT`’s), numbered from 1, each with the step it was pinned at (0: the start) and the change made there. |
| `pin [STEP]` | Pins the edit as it is now, or as it was after STEP changes. |
| `rename N [NAME]` | Names snapshot N (1 to 32 characters of any script, accented letters too, but `"` and `\`; quote it for spaces); without NAME, takes its name away. |
| `unpin N` | Removes snapshot N. |
| `variant N NAME` | Makes a variant NAME of snapshot N (with the history up to it, when its point is still there) and makes it current. |

Each variant can hold up to 16 snapshots.

```console
bayerz snapshot photo.ORF pin
photo.ORF.bz (default): pinned snapshot 1
bayerz snapshot photo.ORF rename 1 "first look"
photo.ORF.bz (default): snapshot 1 is "first look"
bayerz snapshot photo.ORF
 1  "first look", step 2, after white_balance.preset=cloudy  (2 instances)
```
