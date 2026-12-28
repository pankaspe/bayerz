# Bianco e nero

Rende grigia la foto, con i suoi colori a decidere quanto viene chiara ogni parte, e la finisce come una stampa: contrasto, sbiadimento, viraggio e grana.

**Nella camera oscura:** una regolazione (Colore) · **Chiave** `black_white` · ripetibile · si aggiunge con «+ Aggiungi una regolazione con maschera» · non c'è finché non lo aggiungi

## Che cosa fa

Una foto in bianco e nero è più di una foto a colori senza il colore. Un cielo rosso e un prato verde possono essere dello stesso grigio, oppure uno quasi nero e l'altro quasi bianco: dipende da come ogni colore viene trasformato in luce. Sulla pellicola lo sceglieva un filtro colorato davanti all'obiettivo;
qui lo fanno il **filtro** e gli **otto colori**.

Il modulo lavora in due punti della pipeline, come un solo livello:

- la **miscela** trasforma i colori in grigio sulla luce della scena, prima del [color grading](colour-grading.md) e di [AgX](agx.md): un color grading dopo può dare un tono al grigio, e AgX ne forma l'immagine come da ogni altra;
- la **finitura** (contrasto, sbiadimento, viraggio, grana) lavora sull'immagine formata, dopo AgX, come si finisce una stampa.

Entrambe leggono la stessa maschera: la finitura agisce esattamente dove ha agito la miscela.

## Nella camera oscura

Il corpo del livello, dall'alto:

- **Stile**: una griglia di piccole immagini di **questa foto** in ogni stile (Classico, Drammatico, Opaco morbido, Vintage, Noir, High key, Infrarosso). Un clic ne applica uno, come una sola voce della cronologia («Stile: Noir»). Appena un cursore si sposta, l'ultima casella dice **Personalizzato**; se non è cambiato
  niente mostra un **+**. Le piccole immagini vengono sviluppate sulla scheda grafica quando il livello si apre, e di nuovo quando cambia il resto delle modifiche.
- **Filtro**: Nessuno, Giallo, Arancione, Rosso, Verde, Blu, come quadrati piatti nei colori del programma, con il nome sotto; quello scelto ha un anello. Nessuno è la semplice luminosità dei colori.
- **Contrasto**, **Sbiadimento**, **Grana**.
- **Regola sulla foto**: premi un colore sulla foto e trascina in su per schiarirlo, in giù per scurirlo (uno stop ogni 100 pixel). Si muovono i due colori più vicini alla sua tonalità, ognuno in base a quanto è vicino: una voce della cronologia per trascinamento. Una parte grigia della foto non muove niente.
- **Avanzate**: gli otto **colori** come una fila di barre (trascina una barra in su o in giù, Maiusc per passi fini, doppio clic la riporta a 0), il **Viraggio** e la sua intensità, la **dimensione** della grana, e la **miscela** di rosso, verde e blu.

## Quando usarlo

- **Un paesaggio con il cielo**: filtro Rosso, Blu giù di uno stop: cieli scuri, nuvole bianche.
- **Fogliame**: filtro Verde, o Verde su di uno stop.
- **Un ritratto**: filtro Arancione, o Arancione su di mezzo stop: pelle più liscia.
- **Foschia in lontananza**: il filtro Blu la conserva; il Rosso la taglia.
- **Stampa d'epoca**: Vintage, oppure Sbiadimento e viraggio Seppia.
- **Bianco e nero solo in una parte**: un livello con maschera, colore altrove.

## Controlli

