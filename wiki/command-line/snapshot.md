# snapshot

List, pin, name or unpin snapshots of a photo’s edit, or make a variant of one.

```console
bayerz snapshot FILE [list | pin [STEP] | rename N [NAME] | unpin N | variant N NAME] [--variant VARIANT]
```

A snapshot is a point of a variant’s history pinned: the edit as it was there, kept whatever
the history becomes. The darkroom can show one as “before”. See
[History and snapshots](../editing/history.md).

| Action | What it does |
| --- | --- |
| `list` | The default: the current variant’s snapshots (or `--variant VARIANT`’s), numbered from 1, each with the step it was pinned at (0: the start) and the change made there. |
| `pin [STEP]` | Pins the edit as it is now, or as it was after STEP changes. |
| `rename N [NAME]` | Names snapshot N (1 to 32 characters of any script, accented letters too, but `"` and `\`; quote it for spaces); without NAME, takes its name away. |
| `unpin N` | Lets snapshot N go. |
| `variant N NAME` | Makes a variant NAME of snapshot N (with the history up to it, when its point is still there) and makes it current. |

A variant holds 16 snapshots at most.

```console
bayerz snapshot photo.ORF pin
photo.ORF.bz (default): pinned snapshot 1
bayerz snapshot photo.ORF rename 1 "first look"
photo.ORF.bz (default): snapshot 1 is "first look"
bayerz snapshot photo.ORF
 1  "first look", step 2, after white_balance.preset=cloudy  (2 instances)
```
