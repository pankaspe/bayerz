# Black and white

Converts the photo to black and white, letting you choose how light each colour becomes, and
finishes it like a print with contrast, fade, toning and grain.

**In the darkroom:** an adjustment (Colour) · **Key** `black_white` · repeatable · added with
"+ Add an adjustment mask" · off until added

## What it does

Removing the colour isn't enough to make a good black and white photo. A red sky and a green meadow
can end up the same grey, or one almost black and the other almost white, depending on how each
colour is turned into light. With film you decided this by putting a coloured filter on the lens.
Here you use the **filter** and the **eight colours**.

The module is a single layer, but it works at two points of the pipeline:

- the **mix** turns the colours into grey. It works on the light of the scene, before [colour
  grading](colour-grading.md) and [AgX](agx.md), so you can still tone the grey with a grading, and
  AgX forms the picture as it does for any other photo;
- the **finish** (contrast, fade, toning, grain) works after AgX on the formed picture, as you would
  finish a print.

Both use the same mask, so the finish acts exactly where the mix did.

## In the darkroom

From the top, the open layer contains:

- **Look**: a grid of small pictures of **this photo**, one for each look (Classic, Dramatic, Soft
  matte, Vintage, Noir, High key, Infrared). Click one to apply it, which adds one entry to the
  history ("Look: Noir"). When you move a slider the last tile says **Custom**; if nothing has
  changed it shows a **+**. The small pictures are developed on the graphics card when you open the
  layer, and again when the rest of the edit changes.
- **Filter**: None, Yellow, Orange, Red, Green or Blue, shown as squares with their names below and
  a ring around the chosen one. None simply uses the brightness of the colours.
- **Contrast**, **Fade** and **Grain**.
- **Adjust on the photo**: press on a colour in the photo and drag up to make it lighter, or down to
  make it darker (one stop per 100 pixels). This moves the two colours closest to that hue, each
  according to how close it is. Every drag is one history entry. On a grey part of the photo nothing
  moves.
- **Advanced**: the eight **colours** as a row of bars (drag a bar up or down, hold Shift for fine
  steps, double click to go back to 0), **Toning** and its strength, the **size** of the grain, and
  the **mix** of red, green and blue.

## When to use it

- **A landscape with a sky**: a Red filter and Blue one stop down give dark skies and white clouds.
- **Foliage**: use a Green filter, or Green one stop up.
- **A portrait**: an Orange filter, or Orange half a stop up, makes skin smoother.
- **Haze in the distance**: a Blue filter keeps it, a Red one cuts through it.
- **An old print**: choose Vintage, or combine Fade with Sepia toning.
- **Black and white in one part only**: add a layer with a mask, and the rest stays in colour.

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

These are the weights each filter gives to red, green and blue, before the mix: None
0.263/0.678/0.059 (the brightness of Rec. 2020), Yellow 0.42/0.56/0.02, Orange 0.60/0.39/0.01, Red
0.85/0.15/0, Green 0.18/0.78/0.04, Blue 0.12/0.40/0.48. They are scaled so that they add up to one,
and a grey therefore stays the same with any filter.

## With a mask

Like every adjustment, a black and white layer can have a [mask](../editing/masks.md), for example
to convert only the sky, or everything except a red coat. The finish (contrast, fade, toning, grain)
uses the same mask, which is read once before the mix.

If you add another layer **after** a black and white one, it sees a photo that is already grey
there. The Hue and Chroma ranges of its mask won't find any colour in those areas, and its Mask part
tells you so.

## How it works

- **Mix**: the grey of each pixel is the sum of its red, green and blue, weighted by the filter
  (linear light, Rec. 2020), then multiplied by 2 to the power of the stops set for its colour. The
  colour is read in Oklab. Its hue selects the two nearest of the eight colours (hues 25, 60, 95,
  145, 200, 260, 295, 330 degrees), blended with a raised cosine. Its chroma decides how much they
  count (not at all below 0.01, fully above 0.09), so greys don't change.
- **Contrast**: an S-curve around the middle grey of the formed picture, blended with a straight
  line according to the amount (below 0 the S is inverted).
- **Fade**: the blacks are lifted linearly and white stays where it is.
- **Toning**: one tint for the shadows and one for the lights (for sepia, brown shadows and cream
  lights), weighted by how dark or light the grey is. The brightness of the grey doesn't change.
- **Grain**: smooth value noise in two octaves, fixed to the pixels of the photo, so you get the
  same grain at any zoom or in a part developed on its own. It is strongest in the midtones. When it
  is smaller than a screen pixel, as in a fitted view, it averages out as real grain would, so look
  at it at 100 %.

The graphics card and the processor give the same result for both the mix and the finish, and our
tests compare them. At 20 MP they add about 5 ms on the graphics card.

## Where it sits in the pipeline

The mix comes after the [colour equalizer](colour-equalizer.md) and before [colour
grading](colour-grading.md) and [AgX](agx.md). The finish comes after AgX and before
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

`bayerz modules --schema` lists every field. The looks are available only in the darkroom.
