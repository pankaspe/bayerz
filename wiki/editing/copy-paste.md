# Copy and paste an edit

Put all the edits of one photo on another, as a single change you can undo.

In the darkroom:

1. On the photo whose edit you like, press `Ctrl+Shift+C` (or **Copy edit** in the History tab). The
   tab then says "Copied: the edit of NAME".
2. On another photo, press `Ctrl+Shift+V` (or **Paste edit**).

The second photo takes the whole edit, with every module, every instance and its mask. This counts
as one change in its history ("Pasted from NAME"), so a single `Ctrl+Z` takes it back. You can paste
on as many photos as you like, for as long as the window stays open.

> [!NOTE]
> Pasting replaces the edit the photo had. If you want to carry over only a part, such as the white
> balance of a shoot, use a [preset](presets.md).

On the command line, this puts the edit of `other.ORF` (its current variant) on `photo.ORF`:

```console
bayerz edit photo.ORF paste other.ORF
```
