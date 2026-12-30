# Glossary

The words used in these pages, explained simply, from A to Z. Each one is a heading, so a screen
reader can jump from word to word and other pages can link to it.

## A to D

### AgX

The module that forms the picture at the end of the [pipeline](pipeline.md), fitting the light of
the scene to what a screen can show. The name comes from silver halide, the light-sensitive part of
film (Ag is silver, X a halide). See [AgX](../modules/agx.md).

### Bayer filter

The pattern of red, green and blue filters over a camera sensor, one per pixel. See [From sensor to
picture](sensor-to-picture.md).

### Chroma

How colourful a colour is, from grey (none at all) to vivid. Masks use it.

### Clipping, clipped

What happens to light beyond the maximum. A sensor clips when a pixel is full, a display when it
reaches its brightest white. Clipped areas lose their detail.

### Demosaic

The step that estimates, for every pixel, the two colours its filter did not let through. See
[Demosaic](../modules/demosaic.md).

### Display-referred

Said of numbers that describe brightness on a screen, from 0 % to 100 %, as opposed to
scene-referred ones.

## E to L

### EV, stop

The unit photographers measure light in. +1 EV (one stop) is twice the light, −1 EV half. Exposure
is set in EV.

### Feather

How softly a mask fades out at its edges, and how closely it follows the edges in the photo.

### Highlights

The brightest parts of a photo, and also the name of the module that rebuilds the clipped ones. See
[Highlights](../modules/highlights.md).

### Hue

What we usually mean by the name of a colour: red, yellow, green, blue… It is shown round a circle,
from 0° to 360°.

### Instance

One copy of a module in your edit. White balance and exposure can have several, each with its own
values and mask. The first one belongs to the whole photo and is always there.

### Lightness

How light a colour looks, from black (0) to white (100). Masks use it.

### Linear

Said of numbers that grow in step with the light: twice the light, twice the number. The sensor data
and the light Bayerz works on are both linear.

## M to R

### Mask

A map that says how strongly an instance acts on each pixel, from not at all to fully. See
[Masks](../editing/masks.md).

### Mid grey

The grey of a grey card, which reflects 18 % of the light. Exposure and AgX use it as their
reference point.

### Module

A step of the pipeline that you can see and adjust in the sidebar, such as exposure, white balance
or AgX. See [How modules work](../modules/overview.md).

### Pipeline

The fixed chain of steps that goes from the sensor data to the finished picture. See [The
pipeline](pipeline.md).

### RAW file

The data measured by the sensor, as the camera saved them, together with information about the shot.
It isn't a picture yet. The formats Bayerz reads are in [Supported
files](../file-formats/supported-files.md).

### Rec. 2020

A wide colour space that Bayerz uses internally for the light of the scene. It has room for nearly
every colour a camera records.

## S to Z

### Scene-referred

Said of numbers that describe the light of the scene, with no upper limit. Bayerz works this way up
to AgX. See [Scene-referred](scene-referred.md).

### Sidecar

The small text file next to a photo (`photo.ORF.bz`) that holds your edit. The RAW itself is never
written to. See [The sidecar](../file-formats/sidecar.md).

### Snapshot

A moment of an edit's history that you saved so you can return to it. See [History and
snapshots](../editing/history.md).

### sRGB

The colour space of most screens and of the web. Bayerz shows every picture in sRGB, and exports in
sRGB too unless you choose another profile.

### Tone mapping

Fitting a wide range of light into the narrower range of a display. In Bayerz it is done by AgX.

### Variant

A second (or third…) edit of the same photo, kept in the same sidecar. See
[Variants](../editing/variants.md).

### White balance

The adjustment that removes the colour of the light, so that a white shirt looks white by
candlelight as well as in blue shade. See [White balance](../modules/white-balance.md).
