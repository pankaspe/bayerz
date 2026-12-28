# Maschere

Far agire una regolazione su una parte della foto: in base a luminosità, colore o saturazione, o con una forma.

> [!NOTE]
> Gli intervalli di luminosità, tonalità e croma e le forme (gradiente, ellisse, tracciato) si impostano tutti nella camera oscura (qui sotto). Le maschere
> stanno nelle istanze che aggiungi (bilanciamento del bianco, esposizione, filtro graduato, vignetta, contrasto locale, equalizzatore colore, bianco e nero, color
> grading, nitidezza): l'istanza propria di un modulo non ne prende mai una. Per agire su una parte della foto, aggiungi un'istanza.

Una maschera dice dove agisce un'istanza, pixel per pixel, da per niente a del tutto. La costruisci con degli intervalli, li combini, e ammorbidisci il risultato.

## Nella camera oscura

**+ Aggiungi una regolazione con maschera**, in fondo alla barra laterale, aggiunge una regolazione: scegli il modulo (Esposizione, Bilanciamento del bianco, Filtro
graduato, Vignetta, Contrasto locale, Equalizzatore colore, Bianco e nero, Color grading o Nitidezza), poi da dove parte la sua maschera: **Tutta la foto** (la
maschera bianca, non resta fuori niente), oppure **Ombre**, **Toni medi**, **Alte luci**, **Cielo** (l'azzurro con un po' di colore, non la neve). Il nuovo livello sta
in REGOLAZIONI, in alto, applicato per ultimo (vedi [La barra dei moduli](../darkroom/sidebar.md)), e il suo **pannello della maschera** si apre accanto alla barra
laterale. Dai gli stop al livello nella barra laterale, e la forma alla maschera nel pannello.

### Il pannello della maschera

Il pannello sta tra la foto e la barra laterale e sposta la foto di lato; in una finestra stretta (quando alla foto resterebbero meno di 520 px) si appoggia invece sul
bordo della foto. In alto dice di chi è la maschera («Maschera di Esposizione · Cielo»), con ↺ che riporta la maschera con cui è nato il livello e × (o **Esc**) per
chiuderlo. Il corpo di un livello tiene i suoi cursori e una riga sulla sua maschera, **Maschera · Cielo · 2 livelli** (o *propria di questo livello*, *tutta la foto*): un
clic ci apre sopra il pannello, un altro lo chiude; lo stesso fa un clic sulla miniatura della maschera nella riga del livello. Con un modulo aperto alla volta, il pannello
segue il livello che apri (e si chiude su uno senza maschera).

- **FORME**, dove sulla foto: **+ Gradiente**, **+ Ellisse** e **+ Tracciato** (o **G**, **E** e **P** mentre il pannello è aperto) ne disegnano una e posano la sua guida sulla
  foto. Ogni forma **aggiunge** a quelle sopra di lei o **sottrae** (il selettore sulla sua riga, o sulla barra sotto la foto); × o **Canc** la toglie. Senza forme la maschera
  è tutta la foto.
- **INTERVALLO**, quali toni: tre barre, **Luminosità**, **Tonalità** e **Croma**, ognuna dipinta con ciò che legge. La maschera agisce dove tutte e tre sono d'accordo; ciò che
  una barra lascia fuori è velato. Delle sue quattro maniglie le due interne (piene) segnano dove l'effetto è pieno, le due esterne (vuote) dove è svanito. Trascina una maniglia,
  o il centro per spostare l'intervallo; Maiusc trascina con precisione; un doppio clic prende tutta la scala. **Inverti** agisce fuori dall'intervallo. La barra della tonalità
  si richiude su se stessa: un intervallo di rossi può attraversare 0°.
- **Preleva dalla foto**: fai clic o trascina su ciò che la maschera deve prendere; la sua luminosità, tonalità e croma impostano i tre intervalli, letti come questa istanza legge
  la foto (dopo ciò che viene prima di lei). Esc rinuncia.
