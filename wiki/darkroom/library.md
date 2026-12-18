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

## The grid

The folder shown is a grid: its folders first, then its photos, each with its thumbnail and
its name. Double click a photo to open it in a tab; double click a folder to go in, **Up** to
come back. The bar under the grid says how many photos and folders the folder holds.

Thumbnails are **Bayerz's own pictures**: each photo developed small with its edit, or with
the neutral start when it has none, so the grid shows what the darkroom will show. They are
made in the background, the photos on screen first:

1. A thumbnail made before comes back at once from the cache (163 photos in under a fifth of
   a second).
2. Otherwise the **camera's preview** (the JPEG inside the RAW) stands in within a second or
   two, marked with a small **camera** in its corner.
3. Then Bayerz develops each photo small and the camera's preview gives way. The top right of
   the grid says how far it is: "Making previews, 120 of 500", with a bar. On the reference
   machine a 20-megapixel OM-1 photo takes about a ninth of a second: 500 photos in a minute.

While the darkroom works on a photo, the Library waits, so the darkroom never slows down for
it.

Marks on a thumbnail are shapes, never a colour alone, and each is explained by its tooltip:

| Mark | Means |
|---|---|
| Two sliders, top right | The photo has an edit (a sidecar). |
| A camera, bottom left | The camera's preview, until Bayerz's own is made. |
| A frame crossed out | Bayerz cannot read this file. |
| Dimmed | Its disk is not connected: the thumbnail made before is shown. |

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

The **Thumbnail size** slider at the bottom right makes the thumbnails larger or smaller (96
to 320 pixels wide), and so how many fit in a row; `Ctrl+=` and `Ctrl+-` do the same, and so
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
in its own tab (folders among them are left out). Copying and moving the selection to another
folder comes in the next version.

## The keyboard

The Library can be used without the mouse:

| Key | Does |
|---|---|
| `←` `→` `↑` `↓` | Choose the photo or folder beside, above or below; the grid follows. |
| `Home` `End` | The first or the last. |
| `Page Up` `Page Down` | A screen up or down, in the same column. |
| `Shift` + those | Select from the last one clicked to the one reached (`Ctrl+Shift` adds to the selection). |
| `Ctrl` + those | Move without selecting; `Ctrl+Space` selects or lets go the one reached. |
| `Ctrl+A` | Select everything. |
| `Esc` | Select nothing. |
| `Space` | Show the chosen photo large; `Space` or `Esc` again goes back. |
| `Enter` | Open the chosen photo in a tab, or go into the chosen folder; with several selected, open them all. |
| `Backspace` | The folder above. |

## Viewing a photo large

`Space` shows the chosen photo filling the Library, Bayerz's own picture made at the size of
the view, with its edit. `←` and `→` (or the arrows at the bottom left) go to the photo before
and after, `Home` and `End` to the first and last, `Enter` or a double click opens it in a
tab, and `Space` or `Esc` go back to the grid, on the photo you reached.

It is quick because the photos next to the one shown are made while you look at it: going to
the next one shows it at once. Going faster than that, the thumbnail stands in, made large,
until the sharp picture is ready ("Making it sharp…" in the bar); on the reference machine a
20-megapixel OM-1 photo takes about a fifth of a second. These pictures are kept in memory
only, never in the cache.

> [!NOTE]
> The timeline of your outings, ratings and filters come in the next versions.
