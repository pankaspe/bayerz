# Troubleshooting

What to do when something does not work, and how to report a bug.

## The photo is developed on the processor, not the graphics card

The end of `render`’s line, and the title bar’s logo in the darkroom, say where a photo was
developed. In the darkroom a small processor in the bar under the photo marks a photo developed
there; hold the pointer over it for the reason, click it for the setting. If you have a graphics
card:

- Check that **Graphics card** in the [settings](darkroom/settings.md) is not Off.
- Check that a Vulkan driver is installed: `vulkaninfo --summary` should list your card
  (Mesa’s RADV for AMD, ANV for Intel, the proprietary driver for NVIDIA).
- `bayerz render photo.ORF -o test.jpg --backend gpu` fails with a message instead of falling
  back, which says what went wrong.

The processor gives the same picture, only slower.

## The darkroom says “The GPU stopped”

The graphics card’s driver reset the card while Bayerz was using it (a driver may do so when
one piece of work runs too long, or when the card itself fails). Everything Bayerz had on the
card is gone, so the darkroom opens the same photos again on the processor, with your edits:
they are saved as you make them. It stays on the processor until you start Bayerz again.

Bayerz sends a develop to the card in small pieces so that a slow integrated graphics card is
never kept busy long enough for its driver to give up. If it happens anyway, please report it
with the line `journalctl -k | grep -i hang` prints, the name of your graphics card and its driver
(`vulkaninfo --summary`).

## “not supported yet” (exit code 4)

The file is valid but Bayerz does not read it yet: another camera brand, a DNG
compressed as JPEG XL, a sensor with colours other than red, green and blue. See [Supported files](file-formats/supported-files.md).

## “malformed or damaged” (exit code 3)

The file is broken or not what its name says. Try another file from the same card; if the
camera’s own viewer opens it, please report it.

## The edit is locked in the darkroom

The photo’s sidecar could not be read (damaged, or written by a newer Bayerz). Nothing is
written over it. `bayerz get photo.ORF` prints the reason and the line; fix the line by hand,
or move the sidecar away to start fresh.

## The file dialog does not open

`Ctrl+O` uses the desktop portal (`xdg-desktop-portal` with your desktop’s backend). Without
it the darkroom shows the Library instead: a list of the folder’s photos to open by double
click. You can also name the photos when starting: `bayerz darkroom *.ORF`.

## A setting is not kept

Settings are written to `~/.config/bayerz/settings.zon`. If that folder cannot be written,
the darkroom says so once in its [log](darkroom/settings.md#the-log) and keeps working with the settings of this run. See
[settings.zon](file-formats/settings.md).

## `bayerz update` refuses

- A copy built from source is never updated: update it with `git` and build again.
- The release’s signature must check out: install `minisign`.
- `bayerz update --rollback` always goes back to the version you had.

## Reporting a bug

From the darkroom: gear menu → **Report a problem…** (or `Ctrl+K`, or Settings → Log). After a crash
the next start offers the same report by itself. It is shown whole: the version, your system and
graphics card, the crash if there was one and the last lines of [the log](darkroom/settings.md#the-log),
without your photos' names. Add a line on what you were doing, if you like, then:

- **Open GitHub** opens your browser on a new issue already filled in: read it, then send it. It
  needs a GitHub account, and anyone can read what is written there.
- **Copy** puts the report in the clipboard.
- **Save with the whole log…** writes a text file with everything the log holds, to attach to the
  issue: it helps when the report alone does not say enough.

Bayerz never sends anything by itself. If the problem can be repeated, set the log to *Detailed*
first (Settings → Log) and do it once more.

Open an issue on GitHub with the command you ran, what it printed, `bayerz version`, your
graphics card and, if you can share it, the RAW file. Exit code 70 means Bayerz itself leaked
memory: always a bug, please report it.
