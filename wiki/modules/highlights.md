# Highlights

Gives blown highlights a believable colour instead of a pink cast.

**In the darkroom:** DEVELOP, inside **Sensor** (Raw) · **Key** `highlights` · runs once · on until you choose Off · no mask

## What it does

When a pixel of the sensor is full (**clipped**), it can't record any more light. Often this happens
to only one or two of the three colours, while the others go on. A white sky or the centre of a lamp
then turns **pink or magenta**, because green usually clips first and white balance raises red and
blue above it.

Highlights finds these points and rebuilds each one from the surrounding colours that didn't clip. A
blown sky becomes a soft, creamy white, the sun a warm white, and backlit hair loses its pink
fringes.

## When to use it

It is on for every photo, and you will rarely have to touch it. Have a look here if:

- a bright area has an odd colour, such as pink, magenta, or a hard coloured edge around a white;
- you prefer clipped areas in a clean, flat white rather than rebuilt: choose **Clip**;
- you want to see exactly what the sensor clipped: switch it **off**. The clipped light then keeps
  the colour that white balance gives it, which is often pink.

## Controls

| Control | Choices | Default | What it does |
| --- | --- | --- | --- |
| Method (`method`) | Reconstruct, Clip | Reconstruct | **Reconstruct**: each clipped point is rebuilt from the colours that did not clip. **Clip**: a plain neutral white, no detail. |

AgX's panel shows the method too (**Highlight reconstruction**, or **off**), with a link that brings
you here. On the command line: `bayerz edit photo.ORF off highlights`.

## How it works

Highlights works on the sensor's mosaic, before the demosaic. A clipped point takes the average of
its neighbours in the other two colours, plus the usual difference between its own colour and
theirs. That difference is measured once, over the whole photo, just outside the clipped areas, so a
part of the photo developed on its own looks the same as it does in the whole. No point ever ends up
darker than what the sensor recorded.

Detail the sensor never recorded can't be recovered. Where all three colours clipped over a large
area, you get a smooth, believable white.

## Where it sits in the pipeline

After the [hot pixels](hot-pixels.md), before the
[chromatic aberration](chromatic-aberration.md) and the [demosaic](demosaic.md). See [The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF set highlights.method=clip
bayerz analyze photo.ORF        # how much of the photo the sensor clipped
```
