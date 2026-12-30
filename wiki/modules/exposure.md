# Exposure

Makes the photo brighter or darker, in stops, just as the exposure in the camera would have.

**In the darkroom:** DEVELOP (Base) · **Key** `exposure` · the first always there · more can be
added as adjustments, each with its own mask

## What it does

Exposure multiplies the light of the whole picture. **+1 EV** doubles it, like one more stop in the
camera, and **−1 EV** halves it. Since it works on the light of the scene, before AgX forms the
picture, you can brighten a photo without clipping its highlights to flat white: AgX lets them fade
into white gradually. See [Scene-referred](../how-it-works/scene-referred.md).

## When to use it

- **Almost always, and first of all.** Set how bright your subject should be, whether it is a face
  or the mid tones of a landscape. How much of the brightest and darkest light to keep is a job for
  AgX.
- **When you underexposed on purpose** to protect the highlights. Here you bring the photo back up,
  with the detail the sensor recorded in the shadows.
- **For dodging and burning.** Add more exposures, each with a mask, to brighten or darken parts of
  the photo. See below.

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Exposure (`ev`) | −10 to +10 EV | the camera's own, for the first; 0 for the others | +1 doubles the light, −1 halves it. |

The first exposure belongs to the photo. It is always there, with no switch and no mask, and its
slider starts from **the camera's own exposure**, which is the amount by which the maker brightens
every photo (+0.37 EV for the OM-1, read from the file). That is why an unedited OM-1 photo shows
+0.37, and why **↺** goes back there. `ev=1` always means the photo at +1 EV, whatever the camera.

## With a mask: local exposure

**+ Add an adjustment mask** → Exposure adds another exposure as a layer in ADJUSTMENTS. It acts
only inside its mask, and its stops add to those of the first. Choose where the mask starts from
(Whole photo, Shadows, Mid-tones, Highlights, Sky), set the stops, then refine the mask. This is how
you darken a bright sky, lift a face in the shade or burn a corner. See
[Masks](../editing/masks.md).

## How it works

Exposure is a single multiplication of the light. The first one takes no extra time at all, since it
is part of the colour step just before it. A masked exposure multiplies each pixel by its stops, in
proportion to its mask.

Masks read the light as it is **before** any added exposure. This way, brightening the sky doesn't
change which pixels the sky's mask selects, and two masked exposures never interfere with each
other.

## Where it sits in the pipeline

After [capture sharpening](capture-sharpening.md), before [Local contrast](local-contrast.md), the colour modules and [AgX](agx.md). The first
exposure is applied earlier, together with the input colour. See
[The pipeline](../how-it-works/pipeline.md).

## From the command line

```console
bayerz edit photo.ORF set exposure.ev=0.5
bayerz edit photo.ORF mask exposure:sky add luminance 60 70 100 100
bayerz edit photo.ORF set exposure:sky.ev=-1
```

`bayerz get` shows the camera's value for as long as you leave the first exposure alone. There is
more in [edit](../command-line/edit.md).
