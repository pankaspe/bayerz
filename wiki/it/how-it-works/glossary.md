# Glossario

Le parole usate in queste pagine, spiegate in modo semplice, dalla A alla Z. Ogni parola è un titolo, così un lettore di schermo può saltare dall'una all'altra e le altre pagine possono rimandarci.

## Da A a D

### AgX

Il modulo che forma l'immagine alla fine della [pipeline](pipeline.md): adatta la luce della scena a
quello che uno schermo può mostrare. Prende il nome dagli alogenuri d'argento (Ag è l'argento, X un
alogeno), la materia della pellicola. Vedi [AgX](../modules/agx.md).

### Alte luci

Le parti più luminose di una foto. È anche il modulo che ricostruisce quelle bruciate. Vedi
[Alte luci](../modules/highlights.md).

### Bilanciamento del bianco

Rendere neutro quello che era neutro sotto la luce della scena: una camicia bianca, bianca anche a
lume di candela o nell'ombra azzurra. Vedi
[Bilanciamento del bianco](../modules/white-balance.md).

### Clipping, bruciato

Luce oltre quello che qualcosa può contenere. Un sensore brucia quando un pixel è pieno; uno schermo
taglia al suo bianco più luminoso. Le zone bruciate perdono il dettaglio.

### Croma

Quanto è colorato un colore, dal grigio (niente) al vivace. La usano le maschere.

### Demosaicizzazione

Stimare, per ogni pixel, i due colori che il suo filtro non ha lasciato passare. Vedi
[Demosaicizzazione](../modules/demosaic.md).

### Display-referred

Numeri che descrivono la luminosità su uno schermo, da 0 % a 100 %. Il contrario di scene-referred.

## Da E a L

### EV, stop

Un gradino di luce: +1 EV (uno stop) è il doppio della luce, −1 EV la metà. L'esposizione si regola in
EV.

### File delle modifiche

Il piccolo file di testo accanto a una foto (`photo.ORF.bz`) che contiene le tue modifiche; in inglese
si chiama *sidecar*. Il RAW non viene mai scritto. Vedi
[Il file delle modifiche](../file-formats/sidecar.md).

### File RAW

I conteggi del sensore come li ha salvati la fotocamera, con quello che la fotocamera ne dice. Non è
ancora una foto. Quelli che Bayerz legge sono in
[File supportati](../file-formats/supported-files.md).

### Filtro di Bayer

Lo schema di filtri rossi, verdi e blu sopra il sensore di una fotocamera, un colore per pixel. Vedi
[Dal sensore alla foto](sensor-to-picture.md).

### Grigio medio

Il grigio di un cartoncino grigio, che riflette il 18 % della luce. È il punto di riferimento per
l'esposizione e per AgX.

### Istantanea

Un momento salvato della cronologia, a cui tornare. Vedi
[Cronologia e istantanee](../editing/history.md).

### Istanza

Una copia di un modulo nelle tue modifiche. Bilanciamento del bianco ed esposizione possono averne
diverse, ognuna con i suoi valori e la sua maschera. La prima è quella della foto e c'è sempre.

### Lineare

Numeri che crescono insieme alla luce: il doppio della luce, il doppio del numero. Sono lineari i
conteggi del sensore e la luce su cui lavora Bayerz.

### Luminosità

Quanto appare chiaro un colore, dal nero (0) al bianco (100). La usano le maschere.

## Da M a R

### Maschera

Una mappa di dove agisce un'istanza, pixel per pixel, da per niente a del tutto. Vedi
[Maschere](../editing/masks.md).

### Modulo

Un passo della pipeline che puoi vedere e regolare nella barra laterale: esposizione, bilanciamento
del bianco, AgX… Vedi [Come funzionano i moduli](../modules/overview.md).

### Pipeline

La catena fissa di passi dai conteggi del sensore alla foto finita. Vedi [La pipeline](pipeline.md).

### Rec. 2020

Uno spazio colore ampio, usato dentro Bayerz per la luce della scena, con posto per quasi tutti i
colori che una fotocamera registra.

## Da S a Z

### Scene-referred

Numeri che descrivono la luce della scena, senza un limite superiore. Bayerz lavora così fino ad AgX.
Vedi [La luce della scena](scene-referred.md).

### Sfumatura

Con quanta morbidezza una maschera svanisce ai bordi, e quanto da vicino segue i contorni nella foto.

### sRGB

Lo spazio colore di quasi tutti gli schermi e del web. Bayerz mostra ogni foto in sRGB, e in sRGB la
scrive, a meno che tu non scelga un altro profilo.

### Tonalità

Quale colore è un colore: rosso, giallo, verde, blu… Si mostra su un cerchio, da 0° a 360°.

### Tone mapping

Far entrare una gamma ampia di luce in quella più stretta di uno schermo. Lo fa AgX.

### Variante

Una seconda (o terza…) versione delle modifiche della stessa foto, nello stesso file. Vedi
[Varianti](../editing/variants.md).