| Controllo | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- |
| Filtro (`filter`) | nessuno, giallo, arancione, rosso, verde, blu | nessuno | Un filtro davanti all'obiettivo: il suo colore viene più chiaro, l'opposto più scuro. |
| Contrasto (`contrast`) | da −100 a 100 % | 0 % | Ombre più scure e luci più chiare intorno al centro; negativo appiattisce. |
| Sbiadimento (`fade`) | da 0 a 100 % | 0 % | Neri alzati verso un grigio, una stampa opaca (fino a 0,2 del bianco a 100). |
| Grana (`grain`) | da 0 a 100 % | 0 % | Grana da pellicola, soprattutto nei toni medi, ferma sulla foto. |
| Dimensione della grana (`grain_size`), avanzato | da 0,5 a 4 px | 1,5 px | La dimensione della grana, in pixel della foto a dimensione piena. |
| Rosso … Magenta (`red`, `orange`, `yellow`, `green`, `aqua`, `blue`, `purple`, `magenta`), avanzati | da −2 a 2 EV | 0 EV | Le parti di quel colore più chiare o più scure, in stop. |
| Viraggio (`toning`), avanzato | nessuno, seppia, caldo, selenio, freddo | nessuno | Una tinta sopra il grigio: nelle ombre e nelle luci. |
| Intensità del viraggio (`toning_strength`), avanzato | da 0 a 100 % | 50 % | Quanto è forte il viraggio. |
| Miscela rosso/verde/blu (`mix_red`, `mix_green`, `mix_blue`), avanzati | da −100 a 100 % | 0 % | Più o meno di quel canale nel grigio, oltre a quello del filtro. |

I pesi di rosso, verde e blu di ogni filtro, prima della miscela: Nessuno 0,263/0,678/0,059 (la luminosità di Rec. 2020), Giallo 0,42/0,56/0,02, Arancione 0,60/0,39/0,01, Rosso 0,85/0,15/0, Verde 0,18/0,78/0,04, Blu 0,12/0,40/0,48. I pesi sono scalati perché la somma faccia uno, così un grigio resta lo stesso grigio qualunque
sia il filtro.

## Con una maschera

Come ogni regolazione, un livello in bianco e nero prende una [maschera](../editing/masks.md): solo il cielo in bianco e nero, o tutto tranne un cappotto rosso. La sua finitura (contrasto, sbiadimento, viraggio, grana) usa la stessa maschera, letta una volta prima della miscela.

Un livello **dopo** un livello in bianco e nero legge una foto che lì è già grigia. Gli intervalli di Tonalità e Croma della sua maschera non trovano colore dove il bianco e nero ha agito: la sua parte Maschera lo dice.

## Come funziona

- **La miscela**: il grigio di ogni pixel è la somma pesata dal filtro del suo rosso, verde e blu (luce lineare, Rec. 2020), moltiplicata poi per 2 elevato agli stop del suo colore. Il colore viene letto in Oklab: la tonalità sceglie i due colori vicini tra gli otto (tonalità 25, 60, 95, 145, 200, 260, 295, 330 gradi), mescolati da un coseno
  rialzato; la croma decide quanto agiscono (niente sotto 0,01, tutto sopra 0,09), così i grigi vengono risparmiati.
- **Contrasto**: una curva a S intorno al grigio medio dell'immagine formata, mescolata con una linea retta in base alla quantità (una S rovesciata sotto 0).
- **Sbiadimento**: i neri alzati in modo lineare, il bianco fermo.
- **Viraggio**: una tinta per le ombre e una per le luci (per il seppia: ombre marroni, luci crema), ognuna pesata da dove sta il grigio; la luminosità del grigio resta.
- **Grana**: un rumore morbido, in due ottave, fermo sui pixel della foto: la stessa grana a qualunque ingrandimento o in una parte sviluppata da sola. È più forte nei toni medi. A dimensioni più piccole di un pixel dello schermo (una vista adattata) si media e sparisce, come farebbe la grana vera; guardala al 100 %.

La miscela e la finitura lavorano allo stesso modo sulla scheda grafica e sul processore, con lo stesso risultato (i test le confrontano). A 20 MP sulla scheda grafica aggiungono circa 5 ms.

## Il suo posto nella pipeline

La miscela dopo l'[equalizzatore colore](colour-equalizer.md), prima del [color grading](colour-grading.md) e di [AgX](agx.md); la finitura dopo AgX, prima della [nitidezza](sharpen.md).

## Dalla riga di comando

```sh
# Un cielo scuro: filtro rosso, blu giù di uno stop, più contrasto.
bayerz edit photo.ORF set black_white:bw.filter=red black_white:bw.blue=-1 black_white:bw.contrast=30

# Una stampa opaca, con un viraggio.
bayerz edit photo.ORF set black_white:bw.fade=40 black_white:bw.toning=sepia black_white:bw.toning_strength=60

# Grana fine.
bayerz edit photo.ORF set black_white:bw.grain=30 black_white:bw.grain_size=1
```

`bayerz modules --schema` elenca tutti i campi. Gli stili ci sono solo nella camera oscura.
