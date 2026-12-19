# rate

Show or set a photo's rating: 1 to 5 stars, rejected, or none.

```console
bayerz rate FILE [1-5 | reject | none]
```

| Argument | What it does |
| --- | --- |
| none | Shows the rating: `3 stars`, `rejected`, `not rated`. |
| `1` … `5` | Gives the photo that many stars. |
| `reject` | Rejects it (its stars, if any, go). |
| `none` or `0` | Takes the rating away. |

The rating is kept in the photo's [sidecar](../file-formats/sidecar.md), beside its edit and
whatever its variants, the same one the [Library](../darkroom/library.md#rating-photos) sets
with the keys `1` to `5`, `0` and `X`. The photo must exist; a sidecar is made when needed and
deleted when it would hold nothing. A sidecar Bayerz cannot read, or one saved by a newer
Bayerz, is left as it is (exit codes 3 and 4).

With `--json`: `{"file":"P1.ORF","stars":3,"rejected":false}`.

```console
$ bayerz rate P1.ORF 4
P1.ORF: 4 stars
$ bayerz rate P2.ORF reject
P2.ORF: rejected
```
