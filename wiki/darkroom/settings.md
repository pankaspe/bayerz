# Settings

What the Settings sheet changes, and where it is kept.

`Ctrl+,`, or **Settings…** in the gear menu.

| Setting | Choices |
| --- | --- |
| Language | Automatic (the default: the system's language, from `LC_ALL`, `LC_MESSAGES`, `LANG` or `LANGUAGE`; English when the system's is not one Bayerz speaks), English or Italiano. The change is immediate. Italian writes decimals with a comma (`+0,37 EV`) and names keys as an Italian keyboard does (Maiusc, Invio, Canc). File names, sidecars, presets' files, the command line and its messages stay in English |
| Theme | Light, medium or dark grey (dark by default); `Ctrl+Shift+L` or the button beside the gear goes to the next |
| Clipping marks | Colour (the default) or stripes |
| Behind the photo | Medium grey (18 %, the default), the theme's grey, black or white; the Library keeps the theme |
| Space around the photo | 12, 24 (the default) or 40 pixels |
| Assessment frame | The white frame's width: 3, 6 or 10 % (the default) of the shorter side |
| Modules open | One at a time (the default: the open module in focus, see [the sidebar](sidebar.md#one-module-at-a-time)) or any number |
| Export colour profile | sRGB (the default), Display P3, Adobe RGB (1998), ProPhoto RGB, Rec. 2020 or CMYK (coated press): what photos are written in unless an export says otherwise. The darkroom always shows sRGB. `bayerz render` follows `--profile` only |
| Animations | Shown (the default) or reduced. Shown: modules slide open and closed, the mask panel slides in beside the photo, menus and sheets fade, a photo shown large grows out of its thumbnail; all in about 0.15 s. Reduced: everything appears and leaves at once |
| Library thumbnails | Bayerz's own (the default: each photo developed small with its edit) or the camera's previews (quicker, the camera's look, no edit); see [the Library](library.md#the-grid) |

These settings, the sidebar's width and the scope atop it are kept for the next time, in `settings.zon` in
Bayerz's folder: `$XDG_CONFIG_HOME/bayerz`, or `~/.config/bayerz`. See
[settings.zon](../file-formats/settings.md).

Options given to `bayerz darkroom` on the command line (`--language`, `--theme`, `--stripes`…) last for
that run only and are never saved.
