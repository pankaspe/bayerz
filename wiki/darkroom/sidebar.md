# The module sidebar

The scope, the modules and their controls, how changes are saved, and what the file says about the
photo.

At the top of the sidebar there is a scope, calculated on the developed photo as you see it on
screen. The four icons in its top right corner choose which one (each has a tooltip, and the one in
use is in the accent colour). Bayerz remembers your choice.

- **Histogram**: how many pixels there are at each level of red, green and blue, with the dark ones
  on the left.
- **Waveform**: the brightness of the photo (luma), from its left side to its right. Black is at the
  bottom and white at the top, with lines at 0, 25, 50, 75 and 100 %.
- **RGB parade**: the same for red, green and blue, side by side.
- **Vectorscope**: the colours arranged round a circle, with grey at the centre and stronger colours
  further out. Small squares mark red, yellow, green, cyan, blue and magenta at 75 %, and a line
  from the centre shows where skin tones fall.

The histogram counts every pixel of the preview. The other three count one in four, which is enough
for the detail they show.

Under the scope you see how the photo was taken, according to the file: focal length, aperture,
shutter and ISO, then the camera and the lens. This stays in view whichever tab you open; for
everything else the file says, there is [Info](#info).

Below that are four tabs: **Modules**, **Masks** (the masks in your edit, with the named ones first:
see [Masks](../editing/masks.md#the-masks-tab)), **History** (see [History and
snapshots](../editing/history.md)) and **Info**.

## Info

Here you find what the file says about the photo, in four groups:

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

If the file says nothing about an item, its row is left out. The sandboxed decoder reads the file,
just as it does for `bayerz info` (see [info](../command-line/info.md)).

## The modules: a layer stack

In the **Modules** tab the modules are stacked like layers, with **the last one applied on top**.
The order is that of the pipeline, and it never changes.

- **DEVELOP**, at the bottom, holds what every photo needs. Its modules work on the whole photo and
  take no mask, as the padlock beside the title reminds you. From top to bottom: AgX (which forms
  the picture), Exposure, Capture sharpening, White balance, Crop, Lens, Retouch, Raw denoise,
  Sensor. Click the title to fold the section.
- **ADJUSTMENTS**, above it, holds what you add to the photo, each layer with its own mask. This
  part scrolls on its own, and tells you when it is empty.
- **+ Add an adjustment mask**, always at the very bottom, adds a layer. First choose the module
  (Exposure, White balance, Graduated density, Vignette, Local contrast, Colour equalizer, Black and
  white, Colour grading, Sharpen), then where its mask starts from: **Whole photo**, or Shadows,
  Mid-tones, Highlights, Sky (see [Masks](../editing/masks.md)). The new layer opens, ready to use.

Each module is one row, with:

- a **stripe** at the left and an **icon**, both in the colour of its category: Raw (violet), Base
  (blue), Detail (green), Colour (rose), Effects (teal);
- its **name**. An adjustment shows its own name first (Sky, Layer…), then the module's, dimmer;
- its **current setting**, at the right: +0.37 EV, As shot, Auto, Medium, Reconstruct, Off;
- for an adjustment, a **thumbnail of its mask**, where white is the part it acts on. For a moment
  after you change the mask, while it is read again, you see a soft disc instead. Click the
  thumbnail to open the layer and its **mask panel** beside the sidebar, ready for **M**; click
  again to close the panel;
- its **eye**, which switches the module off. The row dims and its setting says Off. AgX and the
  photo's own White balance and Exposure can't be switched off, so their eye is faint, and its
  tooltip explains why. Capture sharpening is on until you switch it off, Raw denoise is off until
  you choose a preset.

### Your presets

When a module is open, its row has a **list button** beside ↺. In its menu you find:

- **Defaults**, to go back to the module's own values;
- **the presets you saved** for this module, with a tick beside the one in use;
- **Save these values…**, to keep the current values under a name of up to 32 characters. If you use
  the name of an existing preset, you replace it;
- **Rename or delete…**, which lists them all.

A preset holds the values but not the mask, so you can save one from an adjustment on a sky and use
it on a face. Applying a preset counts as one change, which `Ctrl+Z` takes back. Photos keep the
values they were given, so deleting a preset doesn't change any of them. When the row is closed, it
shows the preset's name.

Crop, Retouch and Sensor have no presets. You can save up to 20 for each module. They are kept in
`module-presets.zon`, in Bayerz's folder (`~/.config/bayerz`): to use them on another computer, copy
that file. If you want to give a photo's whole edit to other photos, masks included, see
[Presets](../editing/presets.md).

### Sensor

The corrections for what the sensor and the lens recorded are gathered in one row, **Sensor**, at
the bottom of DEVELOP. They come first in the pipeline, and you will rarely need to touch them. The
row shows how highlights and false colours are set (Reconstruct · Low), and has no eye. When you
open it, each correction has its own line, with a short hint under the name and the control at the
right:

- **Hot pixels** (stuck bright dots): a switch. See [Hot pixels](../modules/hot-pixels.md).
- **Highlights** (clipped areas): Reconstruct, Clip or Off. See
  [Highlights](../modules/highlights.md).
- **Chromatic aberration** (colour edges towards the corners): a switch. See
  [Chromatic aberration](../modules/chromatic-aberration.md).
- **Purple fringe** (purple rims against bright light): Off, Low or High. See
  [Chromatic aberration](../modules/chromatic-aberration.md).
- **False colours** (coloured dots on fine detail): Off, Low or High. See
  [Demosaic](../modules/demosaic.md).
- **Demosaic** (how colours are worked out): RCD, or X-Trans on Fujifilm's X-Trans sensors; shown only.

The threshold for hot pixels is under **Advanced**. **↺** puts everything back to its defaults. Each
correction is still a separate module, and that is how the history, the sidecar and the command line
name them: `hot_pixels`, `highlights`, `chromatic_aberration` and `demosaic`.

### Lens

The **Lens** row, above Raw denoise, corrects the distortion and the dark corners, using what the
camera recorded about its lens. It has two switches, **Distortion** and **Vignetting**, and a line
that says what the file contains; the eye turns both off. See [Lens](../modules/lens.md).

### Retouch

The **Retouch** row, under Lens, covers small things (sensor dust, a twig, a trail in the sky) with
picture taken from nearby. When it is open you find **Retouch on the photo** (or **Q**), a short
explanation, and a row for each spot (**Spot 1 · Circle · Heal**): click a row to choose the spot,
or its × to remove it. Below are the fill, feather and opacity of the chosen spot. The closed row
says how many spots there are, and its eye shows the photo without them. See
[Retouch](../modules/retouch.md).

### Crop

The **Crop** row, between White balance and Lens, shows the size you are keeping, in pixels. It has
the **Shape** menu, **Swap**, the **Angle** slider and two buttons that start the tools on the
photo, **Crop on the photo** (C) and **Straighten** (R). The closed row shows the shape and the
angle. Its eye brings back the whole photo without forgetting the crop. See
[Crop](../modules/crop.md).

### Names and groups

To rename an adjustment, press **F2** or choose **Rename** in the layer's right-click menu, and type
directly in the row: `Enter` confirms, `Esc` cancels. If you type the original name again, yours is
removed. The new name is only for display. The history and the command line go on using the original
one (`exposure:sky`), and renaming counts as one change in the history.

To gather all the adjustments of one module under a single row, such as **Exposure ×3**, press
**Ctrl+G** or choose **Group the Exposure layers** in the menu. Click the row to open it, or its eye
to hide or show all of them in one go. **Ungroup**, or Ctrl+G again, separates them. A group is kept
with the variant, and opens by itself when you choose or add one of its layers.

**Show**, at the top, lists all the categories or just one. The tag button beside it writes each
module's category after its name.

### One module at a time

When you click a row it opens, and the one that was open closes. This keeps the stack short, with
the module you are working on in view. The open row is lit, and a bar in the **colour of its
category** runs down beside it and its controls. The row also gets **↺**, which goes back to the
defaults (for exposure that is the camera's own, +0.37 EV on the OM-1), and, if it is an adjustment,
**×** to remove it. The other rows fade to a dimmer grey. You can still recognise the open one
without colour, by its chevron and its controls. While you have a DEVELOP module open, DEVELOP takes
the space it needs and the adjustments keep three rows. Each open module starts with a short
sentence that says what it does.

Rows slide open and closed, so you can follow where the controls go. If you prefer no movement,
choose **Animations: Reduced** in [Settings](settings.md).

**Shift+click** a second row to keep both open, for example to compare two exposures. A normal click
on another row goes back to one. If you would rather open and close each row independently, choose
**Modules open: more than one** in [Settings](settings.md).

Less common parameters are folded under **Advanced**, in a slightly darker drawer inside the module.
If a module's parameters are divided into groups (AgX has Input range, Curve and Look), each group
has its own title and its own Advanced. [Modules](../modules/overview.md) explains what each module
does.

## AgX

Under the range, **Auto range** sets white and black from the light in the photo (see
[AgX](../modules/agx.md)); each of the two is one change in the history. The line **Highlight
reconstruction: METHOD →** (or **off**) opens Sensor.

## Changing a value

- **Drag** a slider and the photo changes as you move. The change is saved when you let go.
- **Double click** a slider to put just that value back to its default.
- **Type** a number: press `Enter` on the active slider, type it, and press `Enter` again.
- **Turn the wheel**, or use two fingers on a touchpad, over a slider's knob. There is no need to
  click: the knob lights up, and the value moves in fine steps, or in larger ones with `Shift`. The
  whole gesture counts as one change. If you start scrolling anywhere else, the sidebar scrolls, and
  it keeps scrolling until you pause even if a knob passes under the pointer. On a touchpad lists
  glide on when you lift your fingers and stop when you touch the pad again; over a knob, moving
  your fingers up always increases the value. With `Ctrl` held, the wheel moves any slider under the
  pointer.
- **Use the keyboard**: `↑` `↓` go from one control to another, `←` `→` change the value, `Tab` goes
  to the next field while you are typing, `Esc` leaves.

Each change is one entry in the history, and is written to the photo's sidecar as soon as you make
it. There is no Save button, and you lose nothing when you close the window.

## White balance

The **Light** list has the presets: As shot, Auto, Daylight, Cloudy, Shade, Tungsten, Fluorescent,
Flash and Custom. When you choose one, Temperature and Tint show its values. If you then move either
of them, the light becomes Custom, starting from there.

With **Pick a neutral area** you click, or drag over, something in the photo that should be grey,
and Bayerz sets the light so that it is. `Esc` cancels.

## When the sidecar cannot be read

If a photo's sidecar is damaged, or was written by a newer version of Bayerz, the photo opens with
its edit locked. You can look at it but not change it, and the file is never overwritten.
