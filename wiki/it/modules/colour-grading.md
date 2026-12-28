# Color grading

Dà a ombre, toni medi e alte luci un colore e un'intensità propri: ombre verde-azzurre e alte luci calde, una pellicola fredda, un bianco e nero con un tono, colori più vivi, con tre ruote.

**Nella camera oscura:** una regolazione (Colore) · **Chiave** `colour_grading` · ripetibile · si aggiunge con «+ Aggiungi una regolazione con maschera»

## Che cosa fa

La foto è divisa in base alla luminosità in tre **zone**: ombre, toni medi e alte luci. Ogni zona ha:

- una **tinta**: una tonalità e un'**intensità**, il punto sulla sua ruota. La tinta colora i grigi della zona e inclina i suoi colori da quella parte; alla stessa intensità un grigio scuro e uno chiaro prendono la stessa tinta.
- **Saturazione**: i suoi colori più forti o più deboli, −100 % grigio.
- **Brillantezza**: la sua luce, +100 % uno stop più chiara, −100 % uno stop più scura, con gli stessi colori.

Su tutta la foto, **Vividezza** ravviva molto i colori spenti e poco quelli vivi, e risparmia i toni della pelle.

Le zone sfumano una nell'altra: un pixel a metà tra ombre e toni medi prende metà di ognuna. Sommate danno sempre tutta la foto.

## Quando usarlo

- Uno **stile**: verde-azzurro e arancione, ombre calde, una pellicola fredda o sbiadita.
- **Viraggio**: i toni medi a −100 % di saturazione e una tinta nelle ombre danno un bianco e nero con un tono.
- **Colori più vivi senza esagerare**: vividezza, invece di saturazione.
- Su una parte della foto, con una maschera: un primo piano più caldo, un cielo più freddo.

Per cambiare un solo colore (il blu del cielo, i verdi) usa invece l'[Equalizzatore colore](colour-equalizer.md); per cambiare il contrasto, [AgX](agx.md).

## Le ruote

Tre ruote una accanto all'altra: **Ombre**, **Toni medi**, **Alte luci**. Quella scelta ha un anello nel colore d'accento; un puntino accanto al nome di una zona vuol dire che cambia qualcosa.

- **Trascina il punto** della ruota scelta, o premi in un punto qualsiasi: l'angolo è la tonalità della tinta, la distanza dal centro la sua intensità. Premere su un'altra ruota la sceglie (e ne trascina il punto se premi proprio lì sopra).
- **Maiusc mentre trascini**: la zona opposta (ombre ↔ alte luci) prende la tonalità complementare alla stessa intensità. Trascina le ombre verso il verde-azzurro con Maiusc, e le alte luci vanno all'arancione.
- **Doppio clic** su una ruota: la sua tinta sparisce.

Sotto le ruote, **Tonalità**, **Intensità**, **Saturazione** e **Brillantezza** della zona scelta come cursori (rotella su un pomello, doppio clic per il valore predefinito), poi **Vividezza**.

Una voce della cronologia per trascinamento («Tinta»).

## Gradua sulla foto

**Gradua sulla foto** ti fa lavorare sull'immagine stessa. Premi su un punto: viene scelta la zona di quella luminosità (la sua ruota prende l'anello). Poi, tenendo premuto:

- trascina **in su o in giù** per la sua saturazione;
- trascina **a sinistra o a destra** per la sua brillantezza.

Una riga sotto il pulsante dice la zona ed entrambi i valori mentre trascini. Una voce della cronologia per trascinamento («Gradua sulla foto»). Esc o di nuovo il pulsante per smettere.

## Stili

Il menu **Stile** in alto: **Teal & orange**, **Ombre calde**, **Pellicola fredda**, **Bleach bypass**, **Paesaggio vivido**, o **Nessuno**. Uno stile imposta le zone e la vividezza (i tuoi confini delle zone restano); qualunque cambiamento successivo lo rende Personalizzato. La riga del livello dice il nome dello stile, altrimenti
quante zone cambiano.

## Abbina

**Abbina ▾**, accanto al menu Stile, misura i colori di un'altra immagine e imposta questo color grading per avvicinarcisi:

- **Come la fotocamera**: il JPEG della fotocamera, quando ce n'è uno con lo stesso nome accanto al RAW (`P1010001.ORF` e `P1010001.JPG`), altrimenti l'anteprima che la fotocamera ha messo dentro il RAW. I colori della fotocamera (per esempio i modi immagine di una Olympus o di una OM System) come punto di partenza. È in grigio, con un
  suggerimento che dice perché, quando non c'è né l'uno né l'altra, o l'anteprima è troppo piccola da misurare. Una fotocamera impostata su Adobe RGB fa JPEG e anteprima in Adobe RGB: Abbina legge l'impostazione dal RAW e li misura in quello spazio.
- **Un'altra foto** aperta in una scheda: i suoi colori come li hai modificati (una foto compare nell'elenco dopo che è stata mostrata una volta).

Per ogni zona, la tinta e la saturazione dell'altra immagine vengono misurate in Oklab e scritte nella **Tonalità**, nell'**Intensità** e nella **Saturazione** della zona; **brillantezza, vividezza e confini delle zone restano** (Abbina riguarda il colore, non la luce). La foto viene misurata com'è prima di questo color grading, con tutto il
resto delle modifiche. Il risultato è approssimativo e lo puoi cambiare: i cursori lo contengono come qualunque altro valore.

