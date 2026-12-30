# Maschere

Applica una regolazione solo a una parte della foto, scelta per luminosità, colore o saturazione,
oppure con una forma.

> [!NOTE]
> Le maschere appartengono alle istanze che aggiungi (bilanciamento del bianco, esposizione, filtro
> graduato, vignetta, contrasto locale, equalizzatore colore, bianco e nero, color grading,
> nitidezza). L'istanza propria di un modulo non ne ha mai una, quindi per lavorare su una parte
> della foto ne aggiungi un'altra. Nella camera oscura puoi impostare gli intervalli di luminosità,
> tonalità e croma, e disegnare le forme (gradiente, ellisse, tracciato).

Una maschera stabilisce, per ogni pixel, quanto agisce un'istanza, da per nulla a completamente. La
costruisci con intervalli e forme, li combini e ammorbidisci il risultato.

## Nella camera oscura

**+ Aggiungi una regolazione con maschera**, in fondo alla barra laterale, aggiunge una regolazione.
Prima scegli il modulo (Esposizione, Bilanciamento del bianco, Filtro graduato, Vignetta, Contrasto
locale, Equalizzatore colore, Bianco e nero, Color grading o Nitidezza), poi da dove parte la
maschera: **Tutta la foto** (non resta fuori nulla), **Ombre**, **Toni medi**, **Alte luci** o
**Cielo** (l'azzurro con un po' di colore, che lascia fuori la neve).

Il nuovo livello va in cima a REGOLAZIONI, dove sta l'ultimo applicato (vedi [La barra dei
moduli](../darkroom/sidebar.md)), e accanto alla barra laterale si apre il suo **pannello della
maschera**. La regolazione si imposta nella barra laterale, la maschera nel pannello.

### Il pannello della maschera

Il pannello sta tra la foto e la barra laterale, e sposta la foto di lato. Se la finestra è stretta
e alla foto resterebbero meno di 520 px, copre invece il bordo della foto. In alto leggi a chi
appartiene la maschera («Maschera di Esposizione · Cielo»), con ↺ per tornare alla maschera con cui
è nato il livello e × (o **Esc**) per chiudere il pannello.

Nella barra laterale, il livello aperto mostra i suoi cursori e una riga sulla maschera, **Maschera
· Cielo · 2 livelli** (o *propria di questo livello*, *tutta la foto*). Fai clic su quella riga, o
sulla miniatura della maschera nella riga del livello, per aprire e chiudere il pannello. Se tieni
aperto un modulo alla volta, il pannello segue il livello che apri, e si chiude se quel livello non
ha una maschera.

- **FORME** stabilisce in che punto della foto agisce la maschera. **+ Gradiente**, **+ Ellisse** e
  **+ Tracciato** (o **G**, **E** e **P** mentre il pannello è aperto) ne disegnano una e ne
  mostrano la guida sulla foto. Ogni forma **aggiunge** a quelle sopra di lei o **sottrae**; lo
  cambi con il selettore sulla sua riga, o sulla barra sotto la foto. Per eliminarla usa × o
  **Canc**. Senza forme, la maschera è tutta la foto.
- **INTERVALLO** stabilisce su quali toni agisce. Ci sono tre barre, **Luminosità**, **Tonalità** e
  **Croma**, ognuna con i colori dei valori che legge, e la maschera agisce dove tutte e tre sono
  d'accordo. La parte esclusa da una barra è velata. Ogni barra ha quattro maniglie: tra le due
  interne (piene) l'effetto è completo, alle due esterne (vuote) è svanito. Trascina una maniglia
  per spostarla, o il centro per spostare tutto l'intervallo; tieni Maiusc per trascinare con più
  precisione, e fai doppio clic per prendere tutta la scala. **Inverti** fa agire la maschera fuori
  dall'intervallo. La barra della tonalità è circolare, quindi un intervallo di rossi può
  attraversare 0°.
- **Preleva dalla foto** ricava i tre intervalli dalla foto. Fai clic o trascina su quello che la
  maschera deve prendere, e Bayerz ne legge luminosità, tonalità e croma come li vede questa
  istanza, dopo tutto quello che viene prima di lei. Con Esc rinunci.
