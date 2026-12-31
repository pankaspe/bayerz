# The Library

Where you find your photos: how the Library is laid out, what it shows, and the keys that move
through it.

The Library is the first tab, and it is where you find your photos. It works from an **index** of
your folders, so nothing is copied or imported: the files stay where they are, and Bayerz never
moves or renames them on its own. When you want to rename, copy, move or delete photos yourself, you
can do it from here, as in a file manager ([Working with files](files.md)).

![The Library, in Italian: at the top the filter bar with stars, camera mode, camera, lens, day, ISO and a small chart of focal lengths; below it eight mountain photos in columns on a mid grey, some with stars, one outlined in orange; on the right the folders, and at the bottom the chosen photo's scope, stars and shooting data.](../images/screens/library.webp "The Library with the filters open. The interface is in Italian here; it speaks English too.")

## The sidebar

In the sidebar you choose what the Library shows. It is on the right, unless you moved it to the
left in [Settings](../darkroom/settings.md#the-settings). At the top you always see **All photos**
(the [timeline](timeline.md)) and **Marked**, the photos you [marked](ratings.md#marked-photos) to
come back to. Below them there are three tabs:

- **Folders** shows your [folders](folders.md#folders), and the folders inside them, as a tree.
  **Add a folder…**, at the end, adds one.
- **By date** lists the years, each with its number of photos. Click a year to see its months, and a
  month to bring it to the top of the timeline.
- **Galleries** has your [galleries](galleries.md) and the filters you saved. **New gallery** makes
  a new one.

You can [drag photos](grid.md#dragging-photos) from the grid onto a folder or a gallery.

Each row has an icon, a name and a number of photos; the one you are looking at has its name in bold
and an orange bar at its left. Below the list is the **chosen photo**, with its name, an **(i)**
that opens [everything about it](info.md), the histogram of its thumbnail, five big stars to click
and its mark (**Mark** / **Marked**). Under those come the camera and lens, the exposure, and the
galleries the photo is in. To hide the sidebar or bring it back, use the button at the right of the
line above the grid, or `Ctrl+B`.

RAW files in a format Bayerz can't read yet (3FR, X3F…) appear in the grid as a grey card with their
type and the words **not supported yet**. Open one to see [what is
missing](../darkroom/opening-photos.md#a-camera-not-supported-yet) and to report it. You can rename,
copy, move and trash them like any other file, but you can't rate, mark, export or compare them, and
the filmstrip skips them. The bar under the grid says how many the folder has, and if you rest the
pointer there you see which types. **All photos**, **By date** and the numbers beside the folders
count only the files Bayerz reads.

## Pictures that are not RAW

JPEG, PNG, TIFF and WebP files, whether they come from your camera or you exported them, sit in the
grid beside the RAWs. You can tell them by a light blue strip on their left edge and a tag (**JPG**,
**PNG**, **TIF**, **WEBP**), which RAWs don't have. A double click or `Enter` shows one large [in
the viewer](../viewer/viewing.md). Since these pictures are already finished, they don't open in the
darkroom, can't be exported and don't appear in the filmstrip. Everything else works as it does for
a RAW: stars, marks, galleries, comparing (also with a RAW), renaming, copying, moving and the
trash. In the [filters](filters.md), **Type** shows only the RAWs, only the JPGs or only the others.

Bayerz reads their colours with the profile inside the file. Some cameras, such as OM System and
Olympus, only note that a picture is Adobe RGB, and Bayerz follows that note; with neither, it takes
the colours as sRGB. It doesn't read pictures in CMYK ([the files it does
read](../file-formats/supported-files.md)).

### A RAW and its JPEG

A RAW and the JPEG of the same shot count as **one photo**. The grid shows the RAW, with a dark
**+JPG** tag at its lower right. Bayerz pairs them when one RAW and one JPEG have the same name in
the same folder (`P1010001.ORF` and `P1010001.JPG`) and were taken within two seconds of each other.
The name alone isn't enough, since a camera's counter starts over sooner or later. In a folder you
have just opened the two may show separately for a moment, until Bayerz has read their times. If
either file doesn't say when it was taken they stay two photos, and what you do to one never touches
the other.

Stars and edits belong to the RAW, and when you rename, copy, move or delete it, the [JPEG goes with
it](files.md). The name of the JPEG is in [Info](info.md). If you export a JPEG next to its RAW with
the same name, Bayerz takes it for the camera's: to see both, export to another folder or with
another name.

## The keyboard

You can use the whole Library without a mouse:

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
| `T` | Open the box with the selected photos' [tags](ratings.md#tags). |
| `S` | Open or close the chosen photo's [series](ratings.md#series). |
| `M` | [Mark](ratings.md#marked-photos) the selected photos, or take the mark away. |
| `B` | Put the selected photos in the last [gallery](galleries.md) used (the first time, name a new one). |
| `F2` | Rename the chosen photo or folder. |
| `Ctrl+Shift+N` | Make a folder in the one shown. |
| `Delete` | Move the selected photos, or the chosen folder, to the trash; in a gallery, take them out of it (the files stay). |
| `Shift+Delete` | Delete the selected photos permanently (asks first). |
| `Menu` or `Shift+F10` | The menu of the selection, as a right click. |
