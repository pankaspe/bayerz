# Things we learned

Short notes from the work on Bayerz, with the newest first.

## A second look costs less than a wrong model

*December 2026, Panasonic lenses.* Panasonic writes the lens's distortion in a tag that has no
public description. We worked out the formula by comparing with what Adobe's converter does on the
older bodies, and the two agree within a tenth of a pixel. On the GH5 Mark II, GH6, GH7, G9 Mark II
and S5, however, the converter doesn't correct the distortion. Before doing the same, we compared
with the cameras' own JPEGs and found that our corrected picture lines up with them far better, so
Bayerz corrects those bodies too. See [Lens](../modules/lens.md).

## Asking for frames is not showing them

*December 2026, the image viewer.* Opening a photo large was jerky. At every frame the animation
asked for the next one, and the window ended up preparing sixteen before it showed any. Now the
animation says when it needs the next frame, and the window prepares one for each frame it shows.

## A graphics card can be taken away

*December 2026, a laptop's Intel UHD 620.* On this laptop every full-size photo failed. The system
resets that card when a single piece of work takes more than 640 milliseconds, and we were sending
the whole development in one go. Bayerz now sends the work in small batches, and if the card is lost
it continues on the processor.

## The best number was the worse photo

*December 2026, [raw denoise](../modules/denoise.md).* We tuned an early version only on the
signal-to-noise figure. It measured well, but the photos looked pasty, with steps along the edges.
We rebuilt it on groups of four photosites, so that the colours of one place are smoothed together,
and this time we judged it by eye at 100 %.

## Count one level at a time

*November 2026, the OM-1.* We thought that the sensor stopped being linear at level 4000, because
there were too many values above it. That was true if you counted them all in one group. When we
counted level by level, they were even up to 4085, followed by the clipped photosites, spread out by
their own noise. The sensor had been linear all along. Bayerz now treats the OM-1 as clipped from
4080.
