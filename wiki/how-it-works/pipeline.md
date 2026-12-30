# The pipeline

Every step from the sensor data to your picture, in the order Bayerz takes them.

The **pipeline** is the chain of steps that develops a photo. The order is always the same and you
can't change it, because each step has been placed where it works best. The modules in the
darkroom's sidebar follow it too, from top to bottom.

![The pipeline in three rows: sensor data, the light of the scene, the picture for the display.](../images/pipeline.svg)

In words, the drawing has three rows, followed in order.

1. **Sensor data**: decode, normalise, hot pixels, highlights, chromatic aberration, denoise,
   demosaic, purple fringe.
2. **The light of the scene**: input colour with the white balance, the masks read, further
   white balances with a mask, capture sharpening, exposure, colour equalizers, colour gradings.
3. **The picture for the display**: AgX forms the picture, then it is encoded for your
   screen or a file.

## 1. Sensor data

These are the sensor's own numbers, with one colour per pixel.

| Step | What it does |
| --- | --- |
| Decode | The isolated helper `bayerz-decode` reads the RAW file and hands back the sensor data and what the camera says about them. See [From sensor to picture](sensor-to-picture.md). |
| Normalise | Removes the sensor's black level, scales its white level to 1, and keeps only the part of the sensor that the camera meant as the picture. |
| [Hot pixels](../modules/hot-pixels.md) | Finds the sensor's hot pixels (single points far brighter than all their neighbours) and gives them the light around them, before they become coloured dots. |
| [Highlights](../modules/highlights.md) | Where one colour of the sensor was full (clipped), rebuilds it from the colours that were not, so a bright sky doesn't turn pink. |
| [Chromatic aberration](../modules/chromatic-aberration.md) | The lens draws the red and blue images slightly larger or smaller than the green one, which leaves coloured fringes towards the corners. This step measures the shift on the photo and lines them up again. |
| [Raw denoise](../modules/denoise.md) | When switched on, removes the sensor's noise, measured on the photo itself, before the demosaic can turn it into coloured mazes. |
| [Demosaic](../modules/demosaic.md) | Estimates, for every pixel, the two colours its filter did not let through. From here on each pixel has red, green and blue. |
| [Purple fringe](../modules/chromatic-aberration.md) | Turns grey the purple rims that a lens leaves on dark edges against bright light. |
| [Lens](../modules/lens.md) | Corrects the distortion and the dark corners using what the camera recorded about its lens, and trims the edges as the camera's JPEG does. The photo is resized for the screen in the same step. |
| [Crop](../modules/crop.md) | Straightens the photo and keeps the rectangle you chose, also in the same step. |

## 2. The light of the scene

From here the picture is light, in a wide colour space with no upper limit. This is the
[scene-referred](scene-referred.md) part.

| Step | What it does |
| --- | --- |
| Input colour | Converts the camera's own red, green and blue into a standard colour space (linear Rec. 2020), with your [white balance](../modules/white-balance.md) and your first [exposure](../modules/exposure.md) already applied. |
| Masks | Every [mask](../editing/masks.md) is read here, once, on the light as the camera exposed it. This way, brightening one part never moves the selection of another. |
| [White balance](../modules/white-balance.md), more | Further white balances, each through its mask, for a second light in the same scene. |
| [Capture sharpening](../modules/capture-sharpening.md) | Recovers the slight softness that lens and sensor give to every photo. |
| [Exposure](../modules/exposure.md), more | Further exposures, each through its mask, to darken a sky or lift a face. |
| [Graduated density](../modules/graduated-density.md) | When added, darkens (or lightens) one side of a line by some stops, with a gradual transition like a graduated ND filter, through its mask. |
| [Vignette](../modules/vignette.md) | When added, darkens (or lightens) the edges by some stops, starting gradually from an oval around the subject, through its mask. |
| [Local contrast](../modules/local-contrast.md) | When added, brings out texture and depth at three sizes without touching the edges, through its mask. |
| [Colour equalizer](../modules/colour-equalizer.md) | When added, changes the hue, saturation and brightness of each colour on its own, through its mask. |
| [Colour grading](../modules/colour-grading.md) | When added, gives shadows, midtones and highlights their own tint, saturation and brilliance, through its mask. |

## 3. The picture for the display

| Step | What it does |
| --- | --- |
| [AgX](../modules/agx.md) | Forms the picture: it sets which light becomes white and which black, spreads the highlights and shadows gently in between, and gives the look (contrast, saturation). |
| [Sharpen](../modules/sharpen.md) | When switched on, makes the detail crisper, working on brightness only, through its mask if it has one. |
| Output | Converts the picture into sRGB, the colour space of screens and of the web (or, for a file, into the space `render --profile` names: Display P3, Adobe RGB, ProPhoto, Rec. 2020, CMYK for print or an ICC profile) and sends it to your screen in the darkroom, or writes it to a JPEG, PNG, TIFF or WebP file. The picture is also turned upright here, according to how the camera was held, and a smaller export can be sharpened for its size (`render --sharpen-for`). |

## Things worth knowing

- **Photos are developed on the graphics card**, through Vulkan, or on the processor when there is
  no usable card. The two pictures are the same to within one step of 8-bit colour.
- **Only what changed is done again.** Everything up to the demosaic is kept while you edit, so
  moving a slider only redevelops from input colour onwards, and that is quick. The photo starts
  again from the beginning only when you change hot pixels, the highlights' method, chromatic
  aberration, false colours or denoise (its masks too).
- **When the photo is shown small**, a faster method replaces the demosaic and treats each 2 × 2
  group of pixels as one. At that size you can't see the difference.
- **Some modules always run, even if you never touch them**: highlights, demosaic, the first white
  balance, the first exposure and AgX. Hot pixels, chromatic aberration and capture sharpening run
  until you switch them off, while denoise only runs once you switch it on.
- **New modules take their own place in this chain** when they arrive, and their page tells you
  where.
