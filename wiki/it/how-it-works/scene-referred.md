# La luce della scena

Perché Bayerz lavora sulla luce della scena, e solo alla fine ne fa un'immagine per il tuo schermo.

Bayerz modifica la **luce della scena** come l'ha registrata la fotocamera, non la luminosità dei
pixel su uno schermo. Questo modo di lavorare si chiama **scene-referred**, cioè riferito alla scena.
Solo l'ultimo modulo, AgX, trasforma quella luce in un'immagine che uno schermo può mostrare. Questa
pagina spiega che cosa significa e che cosa cambia per te.

## Due tipi di numeri

Ci sono due modi di descrivere la stessa foto con i numeri:

- **La luce della scena.** Quanta luce arrivava da ogni punto: un cartoncino grigio, un muro bianco,
  il sole sull'acqua. Non ha un limite superiore: il sole è migliaia di volte più luminoso di un
  cartoncino grigio. Il doppio della luce è il doppio del numero.
- **La luminosità su uno schermo.** Quanto è luminoso un pixel sullo schermo o sulla carta, dal nero
  (0 %) al bianco più chiaro che lo schermo può mostrare (100 %). Ha un tetto rigido: niente è più
  luminoso del 100 %.

I programmi più vecchi, e il JPEG della fotocamera, trasformano presto la luce in luminosità dello
schermo, e poi modificano quella. Bayerz modifica la luce, e la conserva come luce fino alla fine.

## Perché conta

Una scena al sole può coprire da 15 a 20 **stop** di luce: dall'interno di un'ombra al sole che
brilla su un'auto. Uno stop è il doppio della luce. Uno schermo ne mostra molti meno. Qualcosa deve
far entrare la gamma della scena in quella dello schermo, e il modo in cui lo fa decide l'aspetto
della foto.

![Un grafico della luce della scena e della luminosità dello schermo: una conversione diretta taglia circa 2,5 stop sopra il grigio medio; la curva a S di AgX arriva morbida al bianco intorno a +6,5 stop.](../../images/scene-and-display-it.svg)

Il grafico, a parole:

- In orizzontale: la luce della scena, in stop da un **grigio medio** (il grigio al 18 % di un
  cartoncino grigio). 0 è il grigio medio, +1 il doppio della sua luce, −1 la metà.
- In verticale: la luminosità sullo schermo, da 0 a 100 %.
- **La linea tratteggiata** è una conversione diretta, la luce così com'è. Arriva al bianco dello
  schermo già a circa 2,5 stop sopra il grigio medio. Tutto ciò che è più luminoso diventa lo stesso
  bianco piatto: le nuvole in un cielo chiaro, la trama di un vestito bianco.
- **La curva arancione piena** è AgX. Passa per il grigio medio al centro, poi piega morbida, così la
  luce fino a circa 6,5 stop sopra il grigio medio ha ancora la sua sfumatura. Le ombre scendono nel
  nero allo stesso modo, fino a circa 10 stop sotto il grigio medio.

## Una foto vera

La luce di una foto al tramonto, scattata con una OM System OM-1 e misurata dal suo RAW.

![Un istogramma della luce registrata da una foto, in stop da un grigio medio. Quasi tutta sta tra 7 stop sotto e 1 stop sopra; una coda sottile, il sole, arriva a 3 stop sopra. Una conversione semplice taglia tutto oltre 2,5 stop; la gamma di AgX finisce a 6,5.](../../images/photo-light-it.svg)

Quasi tutta la foto sta tra circa 7 stop sotto il grigio medio (la parete di roccia) e 1 stop sopra
(il cielo). Una coda sottile arriva a 3 stop sopra: il sole.

- **Una conversione semplice** (livello del nero, bilanciamento del bianco, i colori della
  fotocamera e la curva sRGB, nient'altro) mostra il bianco a circa 2,5 stop sopra il grigio medio.
  Tutto ciò che è più luminoso, lo 0,31 % della foto, viene tagliato e resta piatto.
- **AgX** mette il bianco a 6,5 stop sopra il grigio medio, se non lo cambi: ci sta tutta la gamma.

## Che cosa cambia mentre modifichi

- **L'esposizione si comporta come quella della fotocamera.** +1 EV raddoppia la luce, esattamente
  come uno stop in più al momento dello scatto. Alzare l'esposizione non brucia: ci pensa AgX a
  smorzare le alte luci.
- **L'ordine conta, ed è fisso.** Tutti i moduli prima di AgX lavorano sulla luce; AgX forma
  l'immagine; dopo c'è soltanto la codifica per lo schermo o per il file. Vedi
  [La pipeline](pipeline.md).
- **I toni medi con l'esposizione, gli estremi con AgX.** Usa l'esposizione per la luminosità del
  soggetto. Usa il bianco e il nero di AgX (o **Gamma automatica**) per scegliere quanto tenere delle
  alte luci e delle ombre. Vedi [AgX](../modules/agx.md).
- **I colori si comportano come la luce.** Il bilanciamento del bianco e il colore di una luce forte
  sono trattati come farebbe l'occhio adattandosi. Le luci molto forti e sature (un neon rosso, il
  sole in un cielo blu) schiarendosi vanno verso il bianco, come sulla pellicola, invece di diventare
  macchie piatte di colore puro.
- **Le maschere scelgono la luce, non i pixel.** Una maschera per luminosità legge la luce della
  scena, perciò seleziona lo stesso cielo per quanto poi lo schiarisci. Vedi
  [Maschere](../editing/masks.md).

## Un paragone in breve

Pensa alla pellicola. Il negativo registra la luce della scena, molta più di quella che una stampa
può mostrare. Stampando si sceglie quale parte di quella luce diventa carta bianca e quale nero
profondo, e con quanta dolcezza il resto si distribuisce in mezzo. In Bayerz, tutto quello che viene
prima di AgX lavora sul negativo; AgX è la stampa.

## In profondità

Per i curiosi, i numeri esatti:

- Lo spazio colore di lavoro è **Rec. 2020 lineare**: abbastanza ampio per quasi tutti i colori che
  una fotocamera registra, con valori che possono superare 1 (più luminosi della carta bianca).
- Il bilanciamento del bianco è un **adattamento cromatico** (CAT16) incorporato nella matrice di
  colore della fotocamera, perciò viene fatto una volta sola, al posto giusto, sulla luce.
- AgX legge la luce su una scala logaritmica (in stop) intorno a un grigio al 18 %. Di base copre
  16,5 stop, da −10 a +6,5. La sua curva, poi il passaggio da Rec. 2020 a sRGB, poi la codifica di
  sRGB, danno l'immagine che vedi.
- Lo schermo riceve **sRGB**. Anche un file esportato, a meno che tu non scelga un altro
  [profilo colore](../darkroom/export.md).
