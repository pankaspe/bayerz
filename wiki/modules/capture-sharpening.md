# Capture sharpening

Takes back the slight softness the lens and the sensor give every photo, without halos and
without sharpening the noise.

**In the darkroom:** Raw section · **Key** `capture_sharpening` · runs once · on until you
switch it off · takes a mask

## What it does

Every photo leaves the camera a little soft. The lens is never perfect, many sensors have a
filter that blurs very slightly on purpose, and the demosaic softens a little too. Capture
sharpening estimates that blur and undoes it. It gives back the sharpness that was there in
front of the lens; it does not invent detail, and it is not the strong, creative sharpening
you might add for a print.

## When to use it

- **Leave it on.** At its defaults it suits most cameras and lenses.
- **Switch it off** (its switch in the module's header) to compare, or for a deliberately
  soft photo.
- **Raise Radius** for a softer lens or an older camera; lower it for a very sharp lens on a
  sensor without a blurring filter.
- **Lower Amount** if fine textures (hair, grass) look harsh.

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Amount (`amount`) | 0 to 200 % | 100 % | How much of the lost sharpness is given back. 100 % is all the model says; 200 % twice. |
| Radius (`radius`) | 0.3 to 1.5 px | 0.7 | How soft the capture is: the size of the blur, in pixels. 0.5 to 0.8 suits most cameras. |
| Threshold (`threshold`), advanced | 0 to 10 | 1 | Local contrast under which nothing is sharpened, so flat areas such as a sky keep their noise as it is. 0 sharpens everything. |

## With a mask

Capture sharpening takes a mask (under its advanced controls): for example, to keep a
portrait's skin as it is while the eyes and hair are sharpened.
See [Masks](../editing/masks.md).

## How it works

The blur is modelled as a small Gaussian, the size Radius says. Bayerz undoes it with a
**deconvolution** (Richardson-Lucy, ten steps) on the brightness only, so colours do not
shift and no coloured fringes appear. Two guards keep it clean:

- where the local contrast is under the threshold, nothing changes: noise in flat areas is
  not sharpened;
- a pixel never goes beyond the range of its eight neighbours: no light or dark halos along
  edges.

It works on the light of the scene, so its result does not depend on your exposure. On the
graphics card it costs about 37 ms for a 20-megapixel photo.

## Where it sits in the pipeline

After the masked [white balances](white-balance.md), before the masked
[exposures](exposure.md). See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF off capture_sharpening       # without it
bayerz edit photo.ORF set capture_sharpening.radius=0.9
bayerz render photo.ORF -o test.jpg --set capture_sharpening.amount=150   # try, not saved
```
