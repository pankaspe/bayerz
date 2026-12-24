# Settings

What the Settings tab changes, and where it is kept.

`Ctrl+,`, or **Settings…** in the gear menu, opens a tab of its own, or goes back to it when it is
open. Its × or `Ctrl+W` closes it and shows the tab you came from; `Esc` does not leave it.

The sections are at the left: **Appearance** (theme, language, interface size, density, sidebar, animations), **Darkroom** (behind
the photo, space around it, assessment frame, clipping marks, modules open), **Library**
(thumbnails), **Export** (colour profile) and **Log**. Every change takes effect at once; there is
nothing to save. From the keyboard, `↑` and `↓` go through sections and settings, `Enter` opens a
section, `←` and `→` change a choice.

## The sample photo

Beside Appearance and Darkroom (above the settings in a narrow window) a small photo shows your
choices as you make them: what lies behind it, the space around it, and its clipped highlights and
shadows marked in colour or stripes. **Assessment frame** under it puts it in the white frame, on
18 % grey, as `A` does in the darkroom; choosing the frame's width shows it too.

## The settings

| Setting | Choices |
| --- | --- |
| Language | Automatic (the default: the system's language, from `LC_ALL`, `LC_MESSAGES`, `LANG` or `LANGUAGE`; English when the system's is not one Bayerz speaks), English or Italiano. The change is immediate. Italian writes decimals with a comma (`+0,37 EV`) and names keys as an Italian keyboard does (Maiusc, Invio, Canc). File names, sidecars, presets' files, the command line and its messages stay in English |
| Theme | Light, medium or dark grey (dark by default) |
| Interface size | 90, 100 (the default), 110, 125 or 150 % of the size your screen asks for: text, buttons and panels. The photo keeps its pixels, in the room that is left. A screen set to a fraction (125 %, 150 %) in your desktop is followed as it is, this comes on top |
| Density | Normal (the default) or compact: in the sidebar the sliders, the layers' rows and the buttons stand closer together, so that more fits without scrolling. The text keeps its size and nothing to press is under 24 pixels |
| Sidebar | At the right (the default) or at the left of the photo, and of the Library's photos. The mask panel goes with it, always between the sidebar and the photo |
| Navigator | Shown (the default) or hidden: the [whole photo, small](viewing.md#the-navigator), over one zoomed in (`N`) |
| Clipping marks | Colour (the default) or stripes |
| Behind the photo | 18 % grey (the default), the theme's grey, black or white; the Library keeps the theme |
| Space around the photo | 12, 24 (the default) or 40 pixels |
| Assessment frame | The white frame's width: 3, 6 or 10 % (the default) of the shorter side |
| Modules open | One at a time (the default: the open module in focus, see [the sidebar](sidebar.md#one-module-at-a-time)) or any number |
| Graphics card | Automatic (the default: the best card there is), Off (the CPU develops the photos and draws the window: slower, the same photo) or one of your cards by name. Under it, what is in use now. The choice takes effect when Bayerz is started again |
| Export colour profile | sRGB (the default), Display P3, Adobe RGB (1998), ProPhoto RGB, Rec. 2020 or CMYK (coated press): what photos are written in unless an export says otherwise. The darkroom always shows sRGB. `bayerz render` follows `--profile` only |
| Animations | Shown (the default) or reduced. Shown: modules slide open and closed, the mask panel slides in beside the photo, menus and sheets fade, a photo shown large grows out of its thumbnail, all in about 0.15 s; what you scroll on a touchpad goes on a little when you lift your fingers. Reduced: everything appears and leaves at once, and scrolling stops with your fingers |
| Library thumbnails | Bayerz's own (the default: each photo developed small with its edit) or the camera's previews (quicker, the camera's look, no edit); see [the Library](library.md#the-grid) |

| Log: what it takes | Errors only (the default) or detailed; see [The log](#the-log) |

## The log

Bayerz keeps a log on your computer, `bayerz.log` in `$XDG_STATE_HOME/bayerz` or
`~/.local/state/bayerz`, so that a problem leaves a trace even when Bayerz was not started from a
terminal. **It is never sent anywhere.** It holds at most about 1 MB: when the file is full it
becomes `bayerz.1.log`, and the one before goes.

- **Errors only**: errors, warnings, when Bayerz was opened and closed, its version, your system
  and graphics card, and a crash with where in the program it happened.
- **Detailed** adds the modules and tools you use, each step of an edit, how long developing took
  and anything that made the window wait. Turn it on to look into something slow or odd, do it
  again, then save the log.

**Save the log…** asks for a folder and writes `bayerz-log-DATE.txt` there, a text file you can
read before giving it to anyone. In it your photos are `photo-1.ORF`, `photo-2.ORF`… (the same
photo always the same number), folders are `folder-1`, and your home folder and user name are left
out. The log in its own folder does have your photos' names and paths: give the saved copy.

## Where they are kept

These settings, the sidebar's width and the scope atop it are kept for the next time, in `settings.zon` in
Bayerz's folder: `$XDG_CONFIG_HOME/bayerz`, or `~/.config/bayerz`. See
[settings.zon](../file-formats/settings.md).

Options given to `bayerz darkroom` on the command line (`--language`, `--theme`, `--stripes`…) last for
that run only and are never saved.
