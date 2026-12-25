# The Library

The Library is the first tab: where your photos are found. It keeps an **index** of them, never
a copy: files stay where they are, and Bayerz never moves or renames anything by itself. You
can rename, copy, move and delete photos from it, as in a file manager
([Working with files](library.md#working-with-files)).

## The sidebar

The sidebar, on the right unless [Settings](settings.md#the-settings) say left, is where you choose what the Library shows. At its top, always in
sight, **All photos** (the [timeline](#the-timeline)) and **Marked**, the photos you
[marked](#marked-photos) to come back to. Under them, three tabs:

- **Folders**: your [folders](#folders) and the folders inside them, as a tree; **Add a
  folder…** at the end adds one.
- **By date**: the years, each with how many photos it holds; click a year to open it on its
  months, and a month to bring it to the top of the timeline.
- **Galleries**: your [galleries](#galleries), and the filters you saved; **New gallery**
  makes one.

Photos can be [dragged](#dragging-photos) from the grid onto a folder or a gallery.

Each row has an icon, a name and a count; the one shown has an orange bar at its left and its
name in bold. Under the list, the **chosen photo**: its name and an **(i)** for
[everything about it](#info), the histogram of its thumbnail, five big stars to click, its mark
(**Mark** / **Marked**), the camera and lens on one line and the exposure on the next, and the
galleries it is in. The sidebar hides
and shows with the button at the right of the line above the grid, or `Ctrl+B`.

RAW files of a format Bayerz does not read yet (ARW, CR3, NEF…) are in the grid as a grey card with their kind and
**not read yet**. Open one to see [what is missing](opening-photos.md#a-camera-not-supported-yet) and report it.
They can be renamed, copied, moved and put in the trash like the others, but not rated, marked, exported or
compared, and the filmstrip leaves them out. The bar under the grid says how many the folder has; rest the
pointer there to see which kinds. **All photos**, **By date** and the numbers beside the folders count only the
files Bayerz reads.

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

## The timeline

**All photos**, at the top of the sidebar, shows the photos of all your Folders together, by the day they were taken, wherever they are on your disks. They are grouped
into **outings**: photos taken less than 3 hours apart belong to the same outing, so a day in
the mountains is one outing and the evening's photos at home another. The newest outing comes
first; inside it, the photos follow the order they were taken. Photos whose date is not known
come last, under **Date unknown**.

Each outing has a header:

- **Its day**, as you would say it: *Today*, *Yesterday*, the weekday within the past week
  (*Tuesday*), else the date (*Saturday 23 April*), with the year when it is not this one.
  Beside Today, Yesterday or a weekday, the date in full.
- **How many photos** it holds, as a small number above the line.
- **The times** (*07:55–09:24*) when the same day holds more than one outing.
- **The folder** most of its photos are in: click it to go to that folder.

Under **BY DATE** the sidebar lists the **years**, folded (click a year to open or fold it),
and under each its **months**, with their counts. Click a month and its newest outing comes to
the top of the grid; the month you are looking at is lit as you scroll.

Dates are those of the camera's clock, as the photo records them: a camera set to the wrong
time puts its photos on the wrong day.

Everything else works as in a folder: selecting, the keys (the arrows go from one outing to
the next, keeping the column), viewing large, opening, the menu, renaming, copying, moving and
deleting. A photo on a disk that is not connected stays in the timeline, dimmed. Click a folder
to go back to its folder.

From the command line, `bayerz darkroom --timeline` opens the Library on the timeline.

## The index

When a folder is added to Folders, and each time Bayerz starts, the Library reads what each RAW photo
says about itself: when it was taken, the camera and lens, ISO, focal length, aperture and
shutter, and the camera's modes (High Res, Live ND, HDR, focus stacking, brackets and bursts).
It is read in the background by the same sandboxed helper that opens photos, a few dozen at a
time: the window keeps answering, and the folder's row says "Reading 120 of 500" meanwhile.

It also reads each photo's [sidecar](../file-formats/sidecar.md): its rating and whether it
holds an edit, so the [filters](#filtering) know them without opening anything. Only new and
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

## The grid

The Library looks like the darkroom: the photos lie on the same **18 % grey** (or the backdrop
chosen in [Settings](settings.md)), their names light and centred under them, and the bar
under them is the darkroom's bar. Above the grid, one line says what is shown: **All photos**
and how many outings, or the folder as a path of links: **↑ Up** goes to the folder above
(`Backspace`), then each folder of the path, from the one in Folders that holds it, a click away;
the last, the folder shown, in bold. Then an **(i)** whose tooltip explains the clicks and keys,
**Open folder…** to show any folder, **Add to Folders** for a folder not in them, the
[search field](#filtering) (`Ctrl+F`), **Filters**, which shows or hides the filter bar, and
**Sidebar**: both have a tick while they are on. In a narrow window these buttons keep their icons
alone. Single photos open with `Ctrl+O` or **Open photos…** in the gear menu.

The folder shown holds its folders first, then its photos. Double click a photo (or `Enter`)
to open it in a tab, or to show its tab when it is open already; double click a folder to go
in, **↑** to come back. In the darkroom, the [filmstrip](window.md#the-filmstrip) and `←` `→`
go through the Library's photos as shown here; the Library's tab (or `Ctrl+1`) comes back
with the photo left open.

### Three layouts

The first three buttons of the bar lay the photos out three ways; the choice is remembered:

| Button | Layout |
|---|---|
| Four squares | **Grid**: every photo in a cell of one size, fitted in it. |
| Two rows of frames | **Rows** (the default): every photo in its own shape, side by side in rows of one height, each row as wide as the window. Portraits take less room, panoramas more; nothing is cropped. |
| Two columns of frames | **Columns**: every photo in its own shape, in columns of one width, each photo going to the shortest column. |

In rows and columns the photos keep the order they were taken in, so the keys and **Shift**
ranges follow it: `←` and `→` go to the photo before and after, `↑` and `↓` to the photo above
or below (in rows the one nearest across, in columns the one in the same column). A photo's
shape comes with its thumbnail; until it is known it takes the shape most of the others have.

The fourth button shows or hides the **names** under the photos.

### The bar

At the left: the layouts, the names, how many photos and folders there are and how many are
selected. In the middle: the photo under the pointer (or the chosen one) with its shooting
data, as the index has them: `_7230018.ORF · OM-1 · M.12-100mm F4.0 · 35 mm · f/8 · 1/800 s ·
ISO 200`. At the right: a copy or move going on, how far the thumbnails are (a bar; its tooltip
says "Making previews, 120 of 500") and the **thumbnail size**.

On the timeline, the outing at the top keeps its **header** in view while you scroll through
it, until the next one pushes it away.

Thumbnails are **Bayerz's own pictures**: each photo developed small with its edit, or with
the neutral start when it has none, so the grid shows what the darkroom will show. They are
made in the background, the photos on screen first:

1. A thumbnail made before comes back at once from the cache (163 photos in under a fifth of
   a second).
2. Otherwise the **camera's preview** (the JPEG inside the RAW) stands in within a second or
   two, marked with a small **camera** in its corner.
3. Then Bayerz develops each photo small and the camera's preview gives way. A bar at the
   right of the bar under the grid says how far it is (its tooltip: "Making previews, 120 of
   500"). On the reference
   machine a 20-megapixel OM-1 photo takes about a ninth of a second: 500 photos in a minute.

While the darkroom works on a photo, the Library waits, so the darkroom never slows down for
it.

Marks on a thumbnail are shapes, never a colour alone, and each is explained by its tooltip:

| Mark | Means |
|---|---|
| Two sliders, top right | The photo has an edit (a sidecar). |
| A camera, top left | The camera's preview, until Bayerz's own is made. |
| A frame crossed out | Bayerz cannot read this file. |
| Dimmed | Its disk is not connected: the thumbnail made before is shown. |
| Stars on a dark tag, bottom left | Its [rating](#rating-photos): 1 to 5 stars, in the accent colour. |
| A crossed circle, bottom right, and dimmed | Rejected. |
| Cards behind it, a count top right | A [series](#series) closed into one. |
| `1/5`, top left, under an orange line | A frame of a [series](#series) opened. |

When you edit a photo and come back to the Library, its thumbnail is made again with the new
edit.

### The cache

Thumbnails are kept in `~/.cache/bayerz/thumbs` (or under `$XDG_CACHE_HOME`), one file per
photo, about a third of a megabyte each. They are found by the photo's size and first bytes,
so a photo moved to another folder keeps its thumbnail, and an unplugged disk's photos keep
theirs. The folder can be deleted at any time: thumbnails are made again when needed.

### Camera previews only

**Settings → Library thumbnails → Camera's previews** shows the camera's JPEGs and develops
nothing: quicker on a slow machine, but they show the camera's look, not your edits. Bayerz's
own is the default.

### Thumbnail size

The **thumbnail size** slider in the bar's right makes the thumbnails larger or smaller (96
to 320 pixels wide in the grid; in rows and columns, the rows' height and the columns' width
follow it), and so how many fit in a row; `Ctrl+=` and `Ctrl+-` do the same, and so
do `Ctrl` with the mouse wheel and a pinch on a touchpad (the photo under the pointer stays
under it). The size is remembered.

## Selecting photos

The grid selects as a file manager does:

- **A click** selects one photo or folder; **Ctrl+click** adds one, or takes it away;
  **Shift+click** selects every one from the last clicked to this one (**Ctrl+Shift+click**
  adds that range to what is already selected).
- **A rectangle**: press on the empty space between or after the thumbnails and drag; what it
  touches is selected. Hold `Ctrl` or `Shift` when you start to add to the selection. Dragged
  past the top or the bottom, the grid scrolls on.
- A click on the empty space, or `Esc`, selects nothing.
- `Ctrl+A` selects everything in the folder.

The bar under the grid says how many are selected. **`Enter` opens every selected photo**, each
in its own tab (folders among them are left out).

## Dragging photos

Press on a photo and drag it: it goes with every other one selected, and a label by the pointer
says how many they are and what letting go would do.

- **Onto a folder**, a row of the **Folders** tab or a folder in the grid: they are **moved**
  there, or **copied** with `Ctrl` held. It is the same as [Move to folder…](#working-with-files): their
  edits go with them, and nothing is written over.
- **Onto a gallery**, or **Marked**: they are put in it; the files stay where they are.
- Rest on a closed folder and it opens; rest on the **Folders** or **Galleries** tab and it shows. At the
  top or bottom edge the list goes on.
- `Esc` gives it up, and so does letting go anywhere else.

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
| `Space` | Show the chosen photo large over the grid; with two or more selected, [compare them](#comparing-photos). `Space` again goes back; `Esc` closes its Info first, then goes back. |
| `Enter` | Open the chosen photo in a tab, or go into the chosen folder; with several selected, open them all. |
| `Backspace` | The folder above. |
| `1` … `5` | Rate the selected photos 1 to 5 stars. |
| `0` | Take their rating away. |
| `X` | Reject them, or take the rejection back. |
| `S` | Open or close the chosen photo's [series](#series). |
| `M` | [Mark](#marked-photos) the selected photos, or take the mark away. |
| `B` | Put the selected photos in the last [gallery](#galleries) used (the first time, name a new one). |
| `F2` | Rename the chosen photo or folder. |
| `Ctrl+Shift+N` | Make a folder in the one shown. |
| `Delete` | Move the selected photos, or the chosen folder, to the trash; in a gallery, take them out of it (the files stay). |
| `Shift+Delete` | Delete the selected photos permanently (asks first). |
| `Menu` or `Shift+F10` | The menu of the selection, as a right click. |

## Working with files

A **right click** on a photo opens its menu (on a photo not selected, it selects it first; on
a selection, it acts on all of it):

| Item | Does |
|---|---|
| **Open** | Opens the photo, or every one selected, in tabs. |
| **Show in the file manager** | Opens its folder in your file manager with the photo selected. |
| **Copy path** | Puts the photo's full path on the clipboard (one line a photo). |
| **Export…** (`Ctrl+E`) | Exports the selection in the background: see [Exporting from the Library](export.md#exporting-from-the-library). |
| **Rename…** (`F2`) | Gives the photo a new name. |
| **Copy to folder…** | Copies the selection to a folder you choose. |
| **Move to folder…** | Moves the selection to a folder you choose. |
| **Move to the trash** (`Delete`) | Puts the selection in the trash. |
| **Delete permanently…** (`Shift+Delete`) | Deletes the selection for good, after asking. |

A folder's menu has **Open folder**, **Show in the file manager**, **Copy path**, **Rename…** and
**Move to the trash** (see [Folders](#folders)). The empty space has **New folder…**.

Whatever you do to a photo, its **edit goes with it**: the sidecar (`NAME.ORF.bz`) is renamed,
copied, moved or deleted together with the photo, so an edit never loses its photo. Nothing
else goes with it: a camera JPEG of the same name, or an `.xmp` of another program, stays a
file of its own. A photo open in a tab is closed first (but for a copy).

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
photos), then deletes the photos and their edits for good.

## Rating photos

Sorting a day's photos is quicker with a rating: **`1` to `5`** give the selected photos that
many stars, **`0`** takes the rating away, and **`X`** rejects them (`X` again takes the
rejection back; over several photos it rejects them all unless all were rejected). A photo
has stars or is rejected, never both. The keypad's digits work too.

The pointer gives stars too: over a thumbnail, five stars show at its bottom left; they light
up to the one under the pointer, and a click gives that photo that many stars (clicking the
stars it already has takes them away), without changing the selection. The chosen photo's
stars and shooting data also sit at the bottom of the sidebar, under the list, to click the
same way, and at the top of its [Info](#info).

The stars show at the bottom left of the thumbnail, on a dark tag; a rejected photo is
dimmed, with a crossed circle at the bottom right. The tooltip says it in words ("3 stars", "Rejected"). While viewing a photo
large, the same keys rate the photo shown, and the bar under it shows its five stars, those
given filled in the accent colour, to click as well.

The rating is the photo's, not one variant's: it is kept in its [sidecar](../file-formats/sidecar.md)
beside the edit, so it goes wherever the photo goes (renamed, copied, moved) and the
[command line](../command-line/rate.md) reads it. A photo rated but never edited gets a sidecar
holding only its rating, still not marked as edited; taking the rating away deletes it again.
It is written in the background, so rating hundreds of photos at once never waits on the disk;
a sidecar Bayerz cannot read (or one saved by a newer Bayerz) is left as it is, and the bar
says why.

## Series

The frames of a bracket or a burst (Pro Capture too) are shown as **one stack**: the series'
cover with two cards behind it and, at its top right, the series' sign and how many frames it
holds. A **click on that count**, or **`S`**, opens it where it is: its frames follow one
another, an orange line over them, each numbered (`2/5`); the first carries `‹ 1/5`, and a
click there (or `S` again) closes it. The menu of a photo in a series has **Open the series**
or **Close the series** too.

- Bayerz knows a series from what the camera wrote in each file: the drive mode, the frame's
  number, the same camera, frames taken one after another (within 2 seconds for a burst, 10
  for a bracket, longer exposures allowed for).
- The cover is the frame with the most stars, else the first.
- **Opening** a closed stack (double click, `Enter`) opens all its frames in tabs; copying,
  moving and deleting it take all its frames too. **Stars** given to it go to the cover alone:
  open the series to rate the others.
- The counts in the bar, the outings' headers and the timeline count every frame.
- With a [filter](#filtering), a series holds only the frames it lets through; one frame left
  is shown alone.
- Which series are open is not kept when Bayerz closes.

## Marked photos

A mark is a bookmark on one photo: *this one I want to come back to*. **`M`** marks the
selected photos (or takes the mark away when they all have it), and so does the ribbon beside
the chosen photo's stars at the bottom of the sidebar, or **Mark** in the menu. A marked photo
has a white ribbon at its top right. **Marked**, under LIBRARY in the sidebar, shows them all,
wherever they are; there `Delete` takes the mark away. A mark says nothing about how good a
photo is (that is what stars are for): it is a reminder.

## Galleries

A gallery is photos you put together under a name, **in your own order**: a trip, a series
for a contest, the portraits of one person. A photo can be in as many galleries as you like;
a gallery only points at its photos, so nothing is copied and the files stay where they are.

- **Making one.** The **+** at the right of GALLERIES, or **Add to a new gallery…** in the
  menu of the selected photos (they go in it).
- **Putting photos in.** Drag them from the grid onto a gallery's name in the sidebar (see
  [Dragging photos](#dragging-photos)), press **`B`** (the last gallery you used), or **Add to …**
  in the menu. Photos already in it are not added twice.
- **The order.** In a gallery, drag photos to where you want them: an orange line shows where
  they will go. Without a filter on, the order is yours and kept.
- **Taking photos out.** `Delete`, or **Take out of the gallery** in the menu: only the
  gallery forgets them.
- **Copying it.** **Copy to folder…** in the header copies every photo shown, with its
  sidecar, to a folder you choose (an external disk, a folder to send): never over a file
  already there, each copy checked.
- **Renaming, removing.** Right click its name in the sidebar. Removing a gallery leaves its
  photos where they are.
- **Moved photos.** A photo moved or renamed (by Bayerz or anything else) is found again by
  its fingerprint, as long as its new folder is in your Folders; the header counts any it cannot
  find (a disk not connected under another name, a photo deleted).
- Only photos of your [Folders](#folders) go in a gallery.

The **filters you saved** are listed under the galleries with a funnel: a click shows every
photo the filter lets through, always up to date (a *smart* gallery). Right click one to
forget it.

Galleries and marks are kept in `galleries.txt` in Bayerz's data folder
(`~/.local/share/bayerz/`). Two windows can be open at once: each takes in what the other
changed when it next saves. A file written by a newer Bayerz is never written over: the window
says that your change is not kept.

## Info

The **(i)** at the right of the chosen photo, at the bottom of the sidebar, shows everything
about it in the sidebar; the grid stays as it was. **Back to the list**, at the top, goes back.


- Its **stars**, to click (not while its disk is not connected), and "Rejected" when it is.
- The **scopes** of its thumbnail, with the darkroom's four views (histogram, waveform, RGB
  parade, vectorscope) behind the icons at their corner. They are counted from Bayerz's own
  thumbnail (the photo's edit, or its neutral start); while only the camera's preview is there,
  the line under them says so. They read the thumbnail, so they are a guide, not the
  darkroom's scopes of the full photo.
- **Shot**: when it was taken (by the camera's clock), camera, lens, focal length, aperture,
  shutter, ISO, and the camera's mode, with its violet mark, and series when it has one ("Tripod High Res",
  "Exposure bracket, frame 2 of 5"), as the [index](#the-index) has them. A photo in a folder
  not in Folders has none of these: the tab says to add its folder to Folders.
- **File**: its name, its folder (the whole path), its size on disk, whether it is edited,
  the folder of Folders it belongs to, and that folder's disk: **Connected** or **Not connected**, and the
  disk's ID (the start of its UUID, enough to tell one disk from another).

## Viewing a photo large

`Space` shows the chosen photo large, floating over the Library, which fades to near black
behind it: the photo grows out of its thumbnail and goes back into it when you close. Its bar
and its Info are dark in every theme, so nothing around the photo competes with it. It is Bayerz's own
picture made at the size of the view, with its edit. Under it a bar gathers what matters about
it: its histogram, its name and when it was taken, camera, lens, focal length, aperture, shutter
and ISO, its five stars to click, its [mark](#marked-photos) and **Open**.

- `←` and `→` (or the round arrows at the sides) go to the photo before and after, `Home` and
  `End` to the first and last.
- `I` (or the **(i)** in the bar) shows its [Info](#info) in a column beside it: scopes,
  shooting data, file, folder. `I` again, `Esc` or the round **×** at the column's top corner
  close it.
- `Z` (or the magnifier, or a double click on the photo) shows it at 1:1, pixel for pixel; drag
  it to move around (or use two fingers on a touchpad); the wheel, or a pinch, goes back and
  forth between fitted and 1:1. A photo you stay on
  for a moment is made at 1:1 in the background (the next one too), so `Z` shows it at once;
  going back to fitted makes nothing again.
- `1` to `5`, `0` and `X` [rate it](#rating-photos), `M` marks it, `Enter` opens it in a tab.
- `Space`, `Esc` (once the Info column is closed) or the **×** at the top right go back to the
  grid, on the photo you reached.

### Comparing photos

With two or more photos selected, `Space` shows them side by side over the grid: two beside
each other, four in two rows, up to nine at a time (more go to pages, "1–9 of 12"). Each has
its own bar with name, stars and shooting data, and **the values that differ from the others are
in orange**: in a bracket the shutter stands out at a glance. The one in focus is outlined in
orange; `Tab` or `←` `→` move the focus, a click chooses it.

`Z` shows them all at 1:1, and with **Zoom together** on (the default) a drag on one moves them
all over the same spot: the quickest way to pick the sharpest of a burst. Up to four photos
compared are made at 1:1 in the background while you look at them; with more, the one in
focus. `Delete` takes the
photo in focus out of the comparison (the file stays); when one is left it is shown alone.
`1` to `5`, `M` and `Enter` act on the one in focus.

Setting **Animations** to **Reduced** in [Settings](settings.md) shows and hides the viewer
without moving.

It is quick because the photos next to the one shown are made while you look at it: going to
the next one shows it at once. Going faster than that, the thumbnail stands in, made large,
until the sharp picture is ready ("Making it sharp…" in the bar); on the reference machine a
20-megapixel OM-1 photo takes about a fifth of a second. These pictures are kept in memory
only, never in the cache.

## Filtering

The **filter bar**, under the header on the sidebar's grey like a panel pulled down over the
photos, narrows what the grid shows: in a folder, its photos (its
folders always stay); on the timeline, the photos of all your Folders, an outing left out when none of
its photos is. Each choice is a word on a small background with a small number above it: **how
many photos a click would show**, the other choices as they are. A choice made has a tick, bold
words and an orange line under it; choices with nothing to show are faint, in a dimmer grey on a fainter background. Click a
choice again to let it go. Every word reads at a contrast of at least 4.5:1 in every theme
(the faint ones 3:1).

| Group | Choices |
|---|---|
| **Stars** | **Any**, then five stars: click the third and only the photos with three stars show (again: any). **and more** beside them shows that many stars or more. The small number after the stars counts the photos of the star under the pointer, or of the one chosen. Then **Not rejected** and **Rejected**, **Edited** and **Not edited**. |
| **Mode** | The camera's modes: **Single** (none), **High Res**, **Live ND**, **HDR**, **Focus stack**, **Bracket**, **Burst** (and **Other** when there are some: live composite, live time, multiple exposure). Several at once show any of them. |
| **Camera**, **Lens** | The most common first, each camera by its model (its full name in the tooltip); the others behind **+N**, in a list. |
| **Day** | The newest days first; the others behind **+N**. |
| **ISO** | Every speed of the photos, lowest first; several at once show any of them. The ten most common show, the others behind **+N**. A range typed or from an older saved filter shows as one more choice: a click lets it go. |
| **Focal** | A histogram: one bar for each focal length (lengths share a bar when there are more than 16), as tall as the photos it would show. Two handles under it stop at the bars' edges: drag the nearer one; `←` `→` move the low one, with `Shift` the high one; a double click takes them all. A click on a bar takes only it, a second click all again. Beside it, the lengths chosen and how many photos they show. |

The groups add up: three stars with **and more** and **Live ND** shows the Live ND photos with
three stars or more.
Photos whose ISO or focal length is not known are left out once ISO or focal length is chosen.

**Search.** The field in the header (`Ctrl+F`) looks for the words typed in
the photo's name, camera and lens. It also takes the bar's choices as words, and more:

| Typed | Shows |
|---|---|
| `alpi` | Photos with *alpi* in the name, camera or lens. |
| `camera:om` `lens:"12-40"` | The camera or lens holds those letters (`camera="OM-1"`: exactly that). |
| `iso>=3200` `focal<=50` `f<=4` | Comparisons (`>=`, `<=`, `>`, `<`, `=`); `focal` in millimetres, `f` the aperture. |
| `iso=200..800` `focal=12..` | A range; an end may be left out. |
| `iso=200,400` | Any of those speeds. |
| `stars=3` `stars>=3` `stars=0` | Exactly three stars; at least three; no stars. |
| `day=2025-04-23` | Taken that day. |
| `mode=high_res` | That mode (`single`, `high_res`, `live_nd`, `hdr`, `focus_stack`, `bracket`, `burst`, `other`). |
| `edited` `rejected` | Edited, rejected; `-edited`, `-rejected` the others (a `-` before any word turns it round). |

`Enter` goes back to the photos; `Esc`, or the **×**, empties the field, and `Esc` again leaves it.

**Saved filters.** **Save…**, at the right of the **Saved** row, keeps the filter under a name
you type; it then sits in that row, one click away (bold while it is the filter in use). A right click removes it.
They are kept in `~/.local/share/bayerz/filters.txt`, one a line: the name, a tab, the filter
in the words above. **Clear** lets every choice go.

The bar under the grid says how many photos the filter lets through ("12 of 118 photos"). **Filters**
in the header hides the bar (remembered); the filter goes on working, and the header
says how many choices narrow, with **Clear** beside them. A folder outside your Folders has no
index to filter by: add it to Folders first. The filter is not kept when Bayerz closes.
