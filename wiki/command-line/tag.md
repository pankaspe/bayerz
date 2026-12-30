# tag

Show a photo's tags, add some or take them away.

```console
bayerz tag FILE [add TAG... | remove TAG... | clear]
```

| Argument | What it does |
| --- | --- |
| none | Shows the tags, one a line. |
| `add TAG...` | Gives the photo these tags, beside the ones it has. |
| `remove TAG...` | Takes these tags away. |
| `clear` | Takes them all away. |

The tags are kept in the photo's [sidecar](../file-formats/sidecar.md), next to its rating and its
edit. They are the ones you give in the [Library](../library/ratings.md#tags) with the key `T`.

A tag has from 1 to 32 characters. Put it between quotes when it contains spaces; commas, double
quotes and backslashes are not allowed. Capitals make no difference between one tag and another.

The photo must exist. Bayerz creates the sidecar when it is needed, and deletes it when there is
nothing left in it. If it can't read a sidecar, or if a newer Bayerz saved it, it leaves the file as
it is (exit codes 3 and 4).

With `--json`: `{"file":"P1.ORF","tags":["glacier","Monte Rosa"]}`.

```console
$ bayerz tag P1.ORF add glacier "Monte Rosa"
glacier
Monte Rosa
$ bayerz tag P1.ORF clear
P1.ORF: no tags
```
