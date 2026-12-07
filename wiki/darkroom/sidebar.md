# The module sidebar

The scope, the modules and their controls, how a change is made and saved, and the photo's
information.

At the top of the sidebar is a scope of the photo as developed, as the screen shows it. Four
icons in its top right corner pick which (each has a tooltip; the one shown is in the accent
colour), and the choice is kept for the next time:

- **Histogram**: how many pixels at each level of red, green and blue, dark on the left.
- **Waveform**: the photo's brightness (luma) from left to right as it is across the photo,
  black at the bottom, white at the top; lines at 0, 25, 50, 75 and 100 %.
- **RGB parade**: the same for red, green and blue, side by side.
- **Vectorscope**: the colours round a circle, grey at the centre, the stronger the farther
  out; small squares mark red, yellow, green, cyan, blue and magenta at 75 %, and a line
  from the centre the way skin tones lie.

The histogram counts every pixel of the preview; the others one pixel in four, enough for
their detail. Under the scope, three tabs: **Modules**, **History** (see
[History and snapshots](../editing/history.md)) and **Info**.

## Info

What the file says about the photo, a row each, in three groups:

- **Camera**: the camera, its serial number, the lens, its serial number, the firmware.
- **Shot**: when it was taken (with the time zone the camera was set to), shutter, aperture,
  ISO, exposure compensation, focal length (and its 35 mm equivalent when the file gives
  it), program, metering, flash and white balance.
- **File**: its name, its folder and the photo's size in pixels.

A row the file says nothing about is left out. The file is read by the sandboxed decoder,
as for `bayerz info` (see [info](../command-line/info.md)).

## The modules

The modules are grouped by task in tabs under **Modules**:

- **Masks**: every adjustment added with a mask, from all the tabs, under the name of the tab
  its module belongs to (BASE, DETAIL…), in the order the picture goes through them, much
  like a list of layers. A click on one opens it at its **Mask** part, ready for **M**.
  Empty, it says so.
- **Base**: Highlights, White balance, Exposure, AgX.
- **Detail**: Hot pixels, Denoise, Capture sharpening, Sharpen.
- **Colour** and **Effects** appear once they have modules.

A small dot after a tab's name says something there is changed from the defaults (a module
set otherwise, switched on or off, a masked adjustment); its tooltip says so too.

The sidebar opens on **Base**. `Alt+1`, `Alt+2`, `Alt+3` choose the tabs in the order shown
(each tab's tooltip names its key). Within a tab the modules are in the order the picture goes
through them, top to bottom; a note under the list says so: Bayerz works on the light of the
scene, as the camera took it in, until AgX forms the picture for the screen. An open module
starts with one short sentence on what it does. Whatever folds shows **[+]** while closed and
**[−]** while open, in the accent colour.

Every module's header holds the same things, in the same places:

- **[+]** or **[−]** and its name (a click folds or opens it);
- three small **red, green and blue dots** after the name of a module that works on the raw,
  before the demosaic (Hot pixels, Highlights, Denoise; the tooltip says so);
- the **mask icon**: an outline (a frame with an empty disc) where the module can take a
  mask, filled in the accent colour where it has one, none where it takes none. A click opens
  the module at its **Mask** part;
- an **×** on an instance added with a mask, to take it out;
- **↺**, which puts its values back to the defaults (faint while they are the defaults
  already); the exposure's default is the camera's own (+0.37 EV on the OM-1);
- its **switch**. It is always there: where a module cannot go off (AgX, and the photo's own
  White balance and Exposure) it is locked on, dimmed, and its tooltip says why. Hot pixels,
  Highlights and Capture sharpening are on until switched off; Denoise and Sharpen off until
  switched on.

Instances added with a mask are listed under their module, indented. **+ Add a masked
adjustment**, under each tab's modules, adds one: choose the module (White balance or
Exposure in Base; in Detail it goes straight on to Sharpen), then a start (see
[Masks](../editing/masks.md)).

### One module at a time

Opening a module closes the one that was open, so the list stays short and the module you
work on is the one in sight: it is **in focus**, an accent bar down the left of its header and
drawer, while the other modules' names step back to a quieter grey and regular weight (the
open one also keeps its **[−]** and its drawer, so the focus is never shown by colour alone).
Opened, it moves to the top of the list when the list can scroll that far. Its header again,
or `←` when the header is focused, closes it.

**Shift+click** a second module's header to open it beside the first, both in focus: to
compare two masked exposures, say. A plain click on another header goes back to one. In
Settings, **Modules open: any number** lets each header open and close its own module, as
before 0.11.6 (see [Settings](settings.md)).

Parameters marked advanced are folded under their own **Advanced** header; opened, they sit
in a drawer a step darker, sunk inside the module. A module whose
parameters come in groups (AgX: Input range, Curve, Look) shows a caption over each, and each group
has its own Advanced. What each module does is in [Modules](../modules/overview.md).

## AgX

Under the range, **Auto range** sets white and black from the photo's own light (see
[AgX](../modules/agx.md)); one change of the history for each. The line **Highlight
reconstruction: METHOD →** (or **off**) opens Highlights.

## Changing a value

- **Drag** a slider. The photo follows as you move; the change is saved when you let go.
- **Double click** a slider to put that value alone back to its default.
- **Type** a number: press `Enter` on a focused slider, type, `Enter` again.
- **The wheel**: over a focused slider, or with `Ctrl` held over any slider, it moves the
  value; `Shift` makes the steps finer. Otherwise the wheel scrolls the sidebar.
- **The keyboard**: `↑` `↓` move the focus between controls, `←` `→` change the value,
  `Tab` goes to the next field while typing, `Esc` leaves.

Every change is one entry of the history, saved in the photo's sidecar as soon as it is made.
There is no Save button and nothing to lose when the window closes.

## White balance

The **Light** list holds the presets: As shot, Auto, Daylight, Cloudy, Shade, Tungsten,
Fluorescent, Flash, Custom. While a preset is chosen, Temperature and Tint show that preset's
light; moving either makes the light Custom, starting from there.

**Pick a neutral area**: click on, or drag over, something in the photo that should be grey;
the light is set so that it is. `Esc` gives up.

## When the sidecar cannot be read

If a photo's sidecar is damaged or was written by a newer Bayerz, the photo opens with its
edit locked: you can look, but no change is made, and the sidecar is never written over.
