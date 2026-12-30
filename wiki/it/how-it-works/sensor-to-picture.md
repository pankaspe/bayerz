# Dal sensore alla foto

Cosa c'è dentro un file RAW, e perché va sviluppato.

Quando scatti, ogni pixel del sensore misura la luce che lo colpisce finché l'otturatore resta
aperto. Il file RAW raccoglie queste misure quasi senza ritocchi: sono dati grezzi, non ancora
un'immagine. A trasformarli in una foto ci pensa un software, che può essere quello della
fotocamera, quando crea il JPEG, oppure un programma di sviluppo come Bayerz.

## Un colore per pixel

Da solo un sensore non distingue i colori. Per registrarli, sopra ogni pixel c'è un minuscolo filtro
rosso, verde o blu, secondo uno schema che si ripete e che si chiama **filtro di Bayer** (da qui il
nome Bayerz). Ogni pixel misura quindi un solo colore. Metà dei filtri sono verdi, perché è nel
verde che i nostri occhi distinguono più dettagli.

![Il mosaico di Bayer: ogni pixel del sensore registra un colore; la demosaicizzazione stima i due colori che mancano a ogni pixel.](../../images/bayer-mosaic-it.svg)

Il disegno mostra:

- A sinistra, un quadrato di 4 × 4 pixel del sensore. Le righe sono rosso, verde, rosso, verde, poi
  verde, blu, verde, blu, e così via.
- Al centro, la **demosaicizzazione**, che stima i due colori mancanti di ogni pixel a partire da
  quelli vicini.
- A destra, lo stesso quadrato, in cui ogni pixel ha ormai rosso, verde e blu.

## Dati lineari

I valori di un RAW crescono in proporzione alla luce: se la luce raddoppia, raddoppia anche il
numero. Si parla di luce **lineare**, e né gli schermi né i nostri occhi funzionano così. Guardati
direttamente, quei dati sembrerebbero scuri e piatti, un po' come un negativo ancora da stampare. È
lo sviluppo a dar loro l'aspetto giusto.

## Perché svilupparlo da te

Il JPEG della fotocamera è una delle versioni possibili della foto, scelta dalla macchina in una
frazione di secondo, e lascia fuori gran parte di quello che il sensore ha registrato. Nel RAW
invece c'è ancora tutto:

- **Più luce.** Un sensore moderno registra da 12 a 14 stop, dalle ombre profonde alle alte luci,
  mentre un JPEG ne conserva molti meno. Un cielo che nel JPEG è bianco, nel RAW può avere ancora le
  nuvole.
- **Il bilanciamento del bianco resta aperto.** Lo scegli dopo, invece di trovartelo già fissato nel
  file.
- **Puoi sempre ripensarci.** Le modifiche vengono salvate a parte, in un piccolo file di testo
  accanto alla foto (il file delle modifiche), e il RAW non viene mai toccato.

## Leggere il file in sicurezza

Ogni produttore ha il suo formato RAW, e la lettura dei file è uno dei punti in cui i programmi
vengono attaccati più spesso. Per questo Bayerz la affida a un piccolo programma separato,
`bayerz-decode`, che il sistema operativo tiene isolato: può leggere quel singolo file, restituire i
dati del sensore e le informazioni della fotocamera, e nient'altro. Se un file è danneggiato o
malevolo, al massimo si blocca quel programma, mentre quello in cui stai lavorando va avanti. Ne
parliamo in [File supportati](../file-formats/supported-files.md).

## E poi

[La luce della scena](scene-referred.md) spiega come Bayerz lavora su questa luce, mentre [La
pipeline](pipeline.md) segue tutti i passaggi, dai dati del sensore alla tua foto.
