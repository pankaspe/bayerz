# Scene-referred

Why Bayerz works on the light of the scene, and only at the end makes it a picture for your
screen.

Bayerz edits the **light of the scene** as the camera recorded it, not the brightness of
pixels on a screen. This way of working is called **scene-referred**. Only the last module,
AgX, turns that light into a picture a screen can show. This page explains what that means
and what it changes for you.

## Two kinds of numbers

There are two ways to describe the same photo with numbers:

- **The light of the scene.** How much light came from each point: a grey card, a white
  wall, the sun on the water. It has no upper limit: the sun is thousands of times brighter
  than a grey card. Twice the light is twice the number.
- **Brightness on a display.** How bright a pixel is on a screen or on paper, from black (0 %)
  to the brightest white the screen can show (100 %). It has a hard ceiling: nothing is
  brighter than 100 %.

Older editors, and the camera's JPEG, turn the light into display brightness early, then edit
that. Bayerz edits the light, and keeps it as light until the very end.

## Why it matters

A sunny scene can span 15 to 20 **stops** of light: from the inside of a shadow to the sun
glinting on a car. One stop is twice the light. A screen shows far fewer stops. Something
has to squeeze the scene's range into the screen's, and how that is done decides how the
picture looks.

![A graph of scene light against display brightness: a straight mapping clips about 2.5 stops above mid grey; AgX's S-curve rolls softly into white near +6.5 stops.](../images/scene-and-display.svg)

The graph, in words:

- Across: the light of the scene, in stops from a **mid grey** (the 18 % grey of a grey
  card). 0 is mid grey, +1 is twice its light, −1 half.
- Up: brightness on the display, 0 to 100 %.
- **The dashed line** is a straight mapping, light as it is. It hits the display's white
  only about 2.5 stops above mid grey. Everything brighter becomes the same flat white:
  the clouds in a bright sky, the texture of a white dress.
- **The solid orange curve** is AgX. It passes mid grey in the middle, then bends softly, so
  light up to about 6.5 stops above mid grey still has its own shade. Shadows roll into black
  the same way, down to about 10 stops below mid grey.

## A real photo

The light of one photo of a sunset, taken with an OM System OM-1 and measured from its RAW.

![A histogram of the light one photo recorded, in stops from a mid grey. Most of it lies between 7 stops below and 1 stop above; a thin tail, the sun, reaches 3 stops above. A plain conversion cuts everything past 2.5 stops; AgX's range ends at 6.5.](../images/photo-light.svg)

Most of the photo lies between about 7 stops below mid grey (the cliff) and 1 stop above (the
sky). A thin tail reaches 3 stops above: the sun.

- **A plain conversion** (black level, white balance, the camera's colours and the sRGB curve,
  nothing more) shows white at about 2.5 stops above mid grey. Everything brighter, 0.31 % of the
  photo, is cut flat.
- **AgX** puts white 6.5 stops above mid grey by default, so the whole range fits.

## What this means while you edit

- **Exposure behaves like the camera's.** +1 EV doubles the light, exactly as one more stop
  in the camera would. Pushing exposure does not clip: AgX rolls the highlights off.
- **Order matters, and it is fixed.** Every module before AgX works on light; AgX forms the
  picture; nothing comes after but the encoding for your screen or file. See
  [The pipeline](pipeline.md).
- **Set the mid tones with exposure, the ends with AgX.** Use exposure for how bright the
  subject is. Use AgX's white and black (or **Auto range**) to choose how much of the
  highlights and shadows is kept. See [AgX](../modules/agx.md).
- **Colours behave as light does.** White balance and the colour of a bright light are
  handled as the eye would adapt to them. Very bright, saturated lights (a red neon, the
  sun through a blue sky) turn towards white as they brighten, as on film, instead of
  turning into flat patches of pure colour.
- **Masks select light, not pixels.** A mask by lightness reads the scene's light, so it
  selects the same sky however much you then brighten it. See
  [Masks](../editing/masks.md).

## A short analogy

Think of film. The negative records the light of the scene, much more than a print can
show. Printing chooses which part of that light becomes white paper and which deep black,
and how softly the rest rolls between them. In Bayerz, everything before AgX works on the
negative; AgX is the print.

## In depth

For the curious, the exact numbers:

- The working colour space is **linear Rec. 2020**: wide enough for nearly every colour a
  camera records, with values allowed above 1 (brighter than white paper).
- White balance is a **chromatic adaptation** (CAT16) folded into the camera's colour matrix,
  so it is done once, in the right place, on the light.
- AgX reads the light on a logarithmic scale (in stops) around an 18 % grey. By default it
  spans 16.5 stops, from −10 to +6.5. Its curve, then Rec. 2020 to sRGB, then sRGB's own
  encoding, give the picture you see.
- The screen gets **sRGB**. An exported file gets sRGB too, unless you choose another
  [colour profile](../darkroom/export.md).
