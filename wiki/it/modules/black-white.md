# Bianco e nero

Converte la foto in bianco e nero, facendoti scegliere quanto deve essere chiaro ogni colore, e la
rifinisce come una stampa con contrasto, sbiadimento, viraggio e grana.

**Nella camera oscura:** una regolazione (Colore) · **Chiave** `black_white` · ripetibile · si aggiunge con «+ Aggiungi una regolazione con maschera» · non c'è finché non lo aggiungi

## Cosa fa

Per una buona foto in bianco e nero non basta togliere il colore. Un cielo rosso e un prato verde
possono diventare dello stesso grigio, oppure uno quasi nero e l'altro quasi bianco, a seconda di
come ogni colore viene convertito in luce. Con la pellicola lo si decideva mettendo un filtro
colorato davanti all'obiettivo. Qui si usano il **filtro** e gli **otto colori**.

Il modulo è un solo livello, ma lavora in due punti della pipeline:

- la **miscela** converte i colori in grigio. Lavora sulla luce della scena, prima del [color
  grading](colour-grading.md) e di [AgX](agx.md), quindi puoi ancora dare un tono al grigio con un
  color grading, e AgX forma l'immagine come per qualsiasi altra foto;
- la **finitura** (contrasto, sbiadimento, viraggio, grana) lavora dopo AgX sull'immagine già
  formata, come si fa con una stampa.

Entrambe usano la stessa maschera, quindi la finitura agisce esattamente dove ha agito la miscela.

## Nella camera oscura

Dall'alto, il livello aperto contiene:

- **Stile**: una griglia di piccole immagini di **questa foto**, una per ogni stile (Classico,
  Drammatico, Opaco morbido, Vintage, Noir, High key, Infrarosso). Con un clic ne applichi uno, e
  nella cronologia compare una sola voce («Stile: Noir»). Quando muovi un cursore, l'ultima casella
  dice **Personalizzato**; se non hai cambiato nulla mostra un **+**. Le piccole immagini vengono
  sviluppate sulla scheda grafica quando apri il livello, e di nuovo quando cambiano le altre
  modifiche.
- **Filtro**: Nessuno, Giallo, Arancione, Rosso, Verde o Blu, mostrati come quadrati con il nome
  sotto e un anello intorno a quello scelto. Nessuno usa semplicemente la luminosità dei colori.
- **Contrasto**, **Sbiadimento** e **Grana**.
- **Regola sulla foto**: premi su un colore nella foto e trascina in su per schiarirlo, in giù per
  scurirlo (uno stop ogni 100 pixel). Si muovono i due colori più vicini a quella tonalità, ognuno
  in base a quanto è vicino. Ogni trascinamento è una voce della cronologia. Su una parte grigia
  della foto non si muove nulla.
- **Avanzate**: gli otto **colori** come una fila di barre (trascinane una in su o in giù, tieni
  Maiusc per i passi fini, fai doppio clic per tornare a 0), il **Viraggio** con la sua intensità,
  la **dimensione** della grana e la **miscela** di rosso, verde e blu.

## Quando usarlo

- **Un paesaggio con il cielo**: il filtro Rosso e il Blu abbassato di uno stop danno cieli scuri e
  nuvole bianche.
- **Fogliame**: usa il filtro Verde, o alza il Verde di uno stop.
- **Un ritratto**: il filtro Arancione, o l'Arancione alzato di mezzo stop, rende la pelle più
  liscia.
- **Foschia in lontananza**: il filtro Blu la conserva, il Rosso la riduce.
- **Una stampa d'epoca**: scegli Vintage, oppure combina lo Sbiadimento con il viraggio Seppia.
- **Bianco e nero solo in una parte**: aggiungi un livello con una maschera, e il resto rimane a
  colori.

## Controlli

