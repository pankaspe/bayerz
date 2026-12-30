# Alte luci

Dà alle alte luci bruciate un colore credibile, invece di una dominante rosa.

**Nella camera oscura:** SVILUPPO, dentro **Sensore** (Raw) · **Chiave** `highlights` · una volta sola · attivo finché non scegli Spento · senza maschera

## Cosa fa

Quando un pixel del sensore è saturo (**bruciato**), non può registrare altra luce. Spesso succede
solo a uno o due dei tre colori, mentre gli altri continuano. Un cielo bianco o il centro di una
lampada diventano allora **rosa o magenta**, perché di solito il primo a saturarsi è il verde, e il
bilanciamento del bianco alza il rosso e il blu più di lui.

Questo modulo trova quei punti e li ricostruisce a partire dai colori vicini che non si sono
bruciati. Un cielo bruciato diventa di un bianco morbido e cremoso, il sole di un bianco caldo, e i
capelli in controluce perdono i bordi rosa.

## Quando usarlo

È attivo per tutte le foto, e avrai raramente bisogno di toccarlo. Dagli un'occhiata se:

- una zona chiara ha un colore strano, come rosa o magenta, o un bordo colorato netto intorno a un
  bianco;
- nelle zone bruciate preferisci un bianco pulito e uniforme a una ricostruzione: scegli **Taglia**;
- vuoi vedere esattamente cosa ha bruciato il sensore: **spegnilo**. La luce bruciata avrà il colore
  che le dà il bilanciamento del bianco, spesso rosa.

## Controlli

| Controllo | Scelte | Predefinito | Cosa fa |
| --- | --- | --- | --- |
| Metodo (`method`) | Ricostruisci, Taglia | Ricostruisci | **Ricostruisci**: ogni punto bruciato viene ricostruito a partire dai colori che non si sono bruciati. **Taglia**: un bianco neutro e uniforme, senza dettaglio. |

Il metodo compare anche nel pannello di AgX (**Ricostruzione delle alte luci**, o **spento**), con
un collegamento che porta qui. Dalla riga di comando: `bayerz edit photo.ORF off highlights`.

## Come funziona

Il modulo lavora sul mosaico del sensore, prima della demosaicizzazione. Un punto bruciato prende la
media dei vicini degli altri due colori, a cui si aggiunge la differenza che di solito c'è tra il
suo colore e i loro. Questa differenza viene misurata una volta sola, su tutta la foto, appena fuori
dalle zone bruciate: così una parte sviluppata da sola appare identica a come appare nella foto
intera. Nessun punto diventa mai più scuro di quanto ha registrato il sensore.

Il dettaglio che il sensore non ha registrato non si può recuperare. Dove si sono bruciati tutti e
tre i colori su una zona ampia, ottieni un bianco uniforme e credibile.

## Il suo posto nella pipeline

Dopo i [pixel caldi](hot-pixels.md), prima dell'[aberrazione cromatica](chromatic-aberration.md) e della [demosaicizzazione](demosaic.md). Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF set highlights.method=clip
bayerz analyze photo.ORF        # quanta parte della foto il sensore ha bruciato
```