- **Opacità** viene dopo, e sotto **Rifinisci** trovi segui i bordi (`feather`), sfocatura e
  contrasto.
- **Salva come maschera con nome** la conserva per altri livelli. Scrivi un nome e premi Invio.
  Qualsiasi altro livello può poi **partire da** quella maschera (nel menu **Parti da**) e
  restringerla con i suoi intervalli.

La maschera prende **prima le forme, poi i toni al loro interno**. Per esempio, un gradiente sul
cielo combinato con un intervallo di luminosità scurisce il cielo chiaro senza toccare una montagna
che vi si staglia.

### Disegnare le forme sulla foto

Mentre il pannello è aperto, la barra sotto la foto è dedicata alla maschera. Ne mostra il nome
(«Maschera · cielo»), gli strumenti gradiente, ellisse e tracciato, e **+ Aggiungi / − Sottrai**,
che vale per la forma che stai modificando e per le successive. Per modificare una forma fai clic
sulla sua riga, o sul suo anello nella foto. Con Invio, Esc o **Fatto** finisci di modificarla, e la
forma resta nella maschera.

- **Gradiente**: l'effetto è completo da un lato della linea e assente dall'altro, e sfuma nella
  fascia tra le linee tratteggiate. Trascina la linea o il suo centro per spostarlo, la maniglia
  rotonda per ruotarlo (a passi di 15° con Maiusc), o una linea tratteggiata per allargare o
  stringere la sfumatura.
- **Ellisse**: l'effetto è completo all'interno e sfuma tutto intorno. La curva continua indica dove
  è a metà, quella tratteggiata interna dove è completo, quella esterna dove finisce. Trascina il
  centro per spostarla, una maniglia quadrata per allungare un lato, l'anello più esterno per
  ruotarla, la curva continua per ridimensionarla, o una curva tratteggiata per cambiare la
  sfumatura.
- **Tracciato**: l'effetto è completo dentro una linea chiusa che disegni tu, e sfuma intorno
  secondo la sua **Sfumatura** (sulla striscia, in percentuale del lato lungo della foto, all'inizio
  2 %). Puoi disegnarlo in due modi:
  - **a mano libera**, come un lazo, che viene naturale con una penna grafica. Premi, disegna
    intorno a quello che ti interessa e rilascia. La linea diventa una serie di pochi punti morbidi
    che la seguono, e le svolte brusche restano angoli;
  - **punto per punto**, come con lo strumento penna. Fai clic per un angolo, o premi e trascina per
    un punto morbido di cui tiri le maniglie (con Alt muovi solo quella che stai tirando, per un
    cambio netto di direzione). Per chiudere il tracciato fai clic sul primo punto, fai doppio clic,
    o premi **Chiudi** o Invio. Backspace elimina l'ultimo punto, con Esc o **Annulla** rinunci.

  Quando il tracciato è chiuso, trascina al suo interno o lungo la linea per spostarlo tutto, un
  punto per spostare solo quello, e le maniglie del punto scelto per modellarne le curve (con Alt,
  una alla volta). Fai doppio clic su un punto per passare da morbido ad angolo e viceversa, o sulla
  linea per aggiungerne uno. Canc elimina il punto scelto, purché ne restino tre, altrimenti
  l'intera forma. Un tracciato può avere fino a 64 punti.

Mentre trascini una forma, la maschera si vede in giallo, e ogni trascinamento è una voce della
cronologia. Le forme sono posizionate sulla foto intera, quindi un ritaglio o una rotazione le
sposta insieme alla foto. Una maschera può avere fino a 8 forme. Se le sue forme vengono dopo gli
intervalli, cosa possibile solo dalla riga di comando, al loro posto vedi una nota.

La maschera compare sulla foto in giallo, con il resto in un grigio spento, mentre trascini un
intervallo. Puoi tenerla visibile con **Mostra sulla foto** in cima al pannello, o premere **M** per
mostrare l'ultima che hai toccato. Quando chiudi la riga del livello o il pannello, la maschera
viene nascosta. Se stai ancora disegnando un tracciato o una forma, il pannello resta aperto finché
non finisci o rinunci con Esc. Per eliminare il livello usa la × nella sua riga. Ogni modifica è una
voce della cronologia.

