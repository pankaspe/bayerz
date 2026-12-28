# Cartelle e dischi

Le cartelle che la Libreria conosce, l'indice che ne tiene, e i dischi che vanno e vengono.

## Cartelle

Le cartelle che aggiungi a **Cartelle** sono quelle che la Libreria conosce, con tutte le cartelle al loro
interno: la cartella delle foto sul disco interno, il disco esterno dove tieni l'archivio. La scheda
**Cartelle** le mostra una per una, con una puntina dopo il nome e quante foto RAW contengono.

La scheda è un **albero**: una freccetta davanti a una cartella la apre su quelle al suo interno, ognuna con
il conto delle sue foto (comprese quelle nelle cartelle più in basso; nessun numero quando non ce ne sono).
Le cartelle con foto vengono dall'indice, quindi si possono aprire anche su un disco non collegato, in
grigio. Quando la griglia mostra una cartella, quelle che la contengono si aprono da sole e la sua riga è
illuminata; se una di loro è chiusa, è illuminata la riga visibile che la contiene. **Solo le cartelle
fissate**, sotto l'albero, elenca soltanto le cartelle che hai aggiunto, come elenco breve; la scelta resta
nelle impostazioni.

Con una riga dell'albero scelta (con un clic, o arrivandoci con le frecce), i tasti si muovono nell'albero:
`↑` `↓` la riga sopra o sotto, `Inizio` `Fine` la prima o l'ultima, `→` apre una cartella (e poi ci entra),
`←` la chiude (o va a quella che la contiene), `Invio` la mostra nella griglia.

- **Aggiungere una cartella.** **Aggiungi cartella…**, in fondo alla scheda, ne chiede una. Puoi anche
  andare in una cartella nella griglia (**Apri cartella…**, sopra la griglia, ne mostra una qualsiasi) e
  premere **Aggiungi a Cartelle**. Una cartella dentro una già aggiunta ne fa già parte.
- **Togliere una cartella.** Clic destro nella scheda, **Togli da Cartelle**. Le sue foto escono
  dall'indice; i file non vengono toccati.
- **Mostrare una cartella.** Un clic (non sulla freccetta): la griglia mostra le sue foto.
- **Creare una cartella.** Clic destro su quella che la conterrà, **Nuova cartella…**; oppure, per crearne
  una dentro la cartella mostrata, clic destro nello spazio vuoto della griglia o `Ctrl+Maiusc+N`.
- **Rinominare una cartella.** Clic destro, **Rinomina…** (`F2` su quella scelta nella griglia). Le sue foto
  aperte in schede vengono prima chiuse. Una cartella aggiunta a Cartelle ci resta, con il nuovo nome.
- **Mettere una cartella nel Cestino.** Clic destro, **Sposta nel Cestino** (`Canc` su quella scelta nella
  griglia). Se dentro c'è qualcosa, Bayerz dice che cosa (foto, altri file, cartelle) e prima chiede; va via
  tutto, e si può ripristinare dal Cestino del tuo desktop. Da qui una cartella non viene mai eliminata
  definitivamente, e una aggiunta a Cartelle va prima tolta da Cartelle.

Una cartella con foto in attesa di essere esportate non si può rinominare né mettere nel Cestino finché non
sono finite.

Dalla riga di comando, `bayerz darkroom --place FOLDER` aggiunge una cartella a Cartelle e ci apre sopra la
Libreria.

## L'indice

Quando una cartella viene aggiunta a Cartelle, e ogni volta che Bayerz si avvia, la Libreria legge ciò che
ogni foto RAW dice di sé: quando è stata scattata, fotocamera e obiettivo, ISO, focale, diaframma e tempo, e
le modalità della fotocamera (High Res, Live ND, HDR, focus stacking, bracketing e raffiche). La lettura
avviene in secondo piano, con lo stesso programma isolato che apre le foto, qualche decina alla volta: la
finestra continua a rispondere, e intanto la riga della cartella dice «Leggo 120 di 500».

Legge anche il [file delle modifiche](../file-formats/sidecar.md) di ogni foto: la sua valutazione e se
contiene modifiche, così i [filtri](filters.md) lo sanno senza aprire niente. Vengono riletti solo i file
nuovi e cambiati (un file con la stessa dimensione e la stessa data non viene aperto); se è cambiato solo il
file delle modifiche, viene riletto solo quello. Mentre Bayerz è aperto, le tue Cartelle sono
**sorvegliate**: una foto copiata, eliminata o rinominata viene notata subito.

Ogni cartella dell'elenco mostra quante foto contiene, al suo interno e più in basso.

L'indice è un solo file, `~/.local/share/bayerz/index.bzx` (o sotto `$XDG_DATA_HOME`). Si può eliminare in
qualunque momento: la Libreria lo ricostruisce all'avvio successivo. Allo stesso modo, un indice rovinato
viene messo da parte.

## Dischi che vanno e vengono

Una cartella di Cartelle su un disco esterno è riconosciuta dal **disco stesso** (l'identificativo del suo
filesystem), non dalla cartella in cui è montato. Quando scolleghi il disco, la cartella resta nella scheda,
in grigio, con scritto **Non collegato**, e le sue cartelle e foto si vedono ancora, dall'indice. Ricollega
il disco, anche in un altro punto, e la cartella viene ritrovata lì.

## File spostati

Ogni foto ha anche un'**impronta**: la sua dimensione, quando è stata scattata, il numero di serie della
fotocamera e i suoi primi byte. Una foto spostata in un'altra cartella delle tue Cartelle è riconosciuta come
la stessa foto. È così che una galleria ritrova una foto che hai spostato.
