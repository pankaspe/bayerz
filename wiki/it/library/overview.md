# La Libreria

Dove trovi le tue foto: un indice delle tue cartelle, mai una copia, con la sua barra laterale e i suoi tasti.

La Libreria è la prima scheda: è lì che trovi le tue foto. Ne tiene un **indice**, mai una copia: i file
restano dove sono, e Bayerz non sposta né rinomina mai niente da solo. Da qui puoi rinominare, copiare,
spostare ed eliminare le foto, come in un gestore file ([Lavorare con i file](files.md)).

![La Libreria: in alto la barra dei filtri con stelle, modalità della fotocamera, fotocamera, obiettivo, giorno, ISO e un piccolo grafico delle focali; sotto, otto foto di montagna in colonne su un grigio medio, alcune con le stelle, una con il contorno arancione; a destra le cartelle, e in basso il grafico, le stelle e i dati di scatto della foto scelta.](../../images/screens/library.webp "La Libreria con i filtri aperti.")

## La barra laterale

La barra laterale, a destra se le [Impostazioni](../darkroom/settings.md#the-settings) non dicono a sinistra,
è dove scegli che cosa mostra la Libreria. In cima, sempre visibili, **Tutte le foto** ([per data](timeline.md))
e **Segnate**, le foto che hai [segnato](ratings.md#marked-photos) per tornarci. Sotto, tre schede:

- **Cartelle**: le tue [cartelle](folders.md#folders) e quelle al loro interno, come un albero; **Aggiungi
  cartella…**, in fondo, ne aggiunge una.
- **Per data**: gli anni, ognuno con quante foto contiene; un clic su un anno lo apre sui suoi mesi, e uno su
  un mese lo porta in cima alla griglia.
- **Gallerie**: le tue [gallerie](galleries.md) e i filtri che hai salvato; **Nuova galleria** ne crea una.

Le foto si possono [trascinare](grid.md#dragging-photos) dalla griglia su una cartella o una galleria.

Ogni riga ha un'icona, un nome e un conto; quella mostrata ha una barra arancione a sinistra e il nome in
grassetto. Sotto l'elenco, la **foto scelta**: il suo nome e una **(i)** per [sapere tutto di lei](info.md),
l'istogramma della sua miniatura, cinque grandi stelle da cliccare, il suo segno (**Segna** / **Segnata**),
fotocamera e obiettivo su una riga ed esposizione su quella dopo, e le gallerie in cui si trova. La barra
laterale si nasconde e si mostra con il pulsante a destra della riga sopra la griglia, o con `Ctrl+B`.

I file RAW di un formato che Bayerz non legge ancora (3FR, X3F…) sono nella griglia come una scheda grigia con
il loro tipo e **non ancora letto**. Aprine uno per vedere [che cosa manca](../darkroom/opening-photos.md#a-camera-not-supported-yet)
e segnalarlo. Si possono rinominare, copiare, spostare e mettere nel Cestino come gli altri, ma non valutare,
segnare, esportare o confrontare, e la striscia delle foto li salta. La barra sotto la griglia dice quanti ce
ne sono nella cartella; fermaci sopra il puntatore per vedere di che tipo. **Tutte le foto**, **Per data** e i
numeri accanto alle cartelle contano solo i file che Bayerz legge.

## Le immagini che non sono RAW

I file JPEG, PNG, TIFF e WebP, quelli della fotocamera o quelli che hai esportato, sono nella griglia accanto ai RAW. Li distinguono una
striscia celeste sul bordo sinistro e un'etichetta (**JPG**, **PNG**, **TIF**, **WEBP**); un RAW non ha né l'una né l'altra. Un doppio clic o `Invio` ne mostra
uno in grande [nel visualizzatore](../viewer/viewing.md): è un'immagine finita, quindi non c'è niente da sviluppare, non
ha una scheda nella camera oscura, non si esporta e non compare nella striscia delle foto. Tutto il resto funziona come per
un RAW: stelle, segni, gallerie, confronto (anche con un RAW), rinominare, copiare, spostare, il Cestino, e i
[filtri](filters.md), dove **Tipo** mostra solo i RAW, solo i JPG o solo gli altri.

I colori si leggono con il profilo incluso nel file, o come Adobe RGB quando la fotocamera si limita a segnarlo, come fanno
OM System e Olympus; senza né l'uno né l'altro si prendono come sRGB. Le immagini in CMYK non si leggono
([quali file si leggono](../file-formats/supported-files.md)).

### Un RAW e il suo JPEG

Un RAW e il JPEG dello stesso scatto sono **una foto sola**: la griglia mostra il RAW, con un'etichetta scura **+JPG** in basso a
destra, e conta i due una volta. Sono una coppia quando hanno lo stesso nome nella stessa cartella (`P1010001.ORF` e
`P1010001.JPG`), un RAW e un JPEG; se le ore in cui sono stati scattati distano più di due secondi, restano due foto.
[Info](info.md) dice il nome del JPEG. Stelle e modifiche sono quelle del RAW; quando lo rinomini, copi, sposti o elimini, il
[JPEG lo segue](files.md). Anche un JPEG che hai esportato accanto al RAW con lo stesso nome viene preso per il suo: esporta in
un'altra cartella, o con un altro nome, per vederli entrambi.

## La tastiera

La Libreria si può usare senza il mouse:

| Tasto | Che cosa fa |
|---|---|
| `←` `→` `↑` `↓` | Sceglie la foto o la cartella accanto, sopra o sotto; la griglia segue. |
| `Inizio` `Fine` | La prima o l'ultima. |
| `Pag Su` `Pag Giù` | Una schermata su o giù, nella stessa colonna (nelle righe, la più vicina in orizzontale). |
| `Maiusc` + questi | Seleziona dall'ultima cliccata a quella raggiunta (`Ctrl+Maiusc` aggiunge alla selezione). |
| `Ctrl` + questi | Si sposta senza selezionare; `Ctrl+Spazio` seleziona o deseleziona quella raggiunta. |
| `Ctrl+A` | Seleziona tutto. |
| `Esc` | Non seleziona niente. |
| `Spazio` | Mostra la foto scelta in grande sopra la griglia; con due o più selezionate, [le confronta](../viewer/comparing.md). Un altro `Spazio` torna indietro; `Esc` chiude prima le sue informazioni, poi torna indietro. |
| `Invio` | Apre la foto scelta in una scheda (un'immagine finita nel visualizzatore), o entra nella cartella scelta; con più foto selezionate, le apre tutte. |
| `Backspace` | La cartella superiore. |
| `1` … `5` | Dà alle foto selezionate da 1 a 5 stelle. |
| `0` | Toglie la valutazione. |
| `X` | Le scarta, o toglie lo scarto. |
| `S` | Apre o chiude la [serie](ratings.md#series) della foto scelta. |
| `M` | [Segna](ratings.md#marked-photos) le foto selezionate, o toglie il segno. |
| `B` | Mette le foto selezionate nell'ultima [galleria](galleries.md) usata (la prima volta, ne chiede il nome). |
| `F2` | Rinomina la foto o la cartella scelta. |
| `Ctrl+Maiusc+N` | Crea una cartella dentro quella mostrata. |
| `Canc` | Sposta nel Cestino le foto selezionate, o la cartella scelta; in una galleria, le toglie da lì (i file restano). |
| `Maiusc+Canc` | Elimina definitivamente le foto selezionate (prima chiede). |
| `Menu` o `Maiusc+F10` | Il menu della selezione, come un clic destro. |
