# How modules work

The modules, the order they run in, and the light they work on.

A photo is developed by modules, always in the same order, top to bottom as the darkroom's
sidebar lists them:

| Module | Section | What it does |
| --- | --- | --- |
| [Highlights](highlights.md) | Base | Gives clipped highlights a likely colour instead of a pink cast |
| [Demosaic](demosaic.md) | Base | Turns the sensor's colour mosaic into full colour pixels |
| [White balance](white-balance.md) | Base | Makes neutral what was neutral under the light of the scene |
| [Capture sharpening](capture-sharpening.md) | Base | Undoes the softness the lens and the sensor give every picture |
| [Exposure](exposure.md) | Base | Brightens or darkens the light, in stops |
| [AgX](agx.md) | Tone | Forms the picture from the scene's light and fits it to the display |

## Scene-referred

Up to AgX the picture is light, as the scene had it, not brightness on a screen: exposure
and white balance act as they would on the light itself, with no ceiling. Only AgX, at the
end, fits that light to what a display can show, softly, as film did. This is why a picture
pushed two stops brighter does not clip harshly: AgX rolls the highlights off.

## Once or repeatable

Highlights, demosaic, capture sharpening and AgX run once. White balance and exposure can
repeat: each copy is an instance with its own values and its own [mask](../editing/masks.md),
so a second exposure can darken only the sky. See [Edits and sidecars](../editing/edits.md).

## Defaults

A photo with no edit is not flat: white balance is the camera's ("as shot"), exposure starts
at the camera's default (+0.37 EV for the OM-1, from the file), highlights are rebuilt, and
AgX forms the picture. Capture sharpening is off until you turn it on.

```console
bayerz modules --schema     # every module and parameter, with ranges and defaults
```
