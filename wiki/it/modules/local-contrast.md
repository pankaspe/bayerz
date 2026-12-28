# Contrasto locale

Fa emergere texture e profondità senza cambiare il contrasto generale della foto: il dettaglio della luce cresce (o si ammorbidisce) a tre dimensioni, mentre i grandi salti di luce, i bordi, restano come sono, quindi niente aloni.

**Nella camera oscura:** una regolazione (Dettaglio) · **Chiave** `local_contrast` · ripetibile · si aggiunge con «+ Aggiungi una regolazione con maschera»

## Che cosa fa

Il contrasto è quanto sono distanti il chiaro e lo scuro. Il contrasto generale (quello di AgX) allontana la luce di tutta la foto in una volta. Il contrasto locale lo fa solo entro piccole zone: la grana di un sasso rispetto al sasso intorno, una cresta
rispetto al suo versante, le pieghe delle nuvole. Le parti più scure e più chiare della foto restano dov'erano.

Lavora su tre dimensioni del dettaglio, ognuna con il suo cursore:

- **Fine · texture**: il dettaglio più fine, largo qualche pixel nella foto intera: la grana della roccia, la corteccia, i tessuti, l'erba.
- **Medio**: decine di pixel: le forme dentro il soggetto, i pannelli di un muro, le pieghe di una nuvola.
- **Grossolano · chiarezza**: centinaia di pixel: grandi zone di luce rispetto a ciò che le circonda, ciò che dà profondità a un paesaggio.

Verso destra, il dettaglio di quella dimensione cresce (+100 % il doppio più forte); verso sinistra si ammorbidisce (−100 % spianato, come per la pelle). I salti di luce più grandi della **Soglia dei bordi** sono bordi: restano come sono, così il cielo
accanto a un tetto non prende un contorno chiaro o scuro.

## Quando usarlo

- **Paesaggi**: profondità in montagne e nuvole (Grossolano), texture in roccia ed erba (Fine).
- **Architettura**: linee e superfici precise (Medio), con una soglia dei bordi più bassa.
- **Ritratti**: pelle ammorbidita con Fine verso sinistra, attraverso una maschera sul viso, senza toccare occhi e capelli.
- **Foschia e luce piatta**: Grossolano fa ritrovare la forma del paesaggio.

## Controlli

| Controllo | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- |
| Fine · texture (`fine`) | da −100 a 100 % | 25 % | Dettaglio di qualche pixel: da −100 spianato a +100 il doppio più forte. |
| Medio (`medium`) | da −100 a 100 % | 35 % | Dettaglio di decine di pixel: le forme dentro il soggetto. |
| Grossolano · chiarezza (`coarse`) | da −100 a 100 % | 20 % | Dettaglio di centinaia di pixel: grandi zone rispetto a ciò che le circonda, la profondità. |
| Ombre (`shadows`) | da 0 a 100 % | 100 % | Quanto agisce nelle ombre: abbassalo per lasciare stare il loro rumore. |
| Alte luci (`highlights`) | da 0 a 100 % | 70 % | Quanto agisce nelle alte luci: abbassalo per tenere morbide nuvole e pelle. |
| Soglia dei bordi (`threshold`), avanzato | da 0,5 a 4 EV | 1,5 EV | I salti di luce più grandi di così sono bordi, e restano come sono: più bassa per non avere nessun alone, più alta per più profondità. |

Le dimensioni sono quelle della foto intera: la vista adattata mostra lo stesso dettaglio, alla sua dimensione, della foto al 100 %.

## Stili

Il menu **Stile** in cima al modulo imposta tutti i valori in un colpo: quattro intensità, da Leggero a Drammatico, poi stili per tipi di foto. Un nuovo Contrasto locale parte da **Naturale**. Scegliere uno stile è una sola voce della cronologia, tolta da
un solo `Ctrl+Z`; appena un cursore si sposta, il menu (e la riga del livello) dice **Personalizzato**.

| Stile | Fine | Medio | Grossolano | Ombre | Alte luci | Soglia dei bordi |
| --- | --- | --- | --- | --- | --- | --- |
| Leggero | 10 % | 15 % | 10 % | 100 % | 70 % | 1,5 EV |
| Naturale (i valori predefiniti) | 25 % | 35 % | 20 % | 100 % | 70 % | 1,5 EV |
| Forte | 45 % | 60 % | 40 % | 100 % | 60 % | 1,5 EV |
| Drammatico | 70 % | 90 % | 75 % | 90 % | 50 % | 2 EV |
| Texture | 50 % | 15 % | 0 % | 100 % | 70 % | 1,5 EV |
| Chiarezza | 0 % | 25 % | 50 % | 100 % | 70 % | 1,5 EV |
| Paesaggio | 35 % | 40 % | 40 % | 80 % | 60 % | 1,5 EV |
| Pelle morbida | −40 % | −10 % | 10 % | 100 % | 100 % | 1,5 EV |
| Architettura | 30 % | 45 % | 20 % | 100 % | 80 % | 1 EV |

## Con una maschera

**+ Aggiungi una regolazione con maschera** aggiunge un Contrasto locale con la sua maschera: **Tutta la foto** per agire ovunque, un inizio da rifinire per una parte: chiarezza solo sul cielo, pelle morbida su un viso. Aggiungine altri per quantità diverse in
punti diversi. Vedi [Maschere](../editing/masks.md).

## Come funziona

Il contrasto locale lavora sulla luminosità di ogni pixel in stop (il logaritmo della sua luce), così un dettaglio nelle ombre e lo stesso dettaglio nelle alte luci contano allo stesso modo. È un **filtro laplaciano locale** (Paris, Hasinoff e Kautz, 2011,
nella forma veloce di Aubry e altri, 2014):

1. La luminosità della foto viene scomposta in una **piramide**: il dettaglio di ogni dimensione, dal più fine al più grossolano, ogni livello grande la metà del precedente.
2. Per un pixel di una certa luminosità, solo le differenze più piccole della soglia dei bordi contano come dettaglio; quelle più grandi sono bordi. Per farlo su tutti i pixel insieme, la foto viene rimappata intorno a una serie di luminosità (distanti un terzo
   della soglia) e ogni foto rimappata viene scomposta nella sua piramide; ogni pixel prende, livello per livello, ciò che danno le due luminosità più vicine alla sua.
3. Il dettaglio di ogni livello viene pesato dal cursore della sua dimensione (i tre cursori passano gradualmente da una dimensione all'altra) e da Ombre o Alte luci dove il pixel è scuro o chiaro, poi la piramide viene ricomposta: un cambiamento di luminosità
   per ogni pixel.
4. Rosso, verde e blu del pixel vengono scalati allo stesso modo da quel cambiamento, così il suo colore resta lo stesso.

La scheda grafica e il processore danno la stessa immagine. Su una foto da 20 megapixel aggiunge circa 90 ms sulla scheda grafica (una RX 6650 XT) e 0,8 s sul processore.

## Il suo posto nella pipeline

Dopo le [esposizioni](exposure.md), prima dell'[Equalizzatore colore](colour-equalizer.md) e del [Color grading](colour-grading.md): le loro ombre, i toni medi e le alte luci sono lette sulla luce che lui lascia. Prima di [AgX](agx.md), sulla luce della scena.
Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF set local_contrast:depth.coarse=50
bayerz edit photo.ORF set local_contrast:skin.fine=-40 local_contrast:skin.highlights=100
bayerz render photo.ORF -o out.jpg --set local_contrast:a.enabled=true
```
