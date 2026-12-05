# White balance

Makes neutral what was neutral under the light of the scene.

**Key** `white_balance` · repeatable · the first always on · further ones switchable and masked (mixed light)

One control for the light of the scene: choose it by name, by temperature and tint, by
picking something grey, or let Bayerz find it.

| Parameter | Values | Default |
| --- | --- | --- |
| `preset` | `as_shot` (the camera's choice), `auto` (from the neutral parts of the picture), `daylight`, `cloudy`, `shade`, `tungsten`, `fluorescent`, `flash` (the camera's own preset when the file has it, a standard light otherwise), `custom` | `as_shot` |
| `temperature` | 2000 to 12000 K: lower for a warmer light (the picture turns cooler to make up for it); setting it makes the preset `custom` | 5500 |
| `tint` | −150 to 150: above 0 a greener light (the picture turns magenta), below 0 more magenta | 0 |
| `adaptation` | 0 to 100 %, advanced: how fully the eye adapts to the light (CAT16); less keeps some of its colour | 100 |

## In the darkroom

While a preset is chosen, Temperature and Tint show that preset's light; moving either makes
the light Custom, starting from there. **Pick a neutral area** takes a clicked point or a
dragged area of the photo as grey. See [The module sidebar](../darkroom/sidebar.md).

## On the command line

```console
bayerz edit photo.ORF set white_balance.preset=cloudy
bayerz edit photo.ORF set white_balance.temperature=4800 white_balance.tint=10
bayerz edit photo.ORF pick-white 0.42 0.61 0.05 0.04   # an area taken as grey
```

## Two lights in one picture

A second instance with a mask balances part of the picture for another light: the shade side
of a street, a window lit by tungsten.

```console
bayerz edit photo.ORF mask white_balance:shade add luminance 0 0 30 45 feather 30
bayerz edit photo.ORF set white_balance:shade.preset=shade
```
