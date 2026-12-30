# La pipeline

Tutti i passaggi dai dati del sensore alla tua foto, nell'ordine in cui Bayerz li esegue.

La **pipeline** è la catena di passaggi che sviluppa una foto. L'ordine è sempre lo stesso e non si
può cambiare, perché ogni passaggio è stato messo nel punto in cui lavora meglio. Lo seguono anche i
moduli nella barra laterale della camera oscura, dall'alto in basso.

![La pipeline in tre righe: i dati del sensore, la luce della scena, l'immagine per lo schermo.](../../images/pipeline-it.svg)

Il disegno ha tre righe, da seguire in ordine.

1. **Dati del sensore**: decodifica, normalizzazione, pixel caldi, alte luci, aberrazione cromatica,
   riduzione del rumore, demosaicizzazione, frange viola.
2. **La luce della scena**: colore iniziale con il bilanciamento del bianco, lettura delle maschere,
   altri bilanciamenti del bianco con maschera, nitidezza di acquisizione, esposizione, equalizzatori
   colore, color grading.
3. **L'immagine per lo schermo**: AgX forma l'immagine, poi viene codificata per lo schermo o per un
   file.

## 1. Dati del sensore

Sono i numeri del sensore, con un solo colore per pixel.

| Passaggio | Cosa fa |
| --- | --- |
| Decodifica | Il programma isolato `bayerz-decode` legge il file RAW e restituisce i dati del sensore e le informazioni della fotocamera. Vedi [Dal sensore alla foto](sensor-to-picture.md). |
| Normalizzazione | Sottrae il livello del nero del sensore, porta a 1 quello del bianco e tiene solo la parte del sensore che per la fotocamera è la foto. |
| [Pixel caldi](../modules/hot-pixels.md) | Trova i pixel caldi del sensore (punti isolati molto più luminosi di tutti i vicini) e assegna loro la luce che hanno intorno, prima che diventino puntini colorati. |
| [Alte luci](../modules/highlights.md) | Dove un colore del sensore era saturo (bruciato), lo ricostruisce a partire da quelli che non lo erano, così un cielo chiaro non diventa rosa. |
| [Aberrazione cromatica](../modules/chromatic-aberration.md) | L'obiettivo disegna le immagini rossa e blu un po' più grandi o più piccole di quella verde, e verso gli angoli restano bordi colorati. Questo passaggio misura lo spostamento sulla foto e le riallinea. |
| [Riduzione rumore raw](../modules/denoise.md) | Se è attiva, toglie il rumore del sensore, misurato sulla foto stessa, prima che la demosaicizzazione lo trasformi in labirinti colorati. |
| [Demosaicizzazione](../modules/demosaic.md) | Stima, per ogni pixel, i due colori che il suo filtro non ha lasciato passare. Da qui in poi ogni pixel ha rosso, verde e blu. |
| [Frange viola](../modules/chromatic-aberration.md) | Rende grigi i bordi viola che un obiettivo lascia sui contorni scuri in controluce. |
| [Obiettivo](../modules/lens.md) | Corregge la distorsione e gli angoli scuri con i dati che la fotocamera ha registrato sul suo obiettivo, e rifila i bordi come nel JPEG della fotocamera. Nello stesso passaggio la foto viene portata alla dimensione dello schermo. |
| [Ritaglio](../modules/crop.md) | Raddrizza la foto e tiene il rettangolo che hai scelto, sempre nello stesso passaggio. |

## 2. La luce della scena

Da qui in poi la foto è luce, in uno spazio colore ampio e senza un limite massimo. È la parte
[scene-referred](scene-referred.md).

| Passaggio | Cosa fa |
| --- | --- |
| Colore iniziale | Converte il rosso, il verde e il blu della fotocamera in uno spazio colore standard (Rec. 2020 lineare), applicando già il tuo [bilanciamento del bianco](../modules/white-balance.md) e la prima [esposizione](../modules/exposure.md). |
| Maschere | Ogni [maschera](../editing/masks.md) viene letta qui, una volta sola, sulla luce così come l'ha esposta la fotocamera. In questo modo, se schiarisci una zona, la selezione di un'altra non si sposta. |
| Altri [bilanciamenti del bianco](../modules/white-balance.md) | Ognuno con la sua maschera, per una seconda luce nella stessa scena. |
| [Nitidezza di acquisizione](../modules/capture-sharpening.md) | Recupera la leggera morbidezza che obiettivo e sensore danno a ogni foto. |
| Altre [esposizioni](../modules/exposure.md) | Ognuna con la sua maschera, per scurire un cielo o schiarire un volto. |
| [Filtro graduato](../modules/graduated-density.md) | Se lo aggiungi, scurisce (o schiarisce) di qualche stop un lato di una linea, con un passaggio graduale come quello di un filtro ND graduato. Può avere una maschera. |
| [Vignetta](../modules/vignette.md) | Se la aggiungi, scurisce (o schiarisce) i bordi di qualche stop, partendo gradualmente da un ovale intorno al soggetto. Può avere una maschera. |
| [Contrasto locale](../modules/local-contrast.md) | Se lo aggiungi, fa risaltare texture e profondità su tre scale di grandezza, senza toccare i contorni. Può avere una maschera. |
| [Equalizzatore colore](../modules/colour-equalizer.md) | Se lo aggiungi, cambia tonalità, saturazione e luminosità di ogni colore separatamente. Può avere una maschera. |
| [Color grading](../modules/colour-grading.md) | Se lo aggiungi, dà a ombre, toni medi e alte luci una tinta, una saturazione e una brillantezza proprie. Può avere una maschera. |

## 3. L'immagine per lo schermo

| Passaggio | Cosa fa |
| --- | --- |
| [AgX](../modules/agx.md) | Forma l'immagine: stabilisce quale luce diventa bianca e quale nera, distribuisce gradualmente alte luci e ombre nel mezzo e dà lo stile (contrasto, saturazione). |
| [Nitidezza](../modules/sharpen.md) | Se è attiva, rende più inciso il dettaglio lavorando solo sulla luminosità. Può avere una maschera. |
| Uscita | Converte l'immagine in sRGB, lo spazio colore degli schermi e del web (o, per un file, in quello indicato con `render --profile`: Display P3, Adobe RGB, ProPhoto, Rec. 2020, CMYK per la stampa o un profilo ICC), poi la manda allo schermo nella camera oscura o la scrive in un file JPEG, PNG, TIFF o WebP. Qui la foto viene anche ruotata secondo come tenevi la fotocamera, e un'esportazione rimpicciolita può ricevere la nitidezza adatta alla sua dimensione (`render --sharpen-for`). |

## Cose utili da sapere

- **Le foto vengono sviluppate sulla scheda grafica**, attraverso Vulkan, o sul processore quando
  non c'è una scheda utilizzabile. Tra le due immagini c'è al massimo un livello di differenza nel
  colore a 8 bit.
- **Viene rifatto solo quello che cambia.** Mentre modifichi, tutto fino alla demosaicizzazione
  resta pronto: quando muovi un cursore si riparte dal colore iniziale, e per questo la risposta è
  rapida. La foto ricomincia da capo solo se cambi i pixel caldi, il metodo delle alte luci,
  l'aberrazione cromatica, i falsi colori o la riduzione del rumore (comprese le sue maschere).
- **Quando la foto è mostrata in piccolo**, la demosaicizzazione viene sostituita da un metodo più
  rapido, che tratta ogni gruppo di 2 × 2 pixel come uno solo. A quella dimensione la differenza non
  si vede.
- **Alcuni moduli lavorano sempre, anche se non li tocchi mai**: alte luci, demosaicizzazione, primo
  bilanciamento del bianco, prima esposizione e AgX. Pixel caldi, aberrazione cromatica e nitidezza
  di acquisizione restano attivi finché non li spegni, mentre la riduzione del rumore parte solo
  quando la accendi.
- **I moduli nuovi trovano il loro posto in questa catena** man mano che arrivano, e nella loro
  pagina c'è scritto quale.