| Controllo | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- |
| Filtro (`filter`) | nessuno, giallo, arancione, rosso, verde, blu | nessuno | Un filtro davanti all'obiettivo: schiarisce il suo stesso colore e scurisce quello opposto. |
| Contrasto (`contrast`) | da −100 a 100 % | 0 % | Ombre più scure e luci più chiare intorno al grigio medio; con valori negativi la foto si appiattisce. |
| Sbiadimento (`fade`) | da 0 a 100 % | 0 % | Schiarisce i neri verso un grigio, come in una stampa opaca (a 100, fino a 0,2 del bianco). |
| Grana (`grain`) | da 0 a 100 % | 0 % | Grana da pellicola, più evidente nei toni medi e fissa sulla foto. |
| Dimensione della grana (`grain_size`), avanzato | da 0,5 a 4 px | 1,5 px | La dimensione della grana, in pixel della foto a dimensione piena. |
| Rosso … Magenta (`red`, `orange`, `yellow`, `green`, `aqua`, `blue`, `purple`, `magenta`), avanzati | da −2 a 2 EV | 0 EV | Schiarisce o scurisce le parti di quel colore, in stop. |
| Viraggio (`toning`), avanzato | nessuno, seppia, caldo, selenio, freddo | nessuno | Una tinta sopra il grigio, nelle ombre e nelle luci. |
| Intensità del viraggio (`toning_strength`), avanzato | da 0 a 100 % | 50 % | Quanto è forte il viraggio. |
| Miscela rosso/verde/blu (`mix_red`, `mix_green`, `mix_blue`), avanzati | da −100 a 100 % | 0 % | Aggiunge o toglie quel canale dal grigio, oltre a quanto fa il filtro. |

Questi sono i pesi che ogni filtro dà a rosso, verde e blu, prima della miscela: Nessuno
0,263/0,678/0,059 (la luminosità di Rec. 2020), Giallo 0,42/0,56/0,02, Arancione 0,60/0,39/0,01,
Rosso 0,85/0,15/0, Verde 0,18/0,78/0,04, Blu 0,12/0,40/0,48. Vengono scalati in modo che la somma
sia uno, quindi un grigio resta uguale con qualsiasi filtro.

## Con una maschera

Come ogni regolazione, un livello in bianco e nero può avere una [maschera](../editing/masks.md),
per esempio per convertire solo il cielo, o tutto tranne un cappotto rosso. La finitura (contrasto,
sbiadimento, viraggio, grana) usa la stessa maschera, letta una volta sola prima della miscela.

Se aggiungi un altro livello **dopo** uno in bianco e nero, quel livello vede una foto che lì è già
grigia. Gli intervalli di Tonalità e Croma della sua maschera non troveranno colori in quelle zone,
e lo segnala la sua parte Maschera.

## Come funziona

- **Miscela**: il grigio di ogni pixel è la somma del suo rosso, verde e blu, con i pesi del filtro
  (luce lineare, Rec. 2020), moltiplicata per 2 elevato agli stop impostati per il suo colore. Il
  colore viene letto in Oklab. La tonalità individua i due più vicini tra gli otto colori (tonalità
  25, 60, 95, 145, 200, 260, 295, 330 gradi), combinati con un coseno rialzato. La croma decide
  quanto contano (per nulla sotto 0,01, del tutto sopra 0,09), quindi i grigi non cambiano.
- **Contrasto**: una curva a S intorno al grigio medio dell'immagine formata, combinata con una
  retta in base alla quantità (sotto 0 la S è rovesciata).
- **Sbiadimento**: i neri vengono alzati in modo lineare, e il bianco resta dov'è.
- **Viraggio**: una tinta per le ombre e una per le luci (per il seppia, ombre marroni e luci
  crema), secondo quanto è scuro o chiaro il grigio. La luminosità del grigio non cambia.
- **Grana**: un rumore morbido, in due ottave, fissato ai pixel della foto, quindi la grana è la
  stessa a qualsiasi ingrandimento o in una parte sviluppata da sola. È più forte nei toni medi.
  Quando è più piccola di un pixel dello schermo, come nella vista adattata, si attenua come farebbe
  la grana vera, perciò guardala al 100 %.

La scheda grafica e il processore danno lo stesso risultato sia per la miscela sia per la finitura,
e i nostri test li confrontano. A 20 MP aggiungono circa 5 ms sulla scheda grafica.

## Il suo posto nella pipeline

La miscela viene dopo l'[equalizzatore colore](colour-equalizer.md) e prima del [color
grading](colour-grading.md) e di [AgX](agx.md). La finitura viene dopo AgX e prima della
[nitidezza](sharpen.md).

## Dalla riga di comando

```sh
# Un cielo scuro: filtro rosso, blu giù di uno stop, più contrasto.
bayerz edit photo.ORF set black_white:bw.filter=red black_white:bw.blue=-1 black_white:bw.contrast=30

# Una stampa opaca, con un viraggio.
bayerz edit photo.ORF set black_white:bw.fade=40 black_white:bw.toning=sepia black_white:bw.toning_strength=60

# Grana fine.
bayerz edit photo.ORF set black_white:bw.grain=30 black_white:bw.grain_size=1
```

`bayerz modules --schema` elenca tutti i campi. Gli stili sono disponibili solo nella camera oscura.
