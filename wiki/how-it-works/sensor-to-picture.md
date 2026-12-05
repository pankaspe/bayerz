# From sensor to picture

What a RAW file holds, and why it is not a picture yet.

A camera does not take a picture: it counts light. Each pixel of the sensor counts how
much light fell on it while the shutter was open. A RAW file is those counts, almost as the
sensor gave them. The picture you see is made later, by a program: by the camera itself for
its JPEG, or by a RAW developer such as Bayerz.

## One colour per pixel

A sensor cannot see colour. To get colour, a tiny filter sits over each pixel, red, green or
blue, in a repeating pattern called the **Bayer filter** (Bayerz is named after it). So each
pixel counts only one colour. Half of them are green, because our eyes see most detail in
green.

![The Bayer mosaic: each sensor pixel records one colour; the demosaic estimates the two missing colours of every pixel.](../images/bayer-mosaic.svg)

The drawing, in words:

- On the left, a patch of 4 × 4 sensor pixels. The rows go red, green, red, green, then
  green, blue, green, blue, and repeat.
- The **demosaic** estimates the two colours each pixel is missing, from its neighbours.
- On the right, the same patch: now every pixel has red, green and blue.

## Linear counts

The counts grow in a straight line with the light: twice the light, twice the count. This is
called **linear** light. A screen does not work that way, and neither do our eyes. So the
counts must be turned into a picture before they look right, and that is what a developer
does. Until then the file is closer to a negative than to a print.

## Why develop it yourself

The camera's JPEG is one way to make the picture, decided by the camera in a fraction of a
second. It throws away most of what the sensor recorded. The RAW keeps it all:

- **More light.** A modern sensor records 12 to 14 stops of light, from deep shadow to bright
  highlight. A JPEG keeps far less. In the RAW, a sky that looks white may still hold its
  clouds.
- **The colour of the light is still open.** White balance is a choice you make afterwards,
  not something burnt into the file.
- **Nothing is lost by changing your mind.** Your changes are kept apart from the file, in a
  small text file next to it (the sidecar). The RAW is never written to.

## Reading the file safely

Every RAW format is different, and reading a file is where programs are most often attacked.
Bayerz reads each RAW inside a small sealed helper program, `bayerz-decode`, locked down by
the operating system: it can read that one file and hand back the sensor's counts and what
the camera says about them, nothing else. A broken or hostile file can at worst crash that
helper, never the program you work in. See
[Supported files](../file-formats/supported-files.md).

## Next

[Scene-referred](scene-referred.md) explains how Bayerz treats that light, and
[The pipeline](pipeline.md) every step from these counts to your picture.
