# Exposure

Brightens or darkens the light, in stops, as the camera's exposure would have.

**In the darkroom:** DEVELOP (Base) · **Key** `exposure` · the first always there · more can be
added as adjustments, each with its own mask

![Exposure open in DEVELOP with its one slider, Exposure 0.00 EV](../images/screens/exposure-side.webp "Exposure open in DEVELOP.")

## What it does

Exposure multiplies the light of the whole picture. **+1 EV** doubles it, as one more stop in
the camera would; **−1 EV** halves it. Because it works on the light of the scene, before AgX
forms the picture, a brighter exposure does not clip the highlights into flat white: AgX rolls
them off softly. See [Scene-referred](../how-it-works/scene-referred.md).

## When to use it

- **First, almost always.** Set how bright your subject should be: a face, a landscape's mid
  tones. Use exposure for that, and AgX for how much of the brightest and darkest light is
  kept.
- **A photo exposed to protect the highlights** (darker on purpose) comes back up here, with
  the shadows' detail the sensor recorded.
- **Dodging and burning**: more exposures, each with a mask, brighten or darken parts of the
  photo. See below.

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Exposure (`ev`) | −10 to +10 EV | the camera's own, for the first; 0 for the others | +1 doubles the light, −1 halves it. |

The first exposure is the photo's own. It is always there, with no switch and no mask. Its
slider starts from **the camera's own exposure**: the brightening the camera's maker gives
every photo (+0.37 EV for the OM-1, read from the file). So an unedited OM-1 photo shows
+0.37, and **↺** brings it back there. `ev=1` always means the photo at +1 EV, whatever the
camera.

## With a mask: local exposure

**+ Add an adjustment mask** → Exposure adds another exposure, a layer of ADJUSTMENTS, that
acts only where its mask says. Each one adds its stops to the first. Pick where its mask starts
(Whole photo, Shadows, Mid-tones, Highlights, Sky), set its stops, and refine the mask. This is how to darken a bright
sky, lift a face in shade, or burn a corner. See [Masks](../editing/masks.md).

## How it works

Exposure is a single multiplication of the light. The first exposure costs nothing at all:
it is folded into the colour step that comes just before it. A masked exposure multiplies each
pixel by its stops, weighted by its mask, from not at all to fully.

Masks read the light **before** any extra exposure. So brightening the sky does not change
which pixels the sky's mask picks, and two masked exposures never disturb each other.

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

`bayerz get` shows the camera's value while your edit leaves the first exposure alone. More
in [edit](../command-line/edit.md).
