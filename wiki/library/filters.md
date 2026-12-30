# Filtering and searching

Narrowing the grid down by stars, mode, camera, lens, day, ISO, focal length and tags, or by
typing.

The **filter bar**, under the line at the top, narrows down what the grid shows. In a folder it
filters the photos and leaves the folders in place. On the timeline it filters the photos of all
your Folders, and outings with nothing left to show disappear.

Each choice has a small number above it, which tells you **how many photos a click would show**,
given the choices already made. The ones you pick get a tick, bold text and an orange line
underneath; click them again to let them go. Choices that would show nothing are faded, but still
readable: the text has a contrast of at least 4.5:1 in every theme, and the faded ones 3:1.

| Group | Choices |
|---|---|
| **Type** | **RAW**, **JPG**, **Others** (PNG, TIFF, WebP) or **All**. The row is there only when the photos are not all of one kind. A RAW with its JPEG is of both. |
| **Stars** | **Any**, then five stars: click the third and only the photos with three stars show (again: any). **and more** beside them shows that many stars or more. The small number after the stars counts the photos of the star under the pointer, or of the one chosen. Then **Not rejected** and **Rejected**, **Edited** and **Not edited**. |
| **Mode** | The camera's modes: **Single** (none), **High Res**, **Live ND**, **HDR**, **Focus stack**, **Bracket**, **Burst** (and **Other** when there are some: live composite, live time, multiple exposure). Several at once show any of them. |
| **Camera**, **Lens** | The most common first, each camera by its model (its full name in the tooltip); the others behind **+N**, in a list. |
| **Day** | The newest days first; the others behind **+N**. |
| **ISO** | Every speed of the photos, lowest first; several at once show any of them. The ten most common show, the others behind **+N**. A range typed or from an older saved filter shows as one more choice: a click lets it go. |
| **Focal** | A histogram: one bar for each focal length (lengths share a bar when there are more than 16), as tall as the photos it would show. Two handles under it stop at the bars' edges: drag the nearer one; `←` `→` move the low one, with `Shift` the high one; a double click takes them all. A click on a bar takes only it, a second click all again. Beside it, the lengths chosen and how many photos they show. |
| **Tags** | The [tags](ratings.md#tags) of the photos, the most used first; the others behind **+N**. Several at once show the photos with any of them. **Untagged** shows those with none. The row is there only when some photo has a tag. |

The groups add up, so three stars with **and more** plus **Live ND** shows the Live ND photos with
three stars or more. As soon as you choose an ISO or a focal length, photos where that value isn't
known are left out.

**Search.** The field at the top (`Ctrl+F`) looks for what you type in the photo's name, camera,
lens and tags. You can also type the choices of the bar as words, and a few things the bar doesn't have:

| Typed | Shows |
|---|---|
| `alpi` | Photos with *alpi* in the name, camera, lens or a tag. |
| `camera:om` `lens:"12-40"` | The camera or lens holds those letters (`camera="OM-1"`: exactly that). |
| `iso>=3200` `focal<=50` `f<=4` | Comparisons (`>=`, `<=`, `>`, `<`, `=`); `focal` in millimetres, `f` the aperture. |
| `iso=200..800` `focal=12..` | A range; an end may be left out. |
| `type=raw` `type=jpg` `type=other` | Only the RAWs; only the JPEGs; only the PNGs, TIFFs and WebPs. |
| `iso=200,400` | Any of those speeds. |
| `stars=3` `stars>=3` `stars=0` | Exactly three stars; at least three; no stars. |
| `day=2025-04-23` | Taken that day. |
| `mode=high_res` | That mode (`single`, `high_res`, `live_nd`, `hdr`, `focus_stack`, `bracket`, `burst`, `other`). |
| `tag:rosa` `tag="Monte Rosa"` | A tag holds those letters; exactly that tag. |
| `tagged` `-tagged` | With at least one tag; with none. |
| `edited` `rejected` | Edited, rejected; `-edited`, `-rejected` the others (a `-` before any word turns it round). |

`Enter` takes you back to the photos. `Esc`, or the **×**, empties the field, and a second `Esc`
leaves it.

**Saved filters.** **Save…**, at the right of the **Saved** row, stores the filter under a name of
your choice. You then find it in that row, one click away, in bold while it is in use; a right click
removes it. Saved filters are kept in `~/.local/share/bayerz/filters.txt`, one per line: the name, a
tab, and the filter in the words listed above. **Clear** takes all the choices off.

The bar under the grid says how many photos get through the filter ("12 of 118 photos").
**Filters**, in the line at the top, hides the bar, and Bayerz remembers that. A filter goes on
working while the bar is hidden, and the line at the top tells you how many choices are active, with
**Clear** beside them. Folders outside your Folders have no index to filter by, so add them first.
The filter isn't kept when you close Bayerz.
