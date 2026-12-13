# The pipeline

Every step from the sensor's counts to your picture, in the order Bayerz takes them.

The **pipeline** is the chain of steps that develops a photo. Bayerz always runs it in the
same order. You cannot reorder it, and you do not need to: each step is where it works best.
The darkroom's sidebar lists the modules in this order, top to bottom.

![The pipeline in three rows: sensor data, the light of the scene, the picture for the display.](../images/pipeline.svg)

The drawing, in words: three rows, followed in order.

1. **Sensor data**: decode, normalise, hot pixels, highlights, chromatic aberration, denoise,
   demosaic, purple fringe.
2. **The light of the scene**: input colour with the white balance, the masks read, further
   white balances with a mask, capture sharpening, exposure, colour equalizers, colour gradings.
3. **The picture for the display**: AgX forms the picture, then it is encoded for your
   screen or a file.

## 1. Sensor data

The sensor's own numbers, one colour per pixel.

| Step | What it does |
| --- | --- |
| Decode | The sealed helper `bayerz-decode` reads the RAW file and hands back the sensor's counts and what the camera says about them. See [From sensor to picture](sensor-to-picture.md). |
| Normalise | Takes off the sensor's black level and scales its white level to 1, keeping only the part of the sensor the camera meant as the picture. |
| [Hot pixels](../modules/hot-pixels.md) | Gives the sensor's hot pixels (lone sites far brighter than all their neighbours) the light around them, before they become coloured dots. |
| [Highlights](../modules/highlights.md) | Where the sensor was full (clipped), rebuilds a likely colour from the colours that were not, so a bright sky is not pink. |
| [Chromatic aberration](../modules/chromatic-aberration.md) | Moves the red and blue pictures back over the green one, read from the photo: the lens drew them a little larger or smaller, which fringes edges towards the corners. |
| [Raw denoise](../modules/denoise.md) | When switched on, takes the sensor's noise out, measured on the photo itself, before the demosaic can turn it into coloured mazes. |
| [Demosaic](../modules/demosaic.md) | Estimates, for every pixel, the two colours its filter did not let through. Now each pixel has red, green and blue. |
| [Purple fringe](../modules/chromatic-aberration.md) | Greys the purple rims a lens leaves on dark edges against bright light. |
| [Lens](../modules/lens.md) | Undoes the distortion and the darker corners the camera recorded for its lens, the edges cut as its own JPEG; the photo is resampled to the size on screen in the same step. |
| [Crop](../modules/crop.md) | Turns the photo level and keeps the rectangle you chose, in the same resampling step. |

## 2. The light of the scene

From here the picture is light, in a wide colour space, with no ceiling. This is the
[scene-referred](scene-referred.md) part.

| Step | What it does |
| --- | --- |
| Input colour | Turns the camera's own red, green and blue into a standard colour space (linear Rec. 2020), with your [white balance](../modules/white-balance.md) and your first [exposure](../modules/exposure.md) built in. |
| Masks | Every [mask](../editing/masks.md) is read here, once, on the light as the camera exposed it. So brightening one part never moves the selection of another. |
| [White balance](../modules/white-balance.md), more | Further white balances, each through its mask: a second light in the same scene. |
| [Capture sharpening](../modules/capture-sharpening.md) | Takes back the slight softness that the lens and the sensor give every photo. |
| [Exposure](../modules/exposure.md), more | Further exposures, each through its mask: darken the sky, lift a face. |
| [Graduated density](../modules/graduated-density.md) | When added, darkens (or lightens) one side of a line by some stops, eased across a band, like a graduated ND filter, through its mask. |
| [Vignette](../modules/vignette.md) | When added, darkens (or lightens) the edges by some stops, eased from an oval around the subject, through its mask. |
| [Local contrast](../modules/local-contrast.md) | When added, brings out texture and depth at three sizes, edges kept as they are, through its mask. |
| [Colour equalizer](../modules/colour-equalizer.md) | When added, changes the hue, saturation and brightness of each colour on its own, through its mask. |
| [Colour grading](../modules/colour-grading.md) | When added, gives shadows, midtones and highlights their own tint, saturation and brilliance, through its mask. |

## 3. The picture for the display

| Step | What it does |
| --- | --- |
| [AgX](../modules/agx.md) | Forms the picture: chooses which light becomes white and which black, rolls the highlights and shadows softly in between, and gives the look (contrast, saturation). |
| [Sharpen](../modules/sharpen.md) | When switched on, adds bite to the picture's detail, on its brightness only, through its mask if it has one. |
| Output | Turns the picture into sRGB, the colour space of screens and of the web (or, for a file, the space `render --profile` names: Display P3, Adobe RGB, ProPhoto, Rec. 2020, CMYK for print or an ICC profile), and writes it: to your screen in the darkroom, or to a JPEG, PNG or TIFF file. The picture is also turned upright here, as the camera was held. An export made smaller can be sharpened here for its size (`render --sharpen-for`). |

## Things worth knowing

- **The picture develops on the graphics card**, through Vulkan, and on the processor when
  there is no usable graphics card. The two give the same picture, to within one step of
  8-bit colour.
- **Only what changed runs again.** The first part, up to the demosaic, is kept while you
  edit. Moving a slider redevelops from input colour onwards, which is why it is quick.
  Only a change of hot pixels, of the highlights' method, of chromatic aberration, of the
  false colours or of denoise (its masks too)
  develops the photo again from the start.
- **When the picture is shown small**, the demosaic is replaced by a quicker way that takes
  each 2 × 2 group of pixels as one. You do not see the difference at that size.
- **Every module is optional to touch, never to run.** Highlights, demosaic, the first white
  balance, the first exposure and AgX always run. Hot pixels, chromatic aberration and
  capture sharpening run until
  you switch them off. Denoise runs once you switch it on.
- **New modules take their place in this chain** as they arrive: colour grading,
  local contrast and others. Their pages say where they sit.
