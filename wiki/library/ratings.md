# Stars, tags, marks and series

Ways to sort a day's worth of photos: stars, rejects, tags that say what is in them, marks for the
ones to come back to, and series that keep a bracket or a burst together.

## Rating photos

Rating is the quickest way to sort through a day's photos. **`1` to `5`** give the selected photos
that many stars, **`0`** takes the rating away and **`X`** rejects them. Press `X` again to take the
rejection back (with several photos, only when all of them were rejected; otherwise they all are
now). A photo either has stars or is rejected, never both. The digits on the keypad work too.

You can also use the pointer. When it is over a thumbnail, five stars appear at the bottom left and
light up to the one you point at; click to give that photo that many stars, or click the stars it
already has to remove them. The selection doesn't change. The chosen photo's stars are also at the
bottom of the sidebar, together with its shooting data, and at the top of its [Info](info.md), and
they work the same way.

On the thumbnail, the stars show at the bottom left on a dark tag. Rejected photos are dimmed and
have a crossed circle at the bottom right. The tooltip says the same in words ("3 stars",
"Rejected"). When you are viewing a photo large the same keys work, and you can click the five stars
in the bar under it, where the ones it has are filled in the accent colour.

The rating belongs to the photo, not to one of its variants. It is stored in the
[sidecar](../file-formats/sidecar.md) with the edit, so it stays with the photo when you rename,
copy or move it, and the [command line](../command-line/rate.md) can read it. If you rate a photo
you never edited, it gets a sidecar with only the rating, and it still doesn't count as edited;
remove the rating and that file is deleted. Ratings are written in the background, so you can rate
hundreds of photos at once without waiting for the disk. If Bayerz can't read a sidecar, or it was
saved by a newer version, it leaves the file alone and tells you why in the bar.

## Tags

A tag is a word or two of your own, such as `glacier` or `Monte Rosa`, that lets you find a photo
again by what is in it.

The chosen photo's tags are at the bottom of the sidebar, under its shooting data. Click the **×**
on one to take it away, or write in the line below and press `Enter` to add one; with commas between
them you can add several at once.

To tag several photos together, select them and press **`T`**, or choose **Tags…** in the menu. A
box opens with all the tags in your Library, those of the selected photos first. A tick means that
every photo has the tag, a dash that only some do, and beside it you read how many ("2 of 4"). Click
a tag to give it to all the photos, or to take it away when they all have it already. As you type,
the list narrows to the tags that match, and `Enter` adds what you wrote, whether it is new or not.
You can also move through the list with `↑` `↓` and press `Enter`. `Esc` closes the box. `T` works
while you are viewing a photo large too.

A tag has at most 32 characters. It can contain spaces, but not commas, double quotes or
backslashes. Capitals make no difference: if you already use `Alba` and type `alba`, the photo gets
`Alba`. The tags of one photo can take up to 1024 bytes in all, which is several dozen.

To find photos by tag, use the **Tags** row of the [filter bar](filters.md) or type the tag in the
search field. Like the rating, tags belong to the photo and are stored in its
[sidecar](../file-formats/sidecar.md), so they follow it when you rename, copy or move it, and
[`bayerz tag`](../command-line/tag.md) can read and change them. A photo with only tags doesn't
count as edited. Bayerz doesn't write tags into exported pictures yet, and doesn't read those of
other programs.

## Marked photos

A mark is a bookmark, for a photo you want to come back to. Press **`M`** to mark the selected
photos, or to remove the mark when they all have it. You can also click the ribbon beside the stars
at the bottom of the sidebar, or choose **Mark** in the menu. Marked photos have a white ribbon at
the top right, and **Marked**, at the top of the sidebar, brings them all together wherever they
are; there, `Delete` takes the mark away. Use stars to say how good a photo is, and marks just as a
reminder.

## Series

The frames of a bracket or a burst (Pro Capture too) are shown as **one stack**: the cover photo
with two cards behind it and, at the top right, a series sign with the number of frames. **Click
that number**, or press **`S`**, to open the series in place. Its frames then follow one another
under an orange line, each with its number (`2/5`). To close it, click `‹ 1/5` on the first frame or
press `S` again. The photo's menu has **Open the series** and **Close the series** too.

- Bayerz recognises a series from what the camera wrote in each file: the drive mode, the frame
  number, the same camera, and frames taken one right after another (within 2 seconds for a burst
  and 10 for a bracket, with allowance for longer exposures).
- The cover is the frame with the most stars, or the first one if none has any.
- **Opening** a closed stack (double click, `Enter`) opens all its frames in tabs, and copying,
  moving or deleting it takes them all too. **Stars**, on the other hand, go only to the cover: to
  rate the other frames, open the series.
- The numbers in the bar, in the outings' headers and in the timeline count every frame.
- With a [filter](filters.md) on, a series contains only the frames that get through. If there is
  just one, it is shown as a single photo.
- Bayerz doesn't remember which series were open when you close it.
