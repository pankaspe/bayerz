# Filtro graduato

Scurisce un lato della foto con un passaggio graduale, come un filtro ND graduato davanti
all'obiettivo. L'uso tipico è abbassare un cielo chiaro senza toccare il paesaggio.

**Nella camera oscura:** una regolazione (Effetti) · lo strumento **G** della barra sotto la foto · **Chiave** `graduated_density` · ripetibile · si aggiunge anche con «+ Aggiungi una regolazione con maschera»

## Cosa fa

Un filtro a densità neutra graduato è un vetro scuro in alto e trasparente in basso. Davanti
all'obiettivo, permette alla fotocamera di registrare il dettaglio sia in un cielo chiaro sia nella
terra più scura sotto. Questo modulo fa la stessa cosa dopo lo scatto. Abbassa di un certo numero di
stop la luce da un lato di una linea, lascia com'è l'altro lato, e sfuma tra i due in una fascia
intorno alla linea.

Lavora sulla luce della scena, prima che [AgX](agx.md) formi l'immagine. Come con il filtro vero, il
cielo si scurisce prima che i toni vengano distribuiti, e ad AgX resta più spazio per il paesaggio.
Con una densità positiva, invece, schiarisce.

## Sulla foto

Premi **G**, o il pulsante del filtro graduato nella barra sotto la foto (dopo l'ingrandimento). La
prima volta che lo fai su una foto, viene aggiunto e aperto un nuovo livello che la copre tutta.
Dopo, G ti riporta all'ultimo livello aggiunto, e **Maiusc+G** (o Maiusc e il pulsante) ne aggiunge
un altro.

Mentre lo strumento è attivo, sulla foto vedi la sua guida:

- la **linea** continua, con una maniglia piena al centro. Trascina l'una o l'altra per spostarla;
- la **maniglia rotonda** lungo la linea serve a ruotarla. Con **Maiusc** ruota a passi di 15°,
  passando anche per l'orizzontale;
- le due linee tratteggiate sono i **bordi** della fascia. Trascinane una per renderla più larga
  (più morbida) o più stretta (più netta).

Una **striscia** in basso sulla foto mostra il nome del livello, la Densità, la Durezza e **Fatto**.
Quando premi Fatto (o Invio, o Esc) lo strumento si chiude e il livello resta, con tutto quello che
hai impostato. Per rivedere la guida, apri il livello nella barra laterale.

Ogni trascinamento è una voce della cronologia («Linea spostata»), e basta un `Ctrl+Z` per
annullarlo. Quando la foto è ingrandita, puoi ancora spostarla trascinando in qualsiasi altro punto.

## Quando usarlo

- **Un cielo chiaro sopra un paesaggio più scuro.** È l'uso classico: uno o due stop di densità, con
  la linea sull'orizzonte.
- **Un orizzonte inclinato o un pendio.** Ruota la linea per seguirlo.
- **Una luce che cala da un lato.** Usa una densità positiva sul lato più scuro.
- **Più filtri insieme.** Puoi aggiungerne un secondo di lato, o un terzo con una maschera, come
  spiegato più sotto.

## Controlli

| Controllo | Intervallo | Predefinito | Cosa fa |
| --- | --- | --- | --- |
| Densità (`density`) | da −6 a 6 EV | −1 EV | Gli stop sul lato scuro: −1 ne dimezza la luce, come un filtro ND da uno stop; con valori positivi schiarisce. |
| Durezza (`hardness`) | da 0 a 100 % | 50 % | Quanto è netto il passaggio dal lato trasparente a quello scuro: con 0 sfuma su quasi tutta la foto, con 100 è un bordo netto. |
| Centro in orizzontale (`x`), avanzato | da −50 a 150 % | 50 % | Il centro della linea, in orizzontale dal bordo sinistro della foto. |
| Centro in verticale (`y`), avanzato | da −50 a 150 % | 50 % | Il centro della linea, in verticale dal bordo superiore della foto. |
| Angolo (`angle`), avanzato | da −180° a 180° | 0° | L'angolo della linea, in senso orario dall'orizzontale; a 0 il lato scuro è sopra. |

La fascia, da nessun effetto all'effetto pieno, è (100 % − durezza) × 0,6 del lato lungo della foto,
quindi il 30 % con il 50 % predefinito. Puoi mettere il centro fuori dalla foto, in modo che dentro
ci sia solo il bordo della fascia.

## Con una maschera

Un filtro graduato parte sempre da tutta la foto, sia che lo aggiunga con lo strumento sia con **+
Aggiungi una regolazione con maschera**. Puoi restringerlo dal suo pannello della maschera, come
qualsiasi altro livello. Per esempio, un intervallo di Luminosità può escludere una montagna che
supera l'orizzonte, così la cima non si scurisce insieme al cielo. Vedi
[Maschere](../editing/masks.md).

## Come funziona

Per ogni pixel il modulo calcola a che punto della fascia si trova, da 0 sul bordo trasparente a 1
su quello scuro, con un inizio e una fine morbidi (uno smoothstep). Poi moltiplica rosso, verde e
blu per 2 elevato a densità × quel valore, quindi cambia la luce e non il colore. La linea è
posizionata sulla foto intera, perciò la vedi nello stesso punto anche in una vista ingrandita o in
un'anteprima più piccola.

La scheda grafica e il processore danno la stessa immagine. Su una foto da 20 megapixel il modulo
aggiunge circa 5 ms sulla scheda grafica (una RX 6650 XT) e qualche decina di millisecondi sul
processore.

## Il suo posto nella pipeline

Dopo le [esposizioni](exposure.md) e prima di [Contrasto locale](local-contrast.md), [Equalizzatore
colore](colour-equalizer.md) e [Color grading](colour-grading.md), che leggono la luce come la
lascia questo modulo. Lavora sulla luce della scena, prima di [AgX](agx.md). Vedi [La
pipeline](../how-it-works/pipeline.md).

## Dalla riga di comando

```console
bayerz edit photo.ORF set graduated_density:sky.density=-1.5 graduated_density:sky.y=40
bayerz edit photo.ORF set graduated_density:sky.angle=-4 graduated_density:sky.hardness=70
bayerz render photo.ORF -o out.jpg --set graduated_density:sky.density=-2
```
