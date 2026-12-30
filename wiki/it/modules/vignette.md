# Vignetta

Scurisce o schiarisce i bordi della foto, sfumando gradualmente da un ovale intorno al soggetto, per
guidare lo sguardo verso di lui.

**Nella camera oscura:** una regolazione (Effetti) · lo strumento **V** della barra sotto la foto · **Chiave** `vignette` · ripetibile · si aggiunge anche con «+ Aggiungi una regolazione con maschera»

## Cosa fa

I vecchi obiettivi lasciavano gli angoli più scuri, e i fotografi hanno continuato a usare
quell'effetto di proposito, perché i bordi scuri trattengono lo sguardo al centro dell'inquadratura.
Questo modulo abbassa di un certo numero di stop la luce fuori da un ovale, lascia com'è quella
all'interno, e sfuma dall'una all'altra.

Lavora sulla luce della scena, prima che [AgX](agx.md) formi l'immagine, quindi i bordi si
scuriscono come succederebbe con meno luce. Le nuvole chiare in un angolo conservano il loro colore
e sembrano ancora nuvole chiare, solo meno luminose. Con una quantità positiva i bordi si
schiariscono, per una vignetta bianca o un ritratto high key.

Questa vignetta è un effetto creativo. Gli angoli scuri dovuti all'obiettivo si correggono in
[Obiettivo](lens.md).

## Sulla foto

Premi **V**, o il pulsante della vignetta nella barra sotto la foto (dopo quello del filtro
graduato). La prima volta che lo fai su una foto, viene aggiunto e aperto un nuovo livello che la
copre tutta. Dopo, V ti riporta all'ultimo livello aggiunto, e **Maiusc+V** (o Maiusc e il pulsante)
ne aggiunge un altro. Se premi **G** mentre lo strumento è attivo, passi al filtro graduato.

Mentre lo strumento è attivo, sulla foto vedi la sua guida:

- la **maniglia** piena al centro sposta l'ovale. Trascinala verso il soggetto, se non è al centro;
- l'**ovale** continuo mostra dove l'effetto è a metà. Trascinalo verso l'interno o verso l'esterno
  per regolare la **dimensione**;
- i due **ovali tratteggiati**, uno interno e uno esterno, mostrano dove l'effetto comincia e dove è
  completo. Trascinane uno per regolare la **sfumatura**: più sono distanti, più il passaggio è
  morbido.

Una **striscia** in basso sulla foto mostra il nome del livello, la Quantità, la Rotondità e
**Fatto**. Quando premi Fatto (o Invio, o Esc) lo strumento si chiude e il livello resta, con tutto
quello che hai impostato. Per rivedere la guida, apri il livello nella barra laterale.

Ogni trascinamento è una voce della cronologia («Ovale spostato»), e basta un `Ctrl+Z` per
annullarlo. Quando la foto è ingrandita, puoi ancora spostarla trascinando in qualsiasi altro punto.

## Quando usarla

- **Il soggetto è al centro**: da −0,5 a −1 EV, con dimensione e sfumatura predefinite. Una buona
  vignetta si percepisce più di quanto si veda.
- **Il soggetto non è al centro**: sposta il centro su di lui.
- **È un ritratto**: porta la rotondità verso 100, per avere un cerchio intorno al viso.
- **È un paesaggio che arriva fino ai bordi**: con una rotondità sotto 0 i lati lunghi restano
  chiari e si scuriscono gli angoli.
- **Vuoi un effetto high key**: usa una quantità positiva, per bordi bianchi.

## Controlli

| Controllo | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- |
| Quantità (`amount`) | da −4 a 4 EV | −1 EV | Gli stop ai bordi: −1 ne dimezza la luce; con valori positivi si schiariscono. |
| Dimensione (`size`) | da 0 a 100 % | 50 % | Dove l'effetto è a metà: con 0 è vicino al centro, con 100 solo negli angoli. |
| Sfumatura (`feather`) | da 0 a 100 % | 50 % | Quanto è graduale il passaggio dal centro ai bordi: con 0 è netto. |
| Rotondità (`roundness`) | da −100 a 100 % | 0 % | 0 segue l'inquadratura (un ovale che ne tocca i quattro lati); 100 è un cerchio; −100 un rettangolo arrotondato. |
| Centro in orizzontale (`x`), avanzato | da −50 a 150 % | 50 % | Il centro, in orizzontale dal bordo sinistro della foto. |
| Centro in verticale (`y`), avanzato | da −50 a 150 % | 50 % | Il centro, in verticale dal bordo superiore della foto. |

Le distanze si misurano rispetto all'ovale che tocca i quattro lati della foto, che vale 1 (gli
angoli sono a circa 1,41). La dimensione colloca l'ovale continuo tra 0,2 (dimensione 0) e 1,3
(dimensione 100), con 0,75 al 50 %. La sfumatura distribuisce il passaggio intorno a lui su un
massimo di 1,6 (0,8 al 50 %). Il cerchio che ottieni con rotondità 100 ha la stessa area di
quell'ovale.

## Con una maschera

Una vignetta parte sempre da tutta la foto, sia che la aggiunga con lo strumento sia con **+
Aggiungi una regolazione con maschera**. Puoi restringerla dal suo pannello della maschera, come
qualsiasi altro livello. Per esempio, un intervallo di Luminosità può escludere un cielo chiaro
negli angoli. Vedi [Maschere](../editing/masks.md).

## Come funziona

Per ogni pixel il modulo calcola la distanza dal centro, rispetto all'ovale. L'ovale è una
superellisse, |u|^p + |v|^p = 1, dove p = 2 è un'ellisse e valori fino a 8 si avvicinano a un
rettangolo quando la rotondità scende sotto 0. L'effetto va da 0 sull'ovale interno a 1 su quello
esterno, con un inizio e una fine morbidi (uno smoothstep). Rosso, verde e blu vengono moltiplicati
per 2 elevato a quantità × quel valore, quindi cambia la luce e non il colore.

L'ovale è posizionato sulla foto ritagliata (o su quella intera, se non c'è un [ritaglio](crop.md)),
quindi segue la tua inquadratura, e lo vedi nello stesso punto anche in una vista ingrandita o in
un'anteprima più piccola.

La scheda grafica e il processore danno la stessa immagine. Su una foto da 20 megapixel servono
pochi millisecondi sulla scheda grafica (una RX 6650 XT), mentre sul processore il tempo è inferiore
alla normale differenza tra una misura e l'altra.

## Il suo posto nella pipeline

Dopo le [esposizioni](exposure.md) e i [filtri graduati](graduated-density.md), e prima di
[Contrasto locale](local-contrast.md), [Equalizzatore colore](colour-equalizer.md) e [Color
grading](colour-grading.md), che leggono la luce come la lascia questo modulo. Lavora sulla luce
della scena, prima di [AgX](agx.md). Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF set vignette:edges.amount=-0.8 vignette:edges.x=40
bayerz edit photo.ORF set vignette:edges.roundness=100 vignette:edges.size=35
bayerz render photo.ORF -o out.jpg --set vignette.amount=-1
```
