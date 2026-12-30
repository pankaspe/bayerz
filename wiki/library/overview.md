# The Library

Where your photos are found: an index of your folders, never a copy, with its sidebar and its keys.

The Library is the first tab: where your photos are found. It keeps an **index** of them, never
a copy: files stay where they are, and Bayerz never moves or renames anything by itself. You
can rename, copy, move and delete photos from it, as in a file manager
([Working with files](files.md)).

![The Library, in Italian: at the top the filter bar with stars, camera mode, camera, lens, day, ISO and a small chart of focal lengths; below it eight mountain photos in columns on a mid grey, some with stars, one outlined in orange; on the right the folders, and at the bottom the chosen photo's scope, stars and shooting data.](../images/screens/library.webp "The Library with the filters open. The interface is in Italian here; it speaks English too.")

## The sidebar

The sidebar, on the right unless [Settings](../darkroom/settings.md#the-settings) say left, is where you choose what the Library shows. At its top, always in
sight, **All photos** (the [timeline](timeline.md)) and **Marked**, the photos you
[marked](ratings.md#marked-photos) to come back to. Under them, three tabs:

- **Folders**: your [folders](folders.md#folders) and the folders inside them, as a tree; **Add a
  folder…** at the end adds one.
- **By date**: the years, each with how many photos it holds; click a year to open it on its
  months, and a month to bring it to the top of the timeline.
- **Galleries**: your [galleries](galleries.md), and the filters you saved; **New gallery**
  makes one.

Photos can be [dragged](grid.md#dragging-photos) from the grid onto a folder or a gallery.

Each row has an icon, a name and a count; the one shown has an orange bar at its left and its
name in bold. Under the list, the **chosen photo**: its name and an **(i)** for
[everything about it](info.md), the histogram of its thumbnail, five big stars to click, its mark
(**Mark** / **Marked**), the camera and lens on one line and the exposure on the next, and the
galleries it is in. The sidebar hides
and shows with the button at the right of the line above the grid, or `Ctrl+B`.

RAW files of a format Bayerz does not read yet (3FR, X3F…) are in the grid as a grey card with their kind and
**not read yet**. Open one to see [what is missing](../darkroom/opening-photos.md#a-camera-not-supported-yet) and report it.
They can be renamed, copied, moved and put in the trash like the others, but not rated, marked, exported or
compared, and the filmstrip leaves them out. The bar under the grid says how many the folder has; rest the
pointer there to see which kinds. **All photos**, **By date** and the numbers beside the folders count only the
files Bayerz reads.

## Pictures that are not RAW

JPEG, PNG, TIFF and WebP files, your camera's or those you exported, are in the grid beside the RAWs. A light blue strip on
their left edge and a tag (**JPG**, **PNG**, **TIF**, **WEBP**) tell them apart; a RAW has neither. A double click or `Enter` shows one large
[in the viewer](../viewer/viewing.md): it is a finished picture, so there is nothing to develop, it has no tab in the
darkroom, and it is not exported or shown in the filmstrip. All the rest works as for a RAW: stars, marks, galleries,
comparing (with a RAW too), renaming, copying, moving, the trash, and the [filters](filters.md), where **Type** shows only
the RAWs, only the JPGs or only the others.

Their colours are read with the profile inside the file, or as Adobe RGB when a camera only notes that, as OM System
and Olympus do; without either they are taken as sRGB. Pictures in CMYK are not read
([which files are](../file-formats/supported-files.md)).

### A RAW and its JPEG

A RAW and the JPEG of the same shot are **one photo**: the grid shows the RAW, with a dark **+JPG** tag at its lower right,
and counts the two once. They are a pair when they have the same name in the same folder (`P1010001.ORF` and
`P1010001.JPG`), one RAW and one JPEG; if the times they were taken at are more than two seconds apart, they stay two
photos. [Info](info.md) names the JPEG. Stars and edits are the RAW's; renamed, copied, moved or deleted, the
[JPEG goes with it](files.md). A JPEG you exported beside the RAW with the same name is taken for its own too: export to
another folder, or with another name, to see both.

## The keyboard

The Library can be used without the mouse:

| Key | Does |
|---|---|
| `←` `→` `↑` `↓` | Choose the photo or folder beside, above or below; the grid follows. |
| `Home` `End` | The first or the last. |
| `Page Up` `Page Down` | A screen up or down, in the same column (in rows, the nearest across). |
| `Shift` + those | Select from the last one clicked to the one reached (`Ctrl+Shift` adds to the selection). |
| `Ctrl` + those | Move without selecting; `Ctrl+Space` selects or lets go the one reached. |
| `Ctrl+A` | Select everything. |
| `Esc` | Select nothing. |
| `Space` | Show the chosen photo large over the grid; with two or more selected, [compare them](../viewer/comparing.md). `Space` again goes back; `Esc` closes its Info first, then goes back. |
| `Enter` | Open the chosen photo in a tab (a finished picture in the viewer), or go into the chosen folder; with several selected, open them all. |
| `Backspace` | The folder above. |
| `1` … `5` | Rate the selected photos 1 to 5 stars. |
| `0` | Take their rating away. |
| `X` | Reject them, or take the rejection back. |
| `S` | Open or close the chosen photo's [series](ratings.md#series). |
| `M` | [Mark](ratings.md#marked-photos) the selected photos, or take the mark away. |
| `B` | Put the selected photos in the last [gallery](galleries.md) used (the first time, name a new one). |
| `F2` | Rename the chosen photo or folder. |
| `Ctrl+Shift+N` | Make a folder in the one shown. |
| `Delete` | Move the selected photos, or the chosen folder, to the trash; in a gallery, take them out of it (the files stay). |
| `Shift+Delete` | Delete the selected photos permanently (asks first). |
| `Menu` or `Shift+F10` | The menu of the selection, as a right click. |
