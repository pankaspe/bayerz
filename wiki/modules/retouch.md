# Retouch

Covers small things you don't want in the photo, such as sensor dust, a twig or a trail in the sky,
using picture from nearby.

**In the darkroom:** DEVELOP, row **Retouch** (Raw) · tool **Q** in the bar under the photo ·
**Key** `retouch` · runs once · off until a spot is added · no mask

## What it does

You work with **spots**. Each one has a shape (a circle, or an outline drawn around something
longer) and a **source**, which is a part of the photo nearby with the same shape. There are two
ways to cover the spot with its source:

- **Heal** (the default) takes the texture of the source, with its grain and fine detail, and gives
  it the light and colour found just around the spot. The edges don't show, even if the source is a
  little lighter or darker.
- **Clone** copies the source as it is. Use it where the surroundings are busy, because there Heal
  would smear their colours into the spot.

Spots are placed on the picture as the camera took it, before the lens correction, the crop and the
rotation. Since sensor dust sits in the same place in every photo of a shoot, you can copy the edit
to another photo and the spot will land on the same speck. Nothing is lost: the spots are in the
sidecar, the RAW isn't touched, and the row's eye shows the photo without them.

## On the photo

Press **Q**, choose **Retouch on the photo** in the row, or click the retouch icon in the bar under
the photo. Each spot has a solid outline and its source a dashed one, with a line between them:

- **click** something small to put a circle there. Bayerz looks nearby for the source whose
  surroundings match best (meanwhile the row says "Finding a patch…");
- **drag around** something longer, such as a vapour trail or a wire, and your line becomes a closed
  shape;
- **drag a spot** to move it while its source stays where it was, or **drag the dashed source** to
  choose another place;
- turn the **wheel** over a spot to make it larger or smaller (your next circle will have the same
  size);
- press **Delete** to remove the chosen spot.

The strip over the photo has **Heal / Clone**, the **Feather** and **Opacity** of the chosen spot,
and **Done**. **Enter** or **Esc** finish too. Each spot you add, move or change is one entry in the
history ("Spot 3").

The row in the sidebar lists all the spots (**Spot 1 · Circle · Heal**). Click one to choose it, or
its × to remove it; the fill, feather and opacity of the chosen spot are there too.

## When to use it

- There is sensor dust in a sky: zoom to 100 % and click each speck.
- There is a vapour trail or a power line: drag around it once, keeping a little wide of it.
- The spot is on a busy background (leaves, stones): use **Clone**, then drag the source onto a part
  that continues the pattern.

## Controls

| Control | In words | Range | Default | What it does |
| --- | --- | --- | --- | --- |
| Fill | `heal`, `clone` | | `heal` | How the source covers the spot |
| Feather | `soft S` | 0 to 10 % of the longer side | 0.2 % | How far beyond the outline the patch fades |
| Opacity | `opacity O` | 0 to 1 | 1 | How much of the patch is kept |

On the command line you add and remove spots with `bayerz edit FILE retouch add SPOT` and `retouch
remove N` (see [edit](../command-line/edit.md)), and `bayerz get` lists them.

## How it works

Retouching happens right after the demosaic, on linear, white-balanced light. **Clone** copies the
source pixel for pixel. **Heal** looks at a ring of points just outside the spot and measures how
much its surroundings differ from the source's (in stops, for each colour). It then spreads that
difference smoothly inside the spot and adds it to the source. The technique is a membrane through
the ring with mean-value coordinates, which computes each pixel on its own, with the same result on
the graphics card and on the processor.

Spots are applied in order, each on the result of the previous ones. If you don't choose a source,
Bayerz tries several places around the spot and takes the one whose ring matches best. On the
graphics card a spot takes well under a millisecond at 20 MP.
