# A demosaic for X-Trans

How we wrote our own method for Fujifilm's X-Trans sensors, and how well it works. December 2026.

## The problem

Most sensors repeat a square of 2 × 2 colours, the [Bayer
filter](../how-it-works/sensor-to-picture.md). Fujifilm's X-Trans repeats a square of 6 × 6. More
than half of its photosites are green, and some reds and blues have no neighbour of the same colour
close by. The method Bayerz uses for Bayer sensors can't work here, because it expects to find every
colour one step away.

The usual solution is Markesteijn's method. It rebuilds the picture several times, once for each
direction in which the detail may run, and for every pixel it keeps the direction that came out
smoothest.

## What we tried

We measured three methods on photographs whose true colours are known.

1. **Markesteijn's**, in three passes, as the reference.
2. **Colour by frequency.** On a regular mosaic, colour sits at fixed frequencies, separate from the
   light, and you can filter it out from there. This came out well behind, at about 36 dB.
3. **Weights learnt from photographs.** Each missing colour is a weighted sum of the photosites
   around it, with the weights that give the smallest error on real pictures.

The third gave the best results, so that is the one we built.

## How it works

1. A first filter estimates how light it is around each photosite, leaving colour aside.
2. From the way that light changes, Bayerz works out which direction the detail runs in, how strong
   it is, and how clearly it follows a single direction. Together these make 96 cases.
3. Each case has its own weights for the 9 × 9 photosites around. Two weighted sums give the two
   missing colours.

It does all this in one pass, with nothing to repeat or compare afterwards, and this suits a
graphics card. Choosing a filter by the direction of the detail is a known idea, while the cases,
the weights and the code are ours.

## Where the weights come from

We took 24 public photos from high-resolution Bayer cameras, developed them, and made them two or
three times smaller. In a picture reduced like this, all three colours are known at every pixel. We
laid an X-Trans mosaic over it, throwing away two colours out of three, and calculated the weights
that bring them back best.

This is an ordinary least squares fit, without any neural network. The result is a table of 96 KB,
and if you make it again from the same photos you get the same file, byte for byte. The photos are
listed in `THIRD_PARTY.md`, and the tool is `zig build xtrans-fit`.

## How it measures

These are the results on 7 other photos that we didn't use for the weights. Higher is better.

| Method | All | Fine detail |
| --- | --- | --- |
| Bayerz's X-Trans | 39.8 dB | 34.9 dB |
| Markesteijn, three passes | 38.7 dB | 33.7 dB |

On the same photos, a Bayer sensor with [Bayerz's usual demosaic](../modules/demosaic.md) gives 40.3
dB. So X-Trans is still a little harder to rebuild, but not by much.

On a Radeon RX 6650 XT, going from the sensor data to full colour takes 0.19 s for 26 megapixels and
0.29 s for 40. That is slower than Bayer, where 24 megapixels take 0.08 s.

These are our own measurements, on a small set of photos made smaller, so take them as a guide. We
also looked at crops from the 37 cameras at 100 %, searching for mazes and false colours, and found
none.

## What we got wrong on the way

- **The colours change place.** An X-Trans pattern is made of blocks of 3 × 3, and red and blue swap
  places from one block to the next. The highlight reconstruction was using the colours of the first
  block everywhere, and a test caught it.
- **The edges.** Near the border, the graphics card and the processor chose different neighbours.
  Now both take the nearest photosite.

## The rest of the chain

Raw denoise, lateral chromatic aberration and the automatic radius of capture sharpening came one
version later (0.14.11). One observation made them possible. A block of 3 × 3 photosites has five
greens, two reds and two blues, and all three groups are centred on the middle of the block. This
means that you can compare the mean colours of any two blocks, even where red and blue have swapped
places.

- **[Raw denoise](../modules/denoise.md)** compares blocks of 3 × 3, while on Bayer it compares
  blocks of 2 × 2. On two photos of known colours with strong noise added, it goes from 27.7 to 36.6
  dB. The same photos on a Bayer pattern go from 28.3 to 36.8.
- **[Chromatic aberration](../modules/chromatic-aberration.md)** measures the shift from the photo
  itself. Fujifilm's cameras write their own figures in the file, so we could compare, and on most
  of the cameras we tried the two curves have the same shape.
- **[Capture sharpening](../modules/capture-sharpening.md)** measures its radius from points of
  light centred on the green in the middle of a block. There are fewer of these, so the fixed radius
  is used on more photos.
