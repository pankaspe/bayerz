# Come funzionano i moduli

Cos'è un modulo, quali ci sono oggi in Bayerz e come leggere le pagine che ne parlano.

Un **modulo** è un passaggio della [pipeline](../how-it-works/pipeline.md) che puoi vedere e
regolare: esposizione, bilanciamento del bianco, AgX… Nella camera oscura ognuno è una riga della
barra laterale. I moduli che servono a ogni foto sono in SVILUPPO. Quello che aggiungi attraverso
una maschera va in REGOLAZIONI, sopra, con l'ultimo applicato in cima.

## I moduli di oggi

Queste pagine sono raggruppate per categoria (base, raw, dettaglio, colore ed effetti), che è anche
il colore della riga di ogni modulo nella barra laterale. All'interno di un gruppo seguono l'ordine
in cui lavorano, e l'ultima colonna indica il posto nell'intera pipeline. Pixel caldi, alte luci,
aberrazione cromatica e demosaicizzazione condividono una sola riga, **Sensore**.

| Modulo | Categoria | Cosa fa | Posto |
| --- | --- | --- | --- |
| [Ritaglio](crop.md) | Base | Raddrizza la foto e la ritaglia in un rettangolo | 8° |
| [Bilanciamento del bianco](white-balance.md) | Base | Toglie la dominante della luce, così i toni neutri restano neutri | 9° |
| [Esposizione](exposure.md) | Base | Schiarisce o scurisce la luce, in stop | 11° |
| [AgX](agx.md) | Base | Forma l'immagine a partire dalla luce e la adatta allo schermo | 18° |
| [Pixel caldi](hot-pixels.md) | Raw | Corregge i pixel caldi del sensore, puntini colorati isolati | 1° |
| [Alte luci](highlights.md) | Raw | Dà alle alte luci bruciate un colore plausibile, invece di una dominante rosa | 2° |
| [Aberrazione cromatica](chromatic-aberration.md) | Raw | Toglie i bordi colorati lasciati dall'obiettivo: quelli laterali, misurati sulla foto, e le frange viola | 3° |
| [Riduzione rumore raw](denoise.md) | Raw | Toglie il rumore del sensore, misurandolo sulla foto | 4° |
| [Demosaicizzazione](demosaic.md) | Raw | Trasforma il mosaico del sensore in pixel con tutti i colori, senza falsi colori | 5° |
| [Ritocco](retouch.md) | Raw | Copre la polvere e le piccole imperfezioni con l'immagine lì vicino | 6° |
| [Obiettivo](lens.md) | Raw | Corregge la distorsione e gli angoli scuri dell'obiettivo, con i dati registrati dalla fotocamera | 7° |
| [Nitidezza di acquisizione](capture-sharpening.md) | Dettaglio | Compensa la morbidezza di obiettivo e sensore | 10° |
| [Contrasto locale](local-contrast.md) | Dettaglio | Fa risaltare texture e profondità senza cambiare il contrasto generale | 14° |
| [Nitidezza](sharpen.md) | Dettaglio | Rende più inciso il dettaglio dell'immagine finita, solo sulla luminosità | 19°, l'ultimo |
| [Equalizzatore colore](colour-equalizer.md) | Colore | Cambia separatamente tonalità, saturazione e luminosità di ogni colore | 15° |
| [Bianco e nero](black-white.md) | Colore | Converte la foto in grigio, usa i colori per decidere quanto è chiara ogni parte e la rifinisce come una stampa | 16°, finitura dopo AgX |
| [Color grading](colour-grading.md) | Colore | Dà a ombre, toni medi e alte luci un colore e un'intensità propri | 17° |
| [Filtro graduato](graduated-density.md) | Effetti | Scurisce gradualmente un lato della foto, come un filtro ND graduato | 12° |
| [Vignetta](vignette.md) | Effetti | Scurisce o schiarisce i bordi, partendo gradualmente da un ovale intorno al soggetto | 13° |

L'elenco di quello che funziona oggi è nell'[Introduzione](../getting-started/introduction.md).

## Com'è fatta la pagina di un modulo

- **Cosa fa**, in parole semplici.
- **Quando usarlo**, con le situazioni in cui aiuta.
- **Controlli**: una tabella con il nome di ogni controllo nella camera oscura, la sua chiave nel
  file delle modifiche (in `codice`), l'intervallo, il valore predefinito e cosa fa. Quelli indicati
  come **avanzati** sono raccolti sotto **Avanzate** nella camera oscura.
- **Con una maschera**, se il modulo ne accetta una.
- **Come funziona**, per i curiosi.
- **Il suo posto nella pipeline**: cosa viene subito prima e cosa subito dopo.
- **Dalla riga di comando**: qualche esempio. Il resto è nella sezione [Riga di
  comando](../command-line/overview.md).

## Una volta sola o più volte

- **Una volta per foto**: pixel caldi, alte luci, aberrazione cromatica, demosaicizzazione,
  obiettivo, ritaglio, nitidezza di acquisizione e AgX.
- **Tutte le volte che serve**: bilanciamento del bianco, esposizione, riduzione del rumore (al
  massimo altre tre), nitidezza, filtro graduato, vignetta, contrasto locale, equalizzatore colore,
  bianco e nero e color grading. La prima copia appartiene al modulo e non accetta maschere (per
  bilanciamento del bianco ed esposizione c'è sempre, e non si può spegnere). Ogni copia in più, che
  si chiama **istanza**, ha i suoi valori, il suo interruttore e la sua
  [maschera](../editing/masks.md): una seconda esposizione, per esempio, può scurire solo il cielo.
  Vedi [Modifiche e file delle modifiche](../editing/edits.md).

## Da dove parte una foto nuova

Una foto che non hai mai modificato non appare piatta, perché i moduli sono già al lavoro:

- il bilanciamento del bianco è quello della fotocamera (**Come scattata**);
- l'esposizione parte da quella della fotocamera (+0,37 EV per la OM-1, letta dal file);
- i pixel caldi sono corretti;
- le alte luci sono ricostruite;
- l'aberrazione cromatica dell'obiettivo è misurata e corretta, insieme alle frange viola (Basso);
- i falsi colori della demosaicizzazione sono eliminati (Basso);
- la distorsione e gli angoli scuri dell'obiettivo sono corretti con i dati registrati dalla
  fotocamera;
- la nitidezza di acquisizione compensa la morbidezza dello scatto;
- AgX forma l'immagine.

Per vedere che effetto hanno, puoi spegnere pixel caldi, alte luci, aberrazione cromatica, frange
viola, falsi colori, le correzioni dell'obiettivo e la nitidezza di acquisizione (i primi cinque
sono in **Sensore**, l'obiettivo ha la sua riga). La riduzione rumore raw è spenta finché non scegli
un preset, e la Nitidezza si aggiunge come regolazione. Per tornare a questi valori premi **↺**
nella riga del modulo aperto.

## Tutti i parametri, dalla riga di comando

```console
bayerz modules --schema     # ogni modulo e parametro, con intervalli e valori predefiniti
```
