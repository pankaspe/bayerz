# darkroom

Open photos in the darkroom, a window to develop them by eye.

```console
bayerz darkroom [FILE...] [OPTIONS]
```

Opens each FILE in a tab; with none, the Library of the current folder. The window itself is
described in [The darkroom](../darkroom/window.md).

| Option | What it does |
| --- | --- |
| `--cpu` | Develops and draws on the processor instead of the graphics card. |
| `--theme light\|medium\|dark` | The grey of the interface, for this run. |
| `--stripes` | Clipping shown as stripes instead of colour. |
| `--backdrop grey\|theme\|black\|white` | What lies behind the photo. |
| `--margin PX` | The space round the photo, in pixels. |
| `--assess` | Starts in the colour assessment view. |
| `--frame PCT` | The assessment frame’s width, 1 to 20 % of the shorter side. |
| `--history` | Opens the sidebar on the History tab. |
| `--memory MIB` | The most memory the RAWs kept open may take together (1024 by default). |
| `--timings` | Logs each develop and its phases. |

Options given here last for this run only; what you change in Settings is kept (see
[Settings](../darkroom/settings.md)).

## Pictures of the window

For tests and documentation, these write one frame to a PNG instead of opening a window, drawn
on the processor:

| Option | The frame |
| --- | --- |
| `--png OUT` | The photo fitted, split before and after, the clipping shown |
| `--png-plain OUT` | The photo fitted, nothing more |
| `--png-100 OUT` | The photo at 100 % |
| `--png-library OUT` | The Library |
| `--png-opening OUT` | The last file’s tab while it is read |
| `--png-cold OUT` | The first file’s tab from its thumbnail, once every photo was let go |

`--tour MS` shows each tab in turn, twice, MS milliseconds apart, then ends (to time a switch).
