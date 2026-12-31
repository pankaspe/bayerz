# Masks

Apply an adjustment to only part of the photo, chosen by brightness, colour or saturation, or with a
shape.

> [!NOTE]
> Masks belong to the instances you add (white balance, exposure, graduated density, vignette, local
> contrast, colour equalizer, black and white, colour grading, sharpen). A module's own instance
> never has one, so to work on part of the photo you add another. In the darkroom you can set ranges
> of lightness, hue and chroma, and draw shapes (gradient, ellipse, path).

A mask says, for each pixel, how much an instance acts there, from not at all to fully. You build it
from ranges and shapes, combine them, and soften the result.

## In the darkroom

**+ Add an adjustment mask**, at the bottom of the sidebar, adds an adjustment. First you choose the
module (Exposure, White balance, Graduated density, Vignette, Local contrast, Colour equalizer,
Black and white, Colour grading or Sharpen), then where its mask starts from: **Whole photo**
(nothing is left out, and the layer is named "layer"), **Shadows**, **Mid-tones**, **Highlights** or
**Sky** (light blue with some colour, which leaves out snow).

The new layer goes on top of ADJUSTMENTS, where the last one is applied (see [The module
sidebar](../darkroom/sidebar.md)), and its **mask panel** opens next to the sidebar. You set the
adjustment in the sidebar and the mask in the panel.

### The mask panel

The panel sits between the photo and the sidebar and moves the photo aside. If the window is narrow
and the photo would have less than 520 px left, it covers the side of the photo instead. At the top
you see whose mask it is ("Mask of Exposure · Sky"), with ↺ to go back to the mask the layer started
with, and × (or **Esc**) to close the panel.

In the sidebar, the open layer has its sliders and one line about the mask, **Mask · Sky · 2
layers** (or *this layer only*, *the whole photo*). Click that line, or the mask's thumbnail in the
layer's row, to open and close the panel. If you keep one module open at a time, the panel follows
the layer you open, and closes when that layer has no mask.

- **SHAPES** say where the mask acts on the photo. **+ Gradient**, **+ Ellipse** and **+ Path** (or
  **G**, **E** and **P** while the panel is open) draw one and show its guide on the photo. Each
  shape **adds** to the ones above it or **subtracts** from them; you change this with the switch on
  its row, or on the bar under the photo. Remove a shape with × or **Delete**. Without shapes, the
  mask is the whole photo.
- **RANGE** says which tones it acts on. There are three bars, **Lightness**, **Hue** and
  **Chroma**, each showing the values it reads, and the mask acts where all three agree. What a bar
  leaves out is veiled. Each bar has four handles: between the two inner ones (filled) the effect is
  full, and at the two outer ones (hollow) it has faded out. Drag a handle to move it, or the middle
  to move the whole range; hold Shift to drag more precisely, and double click to take the whole
  scale. **Invert** makes the mask act outside the range. The hue bar wraps round, so a range of
  reds can cross 0°.
- **Pick from the photo** sets the three ranges from the photo. Click or drag over what you want the
  mask to take, and Bayerz reads its lightness, hue and chroma as this instance sees them, after
  everything that comes before it. Esc cancels.
- **Opacity** follows, and under **Refine** you find follow edges (`feather`), blur and contrast.
- **Save as a named mask** keeps the mask for other layers. Type a name and press Enter. Any other
  layer can then **start from** it (in the **Start from** menu) and narrow it with its own ranges.

The mask takes **the shapes first, then the tones inside them**. For example, a gradient over the
sky combined with a range of lightness darkens the bright sky without touching a mountain that rises
into it.

### Drawing shapes on the photo

