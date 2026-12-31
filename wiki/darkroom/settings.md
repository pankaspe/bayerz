# Settings

What you can change in Bayerz, and where your choices are kept.

Press `Ctrl+,`, or choose **Settings…** in the gear menu. Settings open in a tab of their own, and
if it is already open you go back to it. Close it with its × or with `Ctrl+W`, and you return to the
tab you came from; `Esc` doesn't close it.

On the left are the sections: **Appearance** (theme, language, interface size, density, sidebar,
animations), **Darkroom** (behind the photo, space around it, assessment frame, clipping marks,
modules open), **Library** (thumbnails), **Export** (colour profile) and **Log**. Every change takes
effect at once, with nothing to save. From the keyboard, `↑` and `↓` move through sections and
settings, `Enter` opens a section, and `←` and `→` change a choice.

## The sample photo

Next to Appearance and Darkroom (or above them, in a narrow window) a small photo shows the effect
of your choices as you make them: what is behind it, the space around it, and its clipped highlights
and shadows in colour or stripes. **Assessment frame**, under the photo, puts it in the white frame
on 18 % grey, as `A` does in the darkroom. It also appears while you are choosing the width of the
frame.

## The settings

| Setting | Choices |
| --- | --- |
| Language | Automatic (the default), English or Italiano. Automatic follows the system's language, from `LC_ALL`, `LC_MESSAGES`, `LANG` or `LANGUAGE`, and uses English if Bayerz doesn't speak it. The change is immediate. In Italian, decimals have a comma (`+0,37 EV`) and the keys are named as on an Italian keyboard (Maiusc, Invio, Canc). File names, sidecars, preset files, and the command line with its messages stay in English |
| Theme | Light, medium or dark grey (dark by default) |
| Interface size | 90, 100 (the default), 110, 125 or 150 % of the size your screen asks for, for text, buttons and panels. The photo keeps its pixels, in the space that is left. If your desktop scales the screen by a fraction (125 %, 150 %), Bayerz follows it and adds this on top |
| Density | Normal (the default) or compact. Compact moves the sidebar's sliders, layer rows and buttons closer together, so you see more without scrolling. The text stays the same size, and nothing you can press is smaller than 24 pixels |
| Sidebar | At the right (the default) or at the left, both in the darkroom and in the Library. The mask panel follows it, always between the sidebar and the photo |
| Navigator | Shown (the default) or hidden. It is the [small view of the whole photo](viewing.md#the-navigator) that appears when you zoom in (`N`) |
| Clipping marks | Colour (the default) or stripes |
| Photo background | 18 % grey (the default), the theme's grey, black or white. The Library keeps the theme |
| Space around the photo | 12, 24 (the default) or 40 pixels |
| Assessment frame | The width of the white frame: 3, 6 or 10 % (the default) of the shorter side |
| Modules open | One at a time (the default, with the open module in focus: see [the sidebar](sidebar.md#one-module-at-a-time)) or more than one |
| Graphics card | Automatic (the default: the best card there is), Off, or one of your cards by name. With Off, the CPU develops the photos and draws the window: the photos are the same, but it is slower. Below the choice you see what is in use now. A change takes effect the next time you start Bayerz |
| Export colour profile | sRGB (the default), Display P3, Adobe RGB (1998), ProPhoto RGB, Rec. 2020 or CMYK (coated press). Photos are written in this profile unless an export says otherwise. The darkroom always shows sRGB, and `bayerz render` follows only `--profile` |
| Animations | Shown (the default) or reduced. When shown, modules slide open and closed, the mask panel slides in beside the photo, menus and sheets fade, and a photo shown large grows out of its thumbnail, all in about 0.15 s; touchpad scrolling glides on a little when you lift your fingers. When reduced, everything appears and disappears at once, and scrolling stops with your fingers |
| Library thumbnails | Bayerz's own (the default), where each photo is developed small with its edit, or the camera's previews, which are quicker but show the camera's look without your edit. See [the Library](../library/grid.md) |
| Log: what it takes | Errors only (the default) or detailed. See [The log](#the-log) |

## The log

Bayerz keeps a log on your computer, so that a problem leaves a trace even if you didn't start it
from a terminal. It is `bayerz.log`, in `$XDG_STATE_HOME/bayerz` or `~/.local/state/bayerz`. **It is
never sent anywhere.** It takes up at most about 1 MB: when the file is full it becomes
`bayerz.1.log`, replacing the one before.

- **Errors only** records errors and warnings, when Bayerz was opened and closed, its version, your
  system and graphics card, and, if it crashed, where in the program it happened.
- **Detailed** also records the modules and tools you use, each step of an edit, how long developing
  took and anything that kept the window waiting. If something is slow or odd, turn this on, make it
  happen again, and save the log.

**Save the log…** asks for a folder and writes `bayerz-log-DATE.txt` there, a text file you can read
before giving it to anyone. In this copy your photos are called `photo-1.ORF`, `photo-2.ORF`… (the
same photo always has the same number), folders are called `folder-1`, and your home folder and user
name are left out. The original log does contain the names and paths of your photos, so always share
the saved copy.

## Where they are kept

Bayerz keeps these settings in `settings.zon`, together with the width of the sidebar and the scope
you chose. The file is in its folder, `$XDG_CONFIG_HOME/bayerz` or `~/.config/bayerz`, and is
described in [settings.zon](../file-formats/settings.md).

Options you give to `bayerz darkroom` on the command line (`--language`, `--theme`, `--stripes`…)
only apply to that run and are never saved.
