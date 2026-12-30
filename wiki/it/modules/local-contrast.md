# Contrasto locale

Fa risaltare texture e profondità senza cambiare il contrasto generale della foto e senza creare
aloni. Puoi accentuare o ammorbidire il dettaglio a tre dimensioni diverse.

**Nella camera oscura:** una regolazione (Dettaglio) · **Chiave** `local_contrast` · ripetibile · si aggiunge con «+ Aggiungi una regolazione con maschera»

## Cosa fa

Il contrasto è la distanza tra il chiaro e lo scuro. Quello generale, che si regola in AgX, la
cambia su tutta la foto. Il contrasto locale la cambia solo all'interno di piccole zone, come la
grana di un sasso, una cresta sul suo versante o le pieghe di una nuvola, e lascia dov'erano le
parti più scure e più chiare della foto.

C'è un cursore per ognuna delle tre dimensioni del dettaglio:

- **Fine · texture** è il dettaglio più minuto, largo qualche pixel nella foto intera: la grana
  della roccia, la corteccia, i tessuti, l'erba.
- **Medio** riguarda decine di pixel: le forme all'interno del soggetto, i pannelli di un muro, le
  pieghe di una nuvola.
- **Grossolano · chiarezza** riguarda centinaia di pixel: le grandi zone di luce rispetto a quello
  che le circonda, che danno profondità a un paesaggio.

Sposta un cursore a destra per accentuare il dettaglio di quella dimensione (a +100 % è il doppio),
o a sinistra per ammorbidirlo (a −100 % viene spianato, utile per la pelle). I salti di luce più
grandi della **Soglia dei bordi** vengono considerati bordi e non vengono toccati, così il cielo
accanto a un tetto non prende un contorno chiaro o scuro.

## Quando usarlo

- **Paesaggi**: più profondità in montagne e nuvole con Grossolano, più texture in roccia ed erba
  con Fine.
- **Architettura**: linee e superfici ben definite con Medio, e una soglia dei bordi più bassa.
- **Ritratti**: pelle più morbida con Fine verso sinistra, usando una maschera sul viso che lasci
  fuori occhi e capelli.
- **Foschia e luce piatta**: Grossolano restituisce le forme del paesaggio.

## Controlli

| Controllo | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- |
| Fine · texture (`fine`) | da −100 a 100 % | 25 % | Il dettaglio di qualche pixel: a −100 è spianato, a +100 è il doppio. |
| Medio (`medium`) | da −100 a 100 % | 35 % | Il dettaglio di decine di pixel: le forme all'interno del soggetto. |
| Grossolano · chiarezza (`coarse`) | da −100 a 100 % | 20 % | Il dettaglio di centinaia di pixel: le grandi zone rispetto a quello che le circonda, cioè la profondità. |
| Ombre (`shadows`) | da 0 a 100 % | 100 % | Quanto agisce nelle ombre. Abbassalo per non accentuarne il rumore. |
| Alte luci (`highlights`) | da 0 a 100 % | 70 % | Quanto agisce nelle alte luci. Abbassalo per lasciare morbide le nuvole e la pelle. |
| Soglia dei bordi (`threshold`), avanzato | da 0,5 a 4 EV | 1,5 EV | I salti di luce più grandi di questo valore sono bordi e non vengono toccati. Abbassala per evitare del tutto gli aloni, alzala per più profondità. |

Le dimensioni si riferiscono alla foto intera, quindi la vista adattata mostra lo stesso dettaglio,
in proporzione, della foto al 100 %.

## Stili

Il menu **Stile** in cima al modulo imposta tutti i valori insieme. Contiene quattro intensità, da
Leggero a Drammatico, seguite da stili per diversi tipi di foto. Un nuovo Contrasto locale parte da
**Naturale**. Scegliere uno stile è una sola voce della cronologia, quindi basta un `Ctrl+Z` per
annullare. Quando muovi un cursore, il menu e la riga del livello diventano **Personalizzato**.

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

**+ Aggiungi una regolazione con maschera** aggiunge un Contrasto locale con la sua maschera. Scegli
**Tutta la foto** per applicarlo ovunque, o un punto di partenza da rifinire se ti interessa solo
una parte, per esempio più chiarezza nel cielo o una pelle più morbida su un viso. Puoi aggiungerne
quanti ne servono, con intensità diverse in punti diversi. Vedi [Maschere](../editing/masks.md).

## Come funziona

Il contrasto locale lavora sulla luminosità di ogni pixel in stop (il logaritmo della sua luce),
quindi lo stesso dettaglio conta allo stesso modo nelle ombre e nelle alte luci. È un **filtro
laplaciano locale** (Paris, Hasinoff e Kautz, 2011, nella forma veloce di Aubry e altri, 2014):

1. La luminosità della foto viene scomposta in una **piramide**, che contiene il dettaglio di ogni
   dimensione, dal più fine al più grossolano. Ogni livello è grande la metà del precedente.
2. Per un pixel di una certa luminosità, le differenze più piccole della soglia dei bordi contano
   come dettaglio, quelle più grandi come bordi. Per farlo su tutti i pixel insieme, la foto viene
   rimappata intorno a una serie di luminosità, distanti tra loro un terzo della soglia, e da ogni
   foto rimappata si ricava una piramide. A ogni livello, ciascun pixel prende poi il valore dalle
   due luminosità più vicine alla sua.
3. Il dettaglio di ogni livello viene moltiplicato per il cursore della sua dimensione (i tre
   sfumano gradualmente l'uno nell'altro), e per Ombre o Alte luci dove il pixel è scuro o chiaro.
   Ricomponendo la piramide si ottiene la variazione di luminosità di ogni pixel.
4. Rosso, verde e blu del pixel vengono scalati tutti di quella variazione, quindi il colore resta
   lo stesso.

La scheda grafica e il processore danno la stessa immagine. Su una foto da 20 megapixel il modulo
aggiunge circa 90 ms sulla scheda grafica (una RX 6650 XT) e 0,8 s sul processore.

## Il suo posto nella pipeline

Dopo le [esposizioni](exposure.md) e prima dell'[Equalizzatore colore](colour-equalizer.md) e del
[Color grading](colour-grading.md), che quindi vedono ombre, toni medi e alte luci come le lascia
questo modulo. Lavora sulla luce della scena, prima di [AgX](agx.md). Vedi [La
pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF set local_contrast:depth.coarse=50
bayerz edit photo.ORF set local_contrast:skin.fine=-40 local_contrast:skin.highlights=100
bayerz render photo.ORF -o out.jpg --set local_contrast:a.enabled=true
```
