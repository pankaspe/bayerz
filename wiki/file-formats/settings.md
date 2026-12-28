# settings.zon

Where the darkroom keeps its settings between runs, and what a hand edit may change.

The file is `settings.zon` in Bayerz’s folder: `$XDG_CONFIG_HOME/bayerz`, or
`~/.config/bayerz` when that is not set. It is written as soon as a setting is changed in the
window (a drag of the sidebar’s edge: when you let go). Options given to `bayerz darkroom` on
the command line are never saved.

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

The file may be edited by hand. A value Bayerz refuses leaves that setting at its default,
with one warning naming the line; the other settings are still read. A file that cannot be
read at all gives the defaults. Neither stops the window. A file written by a newer Bayerz is
read for what this one knows and never written over. A file of schema 1 (before 0.10.17)
reads as it is, the scope at its default; one of schema 2 (before 0.11.6) with modules open
one at a time; one of schema 3 (before 0.11.40) exports in sRGB; one of schema 4 (before
0.12.4) shows Bayerz's own thumbnails; one of schema 5 (before 0.12.5) at 172 pixels; one of
schema 6 (before 0.12.8) in the system's language; one of schema 7 (before 0.12.11) lays the
Library out in rows, with names; one of schema 8 (before 0.12.12) shows the filter bar; one of schema 9 (before 0.12.16)
shows the darkroom's filmstrip; one of schema 10 (before 0.12.18) shows animations; one of
schema 11 (before 0.12.21) shows the filmstrip at 54 pixels; one of schema 12 (before 0.12.22) the
folders as a tree; one of schema 13 (before 0.12.28) logs errors only;
one of schema 14 (before 0.13.3) draws the interface at 100 %; one of schema 15 (before 0.13.5)
uses the best graphics card; one of schema 16 (before 0.13.6) has the sidebar at the right, its
rows at normal density; one of schema 17 (before 0.13.7) shows the navigator.
