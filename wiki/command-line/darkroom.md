# darkroom

Open photos in the darkroom, a window where you develop them by eye.

```console
bayerz darkroom [FILE...] [OPTIONS]
```

Each FILE opens in a tab, and a folder opens in the Library. If you don't name anything, you see the
Library of the current folder. A photo that is too large for the graphics card (more than 134
million pixels, or more than its memory can hold) is developed on the processor instead. The window
is described in [The darkroom](../darkroom/window.md).

| Option | What it does |
| --- | --- |
| `--cpu` | Develops and draws on the processor instead of the graphics card, for this run. |
| `--language auto\|en\|it` | The interface's language, for this run (auto: the system's). |
| `--theme light\|medium\|dark` | The grey of the interface, for this run. |
| `--stripes` | Clipping shown as stripes instead of colour. |
| `--backdrop grey\|theme\|black\|white` | What lies behind the photo. |
| `--margin PX` | The space round the photo, in pixels. |
| `--interface-size PCT` | How large text, buttons and panels are: 90, 100, 110, 125 or 150. |
| `--density normal\|compact` | How close the sidebar's rows are. |
| `--sidebar-side right\|left` | The side of the photo the sidebar is on. |
| `--filmstrip-size PX` | The [filmstrip](../darkroom/window.md#the-filmstrip)'s pictures this tall (40 to 200 pixels). |
| `--assess` | Starts in the colour assessment view. |
| `--frame PCT` | The assessment frame’s width, 1 to 20 % of the shorter side. |
| `--history` | Opens the sidebar on the History tab. |
| `--info` | Opens the sidebar on the Info tab; in the Library, on the chosen photo's Info. |
| `--open INSTANCE[,INSTANCE]` | Opens a module in the sidebar, in focus (`exposure`, `exposure:sky`), and a second one beside it. |
| `--shape N` | With `--open`: shape N (from 0) of the first instance's mask, edited on the photo. |
| `--tool crop\|straighten` | Takes up the crop or straightening tool on each photo opened. |
| `--export` | Opens the [export window](../darkroom/export.md) on the first photo. |
| `--place FOLDER` | Adds FOLDER to the Library's [Folders](../library/folders.md#folders) and shows it. |
| `--timeline` | Opens the Library on the [timeline](../library/timeline.md): the photos of all your Folders by date, in outings. |
| `--library-view grid\|rows\|columns` | The Library's [layout](../library/grid.md#three-layouts): cells of one size, rows of one height (the default) or columns of one width. |
| `--no-names` | The Library's photos without their names. |
| `--folders tree\|pinned` | The Library's [Folders](../library/folders.md#folders) tab as a tree (the default) or the pinned folders alone. |
| `--filter LINE` | Narrows the Library as its [filter bar](../library/filters.md) would; `LINE` as a saved filter, such as `"stars>=3 -rejected mode=high_res iso=..800 alpi"`. |
| `--memory MIB` | The most memory the RAWs kept open may take together (1024 by default). |
| `--timings` | Logs each develop and its phases. |

These options apply only this time. To change something for good, use
[Settings](../darkroom/settings.md).

## Pictures of the window

These options are for tests and documentation. Instead of opening a window, they write one frame to
a PNG, drawn on the processor:

| Option | The frame |
| --- | --- |
| `--png OUT` | The photo fitted, before and after split down the photo (`--compare horizontal` across it, `--compare side_by_side` two photos), the clipping shown; `--scope histogram\|waveform\|parade\|vectorscope` the scope atop the sidebar |
| `--png-plain OUT` | The photo fitted, nothing more |
| `--png-100 OUT` | The photo at 100 % |
| `--png-library OUT` | The Library, once every thumbnail of its folder is made (none kept in the cache), its first photo chosen |
| `--png-viewer OUT` | The Library's first photo shown large (Space), once it is made at the view's size; with `--info`, its Info beside it |
| `--png-compare OUT` | The Library's first four photos compared (Space with them selected) |
| `--png-filmstrip OUT` | The first photo with the [filmstrip](../darkroom/window.md#the-filmstrip) under it, once every thumbnail of the Library's folder is made |
| `--png-history OUT` | The photo as it was two changes ago, the pointer on that change in the [History](../editing/history.md) tab |
| `--png-report OUT` | The [report](../troubleshooting.md#reporting-a-bug) on a crash, one made up |
| `--png-updates OUT` | The [updates](../darkroom/window.md#updates) sheet, offering a version made up |
| `--png-menu OUT` | The Library's first three photos selected, the menu of a right click open |
| `--png-rename OUT` | The Library's rename sheet (F2) on its first photo |
| `--png-settings OUT` | The Settings tab, at its first section or at `--section look\|darkroom\|library\|exports\|log` (in the language `--language` names, English by default) |
| `--png-opening OUT` | The last file’s tab while it is read |
| `--png-cold OUT` | The first file’s tab from its thumbnail, once every photo was let go |
| `--png-exports OUT` | The Library with exports part way (12 of 40, 2 failed), the mark in the title bar and its panel open |
| `--png-export-batch OUT` | The export window on the Library's first three photos |

`--tour MS` shows each tab in turn, twice, MS milliseconds apart, and then closes. It is there to
time how long a switch takes.

`--drag MS` zooms the first photo to 100 % and changes its exposure as if you were holding the
slider, with a step every MS milliseconds (40 steps), then lets go and closes. With `--timings`, it
logs how soon each step was shown and how soon the sharp view came back after letting go.
`--drag-sweep KEY=FROM..TO` changes another value, for example `--drag-sweep agx.contrast=0..20`.
These changes are written to the photo's sidecar, so use a copy.
