# The grid

How the photos are shown, selected and dragged.

The Library looks like the darkroom: the photos lie on the same **18 % grey** (or the backdrop
chosen in [Settings](../darkroom/settings.md)), their names light and centred under them, and the bar
under them is the darkroom's bar. Above the grid, one line says what is shown: **All photos**
and how many outings, or the folder as a path of links: **↑ Up** goes to the folder above
(`Backspace`), then each folder of the path, from the one in Folders that holds it, a click away;
the last, the folder shown, in bold. Then an **(i)** whose tooltip explains the clicks and keys,
**Open folder…** to show any folder, **Add to Folders** for a folder not in them, the
[search field](filters.md) (`Ctrl+F`), **Filters**, which shows or hides the filter bar, and
**Sidebar**: both have a tick while they are on. In a narrow window these buttons keep their icons
alone. Single photos open with `Ctrl+O` or **Open photos…** in the gear menu.

The folder shown holds its folders first, then its photos. Double click a photo (or `Enter`)
to open it in a tab, or to show its tab when it is open already; double click a folder to go
in, **↑** to come back. In the darkroom, the [filmstrip](../darkroom/window.md#the-filmstrip) and `←` `→`
go through the Library's photos as shown here; the Library's tab (or `Ctrl+1`) comes back
with the photo left open.

## Three layouts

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

## The bar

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
| Stars on a dark tag, bottom left | Its [rating](ratings.md#rating-photos): 1 to 5 stars, in the accent colour. |
| A crossed circle, bottom right, and dimmed | Rejected. |
| Cards behind it, a count top right | A [series](ratings.md#series) closed into one. |
| `1/5`, top left, under an orange line | A frame of a [series](ratings.md#series) opened. |

When you edit a photo and come back to the Library, its thumbnail is made again with the new
edit.

## The cache

Thumbnails are kept in `~/.cache/bayerz/thumbs` (or under `$XDG_CACHE_HOME`), one file per
photo, about a third of a megabyte each. They are found by the photo's size and first bytes,
so a photo moved to another folder keeps its thumbnail, and an unplugged disk's photos keep
theirs. The folder can be deleted at any time: thumbnails are made again when needed.

## Camera previews only

**Settings → Library thumbnails → Camera's previews** shows the camera's JPEGs and develops
nothing: quicker on a slow machine, but they show the camera's look, not your edits. Bayerz's
own is the default.

## Thumbnail size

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
  there, or **copied** with `Ctrl` held. It is the same as [Move to folder…](files.md): their
  edits go with them, and nothing is written over.
- **Onto a gallery**, or **Marked**: they are put in it; the files stay where they are.
- Rest on a closed folder and it opens; rest on the **Folders** or **Galleries** tab and it shows. At the
  top or bottom edge the list goes on.
- `Esc` gives it up, and so does letting go anywhere else.
