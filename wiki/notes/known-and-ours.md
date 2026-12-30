# What is known, what is ours

How much of Bayerz is written from scratch, and how much of it is a new idea, which is a different
question. December 2026.

## Written from scratch

Many RAW programs are built on shared libraries: one to read the files, one to draw the window, one
to manage colour. Bayerz doesn't use any, and all of these parts are in its own code:

- the readers of the RAW formats, and the small isolated program that opens the files;
- the development, on the graphics card and on the processor;
- the interface, including the window itself;
- the JPEG, PNG, TIFF and WebP writers, and the colour profiles;
- the Library's index.

All it needs from outside is the operating system, the C library and the graphics card's Vulkan
driver.

## Known ideas, our code

We wrote the code, but most of the methods come from other people's work:

| Part | The idea |
| --- | --- |
| [Demosaic](../modules/demosaic.md) on Bayer | RCD, by Luis Sanz Rodríguez |
| [AgX](../modules/agx.md) | AgX, by Troy Sobotka |
| [Capture sharpening](../modules/capture-sharpening.md) | Richardson-Lucy deconvolution |
| [Local contrast](../modules/local-contrast.md) | The local Laplacian filter, in its fast form of 2014 |
| [Raw denoise](../modules/denoise.md) | Non-local means, with a second step like NL-Bayes's |

We didn't discover the file formats either. For example, we learnt Fujifilm's compression by reading
LibRaw's decoder. The constants, tables and descriptions we took are listed in `THIRD_PARTY.md`, in
the repository, with where they come from.

## The parts that are most ours

Both are about Fujifilm's X-Trans sensors.

**The demosaic.** It uses filters learnt from photographs and chosen by the direction of the detail.
That idea is known, and Google's RAISR enlarges pictures in a similar way. The 96 cases, the weights
and the measurements on X-Trans are ours. [A demosaic for X-Trans](x-trans.md) tells how we made it.

**The denoise.** It works by comparing small blocks of photosites. On X-Trans, red and blue swap
places from one block to the next, so at first it seems that blocks can't be compared. But in a
block of 3 × 3, the greens, the reds and the blues all have the same centre, so you can still
compare their means. We noticed this by looking at the pattern, without an article to follow.

We can't say that either of these is new. We haven't searched the literature, and somebody may have
published the same thing before us. If we find out, we will write it here.

## What it costs, what it gives

We have to deal with every new camera, every bug and every odd driver ourselves. And some things
stay out of reach: Nikon's High Efficiency files use TicoRAW, a compression covered by patents, and
for now Bayerz can't read them.

In return, we can change any part and check the effect on everything else. When we taught the
denoise to handle X-Trans, we rewrote its core for both kinds of sensor. Then we developed four
Bayer photos with the old version and the new one, and the results were identical down to the last
bit.
