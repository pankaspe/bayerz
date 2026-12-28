# Equalizzatore colore

Cambia la tonalità, la saturazione e la luminosità di ogni colore per conto suo: un cielo azzurro più profondo, verdi più calmi, una pelle più calda, senza toccare il resto.

**Nella camera oscura:** una regolazione (Colore) · **Chiave** `colour_equalizer` · ripetibile · si aggiunge con «+ Aggiungi una regolazione con maschera»

## Che cosa fa

Tre curve corrono lungo il cerchio dei colori, dal rosso al giallo, al verde, al ciano, al blu e al magenta, fino di nuovo al rosso:

- **Tonalità** gira un colore verso il suo vicino: un cielo ciano verso il blu, un prato giallo-verde verso il verde.
- **Saturazione** rende un colore più forte o più debole: −100 % lo rende grigio.
- **Luminosità** rende un colore più chiaro o più scuro, in stop, lasciandolo lo stesso colore.

Ogni curva è piatta finché non ci metti dei **nodi**. Un nodo agisce su un colore e svanisce lungo la sua **ampiezza**: un nodo stretto tocca una sola sfumatura di blu, uno largo tutti i blu e un po' di ciano. Fino a sei nodi su ogni curva, messi dove vuoi.

I grigi vengono lasciati stare da soli: la neve, le nuvole, un muro bianco e il rumore in un cielo grigio tengono il loro colore qualunque cosa dicano le curve. Non c'è nessuna soglia da impostare.

## Quando usarlo

- **Cieli**: un nodo sul blu in Luminosità, tirato giù, rende il cielo più profondo senza la fascia irregolare di un polarizzatore; in Tonalità, il ciano girato appena verso il blu.
- **Fogliame**: il giallo-verde acido delle foglie di primavera reso più calmo, in Saturazione e Tonalità.
- **Pelle**: arancioni un po' più chiari e meno rossi.
- **Un solo colore che risalta**: la saturazione di tutti gli altri abbassata.
- **Attraverso una maschera**: un secondo equalizzatore solo sul cielo, o solo sul soggetto.

## Il grafico

Il grafico mostra le tre curve sopra i colori: **Tonalità tratteggiata, Saturazione punteggiata, Luminosità continua**. Tonalità / Saturazione / Luminosità, sopra, sceglie la curva che modifichi: è disegnata forte, le altre due tenui, e solo i suoi nodi si possono prendere. La barra
sotto il grafico mostra i colori; la linea al centro è «nessun cambiamento».

- **Fai clic** in un punto qualsiasi del grafico: lì compare un nodo. Tieni premuto e trascina.
- **Trascina un nodo** di lato per cambiare il suo colore, in su o in giù per cambiare il suo valore. Tieni **Maiusc** per passi fini.
- **La rotella** (o due dita su un trackpad) sopra un nodo lo allarga o lo stringe, 5° a passo (Maiusc: 15°).
- **Doppio clic** su un nodo per toglierlo.

La riga sotto il grafico descrive il nodo scelto: il suo colore, la tonalità in gradi, l'ampiezza, e a destra il suo valore, come in «Blu · 250° · ampiezza 90°  −0,35 EV». La zona in cui agisce il nodo scelto è ombreggiata sul grafico.

Ogni trascinamento, e ogni gesto della rotella, è una voce della cronologia («Curve»), tolta da un solo `Ctrl+Z`.

## Regola sulla foto

**Regola sulla foto** ti fa lavorare sulla foto stessa. Quando è illuminato:

1. Premi su un colore nella foto: l'equalizzatore legge quel colore (come gli arriva, in una piccola zona intorno al puntatore) e lo segna sul grafico con una linea tratteggiata.
2. Senza lasciare, trascina **in su** per alzare la curva scelta in quel colore, **in giù** per abbassarla. Se c'è già un nodo vicino a quel colore è lui che si muove; altrimenti ne nasce uno lì.

Premi su un altro colore per regolare quello. Fai clic di nuovo sul pulsante, o premi **Esc**, per smettere. Se premi su un grigio te lo dice: i grigi non vengono cambiati. Smette da solo quando l'equalizzatore viene chiuso.

## Stili

**Stile**, in alto, imposta tutti i nodi in un colpo: un punto di partenza da regolare a occhio. È una sola voce della cronologia; appena un nodo si sposta, il menu dice **Personalizzato**. **Nessuno** toglie tutti i nodi.

