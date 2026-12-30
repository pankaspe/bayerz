# Filtering and searching

Narrowing the grid by stars, mode, camera, lens, day, ISO and focal length, or by typing.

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
| **Type** | **RAW**, **JPG**, **Others** (PNG, TIFF, WebP) or **All**. The row is there only when the photos are not all of one kind. A RAW with its JPEG is of both. |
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
| `type=raw` `type=jpg` `type=other` | Only the RAWs; only the JPEGs; only the PNGs, TIFFs and WebPs. |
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
