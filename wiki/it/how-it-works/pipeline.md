# La pipeline

Ogni passo dai conteggi del sensore alla tua foto, nell'ordine in cui Bayerz li fa.

La **pipeline** è la catena di passi che sviluppa una foto. Bayerz la esegue sempre nello stesso
ordine. Non puoi cambiarlo, e non serve: ogni passo sta dove lavora meglio. La barra laterale della
camera oscura elenca i moduli in quest'ordine, dall'alto in basso.

![La pipeline in tre righe: i dati del sensore, la luce della scena, l'immagine per lo schermo.](../../images/pipeline-it.svg)

Il disegno, a parole: tre righe, da seguire in ordine.

1. **Dati del sensore**: decodifica, normalizzazione, pixel caldi, alte luci, aberrazione cromatica,
   riduzione del rumore, demosaicizzazione, frange viola.
2. **La luce della scena**: colore iniziale con il bilanciamento del bianco, lettura delle maschere,
   altri bilanciamenti del bianco con maschera, nitidezza di acquisizione, esposizione, equalizzatori
   colore, color grading.
3. **L'immagine per lo schermo**: AgX forma l'immagine, poi viene codificata per lo schermo o per un
   file.

## 1. Dati del sensore

I numeri del sensore, un colore per pixel.

| Passo | Che cosa fa |
| --- | --- |
| Decodifica | Il programma sigillato `bayerz-decode` legge il file RAW e restituisce i conteggi del sensore e quello che ne dice la fotocamera. Vedi [Dal sensore alla foto](sensor-to-picture.md). |
| Normalizzazione | Toglie il livello del nero del sensore e porta a 1 quello del bianco, tenendo solo la parte del sensore che la fotocamera considera la foto. |
| [Pixel caldi](../modules/hot-pixels.md) | Dà ai pixel caldi del sensore (punti isolati molto più luminosi di tutti i vicini) la luce che hanno intorno, prima che diventino puntini colorati. |
| [Alte luci](../modules/highlights.md) | Dove il sensore era pieno (bruciato), ricostruisce un colore probabile da quelli che non lo erano, così un cielo chiaro non diventa rosa. |
| [Aberrazione cromatica](../modules/chromatic-aberration.md) | Riporta le immagini rossa e blu sopra quella verde, leggendo lo spostamento dalla foto: l'obiettivo le ha disegnate un po' più grandi o più piccole, e questo lascia bordi colorati verso gli angoli. |
| [Riduzione rumore raw](../modules/denoise.md) | Se è accesa, toglie il rumore del sensore, misurato sulla foto stessa, prima che la demosaicizzazione lo trasformi in labirinti colorati. |
| [Demosaicizzazione](../modules/demosaic.md) | Stima, per ogni pixel, i due colori che il suo filtro non ha lasciato passare. Ora ogni pixel ha rosso, verde e blu. |
| [Frange viola](../modules/chromatic-aberration.md) | Rende grigi i bordi viola che un obiettivo lascia sui contorni scuri contro una luce forte. |
| [Obiettivo](../modules/lens.md) | Annulla la distorsione e gli angoli scuri che la fotocamera ha registrato per il suo obiettivo, con i bordi tagliati come nel suo JPEG; nello stesso passo la foto viene portata alla dimensione dello schermo. |
| [Ritaglio](../modules/crop.md) | Raddrizza la foto e tiene il rettangolo che hai scelto, nello stesso passo di ridimensionamento. |

## 2. La luce della scena

Da qui in poi la foto è luce, in uno spazio colore ampio e senza tetto. È la parte
[scene-referred](scene-referred.md).

| Passo | Che cosa fa |
| --- | --- |
| Colore iniziale | Trasforma il rosso, verde e blu della fotocamera in uno spazio colore standard (Rec. 2020 lineare), con dentro il tuo [bilanciamento del bianco](../modules/white-balance.md) e la tua prima [esposizione](../modules/exposure.md). |
| Maschere | Ogni [maschera](../editing/masks.md) viene letta qui, una volta sola, sulla luce come l'ha esposta la fotocamera. Così schiarire una parte non sposta mai la selezione di un'altra. |
| Altri [bilanciamenti del bianco](../modules/white-balance.md) | Ognuno con la sua maschera: per una seconda luce nella stessa scena. |
| [Nitidezza di acquisizione](../modules/capture-sharpening.md) | Recupera la leggera morbidezza che l'obiettivo e il sensore danno a ogni foto. |
| Altre [esposizioni](../modules/exposure.md) | Ognuna con la sua maschera: per scurire il cielo o schiarire un volto. |
| [Filtro graduato](../modules/graduated-density.md) | Se lo aggiungi, scurisce (o schiarisce) di qualche stop un lato di una linea, sfumando lungo una fascia come un filtro ND graduato, con la sua maschera. |
| [Vignetta](../modules/vignette.md) | Se la aggiungi, scurisce (o schiarisce) i bordi di qualche stop, sfumando da un ovale intorno al soggetto, con la sua maschera. |
| [Contrasto locale](../modules/local-contrast.md) | Se lo aggiungi, fa emergere trama e profondità a tre dimensioni, lasciando i contorni come sono, con la sua maschera. |
| [Equalizzatore colore](../modules/colour-equalizer.md) | Se lo aggiungi, cambia tonalità, saturazione e luminosità di ogni colore per conto suo, con la sua maschera. |
| [Color grading](../modules/colour-grading.md) | Se lo aggiungi, dà a ombre, toni medi e alte luci tinta, saturazione e brillantezza proprie, con la sua maschera. |

## 3. L'immagine per lo schermo

| Passo | Che cosa fa |
| --- | --- |
| [AgX](../modules/agx.md) | Forma l'immagine: sceglie quale luce diventa bianca e quale nera, distribuisce con dolcezza alte luci e ombre in mezzo, e dà lo stile (contrasto, saturazione). |
| [Nitidezza](../modules/sharpen.md) | Se è accesa, dà incisione al dettaglio, solo sulla luminosità, con la sua maschera se ne ha una. |
| Uscita | Porta l'immagine in sRGB, lo spazio colore degli schermi e del web (o, per un file, in quello scelto con `render --profile`: Display P3, Adobe RGB, ProPhoto, Rec. 2020, CMYK per la stampa o un profilo ICC) e la scrive: sullo schermo nella camera oscura, o in un file JPEG, PNG, TIFF o WebP. Qui la foto viene anche girata nel verso in cui era tenuta la fotocamera. Un'esportazione più piccola può ricevere qui la nitidezza adatta alla sua dimensione (`render --sharpen-for`). |

## Cose utili da sapere

- **La foto si sviluppa sulla scheda grafica**, con Vulkan, e sul processore quando non c'è una scheda
  utilizzabile. I due danno la stessa immagine, a meno di un livello del colore a 8 bit.
- **Si rifà solo quello che è cambiato.** La prima parte, fino alla demosaicizzazione, resta pronta
  mentre modifichi. Muovere un cursore risviluppa dal colore iniziale in poi, ed è per questo che è
  veloce. Rifanno la foto dall'inizio solo una modifica ai pixel caldi, al metodo delle alte luci,
  all'aberrazione cromatica, ai falsi colori o alla riduzione del rumore (anche alle sue maschere).
- **Quando la foto è mostrata piccola**, al posto della demosaicizzazione c'è un modo più rapido che
  prende ogni gruppo di 2 × 2 pixel come uno solo. A quella dimensione la differenza non si vede.
- **Puoi non toccare nessun modulo, ma alcuni lavorano sempre.** Alte luci, demosaicizzazione, il
  primo bilanciamento del bianco, la prima esposizione e AgX ci sono sempre. Pixel caldi, aberrazione
  cromatica e nitidezza di acquisizione lavorano finché non li spegni. La riduzione del rumore parte
  quando la accendi.
- **Un modulo nuovo prende il suo posto in questa catena** quando arriva. La sua pagina dice dove.
