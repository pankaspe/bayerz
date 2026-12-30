# Scene-referred

Why Bayerz works on the light of the scene, and leaves the picture for your screen to the very end.

When you edit a photo in Bayerz, you are changing the **light of the scene** as the camera recorded
it, rather than the brightness of the pixels on your screen. This way of working is called
**scene-referred**. The light becomes a picture that a screen can show only in the last module, AgX.
In this page you will find what that means, and what it changes for you.

## Two kinds of numbers

The same photo can be described with numbers in two ways:

- **The light of the scene.** The number says how much light came from each point: a grey card, a
  white wall, the sun on the water. It has no upper limit, and it needs none, since the sun is
  thousands of times brighter than a grey card. Twice the light is twice the number.
- **Brightness on a display.** The number says how bright a pixel is on a screen or on paper, from
  black (0 %) to the brightest white it can show (100 %). Nothing can go above that.

Older editors, like the camera's own JPEG, convert light into display brightness early on and then
edit the result. Bayerz edits the light itself, and converts it only when everything else is done.

## Why it matters

A sunny scene can span 15 to 20 **stops** of light, from the inside of a shadow to the sun glinting
on a car (each stop is twice the light of the one before). A screen shows far fewer. At some point
the wide range has to fit into the narrow one, and the way it is done has a large effect on how the
photo looks.

![A graph of scene light against display brightness: a straight mapping clips about 2.5 stops above mid grey; AgX's S-curve rolls softly into white near +6.5 stops.](../images/scene-and-display.svg)

In words, the graph shows:

- Across, the light of the scene, in stops from a **mid grey** (the 18 % grey of a grey card). 0 is
  mid grey, +1 is twice its light, −1 half.
- Up, the brightness on the display, from 0 to 100 %.
- **The dashed line** is a straight mapping, with the light left as it is. It reaches the display's
  white only about 2.5 stops above mid grey, and everything brighter turns into the same flat white:
  the clouds in a bright sky, the texture of a white dress.
- **The solid orange curve** is AgX. It crosses mid grey in the middle and then bends gently, so
  that light up to about 6.5 stops above mid grey still gets its own shade. Shadows fade into black
  the same way, down to about 10 stops below mid grey.

## A real photo

This is the light in a photo of a sunset, taken with an OM System OM-1 and measured from its RAW.

![A histogram of the light one photo recorded, in stops from a mid grey. Most of it lies between 7 stops below and 1 stop above; a thin tail, the sun, reaches 3 stops above. A plain conversion cuts everything past 2.5 stops; AgX's range ends at 6.5.](../images/photo-light.svg)

Most of the photo lies between about 7 stops below mid grey (the cliff) and 1 stop above it (the
sky). The sun is the thin tail that reaches 3 stops above.

- **A plain conversion** (black level, white balance, the camera's colours and the sRGB curve,
  nothing more) reaches white at about 2.5 stops above mid grey. Everything brighter, 0.31 % of the
  photo, is cut to a flat white.
- **AgX** puts white 6.5 stops above mid grey by default, so the whole range fits.

## What this means while you edit

- **Exposure behaves like the camera's.** +1 EV doubles the light, just as one more stop in the
  camera would. You can push it without clipping, because AgX softens the highlights.
- **The order is fixed.** Every module before AgX works on light, then AgX forms the picture, and
  after that there is only the encoding for your screen or file. [The pipeline](pipeline.md) shows
  every step.
- **Exposure is for the mid tones, AgX for the ends.** Set how bright the subject is with exposure.
  Then use AgX's white and black (or **Auto range**) to decide how much of the highlights and
  shadows to keep. See [AgX](../modules/agx.md).
- **Colours behave as light does.** White balance follows the way our eyes adapt to a coloured
  light. Very bright, saturated lights (a red neon, the sun through a blue sky) drift towards white
  as they get brighter, as they do on film, instead of turning into flat patches of pure colour.
- **Masks select light, not pixels.** A mask by lightness reads the light of the scene, so it keeps
  selecting the same sky however much you brighten it afterwards. See [Masks](../editing/masks.md).

## A short analogy

It works much like film. The negative records the light of the scene, far more of it than a print
can show. When you print, you decide which part of that light becomes white paper, which becomes
deep black, and how gently everything in between is spread out. In Bayerz, the modules before AgX
work on the negative, and AgX makes the print.

## In depth

If you are curious, here are the exact numbers:

- The working colour space is **linear Rec. 2020**, which is wide enough for nearly every colour a
  camera records. Values can go above 1 (brighter than white paper).
- White balance is a **chromatic adaptation** (CAT16) built into the camera's colour matrix, so it
  happens once, directly on the light.
- AgX reads the light on a logarithmic scale (in stops) around an 18 % grey. By default it spans
  16.5 stops, from −10 to +6.5. After its curve come the conversion from Rec. 2020 to sRGB and
  sRGB's own encoding, which give the picture you see.
- The screen gets **sRGB**, and so does an exported file unless you choose another [colour
  profile](../darkroom/export.md).