In una foto modificata prima della 0.11.9, la nitidezza di acquisizione o la nitidezza propria del
modulo possono avere una maschera. Funziona ancora; lo segnala la parte Maschera del modulo, e con
la sua × la elimini.

### Una maschera con nome nel pannello

Quando un livello usa una maschera con nome così com'è (scelta sotto **Parti da**, senza intervalli
o rifiniture propri), il pannello modifica **la maschera con nome stessa**. Il titolo è il nome
della maschera, e una riga ti ricorda quanti livelli la usano («Usata da 2 livelli: un cambiamento
qui li cambia tutti»). Solo l'**Opacità** appartiene al livello. **Rendi propria** dà al livello una
sua copia (`sky_2`): la foto resta identica, e da quel momento le modifiche riguardano solo questo
livello. Puoi lasciare la maschera con nome anche scegliendo *i suoi intervalli* o un'altra maschera
sotto **Parti da**.

## La scheda Maschere

La scheda **Maschere** della barra laterale (Moduli · Maschere · Cronologia · Info) elenca tutte le
maschere della foto:

- **MASCHERE CON NOME**, ognuna con la sua miniatura, il nome e quanti livelli la usano. Fai clic su
  una per aprirla. **USATA DA** ne elenca i livelli, e con un clic ne raggiungi uno. Sotto ci sono
  **Modifica** (apre il livello con il suo pannello), **Rinomina** (i livelli si aggiornano),
  **Duplica** (crea una copia con il prossimo nome libero, non ancora usata da nessun livello) e ×
  per eliminarla. Una maschera che nessun livello usa viene eliminata subito. Se è in uso, Bayerz
  prima chiede, poi dà a ogni livello una copia propria con un nuovo nome, così la foto non cambia.
  Ognuna di queste azioni è una voce della cronologia.
- **IN UN LIVELLO**, in grigio, i livelli che hanno una maschera propria. Fai clic su uno per
  aprirlo con il suo pannello.

```console
bayerz edit photo.ORF mask exposure:sky add luminance 60 70 100 100 intersect hue 200 220 270 290 feather 20
```

## Intervalli

Un intervallo è un canale seguito da quattro numeri, `P0 P1 P2 P3`. L'effetto è nullo fino a P0,
cresce fino a essere completo in P1, resta completo fino a P2 e svanisce in P3. Aggiungi `invert`
dopo i numeri per selezionare tutto il resto.

| Opzione | Cosa fa |
| --- | --- |
| `luminance` | Quanto è chiaro il pixel nell'immagine finita: 0 nero, circa 53 un grigio medio, 66 uno stop più chiaro, 16 tre stop più scuro, 100 bianco. Ombre: `luminance 0 0 25 35`. Alte luci: `luminance 65 75 100 100`. |
| `red, green, blue` | Ogni canale sulla stessa scala della luminosità. |
| `hue` | In gradi: rosso circa 30, giallo 110, verde 140, ciano 195, blu 265, magenta 330. Si può andare oltre 360 per proseguire dall'altra parte del cerchio: `hue 340 350 400 410` va dal magenta al rosso. I grigi non hanno tonalità e restano fuori. |
| `chroma` | Quanto è saturo, da 0 a 100. Un colore sotto 6 conta come grigio. |

## Forme

Una parte della maschera può essere anche una forma disegnata sulla foto. Le posizioni sono frazioni
della foto raddrizzata, dove 0 0 è l'angolo in alto a sinistra e 1 1 quello in basso a destra. Le
dimensioni sono frazioni del lato lungo, così un cerchio resta rotondo. Le forme restano nello
stesso punto comunque fosse tenuta la fotocamera, e anche in un'anteprima o in un ritaglio.

