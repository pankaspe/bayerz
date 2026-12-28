# rate

Mostra o dà la valutazione di una foto: da 1 a 5 stelle, scartata, o nessuna.

```console
bayerz rate FILE [1-5 | reject | none]
```

| Argomento | Che cosa fa |
| --- | --- |
| nessuno | Mostra la valutazione: `3 stars`, `rejected`, `not rated`. |
| `1` … `5` | Dà alla foto quel numero di stelle. |
| `reject` | La scarta (le stelle, se ne aveva, se ne vanno). |
| `none` o `0` | Toglie la valutazione. |

La valutazione sta nel [file delle modifiche](../file-formats/sidecar.md) della foto, accanto alle sue modifiche e qualunque siano le sue varianti: la stessa che si dà nella [Libreria](../library/ratings.md#rating-photos) con i tasti da `1` a `5`, `0` e `X`. La foto deve esistere; il file delle modifiche viene creato quando serve ed eliminato quando non conterrebbe niente. Un file che Bayerz non sa
leggere, o salvato da un Bayerz più nuovo, resta com'è (codici d'uscita 3 e 4).

Con `--json`: `{"file":"P1.ORF","stars":3,"rejected":false}`.

```console
$ bayerz rate P1.ORF 4
P1.ORF: 4 stars
$ bayerz rate P2.ORF reject
P2.ORF: rejected
```
