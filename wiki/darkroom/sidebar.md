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
their detail.

Under the scope stands how the photo was taken, as the file says: focal length, aperture,
shutter and ISO, then the camera and the lens. It stays there on every tab; the rest of what the
file says is in [Info](#info).

Then four tabs: **Modules**, **Masks** (the edit's masks, named
first: see [Masks](../editing/masks.md#the-masks-tab)), **History** (see
[History and snapshots](../editing/history.md)) and **Info**.

## Info

What the file says about the photo, a row each, in four groups:

- **Camera**: the camera, its serial number, the lens, its serial number, the firmware.
- **Shot**: when it was taken (with the time zone the camera was set to), the camera's
  **Mode** (High Res, Live ND, HDR…), with the violet mark of its tab, the **Series** the photo
  belongs to (a bracket or a burst, and which frame it is), its **Megapixels**, shutter, aperture,
  ISO, exposure compensation, focal length (and its 35 mm equivalent when the file gives
  it), program, metering, flash and white balance.
- **Colour**: the space the camera makes its JPEG in (sRGB or Adobe RGB, as set in the
  camera; the RAW itself has none), the working space (linear Rec. 2020, wider than Adobe
  RGB), the screen's (sRGB) and the export profile (Settings).
- **File**: its name, its folder and the photo's size in pixels.

A row the file says nothing about is left out. The file is read by the sandboxed decoder,
as for `bayerz info` (see [info](../command-line/info.md)).

## The modules: a layer stack

Under **Modules** the modules are one stack, like layers: **the last applied on top**. The
order is the pipeline's and never changes.

- **DEVELOP**, anchored at the bottom: what every photo needs, on the whole photo and never
  masked. Top to bottom: AgX (which forms the picture), Exposure, Capture sharpening, White
  balance, Crop, Lens, Retouch, Raw denoise, Sensor. A click on its caption folds it. A padlock
  beside the caption says these take no mask.
- **ADJUSTMENTS**, above it, in their own room that scrolls: what you add to the photo, each
  through its mask. Empty, it says so.
- **+ Add an adjustment mask**, pinned at the very bottom: choose the module (Exposure, White
  balance, Graduated density, Vignette, Local contrast, Colour equalizer, Black and white, Colour grading, Sharpen), then where its mask starts: **Whole photo** first, or Shadows,
  Mid-tones, Highlights, Sky (see [Masks](../editing/masks.md)). The new layer opens, ready.

Each module is one row:

- a **stripe** at the left and an **icon** in the colour of its category: Raw (violet), Base
  (blue), Detail (green), Colour (rose), Effects (teal);
- its **name**; an adjustment shows its own name (Sky, Layer…), then its module, dimmer;
- at the right, **what it is set to**: +0.37 EV, As shot, Auto, Medium, Reconstruct, Off;
- an adjustment's **mask thumbnail**: its real mask, small and upright (white: the whole
  photo; a soft disc while it is read, a moment after the mask changes). A click opens the
  layer and its **mask panel** beside the sidebar, ready for **M** (again: closes the panel);
- its **eye**: closed, the module is off, its row dims and its value says Off. Modules that
  cannot be off (AgX, the photo's own White balance and Exposure) show a faint eye that does
  nothing; its tooltip says why. Capture sharpening is on until closed; Raw denoise is off
  until you choose a preset.

### Your presets

An open module has a **list button** in its row, beside ↺. Its menu holds:

- **Defaults**: the module's own values again;
- **the presets you saved** for this module, a check beside the one in use;
- **Save these values…**: the module's values kept under a name, up to 32 characters. The name of
  a preset you already have replaces it;
- **Rename or delete…**: the list of them.

A preset holds the values and not the mask, so one saved from an adjustment on the sky can go to
another on a face. Applying it is one change: `Ctrl+Z` takes it back. Photos keep the values they
were given: deleting a preset changes none of them. The closed row says the preset's name.

Crop, Retouch and Sensor have none. Up to 20 for each module, in `module-presets.zon` in Bayerz's
folder (`~/.config/bayerz`): copy the file to take them to another computer. To give a photo's
whole edit to others, masks included, see [Presets](../editing/presets.md).

### Sensor

The repairs of what the sensor and the lens recorded share one row, **Sensor**, at the bottom of DEVELOP:
they come first in the pipeline and are rarely touched. Its value says how highlights and
false colours are set (Reconstruct · Low). It has no eye: open, each part has its own line,
its name over a short hint, its control at the right:

- **Hot pixels** (stuck bright dots): a switch. See [Hot pixels](../modules/hot-pixels.md).
- **Highlights** (clipped light): Reconstruct, Clip or Off. See
  [Highlights](../modules/highlights.md).
- **Chromatic aberration** (colour edges to the corners): a switch. See
  [Chromatic aberration](../modules/chromatic-aberration.md).
- **Purple fringe** (purple rims on dark edges): Off, Low or High. See
  [Chromatic aberration](../modules/chromatic-aberration.md).
- **False colours** (dots on fine detail): Off, Low or High. See
  [Demosaic](../modules/demosaic.md).
- **Demosaic** (how colour is filled in): RCD, or X-Trans on Fujifilm's X-Trans sensors; shown only.

**Advanced** holds the hot pixels' threshold. **↺** puts all of them back to their defaults.
Each part is still its own module: the history, the sidecar and the command line name them
`hot_pixels`, `highlights`, `chromatic_aberration` and `demosaic`.

### Lens

The **Lens** row, above Raw denoise, undoes the distortion and the darker corners the camera
recorded for its lens. Open, it has two switches, **Distortion** and **Vignetting**, and a
line saying what the file records; its eye turns both off. See [Lens](../modules/lens.md).

### Retouch

The **Retouch** row, under Lens, covers small things (sensor dust, a twig, a trail in the sky)
with the picture from nearby. Open, it has **Retouch on the photo** (or **Q**), how it works,
and the spots one row each (**Spot 1 · Circle · Heal**, a click choosing it, its × taking it
away), with the chosen spot's fill, feather and opacity. Its value says how many spots there
are; its eye shows the photo without them. See [Retouch](../modules/retouch.md).

### Crop

The **Crop** row, between White balance and Lens, says the kept size in pixels and holds the
**Shape** menu, **Flip**, the **Angle** slider and two buttons: **Crop on the photo** (C) and
**Straighten** (R), which take up the tools on the photo. Its value says the shape and the
angle; its eye shows the whole photo again without forgetting the crop. See
[Crop](../modules/crop.md).

### Names and groups

**F2**, or **Rename** in a layer's right-click menu, edits an adjustment's name in place:
`Enter` keeps it, `Esc` leaves it. Typing its own name back takes the new one away. The name
is only shown: the history and the command line keep calling the layer by its own
(`exposure:sky`), and the rename is one change of the history.

**Ctrl+G**, or **Group the Exposure layers** in the menu, gathers every adjustment of that
module under one row, **Exposure ×3**, closed. A click opens it; its eye hides or shows them
all, as one change. **Ungroup** in its menu, or Ctrl+G again, lets them go. A group is kept
with the variant; it opens by itself when one of its layers is put in focus or added.

**Show**, at the top, lists every category or one alone. The tag button beside it writes each
module's category after its name.

### One module at a time

A click on a row opens it, and closes the one that was open, so the stack stays short and the
module you work on is the one in sight. The open row is lit, a bar in its **category's
colour** runs down the row and its controls, and its **↺** (back to the defaults; the
exposure's default is the camera's own, +0.37 EV on the OM-1) and, for an adjustment, its
**×** (take it out) appear in the row. Every other row steps back to a dimmer grey, so the
open one stands out; it also keeps its open chevron and its controls, so the focus is never
shown by colour alone. While a DEVELOP module is open, DEVELOP takes the room it needs and the
adjustments keep three rows. An open module starts with one short sentence on what it does.

Rows slide open and closed in a moment, so you see where the controls go; with
**Animations: Reduced** in [Settings](settings.md) they open and close at once.

**Shift+click** a second row to open it beside the first: to compare two exposures, say. A
plain click on another row goes back to one. In Settings, **Modules open: any number** lets
each row open and close its own (see [Settings](settings.md)).

Parameters marked advanced are folded under their own **Advanced** header; opened, they sit
in a drawer a step darker, sunk inside the module. A module whose
parameters come in groups (AgX: Input range, Curve, Look) shows a caption over each, and each group
has its own Advanced. What each module does is in [Modules](../modules/overview.md).

## AgX

Under the range, **Auto range** sets white and black from the photo's own light (see
[AgX](../modules/agx.md)); one change of the history for each. The line **Highlight
reconstruction: METHOD →** (or **off**) opens Sensor.

## Changing a value

- **Drag** a slider. The photo follows as you move; the change is saved when you let go.
- **Double click** a slider to put that value alone back to its default.
- **Type** a number: press `Enter` on a focused slider, type, `Enter` again.
- **The wheel** or the trackpad: begun over a slider's knob (no click needed), it moves the
  value in fine steps, `Shift` coarse; the knob lights while it holds the wheel, and one
  gesture is one change. A scroll begun anywhere else scrolls the sidebar, even when a knob
  passes under the pointer, until it pauses. On a touchpad a list goes on when you lift your
  fingers, and stops when you rest them; over a knob, fingers up always means more. With `Ctrl` held, the wheel moves any slider
  under the pointer.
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
