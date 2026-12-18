# Masks

Make an adjustment act on part of the photo: by brightness, colour or saturation, or by a shape.

> [!NOTE]
> Ranges by lightness, hue and chroma and shapes (gradient, ellipse, path) are all set in
> the darkroom (below). Masks live in the instances you add (white balance, exposure, graduated density, vignette, local contrast, colour equalizer, black and white, colour grading, sharpen): a module's own
> instance never takes one. To act on part of the photo, add an instance.

A mask says where an instance acts, pixel by pixel, from not at all to fully. You build it from ranges, combine them, and soften the result.

## In the darkroom

**+ Add an adjustment mask**, at the bottom of the sidebar, adds an adjustment: choose the
module (Exposure, White balance, Graduated density, Vignette, Local contrast, Colour equalizer, Black and white, Colour grading or Sharpen), then where its mask starts: **Whole photo** (the
mask white, nothing left out; named "layer"), or **Shadows**, **Mid-tones**, **Highlights**,
**Sky** (light blue with some colour, not the snow). The new layer sits in ADJUSTMENTS, the
last applied on top (see [The module sidebar](../darkroom/sidebar.md)), and its **mask
panel** opens beside the sidebar. Give the layer its stops in the sidebar and shape the mask
in the panel.

![The mask panel open beside the sidebar for the Midtones colour grading layer of a chameleon photo: Show over the photo, the shapes to add (Gradient, Ellipse, Path), the Lightness range 40 to 65, Hue and Chroma set to all, Pick from the photo, Start from, Save as a named mask, Opacity 100 % and Refine. The bar under the photo reads Mask · midtones](../images/screens/mask-panel.webp "The mask panel of a colour grading layer.")

### The mask panel

The panel stands between the photo and the sidebar and pushes the photo aside; on a narrow
window (when the photo would keep less than 520 px) it lies over the photo's right side
instead. Its head says whose mask it is ("Mask of Exposure · Sky"), with the ↺ that puts back
the start the layer was born with and × (or **Esc**) to close it. A layer's body keeps its
sliders and one line about its mask, **Mask · Sky · 2 layers** (or *this layer's own*, *the
whole photo*): a click opens the panel on it, again closes it; so does a click on the mask's
thumbnail in the layer's row. With one module open at a time, the panel follows the layer you
open (and closes on one without a mask).

- **SHAPES**, where on the photo: **+ Gradient**, **+ Ellipse** and **+ Path** (or **G**,
  **E** and **P** while the panel is open) draw one and lay its guide over the photo. Each shape **adds** to
  the ones above it or **subtracts** from them (the switch on its row, or on the bar under
  the photo); × or **Delete** takes it out. Without shapes the mask is the whole photo.
- **RANGE**, which tones: three bars, **Lightness**, **Hue** and **Chroma**, each painted
  with what it reads. The mask
  acts where all three agree; what a bar leaves out is veiled. Of its four handles the inner
  two (filled) mark where the effect is full, the outer two (hollow) where it has faded out.
  Drag a handle, or the middle to move the range; Shift drags finely; a double click takes
  the whole scale. **Invert** acts outside the range. The hue bar wraps round: a range of reds
  can cross 0°.
- **Pick from the photo**: click or drag over what the mask should take; its lightness, hue and
  chroma set the three ranges, read as this instance reads the photo (after what comes before
  it). Esc gives up.
- **Opacity** and, under **Refine**, follow edges (`feather`), blur and contrast.
- **Save as a named mask**: type a name, Enter. Any other layer can then **start from** it
  (the **Start from** dropdown) and narrow it with its own ranges.

The mask is **the shapes, then the tones within them**: a gradient over the sky met with a
lightness range darkens the bright sky and leaves a mountain rising into it alone.

### Drawing shapes on the photo

While the mask panel is open the bar under the photo turns into the mask's: its name ("Mask ·
sky"), the gradient, the ellipse and the path, and
**+ Add / − Subtract** for the shape edited and the next ones. A click on a shape's row, or on
its ring over the photo, edits it; Enter, Esc or **Done** puts it away (it stays in the mask).

- **Gradient**: full effect on one side of its line, none on the other, fading across the band
  between the dashed lines. Drag the line or its centre to move it, the round handle to turn it
  (Shift: in steps of 15°), a dashed line to widen or narrow the fade.
