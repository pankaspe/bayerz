# Folders and disks

Telling the Library which folders to look in, what its index is for, and what happens when you
unplug a disk.

## Folders

The Library knows the folders you add to **Folders**, and every folder inside them. They can be
anywhere: the photo folder on your internal disk, for example, or the external disk that holds your
archive. The **Folders** tab lists each one with a pin after its name and its number of photos.

The tab is a **tree**. Click the chevron before a folder to see the folders inside it, each with its
number of photos (including the ones further down; there is no number when there are none). This
information comes from the index, so you can open the folders of a disk that isn't connected too:
they are just shown in grey. When the grid shows a folder, the tree opens down to it and lights up
its row. If you close one of the folders above it, the light moves to the closest row you can still
see. To get a short list with only the folders you added, turn on **Only pinned folders** under the
tree; Bayerz remembers the choice.

Once you have clicked a row, or reached it with the arrows, you can move through the tree with the
keyboard: `↑` `↓` go to the row above or below, `Home` `End` to the first or last, `→` opens a
folder (and then goes into it), `←` closes it (or goes to the folder that holds it), and `Enter`
shows it in the grid.

- **Adding a folder.** Use **Add a folder…** at the end of the tab. You can also go to the folder in
  the grid (**Open folder…**, above the grid, shows any folder) and press **Add to Folders**. There
  is no need to add a folder that is inside one you already have.
- **Removing a folder.** Right click it in the tab and choose **Remove from Folders**. Its photos
  leave the index, but the files are not touched.
- **Showing a folder.** Click its name, not the chevron, and the grid shows its photos.
- **Making a folder.** Right click the folder it should go in and choose **New folder…**. To make
  one inside the folder you are looking at, right click an empty part of the grid or press
  `Ctrl+Shift+N`.
- **Renaming a folder.** Right click it and choose **Rename…**, or press `F2` when it is chosen in
  the grid. If any of its photos are open in tabs, they are closed first. A folder you added to
  Folders stays there under its new name.
- **Putting a folder in the trash.** Right click it and choose **Move to the trash**, or press
  `Delete` when it is chosen in the grid. If it isn't empty, Bayerz tells you what is inside
  (photos, other files, folders) and asks before moving all of it; you can put it back from your
  desktop's trash. You can't delete a folder permanently from here, and one you added to Folders has
  to be removed from Folders first.

While a folder has photos waiting to be exported, it can't be renamed or put in the trash.

From the command line, `bayerz darkroom --place FOLDER` adds a folder to Folders and opens the
Library there.

## The index

When you add a folder, and every time Bayerz starts, the Library reads the information in each
photo: when it was taken, with which camera and lens, the ISO, focal length, aperture and shutter
speed, and the camera's special modes (High Res, Live ND, HDR, focus stacking, brackets and bursts).
The same sandboxed helper that opens photos does this in the background, a few dozen files at a
time. You can keep working meanwhile, and the folder's row tells you how far it is ("Reading 120 of
500").

It also reads each photo's [sidecar](../file-formats/sidecar.md) for its rating, its tags and to
know whether it has been edited, so the [filters](filters.md) can use them all without opening anything. After the
first time only new and changed files are read again. A file with the same size and date isn't
opened, and if only the sidecar changed, only the sidecar is read. While Bayerz is open it also
**watches** your Folders, so it notices at once when a photo is copied in, deleted or renamed.

The number beside each folder counts the photos in it and in the folders below.

The index is a single file, `~/.local/share/bayerz/index.bzx` (or under `$XDG_DATA_HOME`). You can
delete it whenever you like, and the Library builds it again the next time it starts. It does the
same if it finds the index damaged.

## Disks that come and go

Bayerz recognises an external disk by the **disk itself** (its filesystem's identifier), not by the
folder it is mounted on. When you unplug it, its folders stay in the tab in grey, marked **Not
connected**, and you can still browse the folders and photos listed in the index. Plug the disk in
again, even in a different place, and Bayerz finds them there.

## Moved files

Each photo has a **fingerprint** made of its size, the time it was taken, the camera's serial number
and its first bytes. If you move a photo to another of your Folders, Bayerz recognises it, which is
how a gallery keeps track of photos that have moved.
