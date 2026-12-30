# Working with files

Renaming, copying, moving and deleting photos without losing their edits.

**Right click** a photo to open its menu. If the photo isn't selected, it gets selected first; if
several are, the menu acts on all of them:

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

The menu of a folder has **Open folder**, **Show in the file manager**, **Copy path**, **Rename…**
and **Move to the trash** (see [Folders](folders.md#folders)). Right click an empty space for **New
folder…**.

Whatever you do to a photo, **its edit goes with it**: the sidecar (`NAME.ORF.bz`) is renamed,
copied, moved or deleted together with the photo. The [JPEG of the same
shot](overview.md#a-raw-and-its-jpeg) follows its RAW too, and when you rename, copy or move them,
either both go or neither does. No other file is involved, so an `.xmp` made by another program
stays where it is. If the photo is open in a tab, the tab is closed first, except for a copy.

**Renaming.** `F2` asks for the new name. The extension stays the same, whether or not you type it.
If the folder already has a file with that name, Bayerz refuses it and changes nothing.

**Copying and moving.** You choose the folder in your desktop's own dialog. The photos are then
copied in the background, one after another, while you keep working. The bar under the grid shows
the progress ("Copying 3 of 12"), and **Stop** ends the job after the current photo. When it is
over, a line tells you how many photos were copied, how many were already there, and how many
couldn't be copied and why.

- **Nothing is ever overwritten.** If the folder already has a photo with that name, both are left
  as they are.
- **Every copy is checked.** After writing it, Bayerz reads it back and compares it with the
  original byte for byte; if it differs, the copy is deleted and counted as failed. Copies keep the
  date of the original.
- **Moving** within the same disk is just a rename, and takes no time. Moving to another disk makes
  a checked copy first, and only then deletes the original.

**The trash.** `Delete` puts the selected photos in your desktop's trash, the same one your file
manager uses, and you can restore them from there. Photos on your home disk go to your home's trash,
and those on an external disk to that disk's own (`.Trash-1000`, at its top level), as file managers
do. If a disk can't have a trash, Bayerz tells you and leaves the photo alone.

**Deleting permanently.** `Shift+Delete` deletes the photos and their edits for good, after asking
you to confirm. `Cancel` is preselected, so pressing `Enter` keeps the photos. If JPEGs of the same
shots are going too, it says how many.
