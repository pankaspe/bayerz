# variant

Elenca, crea, sceglie, rinomina o elimina le varianti delle modifiche di una foto.

```console
bayerz variant FILE [list | create NAME [--from VARIANT] | switch NAME | rename NAME NEW | delete NAME]
```

| Opzione | Che cosa fa |
| --- | --- |
| `list` | Se non dici altro: le varianti, con quella attuale segnata da `*`. |
| `create NAME [--from VARIANT]` | Una copia della variante attuale (o di VARIANT), cronologia compresa; diventa quella attuale. |
| `switch NAME` | Rende attuale NAME. |
| `rename NAME NEW` | Le dà un altro nome. |
| `delete NAME` | La toglie. L'unica rimasta non si può eliminare; se elimini quella attuale lo diventa la prima. |

I nomi hanno da 1 a 32 caratteri tra `a-z 0-9 _ -` e cominciano con una lettera. La foto deve esistere; il file delle modifiche viene creato quando serve.