| Opzione | Cosa fa |
| --- | --- |
| `gradient X1 Y1 X2 Y2` | Nessun effetto nel primo punto, effetto completo nel secondo e oltre, con un passaggio graduale in mezzo, come un filtro graduato. `gradient 0.5 0.6 0.5 0.2` copre la parte alta della foto e sfuma verso il centro. |
| `ellipse X Y RX RY` | Effetto completo all'interno, che sfuma tutto intorno. `angle A` la ruota di A gradi in senso orario; `soft S` stabilisce fin dove sfuma, pari a S volte i suoi raggi (0.5 se non lo indichi, 0 per un bordo netto). |
| `path X Y X Y X Y ...` | Effetto completo dentro la linea chiusa che passa per tre o più punti (dall'ultimo torna al primo), che sfuma tutto intorno. Dopo un punto, `in DX DY` e `out DX DY` ne indicano le maniglie come distanze dal punto, così la linea arriva e riparte in curva (senza, il punto è un angolo). `soft S` dopo i punti stabilisce fin dove sfuma, pari a S volte il lato lungo (0.02 se non lo indichi, 0 per un bordo netto). Se la linea incrocia se stessa, tutti gli anelli contano come interni. Al massimo 256 punti. |

```console
bayerz edit photo.ORF mask exposure:sky add gradient 0.5 0.6 0.5 0.2
bayerz edit photo.ORF set exposure:sky.ev=-1
bayerz edit photo.ORF mask exposure:face add ellipse 0.45 0.35 0.08 0.11 angle -10 soft 0.8
bayerz edit photo.ORF set exposure:face.ev=0.5
bayerz edit photo.ORF mask exposure:rock add path 0.2 0.6 0.45 0.4 out 0.1 0 0.8 0.65 0.5 0.9 soft 0.03
```

Le forme si combinano con gli intervalli come qualsiasi altra parte. Per esempio, `add gradient 0.5
0.6 0.5 0.2 intersect luminance 50 60 100 100` scurisce solo il cielo chiaro e non tocca una
montagna che vi si staglia.

## Combinare

Ogni parte comincia con un'operazione. `add` la unisce alla maschera, `intersect` conserva solo
quello che le due hanno in comune, `subtract` la toglie. Se la prima parte è `intersect` o
`subtract`, la maschera comincia da tutta l'immagine, quindi `subtract luminance 0 0 25 35` da solo
significa «tutto tranne le ombre». Una maschera senza parti è tutta l'immagine.

## Rifinire

| Opzione | Cosa fa |
| --- | --- |
| `feather R` | I bordi della maschera seguono quelli dell'immagine, su R pixel (da 0 a 500). Valori da 10 a 40 evitano che una tonalità o un intervallo stretto diano una maschera punteggiata. |
| `blur R` | Una semplice sfocatura della maschera, su R pixel (da 0 a 500). |
| `contrast C` | Da -1 (più graduale) a 1 (più netta): spinge la maschera verso tutto o niente. |
| `opacity O` | Da 0 a 1: la quantità massima dell'effetto. |

Si applicano in quest'ordine. I raggi sono in pixel della foto a dimensione piena, quindi
un'anteprima appare come l'esportazione.

## Maschere con nome

Se una maschera ti serve più di una volta, dalle un nome. Legge la foto prima di qualsiasi
esposizione, quindi seleziona la stessa zona ovunque la usi, anche dopo che altre istanze hanno
schiarito l'immagine.

```console
bayerz edit photo.ORF named-mask sky add luminance 60 70 100 100 intersect hue 200 220 270 290
bayerz edit photo.ORF mask exposure:sky add mask sky feather 20
bayerz edit photo.ORF mask exposure:land subtract mask sky
```

`bayerz edit photo.ORF remove named-mask:sky` la elimina, se nessuna istanza la usa. `delete-mask
sky` la elimina anche quando è in uso, dopo aver dato a chi la usa una copia propria (`sky_2`,
`sky_3`…), quindi la foto non cambia. `rename-mask sky cielo` la rinomina ovunque sia usata, e
`detach exposure:land sky` dà una copia propria a una sola istanza.

```console
bayerz edit photo.ORF rename-mask sky cielo
bayerz edit photo.ORF detach exposure:land cielo
bayerz edit photo.ORF delete-mask cielo
```

## Vedere le maschere che hai

`bayerz get photo.ORF` scrive ogni maschera con le stesse parole che hai usato per crearla. Puoi
anche passare una maschera come un solo argomento tra virgolette: `mask exposure:sky "add luminance
60 70 100 100"`.

> [!WARNING]
> Un cambiamento forte su un intervallo stretto può invertire i toni, e i più chiari dell'intervallo
> diventano più scuri di quelli vicini. Se succede, allarga l'intervallo o ammorbidiscilo con
> `feather`.
