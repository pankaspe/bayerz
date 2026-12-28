# Come funzionano i moduli

Che cos'è un modulo, quali ha Bayerz oggi, e com'è fatta ogni pagina che ne parla.

Un **modulo** è un passo della [pipeline](../how-it-works/pipeline.md) che puoi vedere e regolare: esposizione, bilanciamento del bianco, AgX… Nella camera oscura ognuno è una riga della
pila di livelli nella barra laterale: quelli che servono a ogni foto in SVILUPPO, ciò che aggiungi attraverso una maschera in REGOLAZIONI sopra, con quello in alto applicato per ultimo.

## I moduli di oggi

Queste pagine sono raggruppate come li colora la barra laterale: base, raw, dettaglio, colore ed effetti. Dentro un gruppo seguono l'ordine in cui lavorano. L'ultima colonna dice il posto di
ognuno in tutta la pipeline; la categoria è il colore della sua riga nella barra laterale. Pixel caldi, alte luci, aberrazione cromatica e demosaicizzazione condividono una riga, **Sensore**.

| Modulo | Categoria | Che cosa fa | Posto |
| --- | --- | --- | --- |
| [Ritaglio](crop.md) | Base | Raddrizza la foto e la taglia in un rettangolo | 8° |
| [Bilanciamento del bianco](white-balance.md) | Base | Rende neutro ciò che era neutro sotto la luce della scena | 9° |
| [Esposizione](exposure.md) | Base | Schiarisce o scurisce la luce, in stop | 11° |
| [AgX](agx.md) | Base | Forma l'immagine dalla luce e la adatta allo schermo | 18° |
| [Pixel caldi](hot-pixels.md) | Raw | Corregge i pixel caldi del sensore, puntini colorati isolati | 1° |
| [Alte luci](highlights.md) | Raw | Dà alle alte luci bruciate un colore plausibile, non una dominante rosa | 2° |
| [Aberrazione cromatica](chromatic-aberration.md) | Raw | Toglie le frange di colore dell'obiettivo: laterali, lette dalla foto, e viola | 3° |
| [Riduzione rumore raw](denoise.md) | Raw | Toglie il rumore del sensore, leggendolo dalla foto | 4° |
| [Demosaicizzazione](demosaic.md) | Raw | Trasforma il mosaico del sensore in pixel a colori pieni, senza falsi colori | 5° |
| [Ritocco](retouch.md) | Raw | Copre polvere e piccole cose con l'immagine lì vicino | 6° |
| [Obiettivo](lens.md) | Raw | Annulla la distorsione e gli angoli più scuri dell'obiettivo, come li ha registrati la fotocamera | 7° |
| [Nitidezza di acquisizione](capture-sharpening.md) | Dettaglio | Recupera la morbidezza di obiettivo e sensore | 10° |
| [Contrasto locale](local-contrast.md) | Dettaglio | Fa emergere texture e profondità senza cambiare il contrasto generale | 14° |
| [Nitidezza](sharpen.md) | Dettaglio | Dà mordente al dettaglio dell'immagine formata, solo sulla sua luminosità | 19°, l'ultimo |
| [Equalizzatore colore](colour-equalizer.md) | Colore | Cambia tonalità, saturazione e luminosità di ogni colore per conto suo | 15° |
| [Bianco e nero](black-white.md) | Colore | Rende grigia la foto, con i suoi colori a decidere la luce di ogni parte, finita come una stampa | 16°, finitura dopo AgX |
| [Color grading](colour-grading.md) | Colore | Dà a ombre, toni medi e alte luci un colore e un'intensità propri | 17° |
| [Filtro graduato](graduated-density.md) | Effetti | Scurisce un lato della foto, sfumando attraverso una linea, come un filtro ND graduato | 12° |
| [Vignetta](vignette.md) | Effetti | Scurisce o schiarisce i bordi, sfumando da un ovale intorno al soggetto | 13° |

Vedi l'[Introduzione](../getting-started/introduction.md) per sapere che cosa funziona oggi.

## Ogni pagina di un modulo ha le stesse parti

- **Che cosa fa**, in parole semplici.
- **Quando usarlo**: le situazioni in cui aiuta.
- **Controlli**: una tabella con il nome di ogni controllo come lo mostra la camera oscura, la sua chiave nel file delle modifiche (in `codice`), il suo intervallo, il valore predefinito e che
  cosa fa. I controlli segnati come **avanzati** sono raccolti sotto il titolo **Avanzate** nella camera oscura.
- **Con una maschera**, per i moduli che ne accettano una.
- **Come funziona**, per i curiosi.
- **Il suo posto nella pipeline**: che cosa viene subito prima e subito dopo.
- **Dalla riga di comando**: qualche esempio. La sezione [Riga di comando](../command-line/overview.md) ha il resto.

## Una volta sola o ripetibili

- **Una volta sola**: pixel caldi, alte luci, aberrazione cromatica, demosaicizzazione, obiettivo, ritaglio, nitidezza di acquisizione e AgX lavorano una volta per foto.
- **Ripetibili**: bilanciamento del bianco, esposizione, riduzione del rumore (al massimo altre tre), nitidezza, filtro graduato, vignetta, contrasto locale, equalizzatore colore, bianco e nero e color
  grading si possono aggiungere di nuovo. Il primo di ognuno è quello proprio del modulo e non prende mai una maschera (quelli di bilanciamento del bianco ed esposizione ci sono sempre, senza
  interruttore). Ogni copia in più (un'**istanza**) ha i suoi valori, il suo interruttore e la sua [maschera](../editing/masks.md): una seconda esposizione può scurire
  solo il cielo. Vedi [Modifiche e file delle modifiche](../editing/edits.md).

## Valori predefiniti: una foto senza modifiche non è piatta

Apri una foto che non hai mai modificato, e ogni modulo fa già il suo lavoro:

- il bilanciamento del bianco è quello della fotocamera (**Come scattata**);
- l'esposizione parte da quella della fotocamera (+0,37 EV per la OM-1, letta dal file);
- i pixel caldi sono corretti;
- le alte luci sono ricostruite;
- l'aberrazione cromatica dell'obiettivo è letta e tolta, e così le frange viola (Basso);
- i falsi colori della demosaicizzazione sono tolti (Basso);
- la distorsione e gli angoli più scuri dell'obiettivo sono annullati, come li ha registrati la fotocamera;
- la nitidezza di acquisizione recupera la morbidezza dello scatto;
- AgX forma l'immagine.

Pixel caldi, alte luci, aberrazione cromatica, frange viola, falsi colori, le correzioni dell'obiettivo e la nitidezza di acquisizione si possono spegnere per confrontare (i primi cinque in **Sensore**,
l'obiettivo nella sua riga). La riduzione rumore raw è spenta finché non scegli un preset; la Nitidezza si aggiunge come regolazione. **↺** nella riga di un modulo aperto riporta i suoi valori a questi.

## Tutti i parametri, dalla riga di comando

```console
bayerz modules --schema     # ogni modulo e parametro, con intervalli e valori predefiniti
```
