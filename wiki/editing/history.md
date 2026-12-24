# History and snapshots

Undo and redo, going back to any change, and snapshots: points of the edit you keep.

![The History tab: Copy edit and Paste edit, the variants with default chosen, Before set to The photo unedited, and the changes with the latest on top, a black and white layer removed, its looks tried before, then changes to the white balance and a colour grading layer](../images/screens/history.webp "The History tab.")

## The history

Every change is an entry of the history: "Exposure +0.70 EV", "White balance · Light
Daylight", "Exposure · Back to the defaults". In the darkroom, the sidebar's **History** tab
lists them in words, the latest on top, down to the photo unedited.

- `Ctrl+Z` undoes the last change; `Ctrl+Shift+Z` or `Ctrl+Y` redoes it.
- A click on a change goes back to it, or forward again. The next change you make drops what
  came after.
- The pointer resting on a change shows the photo as it was there, with its name over it, before
  you go: move from row to row to compare, and away to have your edit back. Nothing is changed.
  The same goes for a snapshot, for another variant, and for the row the keys (`↑` `↓`) are on.
  With before and after shown, that point takes the place of "before". The crop stays the one of
  your edit now, and so does the histogram.

On the command line:

```console
bayerz edit photo.ORF undo        # the last change
bayerz edit photo.ORF undo 3      # the last three
bayerz edit photo.ORF redo
```

## Snapshots

A snapshot is a point of the history pinned, with a name if you like. It keeps the edit as it
was there, whatever the history becomes: undone and changed, the point is gone, the snapshot
stays. A variant holds up to 16.

In the darkroom, right click a change and choose **Pin as a snapshot**. Snapshots are listed
in the History tab; right click one to rename it, unpin it, compare with it, or start a new
variant from it.

```console
bayerz snapshot photo.ORF pin                 # the edit as it is now
bayerz snapshot photo.ORF pin 2               # as it was after 2 changes
bayerz snapshot photo.ORF rename 1 "first look"
bayerz snapshot photo.ORF
 1  "first look", step 2, after white_balance.preset=cloudy  (2 instances)
bayerz snapshot photo.ORF variant 1 natural   # a variant from snapshot 1
```

## What "before" shows

Before and after (`\`, `Y`) compare the photo with something. The History tab's **Before**
list chooses what: the photo unedited (the default), one of the snapshots, or another
[variant](variants.md). The choice lasts while the photo is open; it is not saved.
