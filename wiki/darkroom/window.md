# The window

The darkroom's bars, tabs and menus, and what each part of the window is for.

```console
bayerz darkroom photo.ORF other.ORF
```

The darkroom is Bayerz's window: the photo in the middle, the module sidebar on the right
(or the left: [Settings](settings.md#the-settings)), two low bars on top. It draws everything itself, the title bar included, in neutral greys so
that nothing around the photo tints your judgement of its colour.

![The darkroom window. On top the title bar with the logo, the file name and the window buttons, then the tab bar with one tab, ruscello_live_nd.ORF, marked ND64. In the middle a photo of a snowy mountain stream on a grey backdrop. On the right the sidebar: the histogram, the Modules, Masks, History and Info tabs, the ADJUSTMENTS layers on top and the DEVELOP modules below. At the bottom the bar with the zoom, the tools, the shooting data and the view buttons](../images/screens/window.webp "The darkroom with a Live ND shot open.")

## The title bar

- **The logo**, on the left: a click slides out the version and where photos are developed
  (GPU or CPU); another click hides them.
- **The photo's name**, in the middle.
- **The gear**: Open photos…, Export… (the photo shown, see [Exporting a photo](export.md)),
  Settings…, Commands…, Keyboard shortcuts, Documentation, Check for updates,
  Report a problem…, About Bayerz, Quit.
- **The window's buttons**: minimise, maximise, close.

Drag the empty bar to move the window, double click it to maximise, right click it for the
system's window menu.

## The tabs

Under the title bar, one tab per photo, like a code editor's:

- `<` and `>` go back and forward through the tabs you have looked at (`Alt+←`, `Alt+→`).
- The **Library** is always the first tab, its four squares in orange; it never closes.
- Each photo has its own tab, with its own zoom and its own place in the sidebar. A tab
  still opening shows a small ring of dots; one that failed says why.
- [Settings](settings.md) (`Ctrl+,`) are a tab too, with a gear; there is only one.
- `Ctrl+T` opens an empty tab, `Ctrl+W` closes one, `Ctrl+Tab` and `Ctrl+Shift+Tab` move
  between them, `Ctrl+1`…`Ctrl+9` jump to one (1 the Library, 9 the last).
- A photo stays open until its tab closes (`Ctrl+W` or its ×). `Esc` never leaves the
  darkroom: there it only cancels (a shape being drawn, a field, a panel). To go back to the
  Library and keep the photo open, click the Library's tab or press `Ctrl+1`.

## The filmstrip

Under the bar under the photo, the **filmstrip** shows the Library's photos in a row, as the
Library shows them (filtered, a series as its top frame), the photo shown outlined in orange.
A click on another shows it **in the same tab**, in place of the one there: its edit and history
are already saved in its sidecar, so nothing is lost, and it comes back with the same click.
A photo that already has a tab of its own is shown in that tab instead. `←` and `→` do the same
with the photo before or after; while a control has the focus (after a click on a slider, or
`↑` `↓`), they move its value, and `Esc` lets it go. The wheel scrolls the strip.

Its pictures can be made taller or shorter, from 40 to 200 pixels: drag the strip's top edge,
turn the wheel with `Ctrl` held over the strip, or press `Ctrl+↑` / `Ctrl+↓`. A double click on
the edge puts them back to 54 pixels. Bayerz remembers the size.

`F`, or the strip button at the right of the bar under the photo, shows or hides it; Bayerz
remembers which. `Tab` hides it with the other bars.

## Hiding what is not the photo

- `Tab` hides every bar and panel, leaving the photo alone; `Tab` again brings them back.
- `Ctrl+B` hides the sidebar only. Drag its edge to make it wider or narrower (240 to 560
  pixels); a double click on the edge puts it back to 320.

## Commands by name

`Ctrl+K` (or the gear, **Commands…**) opens a search over everything you can do where you are.
Type a few letters of what you want: `crop`, `undo`, `white`. `↑` `↓` choose, `Enter` does it,
`Esc` closes with nothing done. Each command shows its key, so the ones you use often teach you
their shortcut.

- On a photo it also finds the modules: one of DEVELOP is brought in sight and opened, any
  adjustment can be added as a **new layer** on the whole photo.
- It also goes to the sidebar's tabs, to a section of the settings, to another theme, and to an
  open tab by the photo's name.
- A command that cannot be done yet is dimmed and says why ("Choose a photo first").
- Capitals and accents do not matter. In Italian, the English names are found too.

While you type in a field, or a window such as Export is open, `Ctrl+K` waits.

## Sheets

The keyboard shortcuts (`?`) and About open over the window. `Esc` closes them. About has a **Licences** button with the licence of Bayerz (GNU AGPL 3.0 or later) and
of its font, IBM Plex Sans (SIL Open Font License 1.1).

## After a crash

If Bayerz stopped because of an error, the next start says so in a line under the tabs, once. **See the report** shows what it wrote down when it stopped; **Dismiss** puts the line away. Until you dismiss it, or save, copy or open its report, **Report a problem…** in the gear menu shows that crash; after that, the session under way. Nothing is sent unless you send it: see [Reporting a bug](../troubleshooting.md#reporting-a-bug).

## Updates

Gear menu → **Check for updates** (or `Ctrl+K`) looks for a newer version on GitHub. Bayerz never looks by itself. When there is one, the sheet lists what is new since yours; **Install** downloads it, checks that it is signed with Bayerz's key, tries it, and only then switches to it. If any check fails nothing changes, and the sheet says why.

The version installed starts the next time Bayerz does. **Restart now** does it at once and opens the photos in your tabs again; with exports still to do it asks first, as quitting does. You can close the sheet and work on while it downloads.

The version before is kept: **Back to …** at the foot of the sheet returns to it, from the next start. An older version may not open edits made with a newer one.

If another version was installed meanwhile, from a terminal or another window, nothing is changed and the sheet says so. A version still running keeps its folder until it is closed.

> [!NOTE]
> A copy not installed with the installer is told of a new version but not changed: update it the way it was installed. The list of changes is in English.

**Documentation**, in the same menu, opens this wiki in your browser, at the pages of the version you use. With no browser to open, its address goes to the clipboard.
