# Capture sharpening

Makes up for the slight softness that lens and sensor give to every photo, without halos and without
sharpening the noise.

**In the darkroom:** DEVELOP (Detail) · **Key** `capture_sharpening` · runs once · on until you
switch it off · no mask

## What it does

Every photo leaves the camera slightly soft. No lens is perfect, many sensors have a filter that
blurs a little on purpose, and the demosaic softens things a bit more. Capture sharpening estimates
this blur and removes it, so you get back the sharpness that was there in front of the lens. It
doesn't invent detail, and it is much gentler than the creative sharpening you might add for a
print.

## When to use it

- **Leave it on.** The defaults suit most cameras and lenses, and it works out by itself how soft
  each photo is.
- **Switch it off** (with the switch in the module's header) to compare, or for a photo that is soft
  on purpose.
- **Set Radius by hand** if you aren't happy with the value read from the photo. Go higher for a
  softer lens or an older camera, lower for a very sharp lens on a sensor without a blurring filter.
  Moving it turns Auto radius off.
- **Lower Amount** if fine textures such as hair or grass look harsh.

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Amount (`amount`) | 0 to 200 % | 100 % | How much of the lost sharpness is given back. 100 % is all the model says; 200 % twice. |
| Radius (`radius`) | 0.3 to 1.5 px | 0.7 | How soft the capture is: the size of the blur, in pixels. 0.5 to 0.8 suits most cameras. Used when Auto radius is off, or when the photo has too few sharp points to read. |
| Auto radius (`auto_radius`) | on or off | on | Reads how soft the capture is from the photo's sharpest points of light. Setting Radius turns it off. |
| Iterations (`iterations`), advanced | 1 to 20 | 10 | Steps of the deconvolution: more give back more of a strong blur, and sharpen noise more. |
| Threshold (`threshold`), advanced | 0 to 10 | 1 | Local contrast under which nothing is sharpened, so flat areas such as a sky keep their noise as it is. 0 sharpens everything. |

## No mask

Capture sharpening has no mask, because the lens softened the whole photo and the correction applies
to all of it. If you want to sharpen just one part, use [Sharpen](sharpen.md) with a mask. Edits
made before 0.11.9 with a mask here still keep it: the Mask part tells you, and its × removes it.

## How it works

The blur is described as a small Gaussian. With **Auto radius**, Bayerz measures its size on the raw
photo, before anything else touches it. It looks for tiny points of light on the green photosites (a
glint on a stone, a star, a speck of snow) and reads how quickly each one fades into its neighbours.
The sharpest 2 % of these points give the radius, between 0.4 and 1 pixel. This takes about 7 ms for
a 20-megapixel photo, and `bayerz analyze` shows you the result.

If a photo has fewer than 100 of these points, as with a blurred background or a smooth sky, the
value of Radius is used instead. This is more common on Fujifilm's X-Trans sensors, where only one
photosite in nine can be the centre of such a point. On linear DNGs, small raws and monochrome
sensors there is no mosaic to read, so Radius is always used and the switch isn't shown.

The blur is then removed with a **deconvolution** (Richardson-Lucy, ten steps unless you change
Iterations). It works on brightness only, so the colours don't shift and no coloured fringes appear.
Three safeguards keep the result clean:

- where the local contrast is below the threshold nothing changes, so the noise in flat areas isn't
  sharpened;
- a colour with almost no brightness, such as a dark blue purer than any screen can show, is left as
  it is;
- no pixel goes beyond the range of its eight neighbours, which avoids light or dark halos along the
  edges.

Since it works on the light of the scene, the result doesn't depend on your exposure. On the
graphics card it takes about 37 ms for a 20-megapixel photo.

Bayerz can sharpen at three different points, and this is the first. The [Sharpen](sharpen.md)
module makes the finished picture crisper, and `bayerz render --sharpen-for` sharpens an export for
its final size.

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
