# Exporting a photo

The export window writes the photo shown as a JPEG, TIFF or PNG: its size, file, colour profile, sharpening, metadata, name and folder, with presets for the usual cases.

Open it with `Ctrl+E`, or **Export…** in the gear menu. It lies over the darkroom; `Esc`, **Cancel** or a click outside put it away. **Export** closes it and the photo is written in the background: the bar under the photo says "Exporting…", then what was written (size and weight) or why it could not be. You can go on editing meanwhile; the export uses the edit as it was when you pressed the button.

![The export window over the darkroom: the presets Web 2048, Instagram 4:5, Full size and Print TIFF and + Save; the size by long edge, 2048 px; JPEG at quality 90; the sRGB colour profile; sharpening for Screen; the metadata switches; the name {name}_web; and at the bottom the result, 1536 × 2048 JPEG 90 sRGB, with Cancel and Export](../images/screens/export.webp "The export window with the Web 2048 preset.")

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

JPEG has a **Quality** (90 is a good default); TIFF and PNG have **8 bits** or **16 bits** (TIFF is 16 bits unless you choose, PNG 16 in ProPhoto and Rec. 2020). The **Colour profile** is the space the picture is written in, its profile embedded: the first choice is the one Settings names ([Settings](settings.md)), then sRGB (for screens and the web), Display P3, Adobe RGB (1998), ProPhoto RGB, Rec. 2020 and CMYK for a coated press (TIFF or JPEG only: PNG holds no CMYK). The command line’s [render](../command-line/render.md#output-colour-spaces) says more on each.

## Metadata

Three switches: **Shooting data** (camera, lens, owner, date and exposure), **Location** (where the photo was taken, off unless you turn it on: a photo shared with its position tells where you were) and **Signed** with Bayerz’s name and version as the software. All three off write no metadata at all.

## Name and folder

**Name** is the file’s name without its extension: `{name}` is the RAW’s name, `{variant}` the [variant](../editing/variants.md) exported, `{date}` the day the photo was taken (2026-12-01). Names may hold any letter (accented, of any script); a name that would be a path (`/`, `:`) has those characters made `_`. Invisible characters that would show a name in another order than it is stored are left out.

**Folder** empty writes beside the RAW; a folder name (`export`) writes into that folder beside the RAW, made when missing; a whole path (`/home/me/Pictures`, or `~/Pictures`) writes there. The menu beside it fills the usual ones (your pictures folder is the one your desktop names, such as `~/Immagini`, else `~/Pictures`), and the line under it says where the file goes.

An export never writes over a file: when the name is taken, `_2`, `_3` and so on are added. The line at the bottom of the window says the size, the format, the profile and the file’s name before you press **Export**.

## From the command line

`bayerz render photo.ORF -o out.jpg --export-preset web` uses the same presets (`web`, `instagram`, `full`, `print`, or one you saved, by its name). See [render](../command-line/render.md).
