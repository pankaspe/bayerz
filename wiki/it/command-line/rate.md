# rate

Mostra o assegna la valutazione di una foto: da 1 a 5 stelle, scartata, o nessuna.

```console
bayerz rate FILE [1-5 | reject | none]
```

| Argomento | Cosa fa |
| --- | --- |
| nessuno | Mostra la valutazione: `3 stars`, `rejected`, `not rated`. |
| `1` … `5` | Dà alla foto quel numero di stelle. |
| `reject` | La scarta (e toglie le stelle, se ne aveva). |
| `none` o `0` | Toglie la valutazione. |

La valutazione sta nel [file delle modifiche](../file-formats/sidecar.md) della foto, accanto alle
modifiche, ed è la stessa per tutte le varianti. È quella che dai nella
[Libreria](../library/ratings.md#rating-photos) con i tasti da `1` a `5`, `0` e `X`.

La foto deve esistere. Bayerz crea il file delle modifiche quando serve, e lo elimina quando non
contiene più nulla. Se non riesce a leggerlo, o se l'ha salvato un Bayerz più nuovo, lo lascia com'è
(codici d'uscita 3 e 4).

Con `--json`: `{"file":"P1.ORF","stars":3,"rejected":false}`.

```console
$ bayerz rate P1.ORF 4
P1.ORF: 4 stars
$ bayerz rate P2.ORF reject
P2.ORF: rejected
```
