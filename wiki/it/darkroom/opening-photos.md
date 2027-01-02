# Aprire le foto

Come aprire le foto dalla riga di comando, dalla finestra dei file o dalla Libreria, e quante puoi
tenerne aperte.

## Dalla riga di comando

```console
bayerz darkroom                 # la Libreria della cartella corrente
bayerz darkroom --place ~/Foto  # aggiunge la cartella alle Cartelle della Libreria e la mostra
bayerz darkroom photo.ORF       # una foto
bayerz darkroom *.ORF           # molte, ognuna nella sua scheda
```

## La finestra dei file

Premi `Ctrl+O`, o scegli **Apri foto…** nel menu a ingranaggio, per usare la finestra di apertura
file del tuo desktop, la stessa degli altri programmi (arriva attraverso il portale del desktop).
Puoi scegliere una foto o più di una.

## La Libreria

Se il tuo desktop non ha un portale, o se avvii la camera oscura senza indicare un file, la scheda
Libreria elenca le foto RAW della cartella corrente (ORF, ORI, RW2, ARW, CR2, CR3, NEF, NRW, PEF,
SRW, RWL, RAF e DNG) e le cartelle che contiene. Con un doppio clic su una foto, o con `Invio`, la
apri in una scheda, o passi alla sua scheda se è già aperta; su una cartella, ci entri. Le tue
Cartelle, l'indice e i dischi esterni sono spiegati in [La Libreria](../library/overview.md).

## Mentre si aprono

Ogni foto ha subito la sua scheda, con un segno di attesa finché viene letta e sviluppata in secondo
piano, e intanto puoi lavorare su un'altra. Se fermi il puntatore sulla scheda, ti dice che la foto
si sta aprendo. Se una foto non si può aprire, la scheda spiega il motivo.

Alcune foto hanno un piccolo segno sulla scheda. Lo trovi quando la fotocamera ha composto la foto
da più esposizioni, o quando si tratta di uno scatto di un bracketing o di una raffica: **HR** (High
Res), **ND64** o **GND8** (Live ND / GND), **HDR**, **Stack** (focus stacking fatto dalla
fotocamera), **Comp** (Live Composite), **Bkt 6/7** (scatto 6 di un bracketing da 7), **Burst 4**,
**ProCap 5**. Per le foto composte da più esposizioni il segno è viola, il colore che OM System usa
per quelle modalità. Per leggerlo per esteso ferma il puntatore sulla scheda, oppure guarda in Info.

## Se la fotocamera non è ancora supportata

Se un RAW è in un formato che Bayerz non legge ancora, o viene da una fotocamera di cui non conosce
i colori, la scheda ti dice di che file si tratta e cosa manca, e ti offre tre pulsanti:

- **Segnala su GitHub** apre nel browser una nuova segnalazione, già compilata con la fotocamera, il
  tipo di file, il motivo e la versione di Bayerz. Non contiene né la foto né il suo nome. Non viene
  inviato nulla finché non lo confermi tu da lì, con un account GitHub, e quello che scrivi è
  pubblico.
- **Apri raw.pixls.us** apre il sito che raccoglie foto di esempio per tutti i programmi RAW liberi.
  Una foto di esempio è l'aiuto più utile che puoi darci. Sarà pubblica, con licenza CC0, quindi
  sceglila senza nulla di privato.
- **Apri RawDB** apre una seconda raccolta dello stesso tipo, utile quando la prima non risponde.
  Controlla ogni foto prima di pubblicarla, e le vuole ben esposte, alla luce del giorno, senza
  persone né auto.

Le fotocamere che abbiamo provato finora sono in [Fotocamere
supportate](../file-formats/supported-cameras.md).

## Tante foto, poca memoria

Puoi tenere aperte molte foto. Bayerz conserva in memoria i dati RAW solo di quella mostrata e delle
ultime tre che hai guardato (in tutto al massimo 1 GiB, che puoi cambiare con `--memory MIB`), e
tornare a una di queste è immediato. Delle altre conserva le modifiche e un'immagine piccola: quando
ci torni vedi subito quella, mentre il RAW viene riletto in una frazione di secondo.
