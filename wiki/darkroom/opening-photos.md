# Opening photos

How to open photos from the command line, the file dialog or the Library, and how many you can keep
open.

## From the command line

```console
bayerz darkroom                 # the Library of the current folder
bayerz darkroom --place ~/Foto  # adds the folder to the Library's Folders and shows it
bayerz darkroom photo.ORF       # one photo
bayerz darkroom *.ORF           # many, each in its tab
```

## The file dialog

Press `Ctrl+O`, or choose **Open photos…** in the gear menu, to get your desktop's own file dialog,
the same one your other programs use (it comes through the desktop portal). You can choose one photo
or many.

## The Library

If your desktop has no portal, or if you start the darkroom without a file, the Library tab lists
the RAW photos in the current folder (ORF, ORI, RW2, ARW, CR2, CR3, NEF, NRW, PEF, SRW, RWL, RAF and
DNG) and the folders inside it. Double click a photo, or press `Enter`, to open it in a tab, or to
go to its tab if it is already open; do the same on a folder to go into it. [The
Library](../library/overview.md) explains your Folders, the index, and what happens with external
disks.

## While photos open

Each photo gets its tab straight away, with a busy mark while it is read and developed in the
background, so you can work on another photo in the meantime. If you rest the pointer on the tab, it
says "Opening NAME…". If a photo can't be opened, the tab tells you why.

Some photos have a small mark on their tab. You see it when the camera made the photo from several
exposures, or when it is one frame of a bracket or burst: **HR** (High Res), **ND64** or **GND8**
(Live ND / GND), **HDR**, **Stack** (focus stacked in the camera), **Comp** (Live Composite), **Bkt
6/7** (frame 6 of a 7-frame bracket), **Burst 4**, **ProCap 5**. For photos made of several
exposures the mark is violet, the colour OM System uses for those modes. Rest the pointer on the tab
to read it in full, or look in the Info tab.

## A camera not supported yet

If a RAW is in a format Bayerz doesn't read yet, or comes from a camera whose colours it doesn't
know, its tab tells you what the file is and what is missing, and gives you three buttons:

- **Report on GitHub** opens a new issue in your browser, already filled in with the camera, the
  kind of file, the reason and Bayerz's version. It contains neither the photo nor its name. Nothing
  is sent until you submit it there, which takes a GitHub account, and what you write there is
  public.
- **Open raw.pixls.us** opens the site that collects sample photos for all the free RAW programs. A
  sample is the most useful thing you can give us. It will be public, under CC0, so choose a photo
  with nothing private in it.
- **Open RawDB** opens a second collection of the same kind, useful when the first doesn't answer. It
  checks every photo before publishing it, and wants them well exposed, in daylight, without people
  or cars.

You can see which cameras we have tried in [Supported
cameras](../file-formats/supported-cameras.md).

## Many photos, little memory

You can keep a lot of photos open. Bayerz holds the RAW data in memory only for the photo shown and
the last three you looked at (at most 1 GiB in all, which you can change with `--memory MIB`), and
going back to one of those is immediate. For the others it keeps the edit and a small picture. When
you go back to one you see that picture at once, while the RAW is read again, which takes a fraction
of a second.
