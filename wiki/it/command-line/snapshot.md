# snapshot

Elenca, fissa, rinomina o toglie le istantanee delle modifiche di una foto, o ne trasforma una in
variante.

```console
bayerz snapshot FILE [list | pin [STEP] | rename N [NAME] | unpin N | variant N NAME] [--variant VARIANT]
```

Un'istantanea fissa un punto nella cronologia di una variante e conserva le modifiche com'erano lì,
anche se poi le annulli o le cambi. La camera oscura può mostrarne una come «prima». Vedi
[Cronologia e istantanee](../editing/history.md).

| Azione | Cosa fa |
| --- | --- |
| `list` | Predefinita: elenca le istantanee della variante attuale (o di `--variant VARIANT`), numerate da 1, ognuna con il passo a cui è stata fissata (0: l'inizio) e la modifica fatta lì. |
| `pin [STEP]` | Fissa le modifiche come sono ora, o com'erano dopo STEP modifiche. |
| `rename N [NAME]` | Dà un nome all'istantanea N (da 1 a 32 caratteri di qualunque alfabeto, anche accentati, ma non `"` e `\`; tra virgolette se ha degli spazi); senza NAME, le toglie il nome. |
| `unpin N` | Toglie l'istantanea N. |
| `variant N NAME` | Crea dall'istantanea N una variante NAME (con la cronologia fino a lì, quando il suo punto c'è ancora) e la rende attuale. |

Ogni variante può contenere fino a 16 istantanee.

```console
bayerz snapshot photo.ORF pin
photo.ORF.bz (default): pinned snapshot 1
bayerz snapshot photo.ORF rename 1 "first look"
photo.ORF.bz (default): snapshot 1 is "first look"
bayerz snapshot photo.ORF
 1  "first look", step 2, after white_balance.preset=cloudy  (2 instances)
```
