# Nitidezza

Dà mordente al dettaglio dell'immagine formata, solo sulla sua luminosità: niente frange colorate, e aloni tenuti sotto controllo.

**Nella camera oscura:** una regolazione (Dettaglio) · **Chiave** `sharpen` · ripetibile · si aggiunge con «+ Aggiungi una regolazione con maschera»

## Che cosa fa

La [nitidezza di acquisizione](capture-sharpening.md) restituisce ciò che l'obiettivo e il sensore hanno tolto. Nitidezza va oltre, di proposito: fa risaltare bordi e texture più di quanto facessero davanti all'obiettivo. È la classica **maschera di contrasto**:
l'immagine meno una sua copia sfocata è il suo dettaglio, e un po' di quel dettaglio viene aggiunto di nuovo.

Lavora sull'immagine dopo [AgX](agx.md), quella che vedi, e solo sulla sua luminosità, così un bordo tra due colori diventa più deciso senza un contorno colorato.

## Quando usarla

- **Paesaggi e architettura**: un po' di mordente su roccia, corteccia, pietra.
- **Con «Solo i bordi»** su ritratti e cieli: i bordi diventano nitidi, la pelle e il cielo restano lisci.
- **Con una maschera**, per rendere nitido il soggetto e lasciare morbido lo sfondo: lascia spenta Nitidezza e aggiungine una con maschera. Aggiungine altre per quantità diverse in punti diversi.
- **Non per la dimensione di esportazione.** Il raggio di Nitidezza è in pixel della foto intera: un'immagine rimpicciolita lo perde. La nitidezza per la dimensione finale si dà all'esportazione (vedi sotto).

## Controlli

| Controllo | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- |
| Quantità (`amount`) | da 0 a 500 % | 100 % | Quanto dettaglio viene aggiunto: 100 % il dettaglio un'altra volta, 300 % duro. |
| Raggio (`radius`) | da 0,3 a 3 px | 1 | La dimensione del dettaglio reso nitido: sotto 1 la texture più fine, da 2 a 3 forme più grandi. |
| Soglia (`threshold`) | da 0 a 5 % | 0,5 % | Le differenze più piccole di così non vengono rese nitide, così il rumore leggero resta com'è. |
| Solo i bordi (`edges`) | da 0 a 100 % | 0 % | Risparmia le zone uniformi (cielo, pelle): 0 rende nitido ovunque, 100 % solo i bordi forti. |
| Aloni chiari (`halo_light`) | da 0 a 100 % | 50 % | Quanto si conserva del contorno chiaro accanto a un bordo: 0 niente, 100 % tutto. |
| Aloni scuri (`halo_dark`) | da 0 a 100 % | 100 % | Quanto si conserva del contorno scuro accanto a un bordo: 0 niente, 100 % tutto. |
| Fine (`fine`), avanzato | da 0 a 200 % | 100 % | Dettaglio della dimensione del raggio. |
| Medio (`medium`), avanzato | da 0 a 200 % | 0 % | Dettaglio grande il doppio del raggio: la struttura. |
| Grossolano (`coarse`), avanzato | da 0 a 200 % | 0 % | Dettaglio grande quattro volte il raggio: le forme, un po' di contrasto locale. |

## Preset

**Basso**, **Medio** e **Alto** stanno uno accanto all'altro in cima al modulo. Medio sono i valori predefiniti. Un clic imposta tutti i controlli in un colpo e accende il modulo: una sola voce della cronologia, tolta da un solo `Ctrl+Z`. Appena un cursore si
sposta, nessuno dei tre è illuminato.

| Preset | Quantità | Raggio | Solo i bordi | Altri controlli |
| --- | --- | --- | --- | --- |
| Basso | 60 % | 0,8 | 0 % | come i predefiniti |
| Medio | 100 % | 1 | 0 % | i predefiniti |
| Alto | 180 % | 1,2 | 20 % | come i predefiniti |

Scelti a occhio su ritagli al 100 % di foto della OM System OM-1 a ISO 200. Una Nitidezza con maschera ha gli stessi preset e tiene la sua maschera.

## Con una maschera

**+ Aggiungi una regolazione con maschera** aggiunge una Nitidezza con la sua maschera: **Tutta la foto** per agire ovunque, un inizio da rifinire per una parte. Le modifiche di prima della 0.11.13 possono contenere la Nitidezza propria del modulo, senza maschera: è elencata
tra le regolazioni e funziona come prima. La maschera viene letta sulla luce della scena, come ogni altra, quindi non si sposta quando altri moduli cambiano l'immagine. Vedi [Maschere](../editing/masks.md).

## Come funziona

La luminosità di ogni pixel (la sua luma) viene sfocata con una gaussiana grande quanto il Raggio, poi il doppio e quattro volte tanto: le differenze tra queste sfocature sono il dettaglio fine, medio e grossolano, ognuno pesato dal suo controllo. Le differenze sotto la Soglia
vengono lasciate andare gradualmente. Con Solo i bordi, la parte di ogni pixel segue la forza del bordo su cui si trova.

Gli aloni sono i contorni che una maschera di contrasto lascia lungo un bordo: una linea chiara dal lato chiaro, una scura dal lato scuro. Dove un pixel diventerebbe più chiaro di tutti i suoi otto vicini, di quell'eccesso resta solo la parte indicata da Aloni chiari; più scuro di
tutti, quella di Aloni scuri. Un alone chiaro si nota più di uno scuro, per questo parte da metà.

La stessa quantità di dettaglio viene aggiunta a rosso, verde e blu, così il colore di ogni pixel resta com'era. La scheda grafica e il processore danno la stessa immagine.

## Il suo posto nella pipeline

Dopo [AgX](agx.md), prima dell'uscita. Vedi [La pipeline](../how-it-works/pipeline.md).

## Nitidezza per l'esportazione

`bayerz render --sharpen-for` rende nitido il risultato dopo che è stato rimpicciolito, alla sua dimensione:

- `screen`: un raggio di mezzo pixel, per un'immagine vista su uno schermo;
- `print`: un raggio di un pixel, più forte, per la carta, che ammorbidisce;
- `:low`, `:standard` (il predefinito) o `:high` dopo uno dei due, per dire quanto.

La [finestra di esportazione](../darkroom/export.md) della camera oscura offre la stessa scelta.

## Dalla riga di comando

```console
bayerz edit photo.ORF on sharpen
bayerz edit photo.ORF set sharpen.amount=150 sharpen.edges=50
bayerz render photo.ORF -o web.jpg --size 2000 --sharpen-for screen
bayerz render photo.ORF -o print.tif --sharpen-for print:high
```
