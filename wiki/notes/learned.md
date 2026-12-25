# Things we learned

Short entries from the work on Bayerz, newest first.

## A second look costs less than a wrong model

*December 2026, Panasonic lenses.* Panasonic writes the lens's distortion in a tag that has no public
description. We found the formula by comparing with what Adobe's converter does on the older bodies, and the two
agree within a tenth of a pixel. On the GH5 Mark II, GH6, GH7, G9 Mark II and S5 the converter leaves the distortion
in. We did not copy that. We compared with the cameras' own JPEGs, and the corrected picture lines up far better.
See [Lens](../modules/lens.md).

## Asking for frames is not showing them

*December 2026, the image viewer.* Opening a photo large moved in jerks. The animation asked for
the next frame at every frame, and the window built sixteen before showing one. Now it says when it
wants to wake, and one frame is built for each one shown.

## A graphics card can be taken away

*December 2026, a laptop's Intel UHD 620.* Every full-size photo failed there. The system resets that
card when one piece of work holds it for more than 640 milliseconds, and we sent the whole development in one go.
Bayerz now sends the work in small batches, and goes on with the processor if the card is lost.

## The best number was the worse photo

*December 2026, [raw denoise](../modules/denoise.md).* An early version was tuned on the
signal-to-noise figure alone. It measured well and looked pasty, with steps along the edges. We rebuilt it
on groups of four photosites, so the colours of one place are smoothed together, and judged
it by eye at 100 %.

## Count one level at a time

*November 2026, the OM-1.* We believed the sensor stopped being linear from level 4000, because the values
above it were too many. Counted in one group they were. Counted level by level they are flat up to
4085, then come the clipped photosites, spread by their own noise. The bend was never there. The OM-1 now clips
at 4080.
