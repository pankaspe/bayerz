# Pixel caldi

Elimina i puntini isolati rossi, verdi o blu che compaiono nelle lunghe esposizioni e agli ISO alti.

**Nella camera oscura:** SVILUPPO, dentro **Sensore** (Raw) · **Chiave** `hot_pixels` · una volta sola · attivo finché non lo spegni · senza maschera

## Cosa fa

Tra i milioni di fotositi di un sensore ce n'è qualcuno che segnala molta più luce di quella
ricevuta, soprattutto quando il sensore è caldo, l'esposizione è lunga o l'ISO è alto. Dopo la
demosaicizzazione ognuno diventa un puntino rosso, verde o blu. Questo modulo li trova e assegna
loro la luce dei pixel vicini.

Per essere considerato caldo, un pixel deve essere molto più luminoso di **ciascuno** dei suoi otto
vicini dello stesso colore, e deve essere **isolato**. Un vero punto di luce, come una stella o un
riflesso, viene sempre allargato dall'obiettivo sui pixel intorno, quindi stelle, riflessi e
dettagli fini non vengono toccati. In una foto della OM-1 a ISO 200 il modulo corregge qualche
decina di pixel su 20 milioni; a ISO 12 800, qualche migliaio.

## Quando usarlo

- **Lascialo attivo.** Richiede circa 3 ms sulla scheda grafica e non cambia nient'altro.
- **Spegnilo** se vuoi vedere i dati del sensore così come sono.
- Sotto **Avanzate**, abbassa **Soglia** se resta qualche puntino, o alzala se un minuscolo
  dettaglio reale viene scambiato per un pixel caldo.

Sui file senza mosaico (DNG lineari, small raw, sensori monocromatici) non viene usato, e la sua
riga lo segnala.

## Controlli

| Controllo | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- |
| Soglia (`threshold`), avanzato | da 0,5 a 4 | 2 | Quanto un pixel deve superare tutti i suoi vicini per essere considerato caldo, rispetto a quanto i vicini differiscono tra loro. Se la abbassi ne trova di più; a 1 comincia già a prendere i picchi più alti del rumore. |

## Il suo posto nella pipeline

È il primo di tutti, subito dopo il bilanciamento del bianco dei dati del sensore e prima delle
[alte luci](highlights.md) e della [riduzione del rumore](denoise.md). Appartiene alla parte
iniziale della catena, quella che resta pronta mentre modifichi. Vedi [La
pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF off hot_pixels                  # lascia i dati del sensore così come sono
bayerz edit photo.ORF set hot_pixels.threshold=1.5
```
