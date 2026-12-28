# Dal sensore alla foto

Che cosa contiene un file RAW, e perché non è ancora una foto.

Una fotocamera non scatta un'immagine: conta la luce. Ogni pixel del sensore conta quanta luce gli è
arrivata mentre l'otturatore era aperto. Un file RAW è l'insieme di quei conteggi, quasi come li ha
dati il sensore. La foto che vedi viene fatta dopo, da un programma: dalla fotocamera stessa per il
suo JPEG, o da un programma di sviluppo come Bayerz.

## Un colore per pixel

Un sensore non vede i colori. Per averli, sopra ogni pixel c'è un minuscolo filtro rosso, verde o
blu, in uno schema che si ripete e si chiama **filtro di Bayer** (da cui il nome di Bayerz). Così
ogni pixel conta un colore solo. Metà sono verdi, perché è nel verde che i nostri occhi vedono più
dettaglio.

![Il mosaico di Bayer: ogni pixel del sensore registra un colore; la demosaicizzazione stima i due colori che mancano a ogni pixel.](../../images/bayer-mosaic-it.svg)

Il disegno, a parole:

- A sinistra, un pezzo di sensore di 4 × 4 pixel. Le righe sono rosso, verde, rosso, verde, poi
  verde, blu, verde, blu, e si ripetono.
- La **demosaicizzazione** stima i due colori che mancano a ogni pixel, guardando i vicini.
- A destra, lo stesso pezzo: ora ogni pixel ha rosso, verde e blu.

## Conteggi lineari

I conteggi crescono in linea retta con la luce: il doppio della luce, il doppio del conteggio. Si
chiama luce **lineare**. Uno schermo non funziona così, e nemmeno i nostri occhi. Perciò i conteggi
vanno trasformati in un'immagine prima di apparire giusti, ed è quello che fa lo sviluppo. Fino ad
allora il file somiglia più a un negativo che a una stampa.

## Perché svilupparlo da te

Il JPEG della fotocamera è uno dei modi di fare la foto, deciso dalla fotocamera in una frazione di
secondo. Butta via gran parte di quello che il sensore ha registrato. Il RAW conserva tutto:

- **Più luce.** Un sensore moderno registra da 12 a 14 stop di luce, dall'ombra profonda all'alta
  luce. Un JPEG ne tiene molti meno. Nel RAW, un cielo che sembra bianco può avere ancora le sue
  nuvole.
- **Il colore della luce è ancora da decidere.** Il bilanciamento del bianco è una scelta che fai
  dopo, non qualcosa di impresso nel file.
- **Cambiare idea non costa niente.** Le tue modifiche stanno a parte, in un piccolo file di testo
  accanto alla foto (il file delle modifiche). Il RAW non viene mai scritto.

## Leggere il file in sicurezza

Ogni formato RAW è diverso, e la lettura di un file è il punto in cui i programmi vengono attaccati
più spesso. Bayerz legge ogni RAW dentro un piccolo programma sigillato, `bayerz-decode`, bloccato
dal sistema operativo: può leggere quel solo file e restituire i conteggi del sensore e quello che ne
dice la fotocamera, nient'altro. Un file rotto o ostile può al massimo mandare in errore quel
programma, mai quello in cui lavori. Vedi
[File supportati](../file-formats/supported-files.md).

## E poi

[La luce della scena](scene-referred.md) spiega come Bayerz tratta quella luce, e
[La pipeline](pipeline.md) ogni passo da questi conteggi alla tua foto.
