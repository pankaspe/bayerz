# Color grading

Dà a ombre, toni medi e alte luci un colore e un'intensità propri, con tre ruote. Puoi ottenere
ombre verde-azzurre con alte luci calde, l'aspetto di una pellicola fredda, un bianco e nero virato,
o semplicemente colori più vivi.

**Nella camera oscura:** una regolazione (Colore) · **Chiave** `colour_grading` · ripetibile · si aggiunge con «+ Aggiungi una regolazione con maschera»

## Cosa fa

La foto è divisa per luminosità in tre **zone**: ombre, toni medi e alte luci. Per ogni zona puoi
regolare:

- una **tinta**, fatta di una tonalità e di un'**intensità**, cioè il punto sulla sua ruota. Colora
  i grigi della zona e sposta gli altri colori nella stessa direzione. A parità di intensità, un
  grigio scuro e uno chiaro prendono la stessa tinta.
- la **Saturazione**, che rende i suoi colori più intensi o più spenti. A −100 % diventano grigi.
- la **Brillantezza**, che ne cambia la luce: a +100 % è uno stop più chiara, a −100 % uno stop più
  scura, con gli stessi colori.

La **Vividezza** agisce su tutta la foto. Ravviva molto i colori spenti e poco quelli già vivi, ed è
delicata con i toni della pelle.

Le zone sfumano l'una nell'altra: un pixel a metà tra ombre e toni medi prende metà di ognuna, e
insieme coprono sempre tutta la foto.

## Quando usarlo

- Per dare uno **stile** alla foto: verde-azzurro e arancione, ombre calde, una pellicola fredda o
  sbiadita.
- Per un **viraggio**: i toni medi a −100 % di saturazione e una tinta nelle ombre danno un bianco e
  nero virato.
- Per avere **colori più vivi senza esagerare**: usa la vividezza invece della saturazione.
- Su una parte della foto, con una maschera: un primo piano più caldo, o un cielo più freddo.

Se vuoi cambiare un solo colore, come il blu del cielo o i verdi, usa l'[Equalizzatore
colore](colour-equalizer.md). Per il contrasto usa [AgX](agx.md).

## Le ruote

Ci sono tre ruote una accanto all'altra: **Ombre**, **Toni medi** e **Alte luci**. Quella scelta ha
un anello nel colore d'accento, e un puntino accanto al nome di una zona indica che quella zona
cambia qualcosa.

- **Trascina il punto** della ruota scelta, o premi in un punto qualsiasi. L'angolo è la tonalità
  della tinta, la distanza dal centro la sua intensità. Se premi su un'altra ruota la scegli (e se
  premi proprio sul suo punto, puoi subito trascinarlo).
- **Tieni Maiusc mentre trascini** per dare alla zona opposta (ombre ↔ alte luci) la tonalità
  complementare, con la stessa intensità. Se con Maiusc porti le ombre verso il verde-azzurro, le
  alte luci vanno verso l'arancione.
- **Fai doppio clic** su una ruota per eliminarne la tinta.

Sotto le ruote ci sono i cursori della zona scelta, **Tonalità**, **Intensità**, **Saturazione** e
**Brillantezza** (gira la rotella sopra un pomello per regolarlo, fai doppio clic per il valore
predefinito), seguiti dalla **Vividezza**.

Ogni trascinamento è una voce della cronologia («Tinta»).

## Regola sulla foto

