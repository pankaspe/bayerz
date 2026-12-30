# Equalizzatore colore

Cambia separatamente la tonalità, la saturazione e la luminosità di ogni colore. Puoi rendere più
profondo un cielo azzurro, smorzare i verdi o scaldare la pelle senza toccare il resto.

**Nella camera oscura:** una regolazione (Colore) · **Chiave** `colour_equalizer` · ripetibile · si aggiunge con «+ Aggiungi una regolazione con maschera»

## Cosa fa

Il modulo ha tre curve che percorrono il cerchio dei colori, dal rosso al giallo, al verde, al
ciano, al blu e al magenta, fino a tornare al rosso:

- **Tonalità** sposta un colore verso quello vicino, per esempio un cielo ciano verso il blu, o un
  prato giallastro verso il verde.
- **Saturazione** rende un colore più intenso o più spento. A −100 % diventa grigio.
- **Luminosità** rende un colore più chiaro o più scuro, in stop, senza cambiare il colore in sé.

Ogni curva è piatta finché non ci metti dei **nodi**. Un nodo agisce su un colore e sfuma lungo la
sua **ampiezza**: uno stretto tocca una sola sfumatura di blu, uno largo tutti i blu e un po' di
ciano. Puoi metterne fino a sei su ogni curva, dove vuoi.

I grigi sono protetti automaticamente. La neve, le nuvole, un muro bianco e il rumore in un cielo
grigio restano come sono qualunque cosa facciano le curve, e non c'è una soglia da impostare.

## Quando usarlo

- **Cieli**: abbassa un nodo sul blu in Luminosità per rendere il cielo più profondo, senza la
  fascia irregolare che può lasciare un polarizzatore. In Tonalità puoi spostare leggermente il
  ciano verso il blu.
- **Fogliame**: usa Saturazione e Tonalità per smorzare il giallo-verde acido delle foglie in
  primavera.
- **Pelle**: rendi gli arancioni un po' più chiari e meno rossi.
- **Un solo colore in risalto**: abbassa la saturazione di tutti gli altri.
- **Con una maschera**: aggiungi un secondo equalizzatore che agisca solo sul cielo, o solo sul
  soggetto.

## Il grafico

Il grafico mostra le tre curve sopra i colori: **Tonalità tratteggiata, Saturazione punteggiata,
Luminosità continua**. Con i pulsanti Tonalità / Saturazione / Luminosità, sopra il grafico, scegli
quale modificare. Quella scelta è ben visibile e puoi muoverne i nodi, mentre le altre due sono
tenui. La barra sotto il grafico mostra i colori, e la linea al centro indica «nessun cambiamento».

- **Fai clic** in un punto qualsiasi del grafico per aggiungere un nodo, e tieni premuto se vuoi
  trascinarlo subito.
- **Trascina un nodo** di lato per cambiarne il colore, in su o in giù per cambiarne il valore.
  Tieni premuto **Maiusc** per i passi fini.
- **Gira la rotella** (o usa due dita sul trackpad) sopra un nodo per allargarlo o stringerlo, di 5°
  alla volta (15° con Maiusc).
- **Fai doppio clic** su un nodo per eliminarlo.

La riga sotto il grafico descrive il nodo scelto, con il colore, la tonalità in gradi, l'ampiezza e,
a destra, il valore, come in «Blu · 250° · ampiezza 90°  −0,35 EV». La zona in cui agisce è
ombreggiata sul grafico.

Ogni trascinamento, e ogni giro di rotella, è una voce della cronologia («Curve»), e basta un
`Ctrl+Z` per annullarlo.

## Regola sulla foto

Con **Regola sulla foto** lavori direttamente sull'immagine. Quando il pulsante è illuminato:

1. Premi su un colore nella foto. L'equalizzatore lo legge in una piccola zona intorno al puntatore,
   così come arriva a questo modulo, e lo indica sul grafico con una linea tratteggiata.
2. Senza rilasciare, trascina **in su** per alzare la curva scelta in quel colore, o **in giù** per
   abbassarla. Se vicino a quel colore c'è già un nodo si muove quello, altrimenti ne viene aggiunto
   uno.

Premi su un altro colore per regolare quello. Se premi su un grigio, un messaggio ti avvisa che i
grigi non cambiano. Per smettere fai di nuovo clic sul pulsante o premi **Esc**; succede da sé anche
quando chiudi l'equalizzatore.

## Stili

Il menu **Stile**, in alto, imposta tutti i nodi insieme e ti dà un punto di partenza da regolare a
occhio. Sceglierne uno è una sola voce della cronologia, e quando muovi un nodo il menu diventa
**Personalizzato**. **Nessuno** elimina tutti i nodi.

