# variant

Elenca, crea, sceglie, rinomina o elimina le varianti delle modifiche di una foto.

```console
bayerz variant FILE [list | create NAME [--from VARIANT] | switch NAME | rename NAME NEW | delete NAME]
```

| Opzione | Cosa fa |
| --- | --- |
| `list` | Predefinita: elenca le varianti, con quella attuale segnata da `*`. |
| `create NAME [--from VARIANT]` | Una copia della variante attuale (o di VARIANT), cronologia compresa; diventa quella attuale. |
| `switch NAME` | Rende attuale NAME. |
| `rename NAME NEW` | Cambia il nome della variante. |
| `delete NAME` | Elimina la variante. L'unica rimasta non si può eliminare; se elimini quella attuale, diventa attuale la prima. |

I nomi hanno da 1 a 32 caratteri tra `a-z 0-9 _ -` e cominciano con una lettera. La foto deve
esistere, e Bayerz crea il file delle modifiche quando serve.
