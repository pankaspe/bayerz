# Aprire le foto

Aprire le foto dalla riga di comando, dalla finestra dei file o dalla Libreria, e quante possono restare aperte.

## Dalla riga di comando

```console
bayerz darkroom                 # la Libreria della cartella corrente
bayerz darkroom --place ~/Foto  # aggiunge la cartella alle Cartelle della Libreria e la mostra
bayerz darkroom photo.ORF       # una foto
bayerz darkroom *.ORF           # molte, ognuna nella sua scheda
```

## La finestra dei file

`Ctrl+O`, o **Apri foto…** nel menu a ingranaggio, mostra la finestra dei file del tuo desktop (attraverso il portale del
desktop, la stessa finestra che usano gli altri programmi). Scegli una foto o molte.

## La Libreria

Quando il desktop non ha un portale, o quando la camera oscura si avvia senza un file, la scheda Libreria elenca le foto RAW
della cartella corrente (ORF, ORI, RW2, ARW, CR2, CR3, NEF, NRW, PEF, SRW, RWL, RAF e DNG) e le sue cartelle. Un doppio clic (o
`Invio`) apre una foto in una scheda, o mostra la sua scheda se è già aperta; su una cartella ci entra. Le sue Cartelle, l'indice
e i dischi che vanno e vengono: [La Libreria](../library/overview.md).

## Mentre le foto si aprono

Ogni foto ha subito la sua scheda, con un segno di attesa, mentre viene letta e sviluppata in secondo piano: la finestra continua
a rispondere, e intanto puoi lavorare su un'altra foto. Se fermi il puntatore sulla scheda, dice che la sta aprendo. Se una foto non
si può aprire, la sua scheda dice perché.

Una foto che la fotocamera ha composto da più esposizioni, o uno scatto di un bracketing o di una raffica, porta un piccolo segno
sulla sua scheda: **HR** (High Res), **ND64** o **GND8** (Live ND / GND), **HDR**, **Stack** (messa a fuoco composta nella
fotocamera), **Comp** (Live Composite), **Bkt 6/7** (scatto 6 di un bracketing da 7), **Burst 4**, **ProCap 5**. Il segno di una foto
fatta di più esposizioni è viola, il colore che OM System dà a quelle modalità. Se fermi il puntatore sulla scheda lo dice per esteso,
come la scheda Info.

## Una fotocamera non ancora supportata

Quando un RAW è di un tipo che Bayerz non legge ancora, o di una fotocamera di cui non conosce i colori, la sua scheda dice che cos'è,
che cosa manca, e offre due pulsanti:

- **Segnala su GitHub** apre nel tuo browser una nuova segnalazione già compilata con la fotocamera, il tipo di file, il motivo e la
  versione di Bayerz. La foto e il suo nome non ci sono. Non viene inviato niente finché non lo invii tu da lì, con un account GitHub;
  ciò che si scrive lì è pubblico.
- **Apri raw.pixls.us** apre il sito che raccoglie foto di esempio per tutti i programmi RAW liberi. Una foto di esempio è l'aiuto più
  grande. Ciò che dai lì è pubblico, con licenza CC0: scegli una foto senza niente di privato.

Le fotocamere provate finora sono in [Fotocamere supportate](../file-formats/supported-cameras.md).

## Molte foto, poca memoria

Puoi tenere aperte molte foto. Solo quella mostrata e le ultime tre che hai guardato tengono in memoria i dati del RAW (insieme al
massimo 1 GiB, si cambia con `--memory MIB`); tornare a una di loro è immediato. Le altre tengono le loro modifiche e un'immagine
piccola: tornandoci si vede subito quella, mentre il RAW viene riletto (una frazione di secondo).