Dopo un abbinamento, una riga sotto lo stile dice da dove viene (**Misurato dalla fotocamera**, o **da un'altra foto**), con una **Quantità**: 100 % tutto l'abbinamento, meno per prenderne solo una parte (scala insieme le intensità e le saturazioni delle zone). Una voce della cronologia («Abbina: la fotocamera», «Abbina: un'altra foto»). Uno
stile scelto dopo sostituisce l'abbinamento.

**+ Aggiungi una regolazione con maschera → Color grading · Come la fotocamera** aggiunge un color grading su tutta la foto già abbinato alla fotocamera, in un solo passo.

Ciò che un color grading non può fare, non lo può nemmeno Abbina: colora e satura delle zone, non trasforma un colore in un altro. Quando il cielo della fotocamera è di un altro blu, le zone si avvicinano in media e il cielo resta quello che è; l'[Equalizzatore colore](colour-equalizer.md) sposta un solo colore.

## Zone

In **Avanzate**, il **nastro** mostra la luminosità dal nero al bianco con due confini: dove finiscono le ombre e dove cominciano le alte luci. Trascina un confine: finché lo tieni, la zona che delimita si vede in giallo sulla foto. Con Maiusc si trascina con precisione. **Morbidezza** stabilisce quanto gradualmente una zona lascia il posto
alla successiva (la fascia chiara sotto ogni confine).

La luminosità è quella che leggono le maschere: 0 nero, circa 53 un grigio medio, 100 bianco, come la mostrerà AgX. All'inizio le ombre finiscono a 35, le alte luci cominciano a 70, morbidezza 12.

## Controlli

| Controllo | Intervallo | Predefinito | |
|---|---|---|---|
| Tonalità di ombre / toni medi / alte luci | da 0 a 360° | 220 / 40 / 60 | La tonalità della tinta |
| … intensità | da 0 a 100 % | 0 | Quanto la zona la prende |
| … saturazione | da −100 a +100 % | 0 | I colori della zona |
| … brillantezza | da −100 a +100 % | 0 | La luce della zona, ±1 stop |
| Vividezza | da −100 a +100 % | 0 | I colori spenti di tutta la foto |
| Fine delle ombre | da 5 a 95 | 35 | Avanzate: un confine del nastro |
| Inizio delle alte luci | da 5 a 95 | 70 | Avanzate: l'altro confine |
| Morbidezza | da 1 a 30 | 12 | Avanzate: quanto è ampio ogni passaggio |
| Quantità | da 0 a 100 % | 100 | Dopo un abbinamento: quanto se ne prende (intensità e saturazioni) |

Le tonalità sono quelle di Oklab: 25 rosso, 95 giallo, 145 verde, 200 ciano, 260 blu, 330 magenta.

## Con una maschera

**+ Aggiungi una regolazione con maschera** → **Color grading** → da dove parte la sua maschera: **Tutta la foto** per agire ovunque, oppure Ombre, Toni medi, Alte luci, Cielo. Le zone lavorano dentro la maschera. Vedi [Maschere](../editing/masks.md).

## Come funziona

I pesi delle zone di ogni pixel vengono dalla sua luminosità attraverso i due passaggi (rampe dritte, così la somma fa uno). In **Oklab** (lo spazio colore percettivo di Björn Ottosson) la sua croma viene scalata dalla saturazione delle zone e dalla vividezza (che svanisce verso i colori vivi, e agisce meno intorno alla tonalità della
pelle), poi la tinta viene aggiunta ad a e b in proporzione alla luminosità, così mantiene la stessa forza rispetto alla luce dalle ombre alle alte luci. La sua luce viene poi moltiplicata per 2 elevato alla brillantezza delle zone. La maschera e l'opacità pesano il risultato.

Lavora sulla luce della scena, prima di AgX, così AgX accompagna dolcemente al bianco ciò che ha schiarito. Lo stesso codice per i pixel lavora sulla scheda grafica e sul processore. Per una foto da 20 MP costa circa 4 ms sulla scheda grafica e circa 0,27 s sul processore.

**Abbina** sviluppa la foto in piccolo (400 pixel sul lato lungo) senza questo color grading e misura ogni sua zona e ogni zona dell'altra immagine: la media di a e b per unità di luminosità (la tinta) e la distanza media da lì (quanto è colorata), senza contare i pixel quasi neri e quasi bianchi. Per il JPEG della fotocamera, che mostra la
stessa scena con altri toni, le zone vengono abbinate per ordine (il suo decimo più scuro con il decimo più scuro della foto, e così via), non per luminosità. Dalle due misure esce una prima ipotesi; poi la foto viene sviluppata tre volte con l'ipotesi, misurata di nuovo e corretta, e si tiene la più vicina. Il JPEG della fotocamera viene letto dal
decodificatore isolato, a un ottavo della sua dimensione (la media di ogni blocco di 8 × 8, senza decodificare il resto). Circa 0,15 s con l'anteprima dentro il RAW e 0,3 s con un JPEG da 20 MP accanto (scheda grafica), mezzo secondo sul processore.

## Il suo posto nella pipeline

Dopo l'[Equalizzatore colore](colour-equalizer.md) (così il color grading passa su colori già corretti), subito prima di [AgX](agx.md).

## Dalla riga di comando

```console
$ bayerz edit photo.ORF set colour_grading:look.shadows_hue=215 colour_grading:look.shadows_strength=30
$ bayerz edit photo.ORF set colour_grading:look.highlights_hue=60 colour_grading:look.highlights_strength=22
$ bayerz render photo.ORF -o out.jpg --set colour_grading:a.midtones_saturation=-100 --set colour_grading:a.shadows_strength=20
```

`bayerz modules --schema` elenca tutte le chiavi con i loro intervalli.
