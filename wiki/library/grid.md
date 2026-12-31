# The grid

How the photos are laid out, and how to select and drag them.

The Library looks like the darkroom. The photos lie on the same **18 % grey** (or on the backdrop
you chose in [Settings](../darkroom/settings.md)), with their names centred underneath, and the bar
at the bottom is the darkroom's too.

The line above the grid tells you what you are looking at. For **All photos** it says how many
outings there are; for a folder it shows the path, from the one in your Folders down to the folder
shown, which is in bold. Every folder in the path is a link, and **↑ Up** (or `Backspace`) goes to
the one above. The same line has:

- an **(i)**, whose tooltip explains the clicks and the keys;
- **Open folder…**, to show any folder, and **Add to Folders** when that folder isn't one of yours
  yet;
- the [search field](filters.md) (`Ctrl+F`);
- **Filters** and **Sidebar**, which show or hide the filter bar and the sidebar, and have a tick
  while they are on.

In a narrow window the buttons keep only their icons. To open single photos, use `Ctrl+O` or **Open
photos…** in the gear menu.

A folder shows the folders inside it first, then its photos. Double click a photo (or press `Enter`)
to open it in a tab, or to go to its tab if it is already open; double click a folder to go in, and
use **↑** to come back. In the darkroom, the [filmstrip](../darkroom/window.md#the-filmstrip) and
`←` `→` go through the same photos in the same order as here. The Library's tab (or `Ctrl+1`) brings
you back and leaves the photo open.

## Three layouts

The first three buttons of the bar choose the layout, which Bayerz remembers:

| Button | Layout |
|---|---|
| Four squares | **Grid**: every photo in a cell of one size, fitted in it. |
| Two rows of frames | **Rows** (the default): every photo in its own shape, side by side in rows of one height, each row as wide as the window. Portraits take less room, panoramas more; nothing is cropped. |
| Two columns of frames | **Columns**: every photo in its own shape, in columns of one width, each photo going to the shortest column. |

In rows and columns the photos stay in the order they were taken, and the keys follow it, as do
**Shift** ranges. `←` and `→` go to the previous and the next photo, `↑` and `↓` to the one above or
below (in rows the nearest across, in columns the one in the same column). Bayerz learns a photo's
shape together with its thumbnail, and until then gives it the shape most of the others have.

The fourth button shows or hides the **names** under the photos.

## The bar

On the left you find the layouts, the names, the number of photos and folders, and how many are
selected. In the middle are the shooting data of the photo under the pointer (or of the chosen one),
taken from the index: `_7230018.ORF · OM-1 · M.12-100mm F4.0 · 35 mm · f/8 · 1/800 s · ISO 200`. On
the right you see the copy or move in progress, how far the thumbnails are (a bar whose tooltip says
"Making thumbnails: 120 of 500") and the **thumbnail size**.

When you scroll through the timeline, the **header** of the current outing stays at the top until
the next one pushes it away.

The thumbnails are **developed by Bayerz**. Each photo is developed small with its edit, or with the
neutral starting point if it has none, so the grid shows what you will see in the darkroom. This
happens in the background, starting with the photos on screen:

1. If the thumbnail was made before, it comes straight from the cache (163 photos in under a fifth
   of a second).
2. If not, you see the **camera's preview** (the JPEG inside the RAW) within a second or two, with a
   small **camera** in its corner.
3. Bayerz then develops the photo and replaces the preview. The bar at the right, under the grid,
   shows how far it is (its tooltip: "Making thumbnails: 120 of 500"). On the reference machine a
   20-megapixel OM-1 photo takes about a ninth of a second, which makes 500 photos in a minute.

While the darkroom is working on a photo the Library waits, so it never slows the darkroom down.

The marks on a thumbnail are shapes and never rely on colour alone, and each has a tooltip that
explains it:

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

If you edit a photo and come back to the Library, its thumbnail is made again with the new edit.

## The cache

Thumbnails are kept in `~/.cache/bayerz/thumbs` (or under `$XDG_CACHE_HOME`), one file per photo,
about a third of a megabyte each. Bayerz finds them by the photo's size and first bytes, so a photo
keeps its thumbnail when you move it to another folder or unplug its disk. You can delete the folder
at any time, since thumbnails are made again when they are needed.

## Camera previews only

If your computer is slow, choose **Settings → Library thumbnails → Camera's previews**. The Library
then shows the camera's JPEGs without developing anything, which is quicker, but you see the
camera's look and not your edits. The default is Bayerz's own thumbnails.

## Thumbnail size

The **thumbnail size** slider, at the right of the bar, sets how large the thumbnails are and so how
many fit in a row. They go from 96 to 320 pixels wide in the grid; in the other two layouts the
slider sets the height of the rows or the width of the columns. You can also use `Ctrl+=` and
`Ctrl+-`, `Ctrl` with the mouse wheel, or a pinch on a touchpad, and the photo under the pointer
stays where it is. Bayerz remembers the size.

## Selecting photos

Selecting works as in a file manager:

- **Click** to select one photo or folder, **Ctrl+click** to add one or take it away,
  **Shift+click** to select everything from the last one you clicked to this one (with
  **Ctrl+Shift+click** you add that range to the selection).
- **Drag a rectangle**, starting from an empty space between or after the thumbnails, and everything
  it touches is selected. Hold `Ctrl` or `Shift` as you start to add to the selection. If you drag
  past the top or the bottom, the grid scrolls.
- Click an empty space, or press `Esc`, to select nothing.
- Press `Ctrl+A` to select everything in the folder.

The bar under the grid says how many are selected. **`Enter` opens every selected photo**, each in
its own tab, and skips any folders among them.

## Dragging photos

Press on a photo and drag it. The other selected photos come along, and a label by the pointer tells
you how many they are and what will happen if you let go.

- **Onto a folder**, in the **Folders** tab or in the grid, the photos are **moved** there, or
  **copied** if you hold `Ctrl`. This is the same as [Move to folder…](files.md): their edits go
  with them and nothing is overwritten.
- **Onto a gallery**, or onto **Marked**, the photos are added to it, and the files stay where they
  are.
- If you pause over a closed folder it opens, and if you pause over the **Folders** or **Galleries**
  tab it comes to the front. Near the top or bottom edge the list scrolls.
- To give up, press `Esc` or let go anywhere else.