- **Ellipse**: full effect inside, fading out around it. The solid curve is where the effect is
  half done, the inner dashed one where it is full, the outer where it ends. Drag the centre to
  move it, a square handle to stretch one side alone, the ring beyond it to turn it, the solid
  curve to resize it, a dashed curve to change the fade.
- **Path**: full effect inside a closed line you draw, fading out around it over its
  **Feather** (on the strip, in percent of the photo's longer side; 2 % to start). Draw it
  either way, as suits the hand:
  - **freehand** (a lasso, natural with a pen): press and draw round what you want, let go;
    the line becomes a few smooth points that follow it (sharp turns stay corners);
  - **point by point** (a pen): click for a corner, press and drag for a smooth point whose
    handles you pull (Alt: only the handle you pull, for a sharp change of direction); click
    the first point, double click, **Close** or Enter to close it. Backspace takes the last
    point back, Esc or **Cancel** gives it up.

  Once closed: drag inside it (or its line) to move it all, a point to move it, the handles of
  the point picked to shape its curves (Alt: one alone). A double click on a point makes it
  smooth or a corner; on the line, puts a new point there. Delete takes the point picked out
  (three stay at least), else the shape. A path holds 64 points.

The mask shows in yellow while a shape is dragged. Each drag is one step of the history. Shapes
lie on the whole photo: a crop or a turn moves them with it. A mask holds 8 shapes at most. A
mask whose shapes come after its ranges (made on the command line) is shown as a note instead.

The mask shows over the photo in yellow (the rest a dim grey) while a range is dragged, and
whenever **Show over the photo**, at the top of the panel, is on, or **M** for the mask last
touched. Closing the layer's row closes its mask panel too and puts the mask away; closing
only the panel puts the mask away as well. A path or shape still being drawn keeps the panel
open until it is finished or given up with Esc. The × in the layer's header takes the layer out. Every change is one step of the
history.

An edit made before 0.11.9 may have a mask on a module's own capture sharpening or sharpen:
it keeps working, its Mask part in the module says so, and its × takes the mask off.

### A named mask in the panel

When a layer's mask is a named mask and nothing else (chosen under **Start from**, no ranges
or refinements of its own), the panel changes **the named mask itself**: its title is the
mask's name, and a line says how many layers use it ("Used by 2 layers: a change here changes
them all"). The **Opacity** stays the layer's own. **Detach** gives this layer a copy of its
own (`sky_2`): the photo stays exactly the same, and from then on changes reach this layer
only. Choosing *its own ranges* or another mask under **Start from** makes the layer leave
it.

## The Masks tab

The sidebar's **Masks** tab (Modules · Masks · History · Info) lists the edit's masks:

- **NAMED MASKS**, each with its thumbnail, name and how many layers use it. A click unfolds
  it: **USED BY** lists its layers (a click goes to one), then **Edit** (the layer opened,
  its panel beside), **Rename** (the layers follow), **Duplicate** (a copy under the next
  free name, used by none yet) and × to delete. A mask no layer uses goes at once; one in use
  asks first, and each of its layers then keeps a copy of its own under a new name, so the
  photo does not change. Every one of these is one step of the history.
- **IN ONE LAYER**: the layers whose mask is their own, greyed; a click opens the layer with
  its panel.

```console
bayerz edit photo.ORF mask exposure:sky add luminance 60 70 100 100 intersect hue 200 220 270 290 feather 20
```

![The Masks tab on a photo of a chameleon: under NAMED MASKS, Ellissi pelle (not used) and Iguana ok (2 layers), each with a thumbnail; under IN ONE LAYER, the layers with a mask of their own, such as White balance · Shadows and Colour grading · Midtones, each with its thumbnail](../images/screens/masks-tab.webp "The Masks tab.")

## Ranges

A range is a channel and four numbers, `P0 P1 P2 P3`: no effect up to P0, rising to full at P1, full up to P2, fading to nothing at P3. Add `invert` after the numbers to take everything else instead.

| Option | What it does |
| --- | --- |
| `luminance` | How light the pixel looks in the finished picture: 0 black, about 53 a mid grey, 66 a stop brighter, 16 three stops darker, 100 white. Shadows: `luminance 0 0 25 35`. Highlights: `luminance 65 75 100 100`. |
| `red, green, blue` | Each channel on the same scale as luminance. |
| `hue` | In degrees: red about 30, yellow 110, green 140, cyan 195, blue 265, magenta 330. Past 360 to wrap round: `hue 340 350 400 410` goes from magenta to red. Greys have no hue and are left out. |
| `chroma` | How saturated, 0 to 100. A colour under 6 counts as grey. |

