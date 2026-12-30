# Glossario

Le parole usate in queste pagine, spiegate in modo semplice e in ordine alfabetico. Ognuna è un
titolo, così un lettore di schermo può passare dall'una all'altra e le altre pagine possono
rimandare direttamente alla voce giusta.

## Da A a D

### AgX

Il modulo che forma l'immagine alla fine della [pipeline](pipeline.md), adattando la luce della
scena a quello che uno schermo può mostrare. Il nome viene dagli alogenuri d'argento, la parte
sensibile alla luce della pellicola (Ag è l'argento, X un alogeno). Vedi [AgX](../modules/agx.md).

### Alte luci

Le parti più luminose di una foto, e anche il nome del modulo che ricostruisce quelle bruciate. Vedi
[Alte luci](../modules/highlights.md).

### Bilanciamento del bianco

La regolazione che toglie alla foto la dominante della luce, in modo che una camicia bianca resti
bianca sia a lume di candela sia nell'ombra azzurra. Vedi [Bilanciamento del
bianco](../modules/white-balance.md).

### Clipping, bruciato

Quello che succede alla luce oltre il massimo. In un sensore capita quando un pixel è saturo, in uno
schermo quando si arriva al bianco più luminoso. Le zone bruciate perdono il dettaglio.

### Croma

Quanto è intenso un colore, dal grigio (nessun colore) alle tinte più vivaci. La usano le maschere.

### Demosaicizzazione

Il passaggio che stima, per ogni pixel, i due colori che il suo filtro non ha lasciato passare. Vedi
[Demosaicizzazione](../modules/demosaic.md).

### Display-referred

Si dice dei numeri che descrivono la luminosità su uno schermo, da 0 % a 100 %, in contrapposizione
a scene-referred.

## Da E a L

### EV, stop

L'unità con cui i fotografi misurano la luce. +1 EV (uno stop) è il doppio della luce, −1 EV la
metà. L'esposizione si regola in EV.

### File delle modifiche

Il piccolo file di testo accanto a una foto (`photo.ORF.bz`) che contiene le tue modifiche; in
inglese si chiama *sidecar*. Il RAW non viene mai toccato. Vedi [Il file delle
modifiche](../file-formats/sidecar.md).

### File RAW

I dati misurati dal sensore, così come li ha salvati la fotocamera, insieme alle informazioni sullo
scatto. Non è ancora un'immagine. I formati che Bayerz legge sono in [File
supportati](../file-formats/supported-files.md).

### Filtro di Bayer

Lo schema di filtri rossi, verdi e blu sopra il sensore di una fotocamera, uno per pixel. Vedi [Dal
sensore alla foto](sensor-to-picture.md).

### Grigio medio

Il grigio del classico cartoncino, che riflette il 18 % della luce. Esposizione e AgX lo usano come
punto di riferimento.

### Istantanea

Un momento della cronologia che hai salvato per poterci tornare. Vedi [Cronologia e
istantanee](../editing/history.md).

### Istanza

Una copia di un modulo nelle tue modifiche. Bilanciamento del bianco ed esposizione possono averne
più di una, ognuna con i suoi valori e la sua maschera. La prima vale per tutta la foto e c'è
sempre.

### Lineare

Si dice dei numeri che crescono in proporzione alla luce: se la luce raddoppia, raddoppiano anche
loro. Sono lineari sia i dati del sensore sia la luce su cui lavora Bayerz.

### Luminosità

Quanto appare chiaro un colore, dal nero (0) al bianco (100). La usano le maschere.

## Da M a R

### Maschera

Una mappa che dice quanto agisce un'istanza su ogni pixel, da per nulla a completamente. Vedi
[Maschere](../editing/masks.md).

### Modulo

Un passaggio della pipeline che puoi vedere e regolare nella barra laterale, come esposizione,
bilanciamento del bianco o AgX. Vedi [Come funzionano i moduli](../modules/overview.md).

### Pipeline

La catena fissa di passaggi che porta dai dati del sensore alla foto finita. Vedi [La
pipeline](pipeline.md).

### Rec. 2020

Uno spazio colore ampio, che Bayerz usa internamente per la luce della scena. C'è posto per quasi
tutti i colori che una fotocamera registra.

## Da S a Z

### Scene-referred

Si dice dei numeri che descrivono la luce della scena, senza un limite massimo. Bayerz lavora così
fino ad AgX. Vedi [La luce della scena](scene-referred.md).

### Sfumatura

Quanto gradualmente una maschera svanisce ai bordi, e quanto segue da vicino i contorni della foto.

### sRGB

Lo spazio colore di quasi tutti gli schermi e del web. Bayerz mostra ogni foto in sRGB, e in sRGB la
esporta, a meno che tu non scelga un altro profilo.

### Tonalità

Quello che di solito indichiamo con il nome di un colore: rosso, giallo, verde, blu… Si rappresenta
su un cerchio, da 0° a 360°.

### Tone mapping

L'adattamento di una gamma ampia di luce a quella più stretta di uno schermo. In Bayerz se ne occupa
AgX.

### Variante

Una seconda (o terza…) versione delle modifiche della stessa foto, conservata nello stesso file.
Vedi [Varianti](../editing/variants.md).
