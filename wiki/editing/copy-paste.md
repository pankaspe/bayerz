# Copy and paste an edit

One photo's whole edit put on another, as one change you can undo.

In the darkroom:

1. On the photo whose edit you like, press `Ctrl+Shift+C` (or **Copy edit** in the History
   tab). The History tab then says "Copied: the edit of NAME".
2. On another photo, press `Ctrl+Shift+V` (or **Paste edit**).

The photo's edit becomes the one copied, all of it: every module, every instance and its
mask. It is one change of its history ("Pasted from NAME"), so `Ctrl+Z` takes it back in one
go. The copy lives while the window is open; you can paste it on as many photos as you like.

> [!NOTE]
> A paste replaces the edit, it does not merge it. To carry over only part of an edit, such as
> the white balance of a shoot, use a [preset](presets.md).

On the command line, the edit of `other.ORF` (its current variant) onto `photo.ORF`:

```console
bayerz edit photo.ORF paste other.ORF
```
