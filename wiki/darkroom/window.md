# The window

A tour of the darkroom: its bars, tabs and menus, and what each part of the window is for.

```console
bayerz darkroom photo.ORF other.ORF
```

The photo sits in the middle of the window, with the module sidebar on the right (or on the left, if
you prefer: [Settings](settings.md#the-settings)) and two low bars at the top. Bayerz draws the
whole window itself, title bar included, in neutral greys, so that nothing around the photo affects
how you see its colours.

![The darkroom, in Italian: a grey metal mountain shelter mirrored in a small lake, before and after side by side; on the right the histogram and the module sidebar with a colour grading layer open on its three wheels; under the photo the tools and shooting data, then the filmstrip.](../images/screens/darkroom.webp "The darkroom: before and after side by side, a Colour grading layer open, the filmstrip below.")

## The title bar

- **The logo**, on the left. Click it to see the version and where your photos are developed (GPU or
  CPU), and click again to hide them.
- **The name of the photo**, in the middle.
- **The gear**, with Open photos…, Export… (for the photo shown, see [Exporting a
  photo](export.md)), Settings…, Commands…, Keyboard shortcuts, Documentation, Check for updates,
  Report a problem…, About Bayerz and Quit.
- **The window's buttons**: minimise, maximise, close.

Drag an empty part of the bar to move the window, double click it to maximise, and right click it
for the system's window menu.

## The tabs

Below the title bar there is a tab for each photo, as in a code editor:

- `<` and `>` go back and forward through the tabs you have looked at (`Alt+←`, `Alt+→`).
- The **Library** is always the first tab, with its four squares in orange, and you can't close it.
- Each photo has its own tab, which remembers its zoom and where you were in the sidebar. While a
  tab is opening it shows a small ring of dots; if it couldn't open the photo, it says why.
- [Settings](settings.md) (`Ctrl+,`) open in a tab too, with a gear. There is only ever one.
- `Ctrl+T` opens an empty tab and `Ctrl+W` closes one. `Ctrl+Tab` and `Ctrl+Shift+Tab` move from tab
  to tab, and `Ctrl+1`…`Ctrl+9` jump to one (1 is the Library, 9 the last).
- A photo stays open until you close its tab (`Ctrl+W` or the ×). `Esc` never leaves the darkroom:
  it only cancels what you are doing, such as a shape being drawn, a field or a panel. To go back to
  the Library and keep the photo open, click the Library's tab or press `Ctrl+1`.

## The filmstrip

The **filmstrip**, at the very bottom, shows the Library's photos in a row, in the same way as the
Library (filtered, and with each series as its top frame). The photo you are working on is outlined
in orange. Click another one to open it **in the same tab**, in place of the current photo. Nothing
is lost, because the edit and its history are already saved in the sidecar, and you can go back with
another click. If the photo you click has a tab of its own, you go to that tab instead.

`←` and `→` do the same with the previous and the next photo. When a control has the focus, after a
click on a slider or after `↑` `↓`, they change its value instead; `Esc` releases it. The wheel
scrolls the strip.

You can make the strip taller or shorter, from 40 to 200 pixels: drag its top edge, turn the wheel
over it while holding `Ctrl`, or press `Ctrl+↑` / `Ctrl+↓`. A double click on the edge goes back to
54 pixels. To show or hide it, press `F` or use its button at the right of the bar under the photo.
Bayerz remembers both choices. `Tab` hides the strip together with the other bars.

## Hiding everything but the photo

- `Tab` hides all the bars and panels and leaves only the photo. Press it again to bring them back.
- `Ctrl+B` hides just the sidebar. To make it wider or narrower (240 to 560 pixels), drag its edge;
  a double click on the edge goes back to 320.

## Commands by name

If you don't remember where something is, press `Ctrl+K` (or choose **Commands…** in the gear menu)
and type a few letters of what you want, such as `crop`, `undo` or `white`. `↑` `↓` move through the
results, `Enter` runs the chosen one and `Esc` closes the list. Each command shows its shortcut, so
you end up learning the ones you use most.

- When a photo is open you can find the modules too. A DEVELOP module is brought into view and
  opened, while an adjustment is added as a **new layer** on the whole photo.
- You can also jump to a tab of the sidebar, a section of the settings, another theme, or an open
  tab by the name of its photo.
- Commands that aren't available right now are dimmed and tell you why ("Choose a photo first").
- Capitals and accents don't matter. If you use Bayerz in Italian, you can search by the English
  names too.

`Ctrl+K` doesn't work while you are typing in a field or while a window such as Export is open.

## Sheets

The keyboard shortcuts (`?`) and About open on top of the window, and `Esc` closes them. In About,
the **Licences** button shows the licence of Bayerz (GNU AGPL 3.0 or later) and that of its font,
IBM Plex Sans (SIL Open Font License 1.1).

## After a crash

If Bayerz stopped because of an error, a line under the tabs tells you the next time you start it,
once. **See the report** shows what Bayerz recorded when it stopped, and **Dismiss** removes the
line. Until you dismiss it, or save, copy or open its report, **Report a problem…** in the gear menu
shows that crash; afterwards it shows the current session. Nothing is sent unless you send it
yourself: see [Reporting a bug](../troubleshooting.md#reporting-a-bug).

## Updates

**Check for updates**, in the gear menu (or `Ctrl+K`), looks for a newer version on GitHub. Bayerz
never does this on its own. If there is one, you see what has changed since yours. **Install**
downloads it, checks that it is signed with Bayerz's key and tries it before switching to it. If any
of these checks fails, nothing changes and you are told why.

You can close the sheet and keep working during the download. The new version starts the next time
you open Bayerz, or at once with **Restart now**, which also reopens the photos in your tabs. If
there are exports still to do, it asks first, as it does when you quit.

The previous version is kept, and **Back to …**, at the bottom of the sheet, returns to it from the
next start. Bear in mind that an older version may not be able to open edits made with a newer one.

If another version was installed in the meantime, from a terminal or from another window, nothing
changes and the sheet tells you. A version that is still running keeps its folder until you close
it.

> [!NOTE]
> If you didn't use the installer, Bayerz tells you about new versions but doesn't touch your copy:
> update it the way you installed it. The list of changes is in English.

**Documentation**, in the same menu, opens this wiki in your browser, at the pages for the version
you are using. If no browser can be opened, the address is copied to the clipboard.
