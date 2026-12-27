# Capture sharpening

Takes back the slight softness the lens and the sensor give every photo, without halos and
without sharpening the noise.

**In the darkroom:** DEVELOP (Detail) · **Key** `capture_sharpening` · runs once · on until you
switch it off · no mask

## What it does

Every photo leaves the camera a little soft. The lens is never perfect, many sensors have a
filter that blurs very slightly on purpose, and the demosaic softens a little too. Capture
sharpening estimates that blur and undoes it. It gives back the sharpness that was there in
front of the lens; it does not invent detail, and it is not the strong, creative sharpening
you might add for a print.

## When to use it

- **Leave it on.** At its defaults it suits most cameras and lenses, and it reads how soft
  each photo is by itself.
- **Switch it off** (its switch in the module's header) to compare, or for a deliberately
  soft photo.
- **Set Radius by hand** when the photo's own reading does not suit you: higher for a softer
  lens or an older camera, lower for a very sharp lens on a sensor without a blurring filter.
  Moving it turns Auto radius off.
- **Lower Amount** if fine textures (hair, grass) look harsh.

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Amount (`amount`) | 0 to 200 % | 100 % | How much of the lost sharpness is given back. 100 % is all the model says; 200 % twice. |
| Radius (`radius`) | 0.3 to 1.5 px | 0.7 | How soft the capture is: the size of the blur, in pixels. 0.5 to 0.8 suits most cameras. Used when Auto radius is off, or when the photo has too few sharp points to read. |
| Auto radius (`auto_radius`) | on or off | on | Reads how soft the capture is from the photo's sharpest points of light. Setting Radius turns it off. |
| Iterations (`iterations`), advanced | 1 to 20 | 10 | Steps of the deconvolution: more give back more of a strong blur, and sharpen noise more. |
| Threshold (`threshold`), advanced | 0 to 10 | 1 | Local contrast under which nothing is sharpened, so flat areas such as a sky keep their noise as it is. 0 sharpens everything. |

## No mask

Capture sharpening takes no mask: it corrects the whole photo, as the lens softened it. To
sharpen part of a photo, use a masked [Sharpen](sharpen.md). An edit made before 0.11.9 with
a mask here keeps it; the Mask part says so, and its × takes it off.

## How it works

The blur is modelled as a small Gaussian. With **Auto radius**, Bayerz measures its size on
the raw photo before anything else touches it: it looks for tiny points of light (a highlight
on a stone, a star, a speck of snow) on the green photosites, and reads how fast each falls off
to its neighbours. The sharpest 2 % of those points give the radius, between 0.4 and 1 pixel.
A photo with fewer than 100 such points (a blurred background, a smooth sky) uses Radius
instead. Reading it costs about 7 ms for a 20-megapixel photo. `bayerz analyze` shows what
was read. On Fujifilm's X-Trans sensors only one photosite in nine can be the centre of such a point,
so photos with too few of them are more common. On linear DNGs, small raws and monochrome sensors there is no mosaic to read:
Radius is used, and the switch is not shown.

Bayerz undoes the blur with a **deconvolution** (Richardson-Lucy, ten steps unless Iterations
says otherwise) on the brightness only, so colours do not shift and no coloured fringes
appear. Three guards keep it clean:

- where the local contrast is under the threshold, nothing changes: noise in flat areas is
  not sharpened;
- a colour with next to no brightness, such as a dark blue purer than any screen can show, is left
  as it is;
- a pixel never goes beyond the range of its eight neighbours: no light or dark halos along
  edges.

It works on the light of the scene, so its result does not depend on your exposure. On the
graphics card it costs about 37 ms for a 20-megapixel photo.

This is the first of three sharpenings. The [Sharpen](sharpen.md) module adds bite to the
formed picture, and `bayerz render --sharpen-for` sharpens an export for its final size.

## Where it sits in the pipeline

After the masked [white balances](white-balance.md), before the masked
[exposures](exposure.md). See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF off capture_sharpening       # without it
bayerz edit photo.ORF set capture_sharpening.radius=0.9      # by hand: Auto radius goes off
bayerz edit photo.ORF set capture_sharpening.auto_radius=true # back to the photo's own
bayerz analyze photo.ORF                                       # the radius the photo reads
bayerz render photo.ORF -o test.jpg --set capture_sharpening.amount=150   # try, not saved
```
