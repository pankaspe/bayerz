# Pixel caldi

Corregge i pixel caldi del sensore: i puntini isolati rossi, verdi o blu che lasciano le lunghe esposizioni e gli ISO alti.

**Nella camera oscura:** SVILUPPO, dentro **Sensore** (Raw) · **Chiave** `hot_pixels` · una volta sola · attivo finché non lo spegni · senza maschera

## Che cosa fa

Alcuni dei milioni di fotositi del sensore «perdono»: leggono molta più luce di quella che hanno visto, tanto più quando il sensore è caldo, l'esposizione lunga o l'ISO alto. Dopo la demosaicizzazione ognuno diventa un puntino rosso,
verde o blu. Pixel caldi li trova e dà a ognuno la luce dei suoi vicini.

Un pixel conta come caldo solo quando sta molto sopra **ognuno** dei suoi otto vicini più prossimi dello stesso colore, ed è **isolato**: un vero punto di luce, una stella o un riflesso, viene sempre allargato dall'obiettivo sui pixel
intorno, un pixel caldo mai. Così stelle, riflessi e dettagli fini restano. Su una foto OM-1 a ISO 200 corregge qualche decina di pixel su 20 milioni; a ISO 12 800 qualche migliaio.

## Quando usarlo

- **Lascialo attivo.** Costa circa 3 ms sulla scheda grafica e non cambia nient'altro.
- **Spegnilo** solo per vedere i dati grezzi del sensore così come sono.
- **Avanzate:** abbassa **Soglia** se resta qualche puntino; alzala se un minuscolo dettaglio reale viene preso per un pixel caldo.

Sui file senza mosaico (DNG lineari, small raw, sensori monocromatici) non viene usato, e la sua riga lo dice.

## Controlli

| Controllo | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- |
| Soglia (`threshold`), avanzato | da 0,5 a 4 | 2 | Quanto sopra tutti i suoi vicini deve stare un pixel per contare come caldo, in unità di quanto i vicini differiscono tra loro. Più bassa ne trova di più; 1 prende già i picchi più alti del rumore stesso. |

## Il suo posto nella pipeline

Prima di tutto, subito dopo il bilanciamento del bianco dei dati del sensore, prima delle [alte luci](highlights.md) e della [riduzione del rumore](denoise.md). Fa parte della prima parte della catena, quella che viene conservata. Vedi
[La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF off hot_pixels                  # lascia i dati del sensore così come sono
bayerz edit photo.ORF set hot_pixels.threshold=1.5
```
