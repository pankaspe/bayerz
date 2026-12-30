# La luce della scena

Perché Bayerz lavora sulla luce della scena, e solo alla fine la trasforma in un'immagine per lo
schermo.

Quando modifichi una foto con Bayerz, intervieni sulla **luce della scena** così come l'ha
registrata la fotocamera, non sulla luminosità dei pixel dello schermo. Questo modo di lavorare si
chiama **scene-referred**, cioè riferito alla scena. La luce diventa un'immagine da mostrare sullo
schermo soltanto nell'ultimo modulo, AgX. In questa pagina trovi cosa vuol dire e cosa cambia per
te.

## Due tipi di numeri

La stessa foto si può descrivere con i numeri in due modi:

- **La luce della scena.** Il numero dice quanta luce arrivava da ogni punto: un cartoncino grigio,
  un muro bianco, il sole sull'acqua. Non c'è un limite massimo, anche perché il sole è migliaia di
  volte più luminoso di un cartoncino grigio. Se la luce raddoppia, raddoppia anche il numero.
- **La luminosità su uno schermo.** Il numero dice quanto è luminoso un pixel sullo schermo o sulla
  carta, dal nero (0 %) al bianco più chiaro possibile (100 %). Oltre non si può andare.

I programmi più vecchi, come il JPEG della fotocamera, convertono quasi subito la luce in luminosità
dello schermo e lavorano su quella. Bayerz lavora direttamente sulla luce e la converte solo quando
tutto il resto è fatto.

## Perché è importante

Una scena in pieno sole può coprire da 15 a 20 **stop**, dall'interno di un'ombra al riflesso del
sole su un'auto (ogni stop è il doppio della luce del precedente). Uno schermo ne mostra molti meno.
Prima o poi bisogna far entrare una gamma così ampia in una più stretta, e da come lo si fa dipende
gran parte dell'aspetto della foto.

![Un grafico della luce della scena e della luminosità dello schermo: una conversione diretta taglia circa 2,5 stop sopra il grigio medio; la curva a S di AgX arriva morbida al bianco intorno a +6,5 stop.](../../images/scene-and-display-it.svg)

Il grafico mostra:

- In orizzontale, la luce della scena, in stop rispetto a un **grigio medio** (quello di un
  cartoncino grigio al 18 %). 0 è il grigio medio, +1 il doppio della sua luce, −1 la metà.
- In verticale, la luminosità sullo schermo, da 0 a 100 %.
- **La linea tratteggiata** è una conversione diretta, con la luce lasciata così com'è. Raggiunge il
  bianco dello schermo già a circa 2,5 stop sopra il grigio medio, e tutto quello che è più luminoso
  diventa lo stesso bianco uniforme: le nuvole in un cielo chiaro, la trama di un vestito bianco.
- **La curva arancione continua** è AgX. Passa per il grigio medio al centro e poi si piega
  gradualmente, così anche la luce fino a circa 6,5 stop sopra il grigio medio conserva le sue
  sfumature. Allo stesso modo le ombre scendono verso il nero, fino a circa 10 stop sotto il grigio
  medio.

## Una foto vera

Questa è la luce di una foto al tramonto, scattata con una OM System OM-1 e misurata dal suo RAW.

![Un istogramma della luce registrata da una foto, in stop da un grigio medio. Quasi tutta sta tra 7 stop sotto e 1 stop sopra; una coda sottile, il sole, arriva a 3 stop sopra. Una conversione semplice taglia tutto oltre 2,5 stop; la gamma di AgX finisce a 6,5.](../../images/photo-light-it.svg)

Quasi tutta la foto si trova tra circa 7 stop sotto il grigio medio (la parete di roccia) e 1 stop
sopra (il cielo). La coda sottile che arriva a 3 stop sopra è il sole.

- **Una conversione semplice** (livello del nero, bilanciamento del bianco, colori della fotocamera
  e curva sRGB, nient'altro) raggiunge il bianco a circa 2,5 stop sopra il grigio medio. Tutto
  quello che è più luminoso, lo 0,31 % della foto, diventa un bianco uniforme.
- **AgX** mette il bianco a 6,5 stop sopra il grigio medio, se non lo cambi, e così c'è posto per
  tutta la gamma.

## Cosa cambia mentre modifichi

- **L'esposizione si comporta come sulla fotocamera.** +1 EV raddoppia la luce, proprio come uno
  stop in più al momento dello scatto. Puoi alzarla senza bruciare le alte luci, perché ci pensa AgX
  ad ammorbidirle.
- **L'ordine è fisso.** I moduli prima di AgX lavorano tutti sulla luce, poi AgX forma l'immagine, e
  dopo resta solo la codifica per lo schermo o per il file. Tutti i passaggi sono in [La
  pipeline](pipeline.md).
- **I toni medi con l'esposizione, gli estremi con AgX.** Regola la luminosità del soggetto con
  l'esposizione. Poi usa il bianco e il nero di AgX (o **Gamma automatica**) per decidere quanto
  conservare delle alte luci e delle ombre. Vedi [AgX](../modules/agx.md).
- **I colori si comportano come la luce.** Il bilanciamento del bianco imita il modo in cui l'occhio
  si adatta a una luce colorata. Le luci molto forti e sature (un neon rosso, il sole in un cielo
  blu) schiarendosi tendono al bianco, come sulla pellicola, invece di diventare macchie uniformi di
  colore puro.
- **Le maschere selezionano la luce, non i pixel.** Una maschera per luminosità legge la luce della
  scena, quindi continua a selezionare lo stesso cielo anche se poi lo schiarisci. Vedi
  [Maschere](../editing/masks.md).

## Un paragone in breve

Funziona un po' come la pellicola. Il negativo registra la luce della scena, molta più di quanta ne
possa mostrare una stampa. In fase di stampa si decide quale parte di quella luce diventa carta
bianca, quale diventa nero profondo e con quanta gradualità si distribuisce il resto. In Bayerz i
moduli che precedono AgX lavorano sul negativo, e AgX fa la stampa.

## In profondità

Se sei curioso, ecco i numeri esatti:

- Lo spazio colore di lavoro è **Rec. 2020 lineare**, abbastanza ampio per quasi tutti i colori che
  una fotocamera registra. I valori possono superare 1 (cioè essere più luminosi della carta
  bianca).
- Il bilanciamento del bianco è un **adattamento cromatico** (CAT16) incluso nella matrice di colore
  della fotocamera, quindi avviene una volta sola e direttamente sulla luce.
- AgX legge la luce su una scala logaritmica (in stop) intorno a un grigio al 18 %. Se non lo cambi,
  copre 16,5 stop, da −10 a +6,5. Dopo la sua curva vengono la conversione da Rec. 2020 a sRGB e la
  codifica di sRGB, e il risultato è l'immagine che vedi.
- Lo schermo riceve **sRGB**, e così anche i file esportati, a meno che tu non scelga un altro
  [profilo colore](../darkroom/export.md).
