# Exporting a photo

Saving a finished photo as JPEG, TIFF, PNG or WebP, with the size, colour profile, sharpening and
metadata you want, and presets for the usual cases.

Press `Ctrl+E`, or choose **Export…** in the gear menu, to open the export window over the darkroom.
`Esc`, **Cancel** or a click outside close it. When you press **Export** the window closes and the
photo is written in the background. The bar under the photo says "Exporting…", then what was written
(size and weight), or why it couldn't be. You can go on editing in the meantime, since the export
uses the edit as it was when you pressed the button.

## Presets

Bayerz comes with four:

| Preset | What it writes |
| --- | --- |
| Web 2048 | JPEG 90, sRGB, longest side 2048 pixels, sharpened for a screen, named `{name}_web` |
| Instagram 4:5 | JPEG 90, sRGB, within 1080 × 1350 pixels (a landscape photo stays landscape), sharpened for a screen, named `{name}_ig` |
| Full size | JPEG 95, the whole photo in the colour profile Settings names, not sharpened |
| Print TIFF | TIFF 16 bits, the whole photo in the profile Settings names, sharpened for print, named `{name}_print` |

You can start from one of these, change what you like and save the result as your own preset: **+
Save** asks for a name (if you use an existing one, you replace it). Your presets are listed under
**Yours**, and **Delete** removes the chosen one. They are kept in `export-presets.zon`, in Bayerz's
folder, together with the settings of your last export, so the window opens the way you left it.

## Size

- **Long edge**: the length of the longest side, in pixels.
- **Width × height**: with the chain on, you type one side and the other follows the shape of the
  photo. With the chain off, the photo is fitted within both sides and still keeps its shape.
- **Full size**: the photo as you developed and cropped it.
- **Percent**: a percentage of each side.

Photos are never enlarged. To make one smaller, Bayerz averages the original pixels covered by each
new one. **Sharpen for** then sharpens the result at its final size: Screen for the finest detail,
Print for about 300 pixels per inch (see [Sharpen](../modules/sharpen.md)).

## File and colour profile

**JPEG** has a **Quality**, and 90 is a good choice for most photos. **TIFF** and **PNG** can have
**8 bits** or **16 bits**; unless you choose, TIFF uses 16, and so does PNG in ProPhoto and Rec.
2020.

**WebP** is always 8 bits, up to 16383 pixels a side, and comes in two kinds. **Lossless** keeps the
same pixels as an 8-bit PNG in a smaller file (about a quarter smaller on our OM-1 photos in
colour). **Smaller** has a **Quality**, like JPEG, and is meant for the web and for sending photos.
It stores colour at half the size of the picture, so very thin lines of strong colour come out
slightly softer. Presets saved before this choice existed stay lossless.

The **Colour profile** is the colour space the picture is written in, and the profile is embedded in
the file. The first choice is the one you set in [Settings](settings.md). Then come sRGB (for
screens and the web), Display P3, Adobe RGB (1998), ProPhoto RGB, Rec. 2020 and CMYK for a coated
press (only with TIFF or JPEG, because PNG and WebP can't hold CMYK). There is more about each on
the command line's [render](../command-line/render.md#output-colour-spaces) page.

## Metadata

There are three switches:

- **Shooting data**: camera, lens, owner, date and exposure.
- **Location**: where the photo was taken. It is off until you turn it on, because a photo shared
  with its position tells people where you were.
- **Signed**: Bayerz's name and version, as the software used.

With all three off, the file has no metadata at all.

## Name and folder

**Name** is the name of the file, without the extension. You can use `{name}` for the RAW's name,
`{variant}` for the [variant](../editing/variants.md) you are exporting and `{date}` for the day the
photo was taken (2026-12-01). Names can have letters from any script, accents included. Characters
that would turn the name into a path (`/`, `:`) become `_`, and invisible characters that would make
a name look different from what is stored are removed.

**Folder** decides where the file goes. Leave it empty to write beside the RAW. Type a folder's name
(`export`) to use that folder beside the RAW, which is created if it doesn't exist. Type a whole
path (`/home/me/Pictures`, or `~/Pictures`) to write there. The menu beside the field offers the
usual places (your pictures folder is the one set in your desktop, such as `~/Immagini`, or else
`~/Pictures`), and the line below shows where the file will go.

An export never overwrites a file: if the name is taken, Bayerz adds `_2`, `_3` and so on. Before
you press **Export**, the line at the bottom of the window shows the size, the format, the profile
and the file's name.

## Exporting from the Library

Select some photos in the Library (with a click, with `Ctrl` and `Shift`, with `Ctrl+A`, or from a
gallery), then press `Ctrl+E`, choose **Export…** in the gear menu, or right click one of them and
choose **Export 12 photos…**. The same window opens, with the number of photos in place of their
size. Each photo is exported with its saved edit (the sidecar, in the variant it shows) and keeps
its own proportions, so landscapes and portraits all get the long edge you chose. If a series is
closed, all its frames are exported.

When you press **Export** the window closes, and the photos are written in the background, one at a
time, while you go on working. Thumbnails waiting their turn show an arrow coming out of a tray. The
title bar shows the progress, in words and with a thin line underneath:

| The mark says | Meaning |
| --- | --- |
| Exporting 12/40 | 12 of 40 photos finished |
| Waiting 12/40 | The darkroom is developing or reading a photo: the exports wait for it |
| Paused 12/40 | You paused them |
| Exported 40 · 2 failed | All done; 2 could not be written |

Click it, or press `Ctrl+Shift+E`, to open the exports panel. It shows the photo being written, how
many are left and the last folder used, with **Pause** (or **Resume**), **Cancel the rest** and
**Open the folder** (which shows the last file written in your file manager). Photos that failed are
listed with the reason (the file can't be read, it is no longer there, the disk is full…), and once
the exports are over **Clear** removes them from the list. At the end the bar at the bottom tells
you how many photos were written and where, and the mark in the title bar disappears after a few
seconds.

> [!NOTE]
> If you quit while photos are waiting, Bayerz asks what to do. **Wait, then quit** closes it after
> the last one is written. **Quit now** finishes the current photo and keeps the others for the next
> start (they are listed in `export-queue.txt`, in Bayerz's data folder). **Stay** goes back. If you
> quit a second time, Bayerz closes at once. With two windows open, each has its own exports, and
> what one leaves behind when it closes is picked up by the next that starts.

## From the command line

`bayerz render photo.ORF -o out.jpg --export-preset web` uses the same presets: `web`, `instagram`,
`full`, `print`, or one of your own by its name. See [render](../command-line/render.md).
