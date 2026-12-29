# Che cosa è noto, che cosa è nostro

Quanto di Bayerz è scritto da zero, e quanto è un'idea nuova. Sono due domande diverse. Dicembre 2026.

## Scritto da zero

Molti programmi per i RAW si appoggiano a librerie condivise: una per leggere i file, una per disegnare la finestra, una per gestire il colore. Bayerz non ne usa nessuna. Queste parti sono tutte nel suo codice:

- i lettori dei formati RAW, e il piccolo programma isolato che apre i file;
- lo sviluppo, sulla scheda grafica e sul processore;
- l'interfaccia, fino alla finestra stessa;
- la scrittura di JPEG, PNG, TIFF e WebP, e i profili colore;
- l'indice della Libreria.

Sotto ci sono solo il sistema operativo, la libreria C e il driver Vulkan della scheda grafica.

## Idee note, codice nostro

Scrivere il codice da soli non rende nostra l'idea. Quasi tutti i metodi vengono dal lavoro di altri:

| Parte | L'idea |
| --- | --- |
| [Demosaicizzazione](../modules/demosaic.md) su Bayer | RCD, di Luis Sanz Rodríguez |
| [AgX](../modules/agx.md) | AgX, di Troy Sobotka |
| [Nitidezza di acquisizione](../modules/capture-sharpening.md) | La deconvoluzione di Richardson-Lucy |
| [Contrasto locale](../modules/local-contrast.md) | Il filtro laplaciano locale, nella sua forma veloce del 2014 |
| [Riduzione rumore raw](../modules/denoise.md) | Le medie non locali, con un secondo passo come quello di NL-Bayes |

Nemmeno i formati dei file sono una nostra scoperta. La compressione di Fujifilm, per esempio, l'abbiamo imparata leggendo il decodificatore di LibRaw. `THIRD_PARTY.md`, nel repository, elenca le costanti, le tabelle e le descrizioni che abbiamo preso, e da dove vengono.

## Le parti più nostre

Riguardano entrambe i sensori X-Trans di Fujifilm.

**La demosaicizzazione.** Filtri imparati da fotografie e scelti in base alla direzione del dettaglio sono un'idea nota: RAISR di Google ingrandisce le immagini in modo simile. I 96 casi, i pesi e le misure su X-Trans sono nostri. [Una demosaicizzazione per X-Trans](x-trans.md) racconta com'è nata.

**La riduzione del rumore.** Confronta piccoli blocchi di fotositi. Su X-Trans il rosso e il blu si scambiano di posto da un blocco al successivo, e questo sembra impedire il confronto. Ma in un blocco di 3 × 3 i verdi, i rossi e i blu hanno tutti lo stesso centro, quindi le loro medie si possono confrontare lo stesso. Ci siamo
arrivati guardando lo schema, non da un articolo.

Non diciamo che siano cose nuove. Non abbiamo fatto ricerche nella letteratura, e qualcuno può averle pubblicate prima di noi. Se lo scopriremo, questa pagina lo dirà.

## Che cosa costa, che cosa dà

Ogni nuova fotocamera, ogni bug e ogni driver bizzarro tocca a noi. Alcune porte restano chiuse: i file High Efficiency di Nikon usano una compressione coperta da brevetti, TicoRAW, e per ora Bayerz non li legge.

In cambio possiamo cambiare qualunque parte e controllare tutto. Quando la riduzione del rumore ha imparato X-Trans, il suo nucleo è stato riscritto per entrambi i tipi di sensore. Poi abbiamo sviluppato quattro foto Bayer con la versione vecchia e con la nuova, e sono venute uguali fino all'ultimo bit.