- **Opacità** e, sotto **Rifinisci**, segui i bordi (`feather`), sfocatura e contrasto.
- **Salva come maschera con nome**: scrivi un nome, Invio. Qualunque altro livello può poi **partire da** lei (il menu **Parti da**) e restringerla con i suoi intervalli.

La maschera è **le forme, poi i toni al loro interno**: un gradiente sul cielo incrociato con un intervallo di luminosità scurisce il cielo chiaro e lascia stare una montagna che
ci entra.

### Disegnare le forme sulla foto

Mentre il pannello della maschera è aperto, la barra sotto la foto diventa la sua: il suo nome («Maschera · cielo»), il gradiente, l'ellisse e il tracciato, e **+ Aggiungi / −
Sottrai** per la forma che stai modificando e le prossime. Un clic sulla riga di una forma, o sul suo anello sopra la foto, la modifica; Invio, Esc o **Fatto** la mettono via (resta
nella maschera).

- **Gradiente**: effetto pieno da un lato della sua linea, niente dall'altro, sfumando nella fascia tra le linee tratteggiate. Trascina la linea o il suo centro per spostarlo, la
  maniglia rotonda per girarlo (Maiusc: a passi di 15°), una linea tratteggiata per allargare o stringere la sfumatura.
- **Ellisse**: effetto pieno all'interno, che sfuma tutto intorno. La curva continua è dove l'effetto è a metà, quella tratteggiata interna dove è pieno, quella esterna dove finisce.
  Trascina il centro per spostarla, una maniglia quadrata per allungare un solo lato, l'anello più in là per girarla, la curva continua per ridimensionarla, una curva tratteggiata
  per cambiare la sfumatura.
- **Tracciato**: effetto pieno dentro una linea chiusa che disegni, che sfuma intorno secondo la sua **Sfumatura** (sulla striscia, in percento del lato lungo della foto; 2 % per
  cominciare). Disegnalo in uno dei due modi, come ti viene meglio:
  - **a mano libera** (un lazo, naturale con una penna): premi e disegna intorno a ciò che vuoi, poi lascia; la linea diventa pochi punti morbidi che la seguono (le svolte brusche
    restano angoli);
  - **punto per punto** (una penna): fai clic per un angolo, premi e trascina per un punto morbido di cui tiri le maniglie (Alt: solo la maniglia che tiri, per un cambio netto di
    direzione); fai clic sul primo punto, doppio clic, **Chiudi** o Invio per chiuderlo. Backspace toglie l'ultimo punto, Esc o **Annulla** rinuncia.

  Una volta chiuso: trascina al suo interno (o la sua linea) per spostarlo tutto, un punto per spostare quello, le maniglie del punto scelto per dare forma alle sue curve (Alt: una sola).
  Un doppio clic su un punto lo rende morbido o ad angolo; sulla linea, ci mette un nuovo punto. Canc toglie il punto scelto (ne restano almeno tre), altrimenti la forma. Un tracciato
  contiene 64 punti.

La maschera si vede in giallo mentre trascini una forma. Ogni trascinamento è un passo della cronologia. Le forme stanno sulla foto intera: un ritaglio o una rotazione le sposta con lei.
Una maschera contiene al massimo 8 forme. Una maschera le cui forme vengono dopo gli intervalli (fatta dalla riga di comando) è mostrata invece come una nota.

La maschera si vede sulla foto in giallo (il resto in grigio spento) mentre trascini un intervallo, e ogni volta che **Mostra sulla foto**, in cima al pannello, è attivo, o con **M** per
l'ultima maschera toccata. Chiudere la riga del livello chiude anche il suo pannello e mette via la maschera; anche chiudere solo il pannello la mette via. Un tracciato o una forma ancora
da finire tiene aperto il pannello finché non la finisci o rinunci con Esc. La × nella riga del livello toglie il livello. Ogni modifica è un passo della cronologia.

Una foto modificata prima della 0.11.9 può avere una maschera sulla nitidezza di acquisizione o sulla nitidezza propria del modulo: continua a funzionare, la parte Maschera nel modulo lo
dice, e la sua × toglie la maschera.