| Stile | Che cosa fa |
| --- | --- |
| Cielo più profondo | Blu più scuro (−0,35 EV) e un po' più forte, ciano girato verso il blu. |
| Fogliame naturale | Giallo-verde girato verso il verde, verdi un po' meno saturi e più chiari. |
| Pelle | Arancioni un po' più chiari, meno saturi, appena verso il giallo. |
| Autunno | Arancioni e gialli più forti, gialli e verdi girati verso l'arancione, verdi più deboli. |
| Smorzato (pellicola) | Tutti i colori meno saturi, i verdi e i blu più degli altri. |

Sono stati impostati a occhio su poche foto e potrebbero cambiare con l'uso.

## Controlli

Il modo di impostarlo è il grafico. Nel file delle modifiche e dalla riga di comando ogni nodo è fatto di tre valori; i sei nodi di una curva aspettano ognuno sul suo colore (rosso 25°, giallo 95°, verde 145°, ciano 200°, blu 260°, magenta 330°) con valore 0, senza fare niente, finché
non ne imposti uno.

| Controllo | Chiave | Intervallo | Predefinito |
| --- | --- | --- | --- |
| Nodo tonalità N (N da 1 a 6) | `hue_N` | da −90 a +90° | 0 |
| Nodo saturazione N | `saturation_N` | da −100 a +100 % | 0 |
| Nodo luminosità N | `brightness_N` | da −2 a +2 EV | 0 |
| Il suo colore | `hue_N_at`, `saturation_N_at`, `brightness_N_at` | da 0 a 360° | il colore proprio del nodo |
| La sua ampiezza | `hue_N_width`, … | da 10 a 180° | 60° |

Le tonalità sono quelle di Oklab, in gradi: 25 rosso, 60 arancione, 95 giallo, 145 verde, 200 ciano, 260 blu, 300 viola, 330 magenta. Dove i nodi si sovrappongono i loro valori si sommano (entro ±90° di tonalità, da −100 a +200 % di saturazione, ±4 EV).

## Con una maschera

**+ Aggiungi una regolazione con maschera** → **Equalizzatore colore** → da dove parte la sua maschera: **Tutta la foto** per agire ovunque, oppure Ombre, Toni medi, Alte luci, Cielo. La sua maschera legge la foto con tutte le esposizioni già applicate. Vedi
[Maschere](../editing/masks.md).

## Come funziona

Ogni pixel viene letto in **Oklab** (lo spazio colore percettivo di Björn Ottosson): la sua luminosità, la sua croma (quanto è colorato) e la sua tonalità, un angolo sul cerchio. Le tre curve sono lette a quella tonalità da una tabella con una voce per grado, preparata una volta per
sviluppo:

- la curva della tonalità gira il colore del pixel sul cerchio di quei gradi;
- quella della saturazione scala la sua croma;
- quella della luminosità moltiplica la sua luce per 2 elevato agli stop, come un'esposizione, così il colore resta lo stesso colore.

Un nodo è una gobba morbida (un coseno rialzato), piena sul suo colore e nulla a metà ampiezza da entrambi i lati. Quanto ne prende un pixel va da niente, sotto una croma piccola, a tutto, poco più su: è così che i grigi vengono risparmiati. Poi lo pesano la maschera e l'opacità.

Lavora sulla luce della scena, prima che AgX formi l'immagine, così AgX accompagna dolcemente al bianco ciò che l'equalizzatore ha schiarito. La stessa tabella e lo stesso codice per i pixel lavorano sulla scheda grafica e sul processore; i due coincidono entro un livello su 8 bit. Sulla scheda grafica costa
circa un millisecondo per una foto da 20 MP, sul processore circa 0,1 s.

## Il suo posto nella pipeline

Dopo le [esposizioni](exposure.md) e il [Contrasto locale](local-contrast.md) (così la sua maschera, e Regola sulla foto, leggono la foto schiarita come l'hai schiarita tu), prima del [Color grading](colour-grading.md) e di [AgX](agx.md).

## Dalla riga di comando

```console
$ bayerz edit photo.ORF set colour_equalizer:sky.brightness_5=-0.35
$ bayerz edit photo.ORF set colour_equalizer:sky.saturation_5=20 colour_equalizer:sky.saturation_5_width=90
$ bayerz edit photo.ORF set colour_equalizer:leaves.hue_2=8 colour_equalizer:leaves.hue_2_at=110
$ bayerz render photo.ORF -o out.jpg --set colour_equalizer:a.saturation_4=-40
```

`bayerz modules --schema` elenca tutte le chiavi con i loro intervalli.
