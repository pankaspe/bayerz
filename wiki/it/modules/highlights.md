# Alte luci

Dà alle alte luci bruciate un colore plausibile, invece di una dominante rosa.

**Nella camera oscura:** SVILUPPO, dentro **Sensore** (Raw) · **Chiave** `highlights` · una volta sola · attivo finché non scegli Spento · senza maschera

## Che cosa fa

Quando una parte del sensore è piena (**bruciata**), smette di contare. Spesso si riempiono solo uno o due dei tre colori, e gli altri continuano. Un cielo bianco o il centro di una lampada diventa allora **rosa o magenta**, perché il
bilanciamento del bianco alza il rosso e il blu sopra il verde, che si è riempito per primo.

Alte luci trova quei punti e ricostruisce ognuno a partire dai colori intorno che non si sono riempiti. Un cielo bruciato diventa un bianco morbido e cremoso, il sole in controluce un bianco caldo, e i capelli in controluce perdono le
frange rosa.

## Quando usarlo

È raro doverlo toccare: è attivo per ogni foto. Guardalo quando:

- una zona chiara ha un colore strano: rosa, magenta, o un bordo netto di colore intorno a un bianco;
- nelle zone bruciate preferisci un bianco pulito e piatto a una ricostruzione: scegli **Taglia**;
- vuoi vedere così com'è ciò che il sensore ha bruciato: **spegnilo**. Alla luce bruciata non viene fatto niente, e mantiene il colore che le dà il bilanciamento del bianco (spesso rosa).

## Controlli

| Controllo | Scelte | Predefinito | Che cosa fa |
| --- | --- | --- | --- |
| Metodo (`method`) | Ricostruisci, Taglia | Ricostruisci | **Ricostruisci**: ogni punto bruciato viene ricostruito dai colori che non si sono riempiti. **Taglia**: un bianco neutro e semplice, senza dettaglio. |

La camera oscura mostra il metodo anche nel pannello di AgX (**Ricostruzione delle alte luci**, o **spento**), con un collegamento che porta qui. Dalla riga di comando: `bayerz edit photo.ORF off highlights`.

## Come funziona

Alte luci lavora sul mosaico del sensore, prima della demosaicizzazione. Un punto bruciato prende la media dei suoi vicini degli altri due colori, più quanto il suo colore di solito si discosta dai loro. Quella differenza viene misurata una
volta, su tutta la foto, appena fuori dalle zone bruciate. Così una parte della foto sviluppata da sola dà lo stesso risultato che ha nella foto intera. Un punto non viene mai reso più scuro di ciò che il sensore ha registrato.

Il dettaglio che il sensore non ha mai registrato non può tornare: dove tutti e tre i colori si sono riempiti su una zona ampia, il risultato è un bianco uniforme e plausibile.

## Il suo posto nella pipeline

Dopo i [pixel caldi](hot-pixels.md), prima dell'[aberrazione cromatica](chromatic-aberration.md) e della [demosaicizzazione](demosaic.md). Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF set highlights.method=clip
bayerz analyze photo.ORF        # quanta parte della foto il sensore ha bruciato
```
