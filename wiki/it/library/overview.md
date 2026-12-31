# La Libreria

Il posto in cui ritrovi le tue foto: com'è organizzata la Libreria, cosa mostra e con quali tasti ci
si muove.

La Libreria è la prima scheda, ed è lì che ritrovi le tue foto. Lavora su un **indice** delle tue
cartelle, quindi non copia e non importa nulla: i file restano dove sono e Bayerz non li sposta né
li rinomina di sua iniziativa. Se invece vuoi rinominare, copiare, spostare o eliminare tu delle
foto, puoi farlo da qui, come in un gestore dei file ([Lavorare con i file](files.md)).

![La Libreria: in alto la barra dei filtri con stelle, modalità della fotocamera, fotocamera, obiettivo, giorno, ISO e un piccolo grafico delle focali; sotto, otto foto di montagna in colonne su un grigio medio, alcune con le stelle, una con il contorno arancione; a destra le cartelle, e in basso il grafico, le stelle e i dati di scatto della foto scelta.](../../images/screens/library.webp "La Libreria con i filtri aperti.")

## La barra laterale

Nella barra laterale scegli cosa mostra la Libreria. Si trova a destra, a meno che tu non l'abbia
spostata a sinistra nelle [Impostazioni](../darkroom/settings.md#the-settings). In cima ci sono
sempre **Tutte le foto** ([ordinate per data](timeline.md)) e **Segnate**, cioè le foto che hai
[segnato](ratings.md#marked-photos) per riprenderle più tardi. Sotto trovi tre schede:

- **Cartelle** mostra ad albero le tue [cartelle](folders.md#folders) e quelle che contengono. Per
  aggiungerne una c'è **Aggiungi cartella…**, in fondo.
- **Per data** elenca gli anni, ognuno con il numero delle sue foto. Fai clic su un anno per vederne
  i mesi, e su un mese per portarlo in cima alla griglia.
- **Gallerie** raccoglie le tue [gallerie](galleries.md) e i filtri che hai salvato. Con **Nuova
  galleria** ne crei un'altra.

Dalla griglia puoi [trascinare le foto](grid.md#dragging-photos) su una cartella o su una galleria.

Ogni riga ha un'icona, un nome e un numero di foto; quella che stai guardando ha il nome in
grassetto e una barra arancione a sinistra. Sotto l'elenco c'è la **foto scelta**, con il nome, una
**(i)** che apre [tutte le informazioni](info.md), l'istogramma della miniatura, cinque grandi
stelle da cliccare e il segno (**Segna** / **Segnata**). Seguono fotocamera e obiettivo,
l'esposizione e le gallerie di cui la foto fa parte. Per nascondere la barra o farla tornare usa il
pulsante a destra della riga sopra la griglia, oppure `Ctrl+B`.

I RAW in un formato che Bayerz non sa ancora leggere (3FR, X3F…) compaiono nella griglia come una
scheda grigia, con il tipo di file e la scritta **non ancora supportato**. Aprine uno per vedere [cosa
manca](../darkroom/opening-photos.md#a-camera-not-supported-yet) e segnalarlo. Puoi rinominarli,
copiarli, spostarli e metterli nel Cestino come gli altri file, ma non valutarli, segnarli,
esportarli o confrontarli, e la striscia delle foto li salta. La barra sotto la griglia dice quanti
ce ne sono nella cartella, e se ci fermi sopra il puntatore vedi di che tipo sono. **Tutte le
foto**, **Per data** e i numeri accanto alle cartelle contano solo i file che Bayerz legge.

## Le immagini che non sono RAW

I file JPEG, PNG, TIFF e WebP, che vengano dalla fotocamera o da un'esportazione, stanno nella
griglia insieme ai RAW. Li riconosci dalla striscia celeste sul bordo sinistro e dall'etichetta
(**JPG**, **PNG**, **TIF**, **WEBP**), che i RAW non hanno. Con un doppio clic o con `Invio` ne vedi
uno in grande [nel visualizzatore](../viewer/viewing.md). Sono immagini già finite, quindi non si
aprono nella camera oscura, non si esportano e non compaiono nella striscia delle foto. Per il resto
si comportano come i RAW: stelle, segni, gallerie, confronto (anche con un RAW), rinominare,
copiare, spostare e Cestino. Nei [filtri](filters.md), **Tipo** mostra solo i RAW, solo i JPG o solo
gli altri.

Bayerz ne legge i colori con il profilo incluso nel file. Alcune fotocamere, come le OM System e le
Olympus, si limitano ad annotare che l'immagine è in Adobe RGB, e Bayerz ne tiene conto; se non c'è
nemmeno questa nota, considera i colori sRGB. Non legge invece le immagini in CMYK ([l'elenco dei
file supportati](../file-formats/supported-files.md)).

### Un RAW e il suo JPEG

Un RAW e il JPEG dello stesso scatto valgono come **una foto sola**. Nella griglia vedi il RAW, con
un'etichetta scura **+JPG** in basso a destra. Bayerz li abbina quando un RAW e un JPEG hanno lo
stesso nome nella stessa cartella (`P1010001.ORF` e `P1010001.JPG`) e sono stati scattati a non più
di due secondi l'uno dall'altro. Il nome da solo non basta, perché prima o poi il contatore della
fotocamera ricomincia da capo. In una cartella appena aperta puoi vederli separati per un attimo,
finché Bayerz non ha letto gli orari. Se uno dei due file non dice quando è stato scattato restano
due foto, e quello che fai a una non tocca l'altra.

Stelle e modifiche appartengono al RAW, e quando lo rinomini, copi, sposti o elimini, il [JPEG lo
segue](files.md). Il nome del JPEG è scritto in [Info](info.md). Se esporti un JPEG accanto al suo
RAW con lo stesso nome, Bayerz lo scambia per quello della fotocamera: per vederli entrambi,
esportalo in un'altra cartella o con un altro nome.

## La tastiera

La Libreria si può usare tutta senza mouse:

| Tasto | Cosa fa |
|---|---|
| `←` `→` `↑` `↓` | Passa alla foto o alla cartella accanto, sopra o sotto; la griglia segue. |
| `Inizio` `Fine` | Va alla prima o all'ultima. |
| `Pag Su` `Pag Giù` | Sale o scende di una schermata, nella stessa colonna (nelle righe, alla foto più vicina in orizzontale). |
| `Maiusc` + questi | Seleziona dall'ultima foto cliccata a quella raggiunta (con `Ctrl+Maiusc` aggiunge alla selezione). |
| `Ctrl` + questi | Si sposta senza selezionare; `Ctrl+Spazio` seleziona o deseleziona la foto raggiunta. |
| `Ctrl+A` | Seleziona tutto. |
| `Esc` | Annulla la selezione. |
| `Spazio` | Mostra in grande la foto scelta, sopra la griglia; con due o più foto selezionate, [le confronta](../viewer/comparing.md). Premilo di nuovo per tornare indietro. `Esc` chiude prima le informazioni, poi la foto. |
| `Invio` | Apre la foto scelta in una scheda (un'immagine finita nel visualizzatore), o entra nella cartella scelta; se le foto selezionate sono più di una, le apre tutte. |
| `Backspace` | Torna alla cartella superiore. |
| `1` … `5` | Dà da 1 a 5 stelle alle foto selezionate. |
| `0` | Toglie la valutazione. |
| `X` | Scarta le foto, o annulla lo scarto. |
| `T` | Apre il riquadro con i [tag](ratings.md#tags) delle foto selezionate. |
| `S` | Apre o chiude la [serie](ratings.md#series) della foto scelta. |
| `M` | [Segna](ratings.md#marked-photos) le foto selezionate, o toglie il segno. |
| `B` | Mette le foto selezionate nell'ultima [galleria](galleries.md) usata (la prima volta ti chiede il nome di una nuova). |
| `F2` | Rinomina la foto o la cartella scelta. |
| `Ctrl+Maiusc+N` | Crea una cartella dentro quella mostrata. |
| `Canc` | Sposta nel Cestino le foto selezionate, o la cartella scelta; in una galleria, le toglie da lì (i file restano). |
| `Maiusc+Canc` | Elimina definitivamente le foto selezionate, dopo averti chiesto conferma. |
| `Menu` o `Maiusc+F10` | Apre il menu della selezione, come un clic destro. |
