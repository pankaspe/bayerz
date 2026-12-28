# System requirements

What Bayerz needs to run, what makes it comfortable, and how it does on the two computers it is tested on.

Bayerz runs on modest computers, only more slowly: every photo comes out the same. What makes the
difference is the graphics card, then the size of your photos.

## In short

| | Minimum | Recommended |
| --- | --- | --- |
| System | Linux on x86-64, with glibc 2.28 or later | The same, with a recent distribution |
| Desktop | Wayland (the command line needs no desktop) | Wayland |
| Processor | 2 cores, x86-64-v2 (about 2009 and later) | 6 cores or more, with AVX2 |
| Memory | 4 GB | 16 GB |
| Graphics | None: the processor does the work | A dedicated card with Vulkan 1.2 or later |
| Graphics memory | Shared with the system | 4 GB for photos of 20-24 megapixels, 8 GB for High Res of 80 |
| Disk | 25 MB for the program | An SSD, with room for the thumbnails: 0.3 to 0.5 MB a photo |

The minimum is close to our test laptop, where Bayerz works but makes you wait. The recommended
column is our estimate from the measurements below: we have not tried every kind of computer in
between.

## The two test computers

| | Laptop | Desktop |
| --- | --- | --- |
| Processor | Intel Core i3-8145U, 2 cores | AMD Ryzen 7 5700G, 8 cores |
| Memory | 4 GB, shared with the graphics | 16 GB |
| Graphics | Intel UHD 620, in the processor | AMD Radeon RX 6650 XT, 8 GB |
| One 20 MP RAW to JPEG, on the graphics | about 6 s | 0.44 s |
| The same, on the processor alone | about 5.6 s | 0.82 s |
| One change on the photo in the darkroom | 0.2 to 0.9 s | about 0.01 s |
| Library thumbnails, the first time | 0.65 s a photo | 0.11 s a photo |

The numbers are for photos of an OM-1 and were taken with different versions, from 0.4.6 to 0.14.0.

On the laptop everyday editing is acceptable: its author called it "more responsive, all in all
acceptable". [Raw denoise](../modules/denoise.md) is the heavy part: an export with it takes about
20 s on the laptop's graphics and nearly a minute on its processor.

## How much memory a photo takes

Measured while developing one photo to a JPEG, on the desktop:

| Photo | On the graphics card | On the processor |
| --- | --- | --- |
| 20 megapixels | 1.1 GB of graphics memory, 0.1 GB of memory | 0.6 GB of memory |
| 80 megapixels (High Res) | 4.6 GB of graphics memory (5.1 GB with raw denoise), 0.4 GB of memory | 2.6 GB of memory |

When a photo does not fit on the graphics card, the darkroom develops that one on the processor by
itself. It also keeps the last few photos ready, up to 1 GB.

## The graphics card

Any card whose Vulkan driver is version 1.2 or later and can compute with 64-bit integers and buffer
addresses should do, which is what current drivers offer. **Tried**: AMD Radeon RX 6650 XT and Intel
UHD 620, both with Mesa. **Not tried yet**: NVIDIA cards.

A slow integrated graphics is not always quicker than the processor: on the laptop a plain photo
takes the same on both, while with masks or raw denoise the graphics is two to three times quicker.
[Settings](../darkroom/settings.md) → Darkroom → Graphics card lets you choose, and says what is in
use.

## The system

- **Wayland only**: there is no X11 window. The command line works anywhere.
- **Kernel**: 5.13 or later is best. From there the sealed program that reads RAW files is also locked
  by Landlock; on an older one its other lock (seccomp) still denies it every file and the network.
  Tried on 6.18 and 7.3.
- **AVX2**: the installer picks the build for your processor. Without AVX2 the work done on the
  processor takes about twice as long.
- **Windows and macOS**: not yet.