## Shapes

A part can also be a shape drawn on the photo. Positions are fractions of the upright photo, 0 0 its top left corner and 1 1 its bottom right; sizes are fractions of its longer side, so a circle stays round. Shapes stay on the same spot whatever way the camera was held, and in a preview or a crop.

| Option | What it does |
| --- | --- |
| `gradient X1 Y1 X2 Y2` | No effect at the first point, full at the second and beyond, easing in between: a graduated filter. `gradient 0.5 0.6 0.5 0.2` covers the top of the photo, fading out towards its middle. |
| `ellipse X Y RX RY` | Full inside, fading out around it. `angle A` turns it clockwise by A degrees; `soft S` sets how far it fades, S times its radii (0.5 by default, 0 for a hard edge). |
| `path X Y X Y X Y ...` | Full inside the closed line through three points or more (back from the last to the first), fading out around it. After a point, `in DX DY` and `out DX DY` give its handles as offsets from it, so the line arrives and leaves curved (none: a corner). `soft S` after the points sets how far it fades, S of the longer side (0.02 by default, 0 for a hard edge). Where the line crosses itself, every loop is inside. 256 points at most. |

```console
bayerz edit photo.ORF mask exposure:sky add gradient 0.5 0.6 0.5 0.2
bayerz edit photo.ORF set exposure:sky.ev=-1
bayerz edit photo.ORF mask exposure:face add ellipse 0.45 0.35 0.08 0.11 angle -10 soft 0.8
bayerz edit photo.ORF set exposure:face.ev=0.5
bayerz edit photo.ORF mask exposure:rock add path 0.2 0.6 0.45 0.4 out 0.1 0 0.8 0.65 0.5 0.9 soft 0.03
```

Shapes combine with ranges like any other part: `add gradient 0.5 0.6 0.5 0.2 intersect luminance 50 60 100 100` darkens only the bright sky, leaving a mountain that rises into it alone.

## Combining

Each part starts with an operation. `add` joins it to the mask (either one), `intersect` keeps only what both share, `subtract` takes it away. A mask whose first part is `intersect` or `subtract` starts from the whole picture, so `subtract luminance 0 0 25 35` alone means “everything but the shadows”. No parts at all: the whole picture.

## Refining

| Option | What it does |
| --- | --- |
| `feather R` | Edges that follow the picture’s own, over R pixels (0 to 500). 10 to 40 keep a hue or a narrow range from looking speckled. |
| `blur R` | A plain soft blur of the mask, over R pixels (0 to 500). |
| `contrast C` | From -1 (flatter) to 1 (firmer): pushes the mask towards all or nothing. |
| `opacity O` | From 0 to 1: how much of the effect, at most. |

They apply in that order. Radii are in pixels of the full-size photo, so a preview looks the same as the export.

## Named masks

A mask you need more than once gets a name. It reads the photo before any exposure, so it is the same zone wherever it is used, even after other instances have brightened the picture.

```console
bayerz edit photo.ORF named-mask sky add luminance 60 70 100 100 intersect hue 200 220 270 290
bayerz edit photo.ORF mask exposure:sky add mask sky feather 20
bayerz edit photo.ORF mask exposure:land subtract mask sky
```

`bayerz edit photo.ORF remove named-mask:sky` deletes it, once no instance uses it.
`delete-mask sky` deletes it even when used, each user first getting a copy of its own
(`sky_2`, `sky_3`…, the photo unchanged); `rename-mask sky cielo` renames it (its users
follow); `detach exposure:land sky` gives one instance a copy of its own in place of it.

```console
bayerz edit photo.ORF rename-mask sky cielo
bayerz edit photo.ORF detach exposure:land cielo
bayerz edit photo.ORF delete-mask cielo
```

## Seeing what you have

`bayerz get photo.ORF` prints every mask in the same words you typed. A mask can also be quoted as one argument: `mask exposure:sky "add luminance 60 70 100 100"`.

> [!WARNING]
> A big change on a narrow range can turn tones over (the brightest of the range ending darker than its neighbours): widen the range, or soften it with `feather`.
