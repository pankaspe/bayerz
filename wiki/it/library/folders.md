# Cartelle e dischi

Come dire alla Libreria dove cercare le foto, a cosa serve il suo indice e cosa succede quando
scolleghi un disco.

## Cartelle

La Libreria conosce le cartelle che aggiungi a **Cartelle**, con tutto quello che contengono.
Possono essere ovunque: per esempio la cartella delle foto sul disco interno, o il disco esterno con
l'archivio. La scheda **Cartelle** le elenca una per una, con una puntina dopo il nome e il numero
delle foto.

La scheda è un **albero**. Fai clic sulla freccetta davanti a una cartella per vedere quelle che
contiene, ognuna con il numero delle sue foto (comprese quelle nelle sottocartelle; se non ce ne
sono, non c'è nessun numero). Queste informazioni vengono dall'indice, quindi puoi sfogliare anche
le cartelle di un disco non collegato, che appaiono in grigio. Quando la griglia mostra una
cartella, l'albero si apre fino a quel punto e ne illumina la riga. Se richiudi una delle cartelle
che la contengono, si illumina la riga più vicina ancora visibile. Per avere un elenco breve con le
sole cartelle che hai aggiunto, attiva **Solo le cartelle fissate** sotto l'albero: Bayerz ricorda
la scelta.

Dopo un clic su una riga, o dopo esserci arrivato con le frecce, puoi muoverti nell'albero da
tastiera: `↑` `↓` passano alla riga sopra o sotto, `Inizio` `Fine` alla prima o all'ultima, `→` apre
una cartella (e poi ci entra), `←` la chiude (o passa a quella che la contiene) e `Invio` la mostra
nella griglia.

- **Aggiungere una cartella.** Usa **Aggiungi cartella…**, in fondo alla scheda. Puoi anche
  raggiungere la cartella nella griglia (**Apri cartella…**, sopra la griglia, ne mostra una
  qualsiasi) e premere **Aggiungi a Cartelle**. Se una cartella si trova dentro una che hai già
  aggiunto, non serve aggiungerla.
- **Togliere una cartella.** Fai clic destro sulla cartella nella scheda e scegli **Togli da
  Cartelle**. Le sue foto escono dall'indice, ma i file non vengono toccati.
- **Mostrare una cartella.** Fai clic sul nome, non sulla freccetta, e la griglia ne mostra le foto.
- **Creare una cartella.** Fai clic destro su quella che la deve contenere e scegli **Nuova
  cartella…**. Per crearne una dentro la cartella che stai guardando, fai clic destro su un punto
  vuoto della griglia o premi `Ctrl+Maiusc+N`.
- **Rinominare una cartella.** Fai clic destro e scegli **Rinomina…**, oppure premi `F2` quando è
  scelta nella griglia. Se qualcuna delle sue foto è aperta in una scheda, prima viene chiusa. Una
  cartella aggiunta a Cartelle ci resta, con il nuovo nome.
- **Mettere una cartella nel Cestino.** Fai clic destro e scegli **Sposta nel Cestino**, oppure
  premi `Canc` quando è scelta nella griglia. Se non è vuota, Bayerz ti dice cosa contiene (foto,
  altri file, cartelle) e chiede conferma prima di spostare tutto; dal Cestino del tuo desktop puoi
  sempre ripristinarla. Da qui non puoi eliminare definitivamente una cartella, e se l'hai aggiunta
  a Cartelle devi prima toglierla da lì.

Finché una cartella ha foto in attesa di essere esportate, non si può rinominare né mettere nel
Cestino.

Dalla riga di comando, `bayerz darkroom --place FOLDER` aggiunge una cartella a Cartelle e apre lì
la Libreria.

## L'indice

Quando aggiungi una cartella, e a ogni avvio di Bayerz, la Libreria legge le informazioni contenute
nelle foto: quando sono state scattate, con quale fotocamera e obiettivo, ISO, focale, diaframma,
tempo e le modalità speciali della fotocamera (High Res, Live ND, HDR, focus stacking, bracketing e
raffiche). Se ne occupa in secondo piano lo stesso programma isolato che apre le foto, qualche
decina di file alla volta. Intanto puoi continuare a lavorare, e la riga della cartella ti dice a
che punto è («Lettura in corso: 120 di 500»).

Legge anche il [file delle modifiche](../file-formats/sidecar.md) di ogni foto, per conoscerne la
valutazione e sapere se è stata modificata: così i [filtri](filters.md) possono usare queste
informazioni senza aprire nulla. Dopo la prima volta rilegge solo i file nuovi o cambiati. Se un
file ha la stessa dimensione e la stessa data non lo apre, e se è cambiato solo il file delle
modifiche rilegge solo quello. Finché è aperto, inoltre, Bayerz **sorveglia** le tue Cartelle,
quindi si accorge subito se una foto viene copiata, eliminata o rinominata.

Il numero accanto a ogni cartella conta le foto che contiene, comprese quelle delle sottocartelle.

L'indice è un unico file, `~/.local/share/bayerz/index.bzx` (o sotto `$XDG_DATA_HOME`). Puoi
eliminarlo quando vuoi: la Libreria lo ricostruisce all'avvio successivo. Fa lo stesso se lo trova
danneggiato.

## Se scolleghi un disco

Bayerz riconosce un disco esterno dal **disco stesso** (l'identificativo del suo filesystem), non
dalla cartella in cui è montato. Quando lo scolleghi, le sue cartelle restano nella scheda, in
grigio e con la scritta **Non collegato**, e puoi ancora sfogliare le cartelle e le foto presenti
nell'indice. Quando lo ricolleghi, anche in un punto diverso, Bayerz le ritrova lì.

## File spostati

Ogni foto ha un'**impronta**, ricavata dalla dimensione del file, dall'ora dello scatto, dal numero
di serie della fotocamera e dai primi byte. Se sposti una foto in un'altra delle tue Cartelle,
Bayerz la riconosce, ed è così che le gallerie non perdono di vista le foto spostate.
