# Your first photo

From a RAW file to a finished JPEG, first in the darkroom and then from the command line.

## In the darkroom

```console
bayerz darkroom photo.ORF
```

The photo opens in its own tab, already developed on the graphics card. The sidebar on the right
lists the modules from top to bottom, in the order in which they work on the picture. Here is a
quick first tour:

1. **White balance.** Choose a light from the list (Daylight, Cloudy, Shade…), or press **Pick a
   neutral area** and drag over something that should be grey.
2. **Exposure.** Drag the slider, or point at it and turn the wheel (with Shift for fine steps).
3. **AgX.** Adjust the contrast and saturation of the finished picture.
4. **Before and after.** Hold `\` to see the photo without your edit, or press `Y` to split the
   view. Press it again for a horizontal split, and once more for two photos side by side.
5. **Clipping.** `J` marks blown highlights, `Shift+J` blocked shadows.

Your changes are saved in `photo.ORF.bz` as you make them, so you can close the window whenever you
like. `Ctrl+Z` undoes the last one, and the History tab lists them all in words.

When you are happy with the photo, press `Ctrl+E` and choose a preset, a size and a folder:
[Exporting a photo](../darkroom/export.md) explains the options. The command line can do it too:

```console
bayerz render photo.ORF -o photo.jpg
```

## On the command line

```console
bayerz info photo.ORF
```

This prints what the file says about itself: camera, lens, exposure, white balance as shot,
orientation.

```console
bayerz preview photo.ORF -o look.jpg
```

This makes a picture 1568 pixels on its longest side, in about a third of a second.

```console
bayerz edit photo.ORF set exposure.ev=0.5
exposure.ev = 0.5
photo.ORF.bz (default): saved; 1 to undo, 0 to redo
```

Now the photo is half a stop brighter. The RAW file hasn't changed: the new value is in the sidecar,
which is read by every command that develops the photo, and by the darkroom.

```console
bayerz edit photo.ORF mask exposure:sky add luminance 60 70 100 100 intersect hue 200 220 270 290 feather 20
bayerz edit photo.ORF set exposure:sky.ev=-0.7
```

These two lines add a second exposure, named `sky`, that acts only where the picture is bright and
blue. [Masks](../editing/masks.md) explains how it works.

> [!WARNING]
> The mask alone changes nothing, because a new instance starts at its defaults (0 EV here); Bayerz
> tells you so. It is the second command that gives it a value.

```console
bayerz render photo.ORF -o photo.jpg
```

> [!TIP]
> If you change your mind, `bayerz edit photo.ORF undo` takes back the last change. `bayerz get
> photo.ORF` shows where you are, and `bayerz compare photo.ORF -o diff.png` shows what your edit
> changed, and where.
