# Cosa è noto, cosa è nostro

Quanto di Bayerz è scritto da zero, e quanto è un'idea nuova, che è un'altra domanda. Dicembre 2026.

## Scritto da zero

Molti programmi per i RAW si appoggiano a librerie condivise: una per leggere i file, una per
disegnare la finestra, una per gestire il colore. Bayerz non ne usa nessuna, e tutte queste parti
sono nel suo codice:

- i lettori dei formati RAW, e il piccolo programma isolato che apre i file;
- lo sviluppo, sulla scheda grafica e sul processore;
- l'interfaccia, compresa la finestra stessa;
- la scrittura di JPEG, PNG, TIFF e WebP, e i profili colore;
- l'indice della Libreria.

Dall'esterno gli servono solo il sistema operativo, la libreria C e il driver Vulkan della scheda
grafica.

## Idee note, codice nostro

Il codice l'abbiamo scritto noi, ma quasi tutti i metodi vengono dal lavoro di altri:

| Parte | L'idea |
| --- | --- |
| [Demosaicizzazione](../modules/demosaic.md) su Bayer | RCD, di Luis Sanz Rodríguez |
| [AgX](../modules/agx.md) | AgX, di Troy Sobotka |
| [Nitidezza di acquisizione](../modules/capture-sharpening.md) | La deconvoluzione di Richardson-Lucy |
| [Contrasto locale](../modules/local-contrast.md) | Il filtro laplaciano locale, nella sua forma veloce del 2014 |
| [Riduzione rumore raw](../modules/denoise.md) | Le medie non locali, con un secondo passo come quello di NL-Bayes |

Nemmeno i formati dei file li abbiamo scoperti noi. La compressione di Fujifilm, per esempio,
l'abbiamo imparata leggendo il decodificatore di LibRaw. Le costanti, le tabelle e le descrizioni
che abbiamo preso sono elencate in `THIRD_PARTY.md`, nel repository, con la loro provenienza.

## Le parti più nostre

Riguardano entrambe i sensori X-Trans di Fujifilm.

**La demosaicizzazione.** Usa filtri imparati da fotografie e scelti in base alla direzione del
dettaglio. L'idea è nota, e RAISR di Google ingrandisce le immagini in modo simile. I 96 casi, i
pesi e le misure su X-Trans sono nostri. [Una demosaicizzazione per X-Trans](x-trans.md) racconta
come l'abbiamo fatta.

**La riduzione del rumore.** Lavora confrontando piccoli blocchi di fotositi. Su X-Trans il rosso e
il blu si scambiano di posto da un blocco all'altro, quindi all'inizio sembra che i blocchi non si
possano confrontare. Ma in un blocco di 3 × 3 i verdi, i rossi e i blu hanno tutti lo stesso centro,
e le loro medie si possono confrontare comunque. Ce ne siamo accorti guardando lo schema, senza un
articolo da seguire.

Non possiamo dire che siano cose nuove. Non abbiamo cercato nella letteratura, e qualcuno potrebbe
averle pubblicate prima di noi. Se lo scopriremo, lo scriveremo qui.

## I pro e i contro

Ogni nuova fotocamera, ogni bug e ogni driver bizzarro dobbiamo risolverli da soli. E alcune cose
restano fuori portata: i file High Efficiency di Nikon usano TicoRAW, una compressione coperta da
brevetti, e per ora Bayerz non può leggerli.

In cambio possiamo cambiare qualsiasi parte e controllare l'effetto su tutto il resto. Quando
abbiamo insegnato alla riduzione del rumore a trattare X-Trans, ne abbiamo riscritto il nucleo per
entrambi i tipi di sensore. Poi abbiamo sviluppato quattro foto Bayer con la versione vecchia e con
la nuova, e i risultati erano identici fino all'ultimo bit.
