# Your first photo

From a RAW file to a finished JPEG, in the darkroom or on the command line.

## In the darkroom

```console
bayerz darkroom photo.ORF
```

The photo opens in its own tab, developed on the graphics card. On the right is the module
sidebar, from top to bottom in the order the picture goes through the modules.

1. **White balance.** Choose a light from the list (Daylight, Cloudy, Shade…), or press
   **Pick a neutral area** and drag over something that should be grey.
2. **Exposure.** Drag the slider, or hover it and turn the wheel (Shift for fine steps).
3. **AgX.** Contrast and saturation on top of the finished picture.
4. **Before and after.** Press `\` to see the photo unedited while you hold it, or `Y` for a
   split view (again: split across, then two photos side by side).
5. **Clipping.** `J` marks blown highlights, `Shift+J` blocked shadows.

Every change is saved in `photo.ORF.bz` as you make it: close the window whenever you like.
`Ctrl+Z` undoes, and the History tab lists every change in words.

To export, press `Ctrl+E` and choose a preset, a size and a folder: see
[Exporting a photo](../darkroom/export.md). The command line does the same:

```console
bayerz render photo.ORF -o photo.jpg
```

## On the command line

```console
bayerz info photo.ORF
```

Camera, lens, exposure, white balance as shot, orientation: what the file says about itself.

```console
bayerz preview photo.ORF -o look.jpg
```

A picture 1568 pixels on its longest side, in about a third of a second.

```console
bayerz edit photo.ORF set exposure.ev=0.5
exposure.ev = 0.5
photo.ORF.bz (default): saved; 1 to undo, 0 to redo
```

Half a stop brighter. The change is not in the RAW file: it is in the sidecar, which every
command that develops the photo reads, the darkroom included.

```console
bayerz edit photo.ORF mask exposure:sky add luminance 60 70 100 100 intersect hue 200 220 270 290 feather 20
bayerz edit photo.ORF set exposure:sky.ev=-0.7
```

A second exposure, named `sky`, acting only where the picture is bright and blue.
[Masks](../editing/masks.md) has the details.

> [!WARNING]
> The mask alone changes nothing: a new instance starts at its defaults (0 EV here), and
> Bayerz says so. The second command gives it its value.

```console
bayerz render photo.ORF -o photo.jpg
```

> [!TIP]
> Changed your mind? `bayerz edit photo.ORF undo` takes back the last change, `bayerz get
> photo.ORF` shows where you are, and `bayerz compare photo.ORF -o diff.png` shows what the
> edit changed, and where.
