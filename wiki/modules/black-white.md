# Black and white

Makes the photo grey, its colours deciding how light each part turns out, and finishes it as a
print: contrast, fade, toning and grain.

**In the darkroom:** an adjustment (Colour) · **Key** `black_white` · repeatable · added with
"+ Add an adjustment mask" · off until added

## What it does

A black and white photo is more than the colour photo without its colour. A red sky and a
green meadow can be the same grey, or one can be near black and the other near white: it
depends on how each colour is turned into light. On film, a coloured filter on the lens chose
it; here the **filter** and the **eight colours** do.

The module works in two places of the pipeline, as one layer:

- the **mix** turns the colours into grey on the light of the scene, before
  [colour grading](colour-grading.md) and [AgX](agx.md): a grading after it can tone the grey,
  and AgX forms the picture from it as from any other;
- the **finish** (contrast, fade, toning, grain) works on the formed picture, after AgX, the
  way a print is finished.

Both read the same mask: the finish acts exactly where the mix did.

## In the darkroom

The layer's body, from the top:

- **Look**: a grid of small pictures of **this photo** in each look (Classic, Dramatic, Soft
  matte, Vintage, Noir, High key, Infrared). A click applies one, as one history entry ("Look:
  Noir"). Once a slider moves, the last tile reads **Custom**; with nothing changed it shows
  a **+**. The small pictures are developed on the graphics card when the layer opens, and
  again when the rest of the edit changes.
- **Filter**: None, Yellow, Orange, Red, Green, Blue, as flat squares in the app's own hues,
  the name under each; the chosen one has a ring. None is the plain brightness of the colours.
- **Contrast**, **Fade**, **Grain**.
- **Adjust on the photo**: press a colour on the photo and drag up to make it lighter, down to
  make it darker (a stop per 100 pixels). The two colours nearest its hue move, as much as it
  lies near each: one history entry per drag. A grey part of the photo moves nothing.
- **Advanced**: the eight **colours** as a strip of bars (drag a bar up or down, Shift for fine
  steps, double click puts it back to 0), **Toning** and its strength, the grain's **size**,
  and the red, green and blue **mix**.

## When to use it

- **A landscape with sky**: Red filter, Blue a stop down: dark skies, white clouds.
- **Foliage**: Green filter, or Green up a stop.
- **A portrait**: Orange filter or Orange up half a stop: smoother skin.
- **Haze in the distance**: Blue filter keeps it; Red cuts it.
- **Old print**: Vintage, or Fade and Sepia toning.
- **Black and white in one part only**: a masked layer, colour elsewhere.

## Controls

| Control | Range | Default | What it does |
| --- | --- | --- | --- |
| Filter (`filter`) | none, yellow, orange, red, green, blue | none | A lens filter: its own hue comes out lighter, the opposite darker. |
| Contrast (`contrast`) | −100 to 100 % | 0 % | Darker shadows and brighter lights about the middle; negative flattens. |
| Fade (`fade`) | 0 to 100 % | 0 % | Blacks lifted towards a grey, a matte print (up to 0.2 of white at 100). |
| Grain (`grain`) | 0 to 100 % | 0 % | Film grain, most in the midtones, fixed to the photo. |
| Grain size (`grain_size`), advanced | 0.5 to 4 px | 1.5 px | The grain's size, in pixels of the photo at full size. |
| Red … Magenta (`red`, `orange`, `yellow`, `green`, `aqua`, `blue`, `purple`, `magenta`), advanced | −2 to 2 EV | 0 EV | That colour's parts lighter or darker, in stops. |
| Toning (`toning`), advanced | none, sepia, warm, selenium, cool | none | A tint over the grey: in the shadows and the lights. |
| Toning strength (`toning_strength`), advanced | 0 to 100 % | 50 % | How strong the toning is. |
| Mix red/green/blue (`mix_red`, `mix_green`, `mix_blue`), advanced | −100 to 100 % | 0 % | More or less of that channel in the grey, beyond the filter's. |

The filter's weights of red, green and blue, before the mix: None 0.263/0.678/0.059 (the
brightness of Rec. 2020), Yellow 0.42/0.56/0.02, Orange 0.60/0.39/0.01, Red 0.85/0.15/0,
Green 0.18/0.78/0.04, Blue 0.12/0.40/0.48. The weights are scaled to sum to one, so a grey
stays the same grey whatever the filter.

## With a mask

Like every adjustment, a black and white layer takes a [mask](../editing/masks.md): the sky
alone in black and white, or everything but a red coat. Its finish (contrast, fade, toning,
grain) uses the same mask, read once before the mix.

A layer **after** a black and white layer reads a photo that is already grey there. Its mask's
Hue and Chroma ranges find no colour where the black and white acted: its Mask part says so.

## How it works

- **The mix**: each pixel's grey is the filter's weighted sum of its red, green and blue
  (linear light, Rec. 2020), then multiplied by 2 to the power of the stops of its colour. The
  colour is read in Oklab: its hue picks the two neighbouring of the eight colours (hues 25,
  60, 95, 145, 200, 260, 295, 330 degrees), blended by a raised cosine; its chroma decides how
  much they act (none below 0.01, all above 0.09), so greys are spared.
- **Contrast**: an S-curve about the middle grey of the formed picture, blended with a straight
  line by the amount (an inverted S below 0).
- **Fade**: the blacks lifted linearly, the white kept.
- **Toning**: a shadow tint and a light tint (for sepia: brown shadows, cream lights), each
  weighted by where the grey lies; the grey's brightness kept.
- **Grain**: smooth value noise, two octaves, fixed to the photo's own pixels: the same grain at
  any zoom or in a part developed alone. Its strength peaks in the midtones. At sizes smaller
  than a screen pixel (a fitted view) it averages out, as real grain would; see it at 100 %.

The mix and the finish run on the graphics card and the processor alike, with the same result
(tests compare them). At 20 MP on the graphics card they add about 5 ms.

## Where it sits in the pipeline

The mix after the [colour equalizer](colour-equalizer.md), before
[colour grading](colour-grading.md) and [AgX](agx.md); the finish after AgX, before
[sharpen](sharpen.md).

## From the command line

```sh
# A dark sky: red filter, blue down a stop, more contrast.
bayerz edit photo.ORF set black_white:bw.filter=red black_white:bw.blue=-1 black_white:bw.contrast=30

# A matte, toned print.
bayerz edit photo.ORF set black_white:bw.fade=40 black_white:bw.toning=sepia black_white:bw.toning_strength=60

# Fine grain.
bayerz edit photo.ORF set black_white:bw.grain=30 black_white:bw.grain_size=1
```

`bayerz modules --schema` lists every field. The looks are offered in the darkroom only.
