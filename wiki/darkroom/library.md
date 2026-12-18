# The Library

The Library is the first tab: where your photos are found. It keeps an **index** of them, never
a copy: files stay where they are, and nothing is moved or renamed by Bayerz.

## Places

A place is a folder you tell the Library about, with every folder inside it: your photo
folder on the internal disk, the external disk you keep your archive on. The **Places** list
on the right shows each one with how many RAW photos it holds.

- **Adding a place.** The first time, the Library offers your pictures folder (`~/Pictures`,
  or its name in your language, such as `~/Immagini`). Any other folder: go to it in the list
  and press **Add as place**. A folder inside a place is already part of it.
- **Removing a place.** Right click it in the list, **Remove place**. Its photos leave the
  index; the files themselves are not touched.
- **Showing a place.** Click it: the list shows its folder.

From the command line, `bayerz darkroom --place FOLDER` adds a place and opens the Library
on it.

## The index

When a place is added, and each time Bayerz starts, the Library reads what each RAW photo
says about itself: when it was taken, the camera and lens, ISO, focal length, aperture and
shutter, and the camera's modes (High Res, Live ND, HDR, focus stacking, brackets and bursts).
It is read in the background by the same sandboxed helper that opens photos, a few dozen at a
time: the window keeps answering, and the place's row says "Reading 120 of 500" meanwhile.

Only new and changed files are read again (a file whose size and date are the same is not
opened). While Bayerz is open, the places' folders are **watched**: a photo copied in, deleted
or renamed is noticed at once.

Each folder in the list shows how many photos it holds, in it and below.

The index is one file, `~/.local/share/bayerz/index.bzx` (or under `$XDG_DATA_HOME`). It can
be deleted at any time: the Library builds it again on the next start. A damaged index is set
aside the same way.

## Disks that come and go

A place on an external disk is known by the **disk itself** (its filesystem's identifier), not
by the folder it is mounted on. When the disk is unplugged, the place stays in the list,
greyed, marked **Not connected**, and its folders and photos are still listed from the index.
Plug the disk in again, even somewhere else, and the place is found there.

## Moved files

Each photo also has a **fingerprint**: its size, when it was taken, the camera's serial number
and its first bytes. A photo moved to another folder of your places is recognised as the same
photo. Later versions build on this, so that collections still find a photo you moved.

> [!NOTE]
> Thumbnails, the timeline of your outings, ratings and filters come in the next versions.