Con **Regola sulla foto** lavori direttamente sull'immagine. Premi su un punto, e viene scelta la
zona con quella luminosità (l'anello passa sulla sua ruota). Poi, tenendo premuto:

- trascina **in su o in giù** per cambiarne la saturazione;
- trascina **a sinistra o a destra** per cambiarne la brillantezza.

Mentre trascini, una riga sotto il pulsante mostra la zona ed entrambi i valori. Ogni trascinamento
è una voce della cronologia («Regola sulla foto»). Per smettere premi Esc o fai di nuovo clic sul
pulsante.

## Stili

Il menu **Stile**, in alto, contiene regolazioni già pronte, divise in tre gruppi:

| Gruppo | Stile | Che cosa fa |
|---|---|---|
| Base | **Ombre calde** | Ombre un po' arancioni e più colorate |
| | **Ora dorata** | Ambra su toni medi e alte luci, come il sole della sera |
| | **Paesaggio vivido** | Colori più vivi, soprattutto quelli spenti |
| Cinema | **Teal & orange** | Ombre verde-azzurre, alte luci calde |
| | **Bleach bypass** | Poco colore, ombre scure, alte luci brillanti |
| | **Notte al tungsteno** | Ombre blu, luci calde: strade e paesi di notte |
| | **Stampa da cinema** | Ombre verde-azzurre, alte luci crema, colori pieni |
| | **Cinema tenue** | Colori bassi, ombre fredde |
| Pellicola | **Pellicola fredda** | Ombre fredde, alte luci appena gialle e trattenute |
| | **Ritratto morbido** | Alte luci pesca, colori delicati, ombre più chiare |
| | **Diapositiva intensa** | Ombre profonde e colori forti |
| | **Diapositiva d'epoca** | Ombre dense e rossastre, alte luci calde |
| | **Stampa sbiadita** | Poco colore, ombre magenta, alte luci ingiallite |

Gli stili da pellicola si ispirano a pellicole note, ma non ne sono una copia misurata. Il color
grading lavora su ombre, toni medi e alte luci: non può darti la grana di una pellicola, il suo
contrasto, o il modo in cui tratta un singolo colore.

Uno stile imposta le zone e la vividezza, e conserva i confini che hai dato alle zone. La
**Quantità**, subito sotto il menu, decide quanto applicarne: al 100 % tutto, al 40 % un accenno.
Funziona anche su un color grading fatto da te. Se cambi un altro valore, lo stile diventa
Personalizzato. **Nessuno** lo toglie. La riga del livello mostra il nome dello stile, o altrimenti
quante zone sono cambiate.

## Abbina

**Abbina ▾**, accanto al menu Stile, misura i colori di un'altra immagine e regola questo color
grading per avvicinarsi. Puoi scegliere:

- **Come la fotocamera**, per partire dai colori della fotocamera, per esempio dai modi immagine di
  una Olympus o di una OM System. Usa il JPEG della fotocamera, se accanto al RAW ce n'è uno con lo
  stesso nome (`P1010001.ORF` e `P1010001.JPG`), altrimenti l'anteprima contenuta nel RAW. Se
  mancano entrambi, o l'anteprima è troppo piccola da misurare, la voce è in grigio e un
  suggerimento ti spiega perché. Quando una fotocamera è impostata su Adobe RGB, anche il JPEG e
  l'anteprima sono in Adobe RGB; Abbina legge l'impostazione dal RAW e li misura in quello spazio.
- **Un'altra foto** aperta in una scheda, per prenderne i colori come li hai modificati. Una foto
  compare nell'elenco dopo che l'hai guardata una volta.

Abbina misura in Oklab la tinta e la saturazione di ogni zona dell'altra immagine, e le scrive nella
**Tonalità**, nell'**Intensità** e nella **Saturazione** della zona. Poiché riguarda il colore e non
la luce, **brillantezza, vividezza e confini delle zone restano come sono**. La tua foto viene
misurata con tutte le altre modifiche, ma senza questo color grading. Il risultato è approssimativo,
e puoi ritoccarlo con i cursori come qualsiasi altro valore.

Dopo un abbinamento, una riga sotto lo stile indica da dove viene (**Misurato sul JPEG della fotocamera**, o
**su un'altra foto**), sopra la **Quantità**. Al 100 % hai l'abbinamento completo; abbassala per
prenderne solo una parte (dopo un abbinamento riduce le intensità e le saturazioni di tutte le zone,
non la luce). È una sola
voce della cronologia («Abbina: la fotocamera», «Abbina: un'altra foto»). Se poi scegli uno stile,
sostituisce l'abbinamento.

Per fare tutto in una volta usa **+ Aggiungi una regolazione con maschera → Color grading · Come la
fotocamera**, che aggiunge su tutta la foto un color grading già abbinato alla fotocamera.

Abbina ha gli stessi limiti del color grading: colora e satura delle zone, ma non può trasformare un
colore in un altro. Se il cielo della fotocamera è di un altro blu, le zone si avvicinano in media
mentre il tuo cielo conserva il suo. Per spostare un solo colore usa l'[Equalizzatore
colore](colour-equalizer.md).

## Zone

In **Avanzate**, il **nastro** mostra la luminosità dal nero al bianco con due confini, uno dove
finiscono le ombre e uno dove cominciano le alte luci. Mentre trascini un confine, sulla foto vedi
in giallo la zona che delimita. Tieni Maiusc per trascinare con più precisione. **Morbidezza**
regola quanto è graduale il passaggio da una zona all'altra (la fascia chiara sotto ogni confine).

La luminosità è la stessa che leggono le maschere: 0 è il nero, circa 53 un grigio medio e 100 il
bianco, come li mostrerà AgX. All'inizio le ombre finiscono a 35 e le alte luci cominciano a 70, con
una morbidezza di 12.

## Controlli

| Controllo | Intervallo | Predefinito | |
|---|---|---|---|
| Tonalità di ombre / toni medi / alte luci | da 0 a 360° | 220 / 40 / 60 | La tonalità della tinta |
| … intensità | da 0 a 100 % | 0 | Quanto è forte nella zona |
| … saturazione | da −100 a +100 % | 0 | I colori della zona |
| … brillantezza | da −100 a +100 % | 0 | La luce della zona, ±1 stop |
| Vividezza | da −100 a +100 % | 0 | I colori spenti di tutta la foto |
| Fine delle ombre | da 5 a 95 | 35 | Avanzate: un confine del nastro |
| Inizio delle alte luci | da 5 a 95 | 70 | Avanzate: l'altro confine |
| Morbidezza | da 1 a 30 | 12 | Avanzate: quanto è ampia ogni sfumatura |
| Quantità | da 0 a 100 % | 100 | Quanto applicare dello stile o dell'abbinamento (dopo un abbinamento, solo intensità e saturazioni) |

Le tonalità sono quelle di Oklab: 25 rosso, 95 giallo, 145 verde, 200 ciano, 260 blu, 330 magenta.

## Con una maschera

Scegli **+ Aggiungi una regolazione con maschera** → **Color grading**, poi da dove parte la
maschera: **Tutta la foto** per applicarlo ovunque, oppure Ombre, Toni medi, Alte luci, Cielo. Le
zone lavorano dentro la maschera. Vedi [Maschere](../editing/masks.md).

## Come funziona

La luminosità di ogni pixel ne stabilisce il peso in ogni zona, attraverso le due sfumature (rampe
dritte, così la somma dei pesi è uno). Il colore viene modificato in **Oklab**, lo spazio colore
percettivo di Björn Ottosson. Prima la croma viene scalata dalla saturazione delle zone e dalla
vividezza, che si attenua verso i colori vivi e agisce meno intorno alla tonalità della pelle. Poi
la tinta viene aggiunta ad a e b in proporzione alla luminosità, quindi conserva la stessa forza
rispetto alla luce dalle ombre alle alte luci. Infine la luce viene moltiplicata per 2 elevato alla
brillantezza delle zone, e si applicano la maschera e l'opacità.

Tutto questo avviene sulla luce della scena, prima di AgX, che porta gradualmente verso il bianco
quello che schiarisci qui. Sulla scheda grafica e sul processore ogni pixel viene calcolato con lo
stesso codice. Per una foto da 20 MP servono circa 4 ms sulla scheda grafica e circa 0,27 s sul
processore.

Per calcolare un **Abbina**, Bayerz sviluppa la foto in piccolo (400 pixel sul lato lungo) senza
questo color grading. Poi misura ogni zona nelle due immagini: la media di a e b per unità di
luminosità (la tinta) e la distanza media da quel valore (quanto è colorata la zona), escludendo i
pixel quasi neri e quasi bianchi. Il JPEG della fotocamera mostra la stessa scena con toni diversi,
quindi in quel caso le zone vengono abbinate per ordine e non per luminosità: il suo decimo più
scuro con il decimo più scuro della foto, e così via.

Dalle due misure si ricava una prima ipotesi. La foto viene poi sviluppata tre volte, ogni volta
misurata di nuovo e corretta, e si conserva il risultato più vicino. Il JPEG della fotocamera viene
letto dal decodificatore isolato a un ottavo della sua dimensione (la media di ogni blocco di 8 × 8,
senza decodificare il resto). Sulla scheda grafica un abbinamento richiede circa 0,15 s con
l'anteprima contenuta nel RAW e 0,3 s con un JPEG da 20 MP accanto; sul processore, mezzo secondo.

## Il suo posto nella pipeline

Dopo l'[Equalizzatore colore](colour-equalizer.md), così lavori su colori che hai già corretto, e
subito prima di [AgX](agx.md).

## Dalla riga di comando

```console
$ bayerz edit photo.ORF set colour_grading:look.shadows_hue=215 colour_grading:look.shadows_strength=30
$ bayerz edit photo.ORF set colour_grading:look.highlights_hue=60 colour_grading:look.highlights_strength=22
$ bayerz render photo.ORF -o out.jpg --set colour_grading:a.midtones_saturation=-100 --set colour_grading:a.shadows_strength=20
```

`bayerz modules --schema` elenca tutte le chiavi con i loro intervalli.
