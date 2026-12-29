# Exporting a photo

The export window writes the photo shown as a JPEG, TIFF, PNG or WebP: its size, file, colour profile, sharpening, metadata, name and folder, with presets for the usual cases.

Open it with `Ctrl+E`, or **Export…** in the gear menu. It lies over the darkroom; `Esc`, **Cancel** or a click outside put it away. **Export** closes it and the photo is written in the background: the bar under the photo says "Exporting…", then what was written (size and weight) or why it could not be. You can go on editing meanwhile; the export uses the edit as it was when you pressed the button.

## Presets

Four come with Bayerz:

| Preset | What it writes |
| --- | --- |
| Web 2048 | JPEG 90, sRGB, longest side 2048 pixels, sharpened for a screen, named `{name}_web` |
| Instagram 4:5 | JPEG 90, sRGB, within 1080 × 1350 pixels (a landscape photo stays landscape), sharpened for a screen, named `{name}_ig` |
| Full size | JPEG 95, the whole photo in the colour profile Settings names, not sharpened |
| Print TIFF | TIFF 16 bits, the whole photo in the profile Settings names, sharpened for print, named `{name}_print` |

Change anything and the preset becomes yours to keep: **+ Save** asks a name and saves the settings under it (the same name again replaces it). Saved presets are listed under **Yours**; **Delete** forgets the one chosen. They are kept in `export-presets.zon` in Bayerz’s folder, with the settings you last exported with, so the window opens as you left it.

## Size

- **Long edge**: the longest side, in pixels.
- **Width × height**: with the chain on, type one side and the other follows the photo’s shape; with the chain off, the photo fits within both sides and keeps its shape.
- **Full size**: the photo as developed and cropped.
- **Percent**: a share of each side.

A photo is never made larger than it is. The size is reached by averaging the pixels each one covers, then **Sharpen for** sharpens the result at its own size: Screen for the finest detail, Print for about 300 pixels per inch (see [Sharpen](../modules/sharpen.md)).

## File and colour profile

JPEG has a **Quality** (90 is a good default); TIFF and PNG have **8 bits** or **16 bits** (TIFF is 16 bits unless you choose, PNG 16 in ProPhoto and Rec. 2020). WebP is always 8 bits, up to 16383 pixels a side, and comes in two kinds. **Lossless**: the same pixels as an 8-bit PNG in a smaller file (about a quarter smaller on our OM-1 photos in colour). **Smaller**: with a **Quality**, as JPEG, for the web and for sending; the colour is kept at half the size of the picture, so very thin lines of strong colour soften a little. A preset saved before there was a choice stays lossless. The **Colour profile** is the space the picture is written in, its profile embedded: the first choice is the one Settings names ([Settings](settings.md)), then sRGB (for screens and the web), Display P3, Adobe RGB (1998), ProPhoto RGB, Rec. 2020 and CMYK for a coated press (TIFF or JPEG only: PNG and WebP hold no CMYK). The command line’s [render](../command-line/render.md#output-colour-spaces) says more on each.

## Metadata

Three switches: **Shooting data** (camera, lens, owner, date and exposure), **Location** (where the photo was taken, off unless you turn it on: a photo shared with its position tells where you were) and **Signed** with Bayerz’s name and version as the software. All three off write no metadata at all.

## Name and folder

**Name** is the file’s name without its extension: `{name}` is the RAW’s name, `{variant}` the [variant](../editing/variants.md) exported, `{date}` the day the photo was taken (2026-12-01). Names may hold any letter (accented, of any script); a name that would be a path (`/`, `:`) has those characters made `_`. Invisible characters that would show a name in another order than it is stored are left out.

**Folder** empty writes beside the RAW; a folder name (`export`) writes into that folder beside the RAW, made when missing; a whole path (`/home/me/Pictures`, or `~/Pictures`) writes there. The menu beside it fills the usual ones (your pictures folder is the one your desktop names, such as `~/Immagini`, else `~/Pictures`), and the line under it says where the file goes.

An export never writes over a file: when the name is taken, `_2`, `_3` and so on are added. The line at the bottom of the window says the size, the format, the profile and the file’s name before you press **Export**.

## Exporting from the Library

Select photos in the Library (a click, `Ctrl` and `Shift` clicks, `Ctrl+A`, or a gallery's photos) and press `Ctrl+E`, choose **Export…** in the gear menu, or right-click one of them and choose **Export 12 photos…**. The same window opens, saying how many photos it will write instead of their sizes: each photo is written with the edit saved beside it (its sidecar, the variant it shows) and keeps its own proportions, so a landscape and a portrait both get the long edge you chose. A closed series exports all its frames.

**Export** closes the window at once and the photos are written in the background, one at a time, while you go on. A thumbnail waiting to be exported shows an arrow out of a tray. In the title bar, a mark says how far they are, in words and with a thin line under them:

| The mark says | Meaning |
| --- | --- |
| Exporting 12/40 | 12 of 40 photos finished |
| Waiting 12/40 | The darkroom is developing or reading a photo: the exports wait for it |
| Paused 12/40 | You paused them |
| Exported 40 · 2 failed | All done; 2 could not be written |

A click on it, or `Ctrl+Shift+E`, opens its panel: the photo being written, how many are left, the folder last written into, **Pause** (or **Resume**), **Cancel the rest**, **Open the folder** (shows the last file written in your file manager) and, when some failed, each one with why (the file cannot be read, it is no longer there, the disk is full…). **Clear** forgets them once the exports are over. When all are done the bar at the bottom says how many were written and where, and the mark stays a few seconds.

> [!NOTE]
> Quitting while photos wait asks what to do: **Wait, then quit** closes Bayerz once the last one is written, **Quit now** finishes the photo in hand and keeps the rest for the next start (they are listed in `export-queue.txt` in Bayerz's data folder), **Stay** goes back. Quitting a second time quits now. With two windows open each has its own exports; what a closed one left is taken over by the next that starts.

## From the command line

`bayerz render photo.ORF -o out.jpg --export-preset web` uses the same presets (`web`, `instagram`, `full`, `print`, or one you saved, by its name). See [render](../command-line/render.md).
