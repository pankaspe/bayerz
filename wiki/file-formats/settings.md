# settings.zon

Where the darkroom keeps its settings, and what you can change by hand.

The file is called `settings.zon` and is in Bayerz’s folder, `$XDG_CONFIG_HOME/bayerz`, or
`~/.config/bayerz` if that variable is not set. Bayerz writes it as soon as you change a setting in
the window, or when you let go if you are dragging the edge of the sidebar. Options you give to
`bayerz darkroom` on the command line are never saved here.

```zig
.{
    .schema = 18,
    .theme = .dark,
    .clipping_marks = .colour,
    .backdrop = .grey,
    .margin = 24,
    .frame = 10,
    .sidebar_width = 320,
    .scope = .histogram,
    .modules_open = .one,
    .export_profile = .srgb,
    .thumbnails = .bayerz,
    .thumbnail_size = 172,
    .language = .automatic,
    .library_view = .rows,
    .library_names = .shown,
    .library_filters = .shown,
    .filmstrip = .shown,
    .filmstrip_size = 54,
    .animations = .shown,
    .folders = .tree,
    .log = .errors,
    .interface_size = 100,
    .graphics_card = .automatic,
    .density = .normal,
    .sidebar_side = .right,
    .navigator = .shown,
}
```

| Field | Values | Default |
| --- | --- | --- |
| `theme` | `.light`, `.medium`, `.dark` | `.dark` |
| `clipping_marks` | `.colour`, `.stripes` | `.colour` |
| `backdrop` | `.grey` (18 %), `.theme`, `.black`, `.white` | `.grey` |
| `margin` | Pixels round the photo, 0 to 100 | 24 |
| `frame` | The assessment frame, 1 to 20 % of the shorter side | 10 |
| `sidebar_width` | 240 to 560 pixels | 320 |
| `scope` | Atop the sidebar: `.histogram`, `.waveform`, `.parade`, `.vectorscope` | `.histogram` |
| `modules_open` | The sidebar's modules open `.one` at a time or `.many` | `.one` |
| `export_profile` | `.srgb`, `.display_p3`, `.adobe_rgb`, `.prophoto`, `.rec2020`, `.cmyk` | `.srgb` |
| `thumbnails` | The Library's: `.bayerz` (its own) or `.camera` (the camera's previews) | `.bayerz` |
| `thumbnail_size` | The Library's thumbnails' width, 96 to 320 pixels | 172 |
| `language` | `.automatic` (the system's), `.english`, `.italian` | `.automatic` |
| `library_view` | The Library's layout: `.grid`, `.rows`, `.columns` | `.rows` |
| `library_names` | Names under the Library's photos: `.shown`, `.hidden` | `.shown` |
| `library_filters` | The Library's [filter bar](../library/filters.md): `.shown`, `.hidden` | `.shown` |
| `filmstrip` | The darkroom's [filmstrip](../darkroom/window.md#the-filmstrip): `.shown`, `.hidden` | `.shown` |
| `animations` | Whether modules, panels, menus and the photo shown large in the Library move when they open and close: `.shown`, `.reduced` | `.shown` |
| `filmstrip_size` | The filmstrip's pictures' height, 40 to 200 pixels | 54 |
| `folders` | The Library's Folders tab: `.tree`, `.pinned` | `.tree` |
| `log` | What [the log](../darkroom/settings.md#the-log) takes: `.errors`, `.detailed` | `.errors` |
| `interface_size` | How large the interface is, in percent: 90, 100, 110, 125 or 150 | 100 |
| `graphics_card` | `.automatic`, `.off` (the CPU), or a card's numbers as `lspci -n` shows them, `"1002:73ef"` | `.automatic` |
| `density` | How close the sidebar's rows are: `.normal`, `.compact` | `.normal` |
| `sidebar_side` | Which side of the photo the sidebar is on: `.right`, `.left` | `.right` |
| `navigator` | The [navigator](../darkroom/viewing.md#the-navigator) over a photo zoomed in: `.shown`, `.hidden` | `.shown` |

You can edit the file by hand. If a value isn't valid, that setting goes back to its default, you
get a warning with the line number, and the other settings are read as usual. If the whole file
can't be read, all the settings go back to their defaults. The window opens in either case.

If the file was written by a newer Bayerz, this version reads the settings it knows and never writes
over the file. A file from an older version works too, and the settings it doesn't have yet get
these values:

- schema 1 (before 0.10.17): the scope at its default;
- schema 2 (before 0.11.6): modules open one at a time;
- schema 3 (before 0.11.40): exports in sRGB;
- schema 4 (before 0.12.4): Bayerz's own thumbnails;
- schema 5 (before 0.12.5): thumbnails 172 pixels wide;
- schema 6 (before 0.12.8): the system's language;
- schema 7 (before 0.12.11): the Library in rows, with names;
- schema 8 (before 0.12.12): the filter bar shown;
- schema 9 (before 0.12.16): the darkroom's filmstrip shown;
- schema 10 (before 0.12.18): animations shown;
- schema 11 (before 0.12.21): the filmstrip at 54 pixels;
- schema 12 (before 0.12.22): the folders as a tree;
- schema 13 (before 0.12.28): only errors in the log;
- schema 14 (before 0.13.3): the interface at 100 %;
- schema 15 (before 0.13.5): the best graphics card;
- schema 16 (before 0.13.6): the sidebar on the right, with rows at normal density;
- schema 17 (before 0.13.7): the navigator shown.
