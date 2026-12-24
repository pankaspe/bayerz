# darkroom

Open photos in the darkroom, a window to develop them by eye.

```console
bayerz darkroom [FILE...] [OPTIONS]
```

Opens each FILE in a tab; a folder opens in the Library; with none, the Library of the current
folder. A photo larger than the graphics card takes (more than 134 million pixels, or more than
its memory holds) is developed on the processor instead. The window itself is described in
[The darkroom](../darkroom/window.md).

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
| `--place FOLDER` | Adds FOLDER to the Library's [Folders](../darkroom/library.md#folders) and shows it. |
| `--timeline` | Opens the Library on the [timeline](../darkroom/library.md#the-timeline): the photos of all your Folders by date, in outings. |
| `--library-view grid\|rows\|columns` | The Library's [layout](../darkroom/library.md#three-layouts): cells of one size, rows of one height (the default) or columns of one width. |
| `--no-names` | The Library's photos without their names. |
| `--folders tree\|pinned` | The Library's [Folders](../darkroom/library.md#folders) tab as a tree (the default) or the pinned folders alone. |
| `--filter LINE` | Narrows the Library as its [filter bar](../darkroom/library.md#filtering) would; `LINE` as a saved filter, such as `"stars>=3 -rejected mode=high_res iso=..800 alpi"`. |
| `--memory MIB` | The most memory the RAWs kept open may take together (1024 by default). |
| `--timings` | Logs each develop and its phases. |

Options given here last for this run only; what you change in Settings is kept (see
[Settings](../darkroom/settings.md)).

## Pictures of the window

For tests and documentation, these write one frame to a PNG instead of opening a window, drawn
on the processor:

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

`--tour MS` shows each tab in turn, twice, MS milliseconds apart, then ends (to time a switch).

`--drag MS` zooms the first photo to 100 % and moves its exposure as a slider held, a step
every MS milliseconds (40 steps), then lets go and ends; with `--timings` it logs how soon each
step was shown and how soon the sharp view followed the let-go. `--drag-sweep KEY=FROM..TO`
moves another value, for example `--drag-sweep agx.contrast=0..20`. Edits write the photo's
sidecar: use a copy.