### Una maschera con nome nel pannello

Quando la maschera di un livello è una maschera con nome e nient'altro (scelta sotto **Parti da**, senza intervalli o rifiniture suoi), il pannello cambia **la maschera con nome stessa**: il
suo titolo è il nome della maschera, e una riga dice quanti livelli la usano («Usata da 2 livelli: un cambiamento qui li cambia tutti»). L'**Opacità** resta quella del livello. **Rendi propria**
dà a questo livello una copia tutta sua (`sky_2`): la foto resta identica, e da lì in poi i cambiamenti riguardano solo questo livello. Scegliere *i suoi intervalli* o un'altra maschera sotto
**Parti da** fa sì che il livello la lasci.

## La scheda Maschere

La scheda **Maschere** della barra laterale (Moduli · Maschere · Cronologia · Info) elenca le maschere della foto:

- **MASCHERE CON NOME**, ognuna con la sua miniatura, il nome e quanti livelli la usano. Un clic la apre: **USATA DA** elenca i suoi livelli (un clic ci va), poi **Modifica** (il livello
  aperto, con il suo pannello accanto), **Rinomina** (i livelli seguono), **Duplica** (una copia con il prossimo nome libero, ancora usata da nessuno) e × per eliminarla. Una maschera che
  nessun livello usa sparisce subito; una in uso prima chiede, e ognuno dei suoi livelli ne tiene poi una copia propria con un nuovo nome, così la foto non cambia. Ognuna di queste azioni è un
  passo della cronologia.
- **IN UN LIVELLO**: i livelli che hanno una maschera propria, in grigio; un clic apre il livello con il suo pannello.

```console
bayerz edit photo.ORF mask exposure:sky add luminance 60 70 100 100 intersect hue 200 220 270 290 feather 20
```

## Intervalli

Un intervallo è un canale e quattro numeri, `P0 P1 P2 P3`: nessun effetto fino a P0, che cresce fino a pieno in P1, pieno fino a P2, e svanisce del tutto in P3. Aggiungi `invert` dopo i numeri per
prendere invece tutto il resto.

| Opzione | Che cosa fa |
| --- | --- |
| `luminance` | Quanto è chiaro il pixel nell'immagine finita: 0 nero, circa 53 un grigio medio, 66 uno stop più chiaro, 16 tre stop più scuro, 100 bianco. Ombre: `luminance 0 0 25 35`. Alte luci: `luminance 65 75 100 100`. |
| `red, green, blue` | Ogni canale sulla stessa scala della luminosità. |
| `hue` | In gradi: rosso circa 30, giallo 110, verde 140, ciano 195, blu 265, magenta 330. Oltre 360 per girare intorno: `hue 340 350 400 410` va dal magenta al rosso. I grigi non hanno tonalità e restano fuori. |
| `chroma` | Quanto è saturo, da 0 a 100. Un colore sotto 6 conta come grigio. |

## Forme

Una parte può essere anche una forma disegnata sulla foto. Le posizioni sono frazioni della foto dritta, 0 0 il suo angolo in alto a sinistra e 1 1 quello in basso a destra; le dimensioni sono frazioni del
suo lato lungo, così un cerchio resta rotondo. Le forme restano nello stesso punto comunque fosse tenuta la fotocamera, e anche in un'anteprima o in un ritaglio.

