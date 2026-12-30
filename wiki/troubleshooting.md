# Troubleshooting

What to do when something does not work, and how to report a bug.

## The photo is developed on the processor, not the graphics card

You can see where a photo was developed at the end of `render`’s output line and, in the darkroom,
from the logo in the title bar. The darkroom also shows a small processor in the bar under a photo
that was developed there. Hold the pointer over it to read the reason, or click it to go to the
setting. If you have a graphics card:

- Check that **Graphics card** in the [settings](darkroom/settings.md) is not Off.
- Check that a Vulkan driver is installed. `vulkaninfo --summary` should list your card (with Mesa’s
  RADV for AMD, ANV for Intel, or the proprietary driver for NVIDIA).
- Run `bayerz render photo.ORF -o test.jpg --backend gpu`. With this option Bayerz doesn't switch to
  the processor, but stops with a message that tells you what went wrong.

The picture is the same on the processor, it just takes longer.

## The darkroom says “The GPU stopped”

This means that the graphics card’s driver reset the card while Bayerz was using it. A driver may do
this when one piece of work takes too long, or when the card itself has a problem. Everything Bayerz
had on the card is lost, so the darkroom opens the same photos again on the processor. Your edits
are safe, because they are saved as you make them. Bayerz keeps using the processor until you
restart it.

To avoid this, Bayerz sends the work to the card in small pieces, so that even a slow integrated
card is never busy long enough for its driver to give up. If it happens to you, please report it
with the line printed by `journalctl -k | grep -i hang`, the name of your graphics card and its
driver (`vulkaninfo --summary`).

## “not supported yet” (exit code 4)

The file is fine, but Bayerz can't read it yet. It may come from a camera that isn't supported, be a
DNG compressed as JPEG XL, or come from a sensor with colours other than red, green and blue. See
[Supported files](file-formats/supported-files.md).

## “malformed or damaged” (exit code 3)

The file is broken, or is not what its name says. Try another file from the same memory card. If the
camera’s own software can open the file, please report it.

## The edit is locked in the darkroom

Bayerz couldn't read the photo’s sidecar, either because it is damaged or because a newer Bayerz
wrote it. It won't write anything over it. `bayerz get photo.ORF` prints the reason and the line.
You can correct that line by hand, or move the sidecar elsewhere to start again.

## The file dialog does not open

`Ctrl+O` uses the desktop portal (`xdg-desktop-portal` with the backend for your desktop). If it
isn't there, the darkroom shows the Library instead, where you can open the folder’s photos with a
double click. You can also name the photos when you start Bayerz: `bayerz darkroom *.ORF`.

## A setting is not kept

Settings are saved in `~/.config/bayerz/settings.zon`. If Bayerz can't write to that folder, the
darkroom says so once in its [log](darkroom/settings.md#the-log) and keeps your settings only until
you close it. See [settings.zon](file-formats/settings.md).

## `bayerz update` refuses

- If you built Bayerz from source, `update` doesn't touch it. Update the code with `git` and build
  it again.
- The release’s signature has to be checked, and for that you need `minisign`: install it.
- `bayerz update --rollback` always takes you back to the version you had.

## Reporting a bug

In the darkroom, open the gear menu and choose **Report a problem…** (you also find it with `Ctrl+K`
and in Settings → Log). After a crash, Bayerz offers the same report the next time it starts. You
can read all of it before you do anything. It contains the version, your system and graphics card,
the crash if there was one, and the last lines of [the log](darkroom/settings.md#the-log), without
the names of your photos. If you like, add a line about what you were doing, then choose:

- **Open GitHub** to open your browser on a new issue that is already filled in. Read it, then send
  it. You need a GitHub account, and anyone can read what you write there.
- **Copy** to put the report on the clipboard.
- **Save with the whole log…** to write a text file with everything in the log. Attach it to the
  issue when the report alone doesn't say enough.

Bayerz never sends anything by itself. If you can repeat the problem, first set the log to
*Detailed* (Settings → Log), then do it once more.

Open an issue on GitHub with the command you ran, what it printed, the output of `bayerz version`,
your graphics card and, if you can share it, the RAW file. If the exit code is 70, Bayerz itself
leaked memory. This is always a bug, so please report it.
