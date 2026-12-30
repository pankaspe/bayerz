# History and snapshots

Undo and redo, go back to any point of your work, and keep the points that matter as snapshots.

## The history

The history has an entry for every change you make, such as "Exposure +0.70 EV", "White balance ·
Light Daylight" or "Exposure · Back to the defaults". In the darkroom you find it in the sidebar's
**History** tab, with the latest change on top and the unedited photo at the bottom.

- `Ctrl+Z` undoes the last change, and `Ctrl+Shift+Z` or `Ctrl+Y` redoes it.
- Click a change to go back to it, or forward again. If you then make a new change, everything that
  came after that point is dropped.
- Rest the pointer on a change to see the photo as it was then, with the name of the change over it.
  You can move from row to row to compare, and when you move away your edit is back. Nothing is
  changed. This works for snapshots and other variants too, and for the row you reach with the keys
  (`↑` `↓`). If you are viewing before and after, that point takes the place of "before". The crop
  and the histogram stay those of your current edit.

On the command line:

```console
bayerz edit photo.ORF undo        # the last change
bayerz edit photo.ORF undo 3      # the last three
bayerz edit photo.ORF redo
```

## Snapshots

A snapshot pins a point of the history, with a name if you like. If you undo and take another
direction, that point disappears from the history, but the snapshot keeps the edit as it was. Each
variant can hold up to 16.

In the darkroom, right click a change and choose **Pin as a snapshot**. The snapshots are listed in
the History tab, where you can right click one to rename it, unpin it, compare with it, or start a
new variant from it.

```console
bayerz snapshot photo.ORF pin                 # the edit as it is now
bayerz snapshot photo.ORF pin 2               # as it was after 2 changes
bayerz snapshot photo.ORF rename 1 "first look"
bayerz snapshot photo.ORF
 1  "first look", step 2, after white_balance.preset=cloudy  (2 instances)
bayerz snapshot photo.ORF variant 1 natural   # a variant from snapshot 1
```

## What "before" shows

Before and after (`\`, `Y`) compare the current photo with a point you choose from the **Before**
list in the History tab. It can be the unedited photo (the default), one of the snapshots or another
[variant](variants.md). Your choice lasts while the photo is open and isn't saved.