| Opzione | Che cosa fa |
| --- | --- |
| `gradient X1 Y1 X2 Y2` | Nessun effetto nel primo punto, pieno nel secondo e oltre, con un passaggio graduale in mezzo: un filtro graduato. `gradient 0.5 0.6 0.5 0.2` copre la parte alta della foto, sfumando verso il centro. |
| `ellipse X Y RX RY` | Pieno all'interno, sfuma tutto intorno. `angle A` la gira in senso orario di A gradi; `soft S` stabilisce fin dove sfuma, S volte i suoi raggi (0.5 se non lo indichi, 0 per un bordo netto). |
| `path X Y X Y X Y ...` | Pieno dentro la linea chiusa che passa per tre o più punti (dall'ultimo si torna al primo), sfuma tutto intorno. Dopo un punto, `in DX DY` e `out DX DY` danno le sue maniglie come distanze da lui, così la linea arriva e riparte curva (senza: un angolo). `soft S` dopo i punti stabilisce fin dove sfuma, S del lato lungo (0.02 se non lo indichi, 0 per un bordo netto). Dove la linea incrocia se stessa, ogni anello è dentro. Al massimo 256 punti. |

```console
bayerz edit photo.ORF mask exposure:sky add gradient 0.5 0.6 0.5 0.2
bayerz edit photo.ORF set exposure:sky.ev=-1
bayerz edit photo.ORF mask exposure:face add ellipse 0.45 0.35 0.08 0.11 angle -10 soft 0.8
bayerz edit photo.ORF set exposure:face.ev=0.5
bayerz edit photo.ORF mask exposure:rock add path 0.2 0.6 0.45 0.4 out 0.1 0 0.8 0.65 0.5 0.9 soft 0.03
```

Le forme si combinano con gli intervalli come qualunque altra parte: `add gradient 0.5 0.6 0.5 0.2 intersect luminance 50 60 100 100` scurisce solo il cielo chiaro e lascia stare una montagna che ci entra.

## Combinare

Ogni parte comincia con un'operazione. `add` la unisce alla maschera (una o l'altra), `intersect` tiene solo ciò che hanno in comune, `subtract` la toglie. Una maschera la cui prima parte è `intersect` o `subtract`
parte da tutta l'immagine, quindi `subtract luminance 0 0 25 35` da sola significa «tutto tranne le ombre». Nessuna parte: tutta l'immagine.

## Rifinire

| Opzione | Che cosa fa |
| --- | --- |
| `feather R` | Bordi che seguono quelli dell'immagine, su R pixel (da 0 a 500). Da 10 a 40 evitano che una tonalità o un intervallo stretto sembrino punteggiati. |
| `blur R` | Una semplice sfocatura morbida della maschera, su R pixel (da 0 a 500). |
| `contrast C` | Da -1 (più piatta) a 1 (più decisa): spinge la maschera verso tutto o niente. |
| `opacity O` | Da 0 a 1: quanto dell'effetto, al massimo. |

Si applicano in quest'ordine. I raggi sono in pixel della foto a dimensione piena, quindi un'anteprima appare come l'esportazione.

## Maschere con nome

Una maschera che ti serve più di una volta riceve un nome. Legge la foto prima di qualunque esposizione, quindi è la stessa zona ovunque la usi, anche dopo che altre istanze hanno schiarito l'immagine.

```console
bayerz edit photo.ORF named-mask sky add luminance 60 70 100 100 intersect hue 200 220 270 290
bayerz edit photo.ORF mask exposure:sky add mask sky feather 20
bayerz edit photo.ORF mask exposure:land subtract mask sky
```

`bayerz edit photo.ORF remove named-mask:sky` la elimina, quando nessuna istanza la usa. `delete-mask sky` la elimina anche se è in uso, e chi la usava ne riceve prima una copia propria (`sky_2`, `sky_3`…, la
foto non cambia); `rename-mask sky cielo` la rinomina (chi la usa segue); `detach exposure:land sky` dà a un'istanza una copia propria al suo posto.

```console
bayerz edit photo.ORF rename-mask sky cielo
bayerz edit photo.ORF detach exposure:land cielo
bayerz edit photo.ORF delete-mask cielo
```

## Vedere che cosa hai

`bayerz get photo.ORF` scrive ogni maschera con le stesse parole che hai usato tu. Una maschera si può anche dare come un solo argomento tra virgolette: `mask exposure:sky "add luminance 60 70 100 100"`.

> [!WARNING]
> Un grande cambiamento su un intervallo stretto può rovesciare i toni (il più chiaro dell'intervallo finisce più scuro dei suoi vicini): allarga l'intervallo, o ammorbidiscilo con `feather`.
