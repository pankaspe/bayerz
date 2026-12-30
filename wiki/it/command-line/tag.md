# tag

Mostra i tag di una foto, ne aggiunge o ne toglie.

```console
bayerz tag FILE [add TAG... | remove TAG... | clear]
```

| Argomento | Cosa fa |
| --- | --- |
| nessuno | Mostra i tag, uno per riga. |
| `add TAG...` | Aggiunge questi tag a quelli che la foto ha già. |
| `remove TAG...` | Toglie questi tag. |
| `clear` | Li toglie tutti. |

I tag stanno nel [file delle modifiche](../file-formats/sidecar.md) della foto, accanto alla
valutazione e alle modifiche. Sono quelli che dai nella [Libreria](../library/ratings.md#tags) con il
tasto `T`.

Un tag ha da 1 a 32 caratteri. Se contiene spazi, scrivilo tra virgolette; dentro il tag non puoi
usare virgole, virgolette doppie e barre rovesciate. Le maiuscole non distinguono un tag da un altro.

La foto deve esistere. Bayerz crea il file delle modifiche quando serve, e lo elimina quando non
contiene più nulla. Se non riesce a leggerlo, o se l'ha salvato un Bayerz più nuovo, lo lascia com'è
(codici d'uscita 3 e 4).

Con `--json`: `{"file":"P1.ORF","tags":["ghiacciaio","Monte Rosa"]}`.

```console
$ bayerz tag P1.ORF add ghiacciaio "Monte Rosa"
ghiacciaio
Monte Rosa
$ bayerz tag P1.ORF clear
P1.ORF: no tags
```
