# Glossary

The words these pages use, in plain language, from A to Z. Each word is a heading, so a
screen reader can jump from one to the next, and other pages can link straight to it.

## A to D

### AgX

The module that forms the picture at the end of the [pipeline](pipeline.md): it fits the
scene's light to what a screen can show. Named after silver halide (Ag is silver, X a
halide), the stuff of film. See [AgX](../modules/agx.md).

### Bayer filter

The pattern of red, green and blue filters over a camera sensor, one colour per pixel. See
[From sensor to picture](sensor-to-picture.md).

### Chroma

How colourful a colour is, from grey (none) to vivid. Used by masks.

### Clipping, clipped

Light beyond what something can hold. A sensor clips when a pixel is full; a display clips
at its brightest white. Clipped areas lose their detail.

### Demosaic

Estimating, for every pixel, the two colours its filter did not let through. See
[Demosaic](../modules/demosaic.md).

### Display-referred

Numbers that describe brightness on a screen, from 0 % to 100 %. The opposite of
scene-referred.

## E to L

### EV, stop

A step of light: +1 EV (one stop) is twice the light, −1 EV half. Exposure is set in EV.

### Feather

How softly a mask fades at its edges, and how closely it follows the edges in the photo.

### Highlights

The brightest parts of a photo. Also the module that rebuilds clipped ones. See
[Highlights](../modules/highlights.md).

### Hue

Which colour a colour is: red, yellow, green, blue… Shown round a circle, 0° to 360°.

### Instance

One copy of a module in an edit. White balance and exposure can have several, each with its
own values and mask. The first is the photo's own and is always there.

### Lightness

How light a colour looks, from black (0) to white (100). Used by masks.

### Linear

Numbers that grow in step with the light: twice the light, twice the number. The sensor's
counts and Bayerz's working light are linear.

## M to R

### Mask

A map of where an instance acts, pixel by pixel, from not at all to fully. See
[Masks](../editing/masks.md).

### Mid grey

The grey of a grey card, reflecting 18 % of the light. The reference point for exposure and
for AgX.

### Module

One step of the pipeline you can see and set in the sidebar: exposure, white balance, AgX…
See [How modules work](../modules/overview.md).

### Pipeline

The fixed chain of steps from the sensor's counts to the finished picture. See
[The pipeline](pipeline.md).

### RAW file

The sensor's counts as the camera saved them, with what the camera says about them. Not a
picture yet. The ones Bayerz reads are in [Supported files](../file-formats/supported-files.md).

### Rec. 2020

A wide colour space, used inside Bayerz for the light of the scene, with room for nearly
every colour a camera records.

## S to Z

### Scene-referred

Numbers that describe the light of the scene, with no upper limit. Bayerz edits this way
until AgX. See [Scene-referred](scene-referred.md).

### Sidecar

The small text file next to a photo (`photo.ORF.bz`) that holds your edit. The RAW itself is
never written to. See [The sidecar](../file-formats/sidecar.md).

### Snapshot

A saved moment of an edit's history, to come back to. See
[History and snapshots](../editing/history.md).

### sRGB

The colour space of most screens and of the web. Bayerz shows every picture in sRGB, and
writes it in sRGB unless you choose another profile.

### Tone mapping

Fitting a wide range of light into the narrower range of a display. AgX does it.

### Variant

A second (or third…) edit of the same photo, kept in the same sidecar. See
[Variants](../editing/variants.md).

### White balance

Making neutral what was neutral under the light of the scene: a white shirt white under
candlelight or blue shade. See [White balance](../modules/white-balance.md).
