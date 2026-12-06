# Settings

What the Settings sheet changes, and where it is kept.

`Ctrl+,`, or **Settings…** in the gear menu.

| Setting | Choices |
| --- | --- |
| Theme | Light, medium or dark grey (dark by default); `Ctrl+Shift+L` or the button beside the gear goes to the next |
| Clipping marks | Colour (the default) or stripes |
| Behind the photo | Medium grey (18 %, the default), the theme's grey, black or white; the Library keeps the theme |
| Space around the photo | 12, 24 (the default) or 40 pixels |
| Assessment frame | The white frame's width: 3, 6 or 10 % (the default) of the shorter side |
| Modules open | One at a time (the default: the open module in focus, see [the sidebar](sidebar.md#one-module-at-a-time)) or any number |

These settings, the sidebar's width and the scope atop it are kept for the next time, in `settings.zon` in
Bayerz's folder: `$XDG_CONFIG_HOME/bayerz`, or `~/.config/bayerz`. See
[settings.zon](../file-formats/settings.md).

Options given to `bayerz darkroom` on the command line (`--theme`, `--stripes`…) last for
that run only and are never saved.
