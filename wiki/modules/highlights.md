# Highlights

Gives clipped highlights a likely colour, instead of a pink cast.

**In the darkroom:** DEVELOP, inside **Sensor** (Raw) · **Key** `highlights` · runs once · on until you choose Off · no mask

## What it does

When part of the sensor is full (**clipped**), it stops counting. Often only one or two of
the three colours clip, and the others go on. A white sky or the centre of a lamp then comes
out **pink or magenta**, because white balance raises red and blue above the green that
clipped first.

Highlights finds those points and rebuilds each from the colours around it that did not clip.
A burnt sky becomes a soft, creamy white, the sun against the light a warm white, and backlit
hair loses its pink fringes.

## When to use it

You rarely need to touch it: it is on for every photo. Look at it when:

- a bright area has an odd colour: pink, magenta, or a hard edge of colour around a white;
- you prefer clean, flat white in clipped areas to a rebuilt guess: choose **Clip**;
- you want to see what the sensor clipped, as it is: switch it **off**. Nothing is done to
  the clipped light, which keeps the colour the white balance gives it (often pink).

## Controls

| Control | Choices | Default | What it does |
| --- | --- | --- | --- |
| Method (`method`) | Reconstruct, Clip | Reconstruct | **Reconstruct**: each clipped point is rebuilt from the colours that did not clip. **Clip**: a plain neutral white, no detail. |

The darkroom also shows the method in AgX's panel (**Highlight reconstruction**, or **off**),
with a link back here. On the command line: `bayerz edit photo.ORF off highlights`.

## How it works

Highlights works on the sensor's own mosaic, before the demosaic. A clipped point takes the
average of its neighbours of the two other colours, plus how much its own colour usually
stands apart from theirs. That difference is measured once, on the whole photo, just outside
the clipped areas. So a part of the photo developed alone gets the same result as in the
whole photo. A point is never made darker than what the sensor recorded.

Detail that the sensor never recorded cannot come back: where all three colours clipped over a
large area, the result is a smooth, plausible white.

## Where it sits in the pipeline

After the [hot pixels](hot-pixels.md), before the
[chromatic aberration](chromatic-aberration.md) and the [demosaic](demosaic.md). See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF set highlights.method=clip
bayerz analyze photo.ORF        # how much of the photo the sensor clipped
```