While the mask panel is open, the bar under the photo belongs to the mask. It shows its name ("Mask
· sky"), the gradient, ellipse and path tools, and **+ Add / − Subtract**, which applies to the
shape you are editing and to the next ones. To edit a shape, click its row or its ring on the photo.
Enter, Esc or **Done** finish the editing, and the shape stays in the mask.

- **Gradient**: the effect is full on one side of the line and absent on the other, and fades across
  the band between the dashed lines. Drag the line or its centre to move it, the round handle to
  turn it (in steps of 15° with Shift), or a dashed line to make the fade wider or narrower.
- **Ellipse**: the effect is full inside and fades out around it. The solid curve marks where it is
  half done, the inner dashed one where it is full and the outer one where it ends. Drag the centre
  to move it, a square handle to stretch one side, the ring further out to turn it, the solid curve
  to resize it, or a dashed curve to change the fade.
- **Path**: the effect is full inside a closed line that you draw, and fades out around it according
  to its **Feather** (on the strip, in percent of the photo's longer side, 2 % to start with). You
  can draw it in two ways:
  - **freehand**, like a lasso, which feels natural with a pen. Press, draw around what you want and
    let go. The line becomes a few smooth points that follow it, and sharp turns stay as corners;
  - **point by point**, like the pen tool. Click to add a corner, or press and drag for a smooth
    point whose handles you pull (with Alt you move only the handle you are pulling, for a sharp
    change of direction). To close the path, click the first point, double click, or press **Close**
    or Enter. Backspace removes the last point, and Esc or **Cancel** discards the path.

  When the path is closed, drag inside it or along its line to move all of it, drag a point to move
  just that one, and drag the handles of the chosen point to shape its curves (with Alt, one at a
  time). Double click a point to turn it from smooth to corner and back, or double click the line to
  add a new point. Delete removes the chosen point, as long as three remain, or otherwise the whole
  shape. A path can have up to 64 points.

While you drag a shape, the mask is shown in yellow, and each drag is one entry in the history.
Shapes are placed on the whole photo, so a crop or a rotation moves them along with it. A mask can
have up to 8 shapes. If its shapes come after its ranges, which can only be done on the command
line, you see a note instead.

The mask appears over the photo in yellow, with the rest in dim grey, while you drag a range. You
can keep it visible with **Show on the photo** at the top of the panel, or press **M** to show the
last mask you touched. When you close the layer's row or the panel, the mask is hidden. If you are
still drawing a path or a shape, the panel stays open until you finish it or give up with Esc. To
remove the layer, use the × in its header. Every change is one entry in the history.

In an edit made before 0.11.9, a module's own capture sharpening or sharpen may have a mask. It
still works; the Mask part of the module tells you about it, and its × removes it.

### A named mask in the panel

When a layer uses a named mask as it is (chosen under **Start from**, with no ranges or refinements
of its own), the panel edits **the named mask itself**. The title is the name of the mask, and a
line reminds you how many layers use it ("Used by 2 layers: changes apply to all of them"). Only
the **Opacity** belongs to the layer. **Detach** gives the layer its own copy (`sky_2`): the photo
stays exactly the same, and from then on your changes affect only this layer. You can also leave the
named mask by choosing *its own ranges* or another mask under **Start from**.

## The Masks tab

The sidebar's **Masks** tab (Modules · Masks · History · Info) lists all the masks of the photo:

- **NAMED MASKS**, each with its thumbnail, its name and how many layers use it. Click one to unfold
  it. **USED BY** lists its layers, and you can click one to go there. Below it you have **Edit**
  (opens the layer with its panel), **Rename** (the layers follow), **Duplicate** (makes a copy with
  the next free name, not yet used by any layer) and × to delete. A mask that no layer uses is
  deleted at once. If it is in use, Bayerz asks first, and then gives each layer its own copy with a
  new name, so the photo doesn't change. Each of these actions is one entry in the history.
- **IN ONE LAYER**, in grey, the layers that have a mask of their own. Click one to open it with its
  panel.

```console
bayerz edit photo.ORF mask exposure:sky add luminance 60 70 100 100 intersect hue 200 220 270 290 feather 20
```

## Ranges

A range is a channel followed by four numbers, `P0 P1 P2 P3`. The effect is zero up to P0, rises
until it is full at P1, stays full up to P2 and fades to nothing at P3. Add `invert` after the
numbers to select everything else.

| Option | What it does |
| --- | --- |
| `luminance` | How light the pixel looks in the finished picture: 0 black, about 53 a mid grey, 66 a stop brighter, 16 three stops darker, 100 white. Shadows: `luminance 0 0 25 35`. Highlights: `luminance 65 75 100 100`. |
| `red, green, blue` | Each channel on the same scale as luminance. |
| `hue` | In degrees: red about 30, yellow 110, green 140, cyan 195, blue 265, magenta 330. Past 360 to wrap round: `hue 340 350 400 410` goes from magenta to red. Greys have no hue and are left out. |
| `chroma` | How saturated, 0 to 100. A colour under 6 counts as grey. |

## Shapes

A part of a mask can also be a shape drawn on the photo. Positions are fractions of the upright
photo, where 0 0 is the top left corner and 1 1 the bottom right. Sizes are fractions of its longer
side, so a circle stays round. Shapes stay in the same spot however the camera was held, and also in
a preview or a crop.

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

Shapes combine with ranges like any other part. For example, `add gradient 0.5 0.6 0.5 0.2 intersect
luminance 50 60 100 100` darkens only the bright sky and leaves alone a mountain that rises into it.

## Combining

Each part starts with an operation. `add` joins it to the mask, `intersect` keeps only what the two
have in common, and `subtract` takes it away. If the first part is `intersect` or `subtract`, the
mask starts from the whole picture, so `subtract luminance 0 0 25 35` on its own means “everything
but the shadows”. A mask without parts is the whole picture.

## Refining

| Option | What it does |
| --- | --- |
| `feather R` | Edges that follow the picture’s own, over R pixels (0 to 500). 10 to 40 keep a hue or a narrow range from looking speckled. |
| `blur R` | A plain soft blur of the mask, over R pixels (0 to 500). |
| `contrast C` | From -1 (flatter) to 1 (firmer): pushes the mask towards all or nothing. |
| `opacity O` | From 0 to 1: how much of the effect, at most. |

They are applied in this order. The radii are in pixels of the full-size photo, so a preview looks
the same as the export.

## Named masks

If you need a mask more than once, give it a name. It reads the photo before any exposure, so it
selects the same area wherever you use it, even after other instances have brightened the picture.

```console
bayerz edit photo.ORF named-mask sky add luminance 60 70 100 100 intersect hue 200 220 270 290
bayerz edit photo.ORF mask exposure:sky add mask sky feather 20
bayerz edit photo.ORF mask exposure:land subtract mask sky
```

`bayerz edit photo.ORF remove named-mask:sky` deletes it if no instance uses it. `delete-mask sky`
deletes it even when it is in use, after giving each user its own copy (`sky_2`, `sky_3`…), so the
photo doesn't change. `rename-mask sky cielo` renames it everywhere it is used, and `detach
exposure:land sky` gives a single instance its own copy.

```console
bayerz edit photo.ORF rename-mask sky cielo
bayerz edit photo.ORF detach exposure:land cielo
bayerz edit photo.ORF delete-mask cielo
```

## Seeing what you have

`bayerz get photo.ORF` prints every mask in the same words you used to write it. You can also pass a
mask as one quoted argument: `mask exposure:sky "add luminance 60 70 100 100"`.

> [!WARNING]
> A strong change on a narrow range can reverse the tones, so that the brightest ones in the range
> end up darker than their neighbours. If this happens, widen the range or soften it with `feather`.
