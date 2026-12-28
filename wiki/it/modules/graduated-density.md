# Filtro graduato

Scurisce un lato della foto, sfumando attraverso una linea, come un filtro ND graduato davanti all'obiettivo: un cielo chiaro abbassato verso la terra, senza toccare la terra.

**Nella camera oscura:** una regolazione (Effetti) · lo strumento **G** della barra sotto la foto · **Chiave** `graduated_density` · ripetibile · si aggiunge anche con «+ Aggiungi una regolazione con maschera»

## Che cosa fa

Un filtro a densità neutra graduato è un pezzo di vetro, scuro in alto e trasparente in basso. Tenuto davanti all'obiettivo, permette alla fotocamera di conservare nello stesso scatto il dettaglio in un cielo chiaro e nella terra più scura sotto. Questo modulo fa lo stesso alla foto dopo: la luce da un lato di una linea viene abbassata di un certo
numero di stop, quella dall'altro lato resta com'è, e una fascia intorno alla linea sfuma da una all'altra.

Lavora sulla luce della scena, prima che [AgX](agx.md) formi l'immagine. È quindi come il filtro vero: la luce del cielo viene abbassata prima che i toni siano distribuiti, e AgX ha poi più spazio per la terra. Una densità positiva invece schiarisce.

## Sulla foto

Premi **G**, o il pulsante del filtro graduato nella barra sotto la foto (dopo l'ingrandimento). La prima volta su una foto, un nuovo livello viene aggiunto su tutta la foto e aperto; dopo, G torna all'ultimo livello aggiunto. **Maiusc+G** (o Maiusc e il pulsante) ne aggiunge un altro.

Mentre lo strumento è attivo, la foto mostra la sua guida:

- la **linea**, continua, con una maniglia piena al centro: trascina la linea o la maniglia per spostarla;
- una **maniglia rotonda** lungo la linea: trascinala per girare la linea. Con **Maiusc** gira a passi di 15°, compresa la posizione in piano;
- i due **bordi** della fascia, tratteggiati: trascinane uno per rendere la fascia più larga (più morbida) o più stretta (più dura).

Una **striscia** in basso sopra la foto contiene il nome del livello, la sua Densità e la sua Durezza, e **Fatto**. Fatto (o Invio, o Esc) mette via lo strumento: il livello resta, con tutto ciò che hai impostato. Aprire il livello nella barra laterale mostra di nuovo la guida.

Ogni trascinamento è una voce della cronologia («Linea spostata»), tolta da un solo `Ctrl+Z`. Altrove, un trascinamento sulla foto continua a spostarla, quando è ingrandita.

## Quando usarlo

- **Un cielo chiaro sopra una terra più scura**: l'uso classico, uno stop o due di densità, la linea sull'orizzonte.
- **Un orizzonte inclinato o un pendio**: gira la linea per seguirlo.
- **Luce che cala da un lato**: una densità positiva sul lato più scuro.
- **Più di uno**: un secondo da un lato, un terzo con una maschera (qui sotto).

## Controlli

| Controllo | Intervallo | Predefinito | Che cosa fa |
| --- | --- | --- | --- |
| Densità (`density`) | da −6 a 6 EV | −1 EV | Gli stop dal lato denso: −1 dimezza la sua luce, come un filtro ND da uno stop; positiva schiarisce. |
| Durezza (`hardness`) | da 0 a 100 % | 50 % | Quanto è netto il passaggio dal trasparente al denso: 0 sfuma su quasi tutta la foto, 100 è un bordo netto. |
| Centro in orizzontale (`x`), avanzato | da −50 a 150 % | 50 % | Il centro della linea, in orizzontale dal bordo sinistro della foto. |
| Centro in verticale (`y`), avanzato | da −50 a 150 % | 50 % | Il centro della linea, in verticale dal bordo superiore della foto. |
| Angolo (`angle`), avanzato | da −180° a 180° | 0° | L'angolo della linea, in senso orario dall'orizzontale; a 0 il lato denso è sopra. |

La fascia da nessun effetto a effetto pieno è (100 % − durezza) × 0,6 del lato lungo della foto: 30 % con il 50 % predefinito. Il centro può stare fuori dalla foto, così ci entra solo il bordo della fascia.

## Con una maschera

Un filtro graduato aggiunto dallo strumento o da **+ Aggiungi una regolazione con maschera** parte su tutta la foto. Il suo pannello della maschera lo restringe come quello di ogni altro livello: un intervallo di Luminosità lo tiene lontano da una montagna che sale sopra l'orizzonte, così la cima non si scurisce insieme al cielo. Vedi
[Maschere](../editing/masks.md).

## Come funziona

Per ogni pixel il modulo legge quanto è avanti nella fascia, da 0 sul bordo trasparente a 1 su quello denso, con un passaggio morbido alle due estremità (uno smoothstep), e moltiplica allo stesso modo il suo rosso, verde e blu per 2 elevato a densità × quella parte. Il colore resta lo stesso; cambia solo la luce. La linea è collocata sulla foto
intera, quindi una vista ingrandita o un'anteprima più piccola la mostra nello stesso punto. La scheda grafica e il processore danno la stessa immagine; su una foto da 20 megapixel aggiunge circa 5 ms sulla scheda grafica (una RX 6650 XT) e qualche decina di millisecondi sul processore.

## Il suo posto nella pipeline

Dopo le [esposizioni](exposure.md), prima di [Contrasto locale](local-contrast.md), [Equalizzatore colore](colour-equalizer.md) e [Color grading](colour-grading.md), che leggono la luce che lui lascia. Prima di [AgX](agx.md), sulla luce della scena. Vedi [La pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF set graduated_density:sky.density=-1.5 graduated_density:sky.y=40
bayerz edit photo.ORF set graduated_density:sky.angle=-4 graduated_density:sky.hardness=70
bayerz render photo.ORF -o out.jpg --set graduated_density:sky.density=-2
```
