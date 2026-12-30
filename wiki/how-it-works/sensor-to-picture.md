# From sensor to picture

What is inside a RAW file, and why it needs developing.

When you press the shutter, every pixel on the sensor measures the light that reaches it. A RAW file
stores those measurements almost untouched, so it isn't a picture yet. Software has to turn it into
one: either the camera, when it makes its JPEG, or a RAW developer like Bayerz.

## One colour per pixel

A sensor can't see colour by itself. To record it, each pixel has a tiny red, green or blue filter
on top, laid out in a repeating pattern called the **Bayer filter**, which is where Bayerz gets its
name. This means that each pixel measures one colour only. Half of the filters are green, because
green is where our eyes see the most detail.

![The Bayer mosaic: each sensor pixel records one colour; the demosaic estimates the two missing colours of every pixel.](../images/bayer-mosaic.svg)

In words, the drawing shows:

- On the left, a patch of 4 × 4 sensor pixels. The rows go red, green, red, green, then green, blue,
  green, blue, and repeat.
- In the middle, the **demosaic**, which looks at the neighbours of each pixel to estimate the two
  colours it is missing.
- On the right, the same patch, where every pixel now has red, green and blue.

## Linear data

The numbers in a RAW file grow in step with the light: twice the light gives twice the number. This
is called **linear** light, and neither screens nor our eyes work that way. If you looked at the
numbers directly they would seem dark and flat, a bit like a negative before printing. Developing is
what makes them look right.

## Why develop it yourself

The camera's JPEG is one version of the picture, which the camera chose in a fraction of a second,
and it leaves out most of what the sensor recorded. With the RAW you still have all of it:

- **More light.** A modern sensor records 12 to 14 stops, from deep shadows to bright highlights,
  and a JPEG keeps far fewer. A sky that looks white in the JPEG may still have its clouds in the
  RAW.
- **White balance is still open.** You choose it afterwards, instead of finding it already baked
  into the file.
- **You can always change your mind.** Your changes are kept in a small text file next to the photo
  (the sidecar), and the RAW is never written to.

## Reading the file safely

Every camera maker has its own RAW format, and reading files is where programs are most often
attacked. So Bayerz leaves this job to a small separate program, `bayerz-decode`, which the
operating system keeps isolated. It can read that one file, hand back the sensor data and what the
camera says about them, and do nothing else. If a file is broken or malicious, the worst it can do
is crash the helper, while the program you are working in carries on. There is more in [Supported
files](../file-formats/supported-files.md).

## Next

[Scene-referred](scene-referred.md) explains how Bayerz works with this light, and [The
pipeline](pipeline.md) follows every step from the sensor data to your picture.
