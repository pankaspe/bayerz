# What is known, what is ours

How much of Bayerz is written from scratch, and how much of it is a new idea. They are two different
questions. December 2026.

## Written from scratch

Many RAW programs stand on shared libraries: one to read the files, one to draw the window, one to
manage colour. Bayerz has none of them. These parts are all in its own code:

- the readers of the RAW formats, and the small locked-down program that opens the files;
- the development, on the graphics card and on the processor;
- the interface, down to the window itself;
- the JPEG, PNG, TIFF and WebP writers, and the colour profiles;
- the Library's index.

Under it there are only the operating system, the C library and the graphics card's Vulkan driver.

## Known ideas, our code

Writing the code ourselves does not make the idea ours. Most of the methods come from other people's work:

| Part | The idea |
| --- | --- |
| [Demosaic](../modules/demosaic.md) on Bayer | RCD, by Luis Sanz Rodríguez |
| [AgX](../modules/agx.md) | AgX, by Troy Sobotka |
| [Capture sharpening](../modules/capture-sharpening.md) | Richardson-Lucy deconvolution |
| [Local contrast](../modules/local-contrast.md) | The local Laplacian filter, in its fast form of 2014 |
| [Raw denoise](../modules/denoise.md) | Non-local means, with a second step like NL-Bayes's |

The file formats are not our discovery either. We learnt Fujifilm's compression, for example, by reading
LibRaw's decoder. `THIRD_PARTY.md`, in the repository, lists the constants, tables and descriptions we took,
and where they come from.

## The parts that are most ours

They are both about Fujifilm's X-Trans sensors.

**The demosaic.** Filters learnt from photographs and picked by the direction of the detail are a
known idea: Google's RAISR enlarges pictures in a similar way. The 96 cases, the weights and the
measures on X-Trans are ours. [A demosaic for X-Trans](x-trans.md) tells how it was made.

**The denoise.** It compares small blocks of photosites. On X-Trans red and blue swap places from one
block to the next, which seems to forbid the comparison. But in a block of 3 × 3 the greens, the reds
and the blues all have the same centre, so their means can be compared all the same. We got there by looking at the
pattern, not from an article.

We do not claim that either is new. We have not searched the literature, and somebody may have
published the same thing before us. If we find it, this page will say so.

## What it costs, what it gives

Every new camera, every bug and every odd driver is ours to deal with. Some doors stay closed: Nikon's High
Efficiency files use a compression covered by patents, TicoRAW, and for now Bayerz does not read them.

In return we can change any part and check the whole. When the denoise learnt X-Trans, its core was
rewritten for both kinds of sensor. We then developed four Bayer photos with the old version and the new
one, and they came out the same to the last bit.
