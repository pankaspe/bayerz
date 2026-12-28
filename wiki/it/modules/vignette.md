# Vignetta

Scurisce (o schiarisce) i bordi della foto, sfumando da un ovale intorno al soggetto, per portare lo sguardo dentro.

**Nella camera oscura:** una regolazione (Effetti) · lo strumento **V** della barra sotto la foto · **Chiave** `vignette` · ripetibile · si aggiunge anche con «+ Aggiungi una regolazione con maschera»

## Che cosa fa

I vecchi obiettivi davano angoli più scuri; da allora i fotografi hanno conservato quell'aspetto di proposito: i bordi scuri tengono lo sguardo al centro dell'inquadratura. Questo modulo abbassa la luce fuori da un ovale di un certo numero di stop, lascia com'è quella dentro, e sfuma da una all'altra.

Lavora sulla luce della scena, prima che [AgX](agx.md) formi l'immagine. I bordi si scuriscono quindi come li scurirebbe una luce più debole: le nuvole chiare in un angolo restano nuvole chiare, solo meno, e tengono il loro colore. Una quantità positiva invece schiarisce i bordi (una vignetta bianca, un ritratto high key).

Questa è una vignetta creativa. Gli angoli più scuri che un obiettivo lascia nel file li annulla [Obiettivo](lens.md).

## Sulla foto

Premi **V**, o il pulsante della vignetta nella barra sotto la foto (dopo quello del filtro graduato). La prima volta su una foto, un nuovo livello viene aggiunto su tutta la foto e aperto; dopo, V torna all'ultimo livello aggiunto. **Maiusc+V** (o Maiusc e il pulsante) ne aggiunge un altro. **G**, mentre è attiva, passa
allo strumento del filtro graduato.

Mentre lo strumento è attivo, la foto mostra la sua guida:

- una **maniglia** piena al centro: trascinala per spostare l'ovale (fuori centro, verso il soggetto);
- l'**ovale**, continuo: dove l'effetto è a metà. Trascinalo in dentro o in fuori per stabilire la **dimensione**;
- due **ovali tratteggiati**, dentro e fuori: dove l'effetto comincia e dove è pieno. Trascinane uno per stabilire la **sfumatura**: più sono distanti, più è dolce.

Una **striscia** in basso sopra la foto contiene il nome del livello, la sua Quantità e la sua Rotondità, e **Fatto**. Fatto (o Invio, o Esc) mette via lo strumento: il livello resta, con tutto ciò che hai impostato. Aprire il livello nella barra laterale mostra di nuovo la guida.

Ogni trascinamento è una voce della cronologia («Ovale spostato»), tolta da un solo `Ctrl+Z`. Altrove, un trascinamento sulla foto continua a spostarla, quando è ingrandita.

## Quando usarla

- **Un soggetto al centro**: da −0,5 a −1 EV, con dimensione e sfumatura predefinite; si deve sentire più che vedere.
- **Un soggetto fuori centro**: spostaci sopra il centro.
- **Un ritratto**: rotondità verso 100 per un cerchio intorno al viso.
- **Un paesaggio che arriva fino ai bordi**: una rotondità sotto 0 tiene illuminati i lati lunghi e scurisce gli angoli.
- **High key**: una quantità positiva, bordi bianchi.

## Controlli

| Controllo | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- |
| Quantità (`amount`) | da −4 a 4 EV | −1 EV | Gli stop ai bordi: −1 dimezza la loro luce; positiva li schiarisce. |
| Dimensione (`size`) | da 0 a 100 % | 50 % | Dove è a metà: 0 stretta intorno al centro, 100 solo gli angoli. |
| Sfumatura (`feather`) | da 0 a 100 % | 50 % | Quanto è dolce il passaggio dal centro ai bordi: 0 è un bordo netto. |
| Rotondità (`roundness`) | da −100 a 100 % | 0 % | 0 segue l'inquadratura (un ovale che tocca i suoi quattro lati); 100 un cerchio; −100 un rettangolo arrotondato. |
| Centro in orizzontale (`x`), avanzato | da −50 a 150 % | 50 % | Il centro, in orizzontale dal bordo sinistro della foto. |
| Centro in verticale (`y`), avanzato | da −50 a 150 % | 50 % | Il centro, in verticale dal bordo superiore della foto. |

Le distanze sono misurate in unità dell'ovale che tocca i quattro lati della foto (1 su di lui, circa 1,41 negli angoli). La dimensione mette l'ovale continuo da 0,2 (dimensione 0) a 1,3 (dimensione 100) di quell'unità, 0,75 al 50 %; la sfumatura distribuisce il passaggio intorno a lui su un massimo di 1,6 (0,8 al 50 %). Il cerchio a rotondità 100
ha la stessa area di quell'ovale.

## Con una maschera

Una vignetta aggiunta dallo strumento o da **+ Aggiungi una regolazione con maschera** parte su tutta la foto. Il suo pannello della maschera la restringe come quello di ogni altro livello: un intervallo di Luminosità, per esempio, la tiene lontana dal cielo chiaro negli angoli. Vedi [Maschere](../editing/masks.md).

## Come funziona

Per ogni pixel il modulo legge la distanza dal centro, misurata rispetto all'ovale (una superellisse, |u|^p + |v|^p = 1: p = 2 un'ellisse, fino a 8 verso un rettangolo quando la rotondità scende sotto 0), e sfuma da 0 sull'ovale interno a 1 su quello esterno (uno smoothstep). Moltiplica allo stesso modo rosso, verde e blu per 2 elevato a
quantità × quella parte: il colore resta lo stesso, cambia solo la luce. L'ovale è collocato sulla foto ritagliata (su quella intera senza un [ritaglio](crop.md)), quindi segue l'inquadratura che hai scelto, e una vista ingrandita o un'anteprima più piccola lo mostra nello stesso punto. La scheda grafica e il processore danno la stessa
immagine; su una foto da 20 megapixel costa qualche millisecondo sulla scheda grafica (una RX 6650 XT), e sul processore meno di quanto due misure differiscano tra loro.

## Il suo posto nella pipeline

Dopo le [esposizioni](exposure.md) e i [filtri graduati](graduated-density.md), prima di [Contrasto locale](local-contrast.md), [Equalizzatore colore](colour-equalizer.md) e [Color grading](colour-grading.md), che leggono la luce che lei lascia. Prima di [AgX](agx.md), sulla luce della scena. Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF set vignette:edges.amount=-0.8 vignette:edges.x=40
bayerz edit photo.ORF set vignette:edges.roundness=100 vignette:edges.size=35
bayerz render photo.ORF -o out.jpg --set vignette.amount=-1
```
