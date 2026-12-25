# Opening photos

Opening photos from the command line, the file dialog or the Library, and how many can stay
open.

## From the command line

```console
bayerz darkroom                 # the Library of the current folder
bayerz darkroom --place ~/Foto  # adds the folder to the Library's Folders and shows it
bayerz darkroom photo.ORF       # one photo
bayerz darkroom *.ORF           # many, each in its tab
```

## The file dialog

`Ctrl+O`, or **Open photos…** in the gear menu, shows your desktop's own file dialog (through
the desktop portal, the same dialog every other program uses). Choose one photo or many.

## The Library

When the desktop has no portal, or when the darkroom starts with no file, the Library tab
lists the current folder's RAW photos (ORF, ORI, RW2 and DNG) and its folders. A double click (or `Enter`) opens a
photo in a tab, or shows its tab if it is open already; on a folder it goes in. Its Folders,
the index and disks that come and go: [The Library](library.md).

## While photos open

Each photo gets its tab at once, with a busy mark, while it is read and developed in the
background: the window keeps answering, and you can work on another photo meanwhile. Resting
the pointer on the tab says "Opening NAME…". If a photo cannot be opened, its tab says why.

A photo the camera made from several exposures, or one frame of a bracket or burst, carries a
small mark on its tab: **HR** (High Res), **ND64** or **GND8** (Live ND / GND), **HDR**,
**Stack** (focus stacked in the camera), **Comp** (Live Composite), **Bkt 6/7** (frame 6 of a
7-frame bracket), **Burst 4**, **ProCap 5**. The mark of a photo made of several
exposures is violet, the colour OM System gives those modes. Resting the pointer on the tab says it
in full, as the Info tab does.

## Many photos, little memory

You can keep many photos open. Only the one shown and the last three you looked at keep their
RAW data in memory (together at most 1 GiB, set with `--memory MIB`); going back to one of
them is immediate. The others keep their edit and a small picture: going back to one shows
that picture at once, while the RAW is read again (a fraction of a second).
