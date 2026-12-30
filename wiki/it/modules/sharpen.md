# Nitidezza

Rende più incisi i dettagli dell'immagine finita. Lavora solo sulla luminosità, quindi non lascia
bordi colorati, e tiene sotto controllo gli aloni.

**Nella camera oscura:** una regolazione (Dettaglio) · **Chiave** `sharpen` · ripetibile · si aggiunge con «+ Aggiungi una regolazione con maschera»

## Cosa fa

La [nitidezza di acquisizione](capture-sharpening.md) restituisce la nitidezza che obiettivo e
sensore hanno tolto. Questo modulo va volutamente oltre, e fa risaltare contorni e texture più di
quanto risaltassero nella realtà. Usa la classica **maschera di contrasto**: sottraendo all'immagine
una sua copia sfocata si ottiene il dettaglio, e una parte di quel dettaglio viene aggiunta di
nuovo.

Lavora dopo [AgX](agx.md), sull'immagine come la vedi, e solo sulla sua luminosità. Il confine tra
due colori diventa quindi più netto senza prendere un bordo colorato.

## Quando usarla

- **Paesaggi e architettura**, per rendere un po' più incise roccia, corteccia e pietra.
- **Ritratti e cieli, con «Solo i bordi»**: i contorni diventano più nitidi, mentre la pelle e il
  cielo restano lisci.
- **Con una maschera**, per dare nitidezza al soggetto e lasciare morbido lo sfondo. Lascia spenta
  Nitidezza e aggiungine una con maschera, o più di una, con intensità diverse in punti diversi.
- **Non per la dimensione di esportazione.** Il raggio di Nitidezza è in pixel della foto intera, e
  l'effetto si perde quando l'immagine viene rimpicciolita. La nitidezza per la dimensione finale si
  applica all'esportazione, come spiegato più sotto.

## Controlli

| Controllo | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- |
| Quantità (`amount`) | da 0 a 500 % | 100 % | Quanto dettaglio aggiungere: 100 % lo raddoppia, 300 % è un effetto molto duro. |
| Raggio (`radius`) | da 0,3 a 3 px | 1 | La dimensione del dettaglio su cui agisce: sotto 1 la texture più fine, da 2 a 3 forme più grandi. |
| Soglia (`threshold`) | da 0 a 5 % | 0,5 % | Le differenze più piccole di questo valore non vengono toccate, così il rumore leggero resta com'è. |
| Solo i bordi (`edges`) | da 0 a 100 % | 0 % | Risparmia le zone uniformi (cielo, pelle): con 0 agisce ovunque, con 100 % solo sui bordi netti. |
| Aloni chiari (`halo_light`) | da 0 a 100 % | 50 % | Quanto conservare del contorno chiaro accanto a un bordo: con 0 sparisce, con 100 % resta tutto. |
| Aloni scuri (`halo_dark`) | da 0 a 100 % | 100 % | Quanto conservare del contorno scuro accanto a un bordo: con 0 sparisce, con 100 % resta tutto. |
| Fine (`fine`), avanzato | da 0 a 200 % | 100 % | Il dettaglio della stessa dimensione del raggio. |
| Medio (`medium`), avanzato | da 0 a 200 % | 0 % | Il dettaglio grande il doppio del raggio: la struttura. |
| Grossolano (`coarse`), avanzato | da 0 a 200 % | 0 % | Il dettaglio grande quattro volte il raggio: le forme, con un po' di contrasto locale. |

## Preset

**Basso**, **Medio** e **Alto** sono uno accanto all'altro in cima al modulo, e Medio corrisponde ai
valori predefiniti. Con un clic imposti tutti i controlli e accendi il modulo. È una sola voce della
cronologia, quindi basta un `Ctrl+Z` per annullare. Appena muovi un cursore, nessuno dei tre resta
illuminato.

| Preset | Quantità | Raggio | Solo i bordi | Altri controlli |
| --- | --- | --- | --- | --- |
| Basso | 60 % | 0,8 | 0 % | come i predefiniti |
| Medio | 100 % | 1 | 0 % | i predefiniti |
| Alto | 180 % | 1,2 | 20 % | come i predefiniti |

Li abbiamo scelti a occhio, su ritagli al 100 % di foto della OM System OM-1 a ISO 200. Una
Nitidezza con maschera ha gli stessi preset, e quando ne scegli uno conserva la sua maschera.

## Con una maschera

**+ Aggiungi una regolazione con maschera** aggiunge una Nitidezza con la sua maschera. Scegli
**Tutta la foto** per applicarla ovunque, o un punto di partenza da rifinire per una sola parte. Le
modifiche precedenti alla 0.11.13 possono contenere la Nitidezza propria del modulo, senza maschera:
la trovi tra le regolazioni e funziona come prima.

Come tutte le altre, la maschera viene letta sulla luce della scena, quindi non si sposta quando
altri moduli cambiano l'immagine. Vedi [Maschere](../editing/masks.md).

## Come funziona

La luminosità di ogni pixel (la sua luma) viene sfocata con una gaussiana grande quanto il Raggio,
poi con una grande il doppio e una quattro volte tanto. Le differenze tra queste sfocature sono il
dettaglio fine, medio e grossolano, ognuno regolato dal suo controllo. Le differenze sotto la Soglia
vengono escluse gradualmente. Con Solo i bordi, l'effetto su ogni pixel dipende da quanto è netto il
bordo su cui si trova.

Gli aloni sono i contorni che una maschera di contrasto lascia lungo un bordo: una linea chiara
dalla parte chiara, una scura dalla parte scura. Quando un pixel diventerebbe più chiaro di tutti i
suoi otto vicini, dell'eccesso si conserva solo la parte indicata da Aloni chiari. Quando
diventerebbe più scuro di tutti, decide Aloni scuri. Gli aloni chiari si notano di più, per questo
partono da metà.

Rosso, verde e blu ricevono la stessa quantità di dettaglio, quindi il colore di ogni pixel non
cambia. La scheda grafica e il processore danno la stessa immagine.

## Il suo posto nella pipeline

Dopo [AgX](agx.md), prima dell'uscita. Vedi [La pipeline](../how-it-works/pipeline.md).

## Nitidezza per l'esportazione

`bayerz render --sharpen-for` aumenta la nitidezza dell'immagine dopo che è stata rimpicciolita,
alla sua dimensione finale:

- `screen`: un raggio di mezzo pixel, per guardarla su uno schermo;
- `print`: un raggio di un pixel, più forte, perché la carta ammorbidisce l'immagine;
- aggiungi `:low`, `:standard` (il valore predefinito) o `:high` a uno dei due per scegliere
  l'intensità.

La stessa scelta è nella [finestra di esportazione](../darkroom/export.md) della camera oscura.

## Dalla riga di comando

```console
bayerz edit photo.ORF on sharpen
bayerz edit photo.ORF set sharpen.amount=150 sharpen.edges=50
bayerz render photo.ORF -o web.jpg --size 2000 --sharpen-for screen
bayerz render photo.ORF -o print.tif --sharpen-for print:high
```
