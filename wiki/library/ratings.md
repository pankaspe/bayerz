# Stars, marks and series

Sorting a day of photos: stars, rejected photos, marks to come back to, and the frames of a bracket or a burst kept together.

## Rating photos

Sorting a day's photos is quicker with a rating: **`1` to `5`** give the selected photos that
many stars, **`0`** takes the rating away, and **`X`** rejects them (`X` again takes the
rejection back; over several photos it rejects them all unless all were rejected). A photo
has stars or is rejected, never both. The keypad's digits work too.

The pointer gives stars too: over a thumbnail, five stars show at its bottom left; they light
up to the one under the pointer, and a click gives that photo that many stars (clicking the
stars it already has takes them away), without changing the selection. The chosen photo's
stars and shooting data also sit at the bottom of the sidebar, under the list, to click the
same way, and at the top of its [Info](info.md).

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

## Marked photos

A mark is a bookmark on one photo: *this one I want to come back to*. **`M`** marks the
selected photos (or takes the mark away when they all have it), and so does the ribbon beside
the chosen photo's stars at the bottom of the sidebar, or **Mark** in the menu. A marked photo
has a white ribbon at its top right. **Marked**, at the top of the sidebar, shows them all,
wherever they are; there `Delete` takes the mark away. A mark says nothing about how good a
photo is (that is what stars are for): it is a reminder.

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
- With a [filter](filters.md), a series holds only the frames it lets through; one frame left
  is shown alone.
- Which series are open is not kept when Bayerz closes.
