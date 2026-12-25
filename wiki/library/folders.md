# Folders and disks

The folders the Library knows, the index it keeps of them, and disks that come and go.

## Folders

The folders you add to **Folders** are the ones the Library knows, with every folder inside
them: your photo folder on the internal disk, the external disk you keep your archive on. The
**Folders** tab shows each one, with a pin after its name, and how many RAW photos it holds.

The tab is a **tree**: a chevron before a folder opens it on the folders inside it, each
with its photos counted (those in the folders below included; no number when there is none).
The folders with photos come from the index, so on a disk that is not
connected they can be opened too, greyed. When the grid shows a folder, the folders holding it
open by themselves and its row is lit; with one of them closed, the row in sight that holds it
is lit instead. **Only pinned folders**, under the tree, lists the folders you added alone, as
a short list; it is kept in the settings.

With a row of the tree chosen (click it, or move to it with the arrows), the keys move in the
tree: `↑` `↓` the row above or below, `Home` `End` the first or last, `→` opens a folder (and
then goes into it), `←` closes it (or goes to the folder holding it), `Enter` shows it in the
grid.

- **Adding a folder.** **Add a folder…** at the end of the tab asks for one. You can also go to
  a folder in the grid (**Open folder…** above the grid shows any folder) and press **Add to
  Folders**. A folder inside one already added is already part of it.
- **Removing a folder.** Right click it in the tab, **Remove from Folders**. Its photos leave
  the index; the files themselves are not touched.
- **Showing a folder.** Click it (not its chevron): the grid shows its photos.
- **Making a folder.** Right click the one it goes in, **New folder…**; or, for one inside the
  folder shown, right click the empty space of the grid or press `Ctrl+Shift+N`.
- **Renaming a folder.** Right click it, **Rename…** (`F2` on one chosen in the grid). The photos
  in it that are open in tabs are closed first. One added to Folders stays there, by its new name.
- **Putting a folder in the trash.** Right click it, **Move to the trash** (`Delete` on one chosen
  in the grid). When something is in it, Bayerz says what (photos, other files, folders) and asks
  first; all of it goes, and can be put back from your desktop's trash. A folder is never deleted
  permanently from here, and one added to Folders has to be removed from Folders first.

A folder with photos waiting to be exported is neither renamed nor put in the trash until they
are done.

From the command line, `bayerz darkroom --place FOLDER` adds a folder to Folders and opens
the Library on it.

## The index

When a folder is added to Folders, and each time Bayerz starts, the Library reads what each RAW photo
says about itself: when it was taken, the camera and lens, ISO, focal length, aperture and
shutter, and the camera's modes (High Res, Live ND, HDR, focus stacking, brackets and bursts).
It is read in the background by the same sandboxed helper that opens photos, a few dozen at a
time: the window keeps answering, and the folder's row says "Reading 120 of 500" meanwhile.

It also reads each photo's [sidecar](../file-formats/sidecar.md): its rating and whether it
holds an edit, so the [filters](filters.md) know them without opening anything. Only new and
changed files are read again (a file whose size and date are the same is not opened); a photo
whose sidecar alone changed has only its sidecar read again. While Bayerz is open, your Folders are **watched**: a photo copied in, deleted
or renamed is noticed at once.

Each folder in the list shows how many photos it holds, in it and below.

The index is one file, `~/.local/share/bayerz/index.bzx` (or under `$XDG_DATA_HOME`). It can
be deleted at any time: the Library builds it again on the next start. A damaged index is set
aside the same way.

## Disks that come and go

A folder of Folders on an external disk is known by the **disk itself** (its filesystem's identifier), not
by the folder it is mounted on. When the disk is unplugged, the folder stays in the tab,
greyed, marked **Not connected**, and its folders and photos are still listed from the index.
Plug the disk in again, even somewhere else, and the folder is found there.

## Moved files

Each photo also has a **fingerprint**: its size, when it was taken, the camera's serial number
and its first bytes. A photo moved to another folder of your Folders is recognised as the same
photo. Later versions build on this, so that collections still find a photo you moved.
