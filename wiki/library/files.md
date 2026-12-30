# Working with files

Renaming, copying, moving and deleting photos, each with its edit.

A **right click** on a photo opens its menu (on a photo not selected, it selects it first; on
a selection, it acts on all of it):

| Item | Does |
|---|---|
| **Open** | Opens the photo, or every one selected, in tabs. |
| **Show in the file manager** | Opens its folder in your file manager with the photo selected. |
| **Copy path** | Puts the photo's full path on the clipboard (one line a photo). |
| **Export…** (`Ctrl+E`) | Exports the selection in the background: see [Exporting from the Library](../darkroom/export.md#exporting-from-the-library). |
| **Rename…** (`F2`) | Gives the photo a new name. |
| **Copy to folder…** | Copies the selection to a folder you choose. |
| **Move to folder…** | Moves the selection to a folder you choose. |
| **Move to the trash** (`Delete`) | Puts the selection in the trash. |
| **Delete permanently…** (`Shift+Delete`) | Deletes the selection for good, after asking. |

A folder's menu has **Open folder**, **Show in the file manager**, **Copy path**, **Rename…** and
**Move to the trash** (see [Folders](folders.md#folders)). The empty space has **New folder…**.

Whatever you do to a photo, its **edit goes with it**: the sidecar (`NAME.ORF.bz`) is renamed,
copied, moved or deleted together with the photo, so an edit never loses its photo. The
[JPEG of the same shot](overview.md#a-raw-and-its-jpeg) goes with its RAW too: renamed, copied or moved, both go or
neither does. Nothing else goes with it: an `.xmp` of another program stays a file of its own. A photo open in a tab is closed first (but for a copy).

**Renaming.** `F2` asks for the new name; the extension stays as it is (typing it again does no
harm). A name already taken in the folder is refused, and nothing changes.

**Copying and moving.** The desktop's own dialog asks for the folder. The photos are copied in
the background, one after another, while you keep working; the bar under the grid says how far
it is ("Copying 3 of 12") and **Stop** ends it after the photo in hand. Then a line says what
was done: how many copied, how many were already there, how many could not be done and why.

- **Nothing is ever overwritten**: a photo whose name is already in the folder is left as it
  is, the one in the folder too.
- **Each copy is checked**: written to the disk, then read back and compared with the original
  byte for byte; a copy that differs is deleted and counted as not done. The copy keeps the
  original's date.
- **Moving** on the same disk is a rename, at once. To another disk it is a checked copy, and
  only then is the original deleted.

**The trash.** `Delete` puts the selected photos in your desktop's trash, the same one your file
manager uses: they can be put back from there. A photo on the home disk goes to your home's
trash; one on an external disk to that disk's own trash (`.Trash-1000` at its top), as file
managers do. A disk that cannot hold a trash says so, and the photo stays.

**Deleting permanently.** `Shift+Delete` asks first (`Cancel` is chosen, so `Enter` keeps the
photos), then deletes the photos and their edits for good. When JPEGs of the same shots go too, it says how many.
