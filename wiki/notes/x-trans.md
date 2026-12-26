# A demosaic for X-Trans

How we wrote our own method for Fujifilm's X-Trans sensors, and how it measures. December 2026.

## The problem

Most sensors repeat a square of 2 × 2 colours, the [Bayer filter](../how-it-works/sensor-to-picture.md).
Fujifilm's X-Trans repeats one of 6 × 6. More than half of its photosites are green, and some reds
and blues have no neighbour of their own colour close by. What Bayerz did for Bayer sensors does
not apply: it counts on finding every colour one step away.

The usual answer is Markesteijn's method. It rebuilds the picture several times, once for each
direction the detail may run in, and keeps for every pixel the direction that came out smoothest.

## What we tried

We measured three ways on photographs whose true colours are known.

1. **Markesteijn's**, in three passes, as the reference.
2. **Colour by frequency.** On a regular mosaic the colour sits at fixed frequencies, apart from
   the light, and can be filtered out from there. It came out well behind, at about 36 dB.
3. **Weights learnt from photographs.** Each missing colour is a weighted sum of the photosites
   around, and the weights are those that make the smallest error on real pictures.

The third did best, so we built that one.

## How it works

1. A first filter estimates how light it is around each photosite, colour aside.
2. From the slopes of that light Bayerz reads three things: which way the detail runs, how strong
   it is, and how clearly it has one direction. Together they make 96 cases.
3. Each case has its own weights for the 9 × 9 photosites around. Two weighted sums give the two
   missing colours.

There is nothing to iterate and nothing to compare afterwards, which suits a graphics card.
Choosing a filter by the direction of the detail is a known idea. The cases, the weights and the
code are ours.

## Where the weights come from

We took 24 public photos from high-resolution Bayer cameras, developed them and made them
two or three times smaller. In a picture made smaller this way all three colours are known at
every pixel. We laid an X-Trans mosaic over it, throwing two colours of three away, and asked for the
weights that best bring them back.

It is an ordinary least squares fit, not a neural network. The result is a table of 96 KB,
and making it again from the same photos gives the same file, byte for byte. The photos are listed
in `THIRD_PARTY.md`, and `zig build xtrans-fit` is the tool.

## How it measures

On 7 other photos, not used for the weights. Higher is better.

| Method | All | Fine detail |
| --- | --- | --- |
| Bayerz's X-Trans | 39.8 dB | 34.9 dB |
| Markesteijn, three passes | 38.7 dB | 33.7 dB |

A Bayer sensor with [Bayerz's usual demosaic](../modules/demosaic.md) gives 40.3 dB on the same photos. So
X-Trans is still a little harder to rebuild, but the distance is small.

On a Radeon RX 6650 XT, going from the raw samples to full colour takes 0.19 s for 26 megapixels and
0.29 s for 40. It is slower than Bayer, where 24 megapixels take 0.08 s.

These are our own measures, on a small set of photos made smaller. They are a guide, not a proof. We
also looked at crops from the 37 cameras at 100 %, for mazes and false colours, and found none.

## What we got wrong on the way

- **The colours change place.** An X-Trans pattern is made of blocks of 3 × 3, and red and blue swap from one
  block to the next. The highlight reconstruction used the first block's colours everywhere. A
  test found it.
- **The edges.** Near the border the card and the processor chose different neighbours. Now both
  take the nearest photosite.

## The rest of the chain

Raw denoise, lateral chromatic aberration and the automatic radius of capture sharpening came one version later
(0.14.11). They needed one idea. A block of 3 × 3 photosites has five greens, two reds and two blues, and all
three groups are centred on the middle of the block. So the mean colours of any two blocks can be compared,
even where red and blue have swapped places.

- **[Raw denoise](../modules/denoise.md)** compares blocks of 3 × 3 where it compares blocks of 2 × 2 on Bayer. On two photos
  of known colours with strong noise added, it goes from 27.7 to 36.6 dB. The same photos on a Bayer pattern
  go from 28.3 to 36.8.
- **[Chromatic aberration](../modules/chromatic-aberration.md)** reads the shift from the photo. Fujifilm's cameras write
  their own figures in the file, so we could compare: on most of the cameras tried the two curves have the same shape.
- **[Capture sharpening](../modules/capture-sharpening.md)** reads its radius from points of light centred on the green in the
  middle of a block. There are fewer of them, so more photos fall back on the fixed radius.