| Stile | Cosa fa |
| --- | --- |
| Cielo più profondo | Blu più scuro (−0,35 EV) e un po' più intenso, ciano spostato verso il blu. |
| Fogliame naturale | Giallo-verde spostato verso il verde, verdi un po' meno saturi e più chiari. |
| Pelle | Arancioni un po' più chiari, meno saturi e leggermente verso il giallo. |
| Autunno | Arancioni e gialli più intensi, gialli e verdi spostati verso l'arancione, verdi più spenti. |
| Smorzato (pellicola) | Tutti i colori meno saturi, soprattutto i verdi e i blu. |

Li abbiamo regolati a occhio su poche foto, e potrebbero cambiare usandoli di più.

## Controlli

Il modo più semplice di regolare l'equalizzatore è il grafico. Nel file delle modifiche e dalla riga
di comando ogni nodo ha tre valori. I sei nodi di una curva partono ognuno dal proprio colore (rosso
25°, giallo 95°, verde 145°, ciano 200°, blu 260°, magenta 330°) con valore 0, e non hanno effetto
finché non ne imposti uno.

| Controllo | Chiave | Intervallo | Predefinito |
| --- | --- | --- | --- |
| Nodo tonalità N (N da 1 a 6) | `hue_N` | da −90 a +90° | 0 |
| Nodo saturazione N | `saturation_N` | da −100 a +100 % | 0 |
| Nodo luminosità N | `brightness_N` | da −2 a +2 EV | 0 |
| Il suo colore | `hue_N_at`, `saturation_N_at`, `brightness_N_at` | da 0 a 360° | il colore proprio del nodo |
| La sua ampiezza | `hue_N_width`, … | da 10 a 180° | 60° |

Le tonalità sono quelle di Oklab, in gradi: 25 rosso, 60 arancione, 95 giallo, 145 verde, 200 ciano,
260 blu, 300 viola, 330 magenta. Dove i nodi si sovrappongono i valori si sommano (entro ±90° di
tonalità, da −100 a +200 % di saturazione, ±4 EV).

## Con una maschera

Scegli **+ Aggiungi una regolazione con maschera** → **Equalizzatore colore**, poi da dove parte la
maschera: **Tutta la foto** per applicarlo ovunque, oppure Ombre, Toni medi, Alte luci, Cielo. La
maschera legge la foto con tutte le esposizioni già applicate. Vedi [Maschere](../editing/masks.md).

## Come funziona

Ogni pixel viene letto in **Oklab**, lo spazio colore percettivo di Björn Ottosson, come una
luminosità, una croma (quanto è colorato) e una tonalità, che è un angolo sul cerchio. Il valore
delle tre curve a quella tonalità viene da una tabella con una voce per grado, preparata una volta
per ogni sviluppo:

- la curva della tonalità ruota il colore del pixel di quei gradi;
- quella della saturazione ne scala la croma;
- quella della luminosità ne moltiplica la luce per 2 elevato agli stop, come un'esposizione, quindi
  il colore in sé non cambia.

Un nodo è una gobba morbida (un coseno rialzato), con l'effetto massimo sul suo colore e nullo a
metà ampiezza da entrambi i lati. Per proteggere i grigi, l'effetto è nullo sotto una piccola croma
e diventa completo poco sopra. Per ultime si applicano la maschera e l'opacità.

L'equalizzatore lavora sulla luce della scena, prima che AgX formi l'immagine, quindi quello che
schiarisci qui viene poi accompagnato gradualmente verso il bianco. La scheda grafica e il
processore usano la stessa tabella e lo stesso codice per ogni pixel, e coincidono entro un livello
su 8 bit. Per una foto da 20 MP serve circa un millisecondo sulla scheda grafica e circa 0,1 s sul
processore.

## Il suo posto nella pipeline

Dopo le [esposizioni](exposure.md) e il [Contrasto locale](local-contrast.md), così la sua maschera
e Regola sulla foto vedono la foto già schiarita come l'hai voluta, e prima del [Color
grading](colour-grading.md) e di [AgX](agx.md).

## Dalla riga di comando

```console
$ bayerz edit photo.ORF set colour_equalizer:sky.brightness_5=-0.35
$ bayerz edit photo.ORF set colour_equalizer:sky.saturation_5=20 colour_equalizer:sky.saturation_5_width=90
$ bayerz edit photo.ORF set colour_equalizer:leaves.hue_2=8 colour_equalizer:leaves.hue_2_at=110
$ bayerz render photo.ORF -o out.jpg --set colour_equalizer:a.saturation_4=-40
```

`bayerz modules --schema` elenca tutte le chiavi con i loro intervalli.
