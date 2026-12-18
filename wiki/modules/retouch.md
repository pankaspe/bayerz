# Retouch

Covers small things (sensor dust, a twig, a trail in the sky) with the picture from nearby.

**In the darkroom:** DEVELOP, row **Retouch** (Raw) · tool **Q** in the bar under the photo ·
**Key** `retouch` · runs once · off until a spot is added · no mask

![The retouch tool on a photo of a snowy stream: the tool bar under the photo with Heal chosen, Clone, the hint Click a spot, or drag around one, and Done](../images/screens/retouch.webp "The retouch tool, ready for a spot.")

## What it does

Each **spot** is a shape (a circle, or a line drawn around something longer) and a **source**,
a part of the photo nearby of the same shape. The spot is covered with the source:

- **Heal** (the default) takes the source's texture (its grain, its fine detail) and gives it
  the light and colour just around the spot. No edge shows, even when the source is a little
  lighter or darker than the spot.
- **Clone** copies the source as it is: for a spot whose surroundings are busy, where heal
  would smear their colours into it.

Spots are placed on the camera's picture itself, before the lens is corrected, the photo
cropped or turned upright: sensor dust lies at the same place on every photo of a shoot, so a
spot copied with the edit to another photo lands on the same speck. Nothing is thrown away:
the sidecar keeps the spots, the RAW is untouched, and the row's eye shows the photo without
them.

## On the photo

Press **Q**, or **Retouch on the photo** in the row, or the retouch icon in the bar under the
photo. Every spot is drawn with a solid outline, its source dashed, and a line between them:

- **click** something small: a circle there; the source is found nearby, where the photo
  around it matches best ("Finding a patch…" in the row meanwhile);
- **drag around** something longer (a vapour trail, a wire): the line becomes a closed shape;
- **drag a spot** to move it (its source stays where it was), **drag its dashed source** to
  choose another place;
- the **wheel** over a spot makes it larger or smaller (the next circle takes that size);
- **Delete** takes the chosen spot away.

A strip over the photo holds **Heal / Clone**, the chosen spot's **Feather** and **Opacity**,
and **Done**. **Enter** or **Esc** ends too. Each spot added, moved or changed is one entry in
the history ("Spot 3").

The row lists every spot (**Spot 1 · Circle · Heal**), a click choosing it, its × taking it
away; the chosen spot's fill, feather and opacity are there too.

## When to use it

- Sensor dust in a sky: zoom to 100 %, click each speck.
- A vapour trail, a power line: one drag around it, a little wider than it.
- A spot on a busy background (leaves, stones): **Clone**, then drag the source onto a part
  that continues the pattern.

## Controls

| Control | In words | Range | Default | What it does |
| --- | --- | --- | --- | --- |
| Fill | `heal`, `clone` | | `heal` | How the source covers the spot |
| Feather | `soft S` | 0 to 10 % of the longer side | 0.2 % | How far beyond the outline the patch fades |
| Opacity | `opacity O` | 0 to 1 | 1 | How much of the patch is kept |

From the command line, spots are added and taken away with `bayerz edit FILE retouch add SPOT`
and `retouch remove N` (see [edit](../command-line/edit.md)); `bayerz get` lists them.

## How it works

A spot runs on the picture right after the demosaic: linear light, balanced, as the sensor saw
it. **Clone** copies the source pixel for pixel. **Heal** measures, on a ring of points just
outside the spot, how much the spot's surroundings differ from the source's (in stops, per
colour), spreads that difference smoothly inside (a membrane through the ring, with mean-value
coordinates: each pixel computed on its own, the same on the graphics card and the processor),
and adds it to the source. Spots run in order, each on what the ones before it left. A source
not given is chosen among places around the spot, the one whose own ring matches the spot's
best. On the graphics card a spot costs well under a millisecond at 20 MP.
