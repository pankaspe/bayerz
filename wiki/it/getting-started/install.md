# Installazione

Come installare Bayerz, con l'installatore o dal codice sorgente, e come aggiornarlo o tornare a una
versione precedente.

Bayerz è composto da due programmi che devono stare insieme: `bayerz`, quello che avvii tu, e
`bayerz-decode`, il programma isolato che legge i file RAW. Per ora funziona su Linux x86-64.

## Con l'installatore

Scarica lo script, dagli un'occhiata se vuoi e avvialo. Non chiede mai i permessi di amministratore,
perché installa tutto nella tua cartella personale.

```console
curl -fsSLO https://raw.githubusercontent.com/pankaspe/bayerz/main/install.sh
less install.sh      # ogni passo è spiegato all'inizio
sh install.sh
```

Lo script sceglie la versione adatta al tuo processore e la scarica solo in HTTPS. Poi controlla la
firma e la somma di controllo, verifica che nell'archivio ci siano soltanto i file di Bayerz e prova
il nuovo programma prima di metterlo al posto del vecchio. Per ogni passaggio stampa una riga (i
messaggi sono in inglese):

```console
sh install.sh --from ~/Downloads/bayerz

  Bayerz installer

  › Computer   linux-x86_64-v3 (a processor with AVX2)
  ✓ Files      SHA256SUMS and its signature (from ~/Downloads/bayerz)
  › Release    Bayerz 0.10.12
  ✓ Archive    bayerz-0.10.12-linux-x86_64-v3.tar.gz (SHA-256 matches)
  ✓ Install    ~/.local/share/bayerz/versions/0.10.12 (previous: 0.10.11)
  ✓ Link       ~/.local/bin/bayerz → ~/.local/share/bayerz/current/bayerz
  ✓ Menu       Bayerz is in the applications menu
  Bayerz 0.10.12 is installed. Start with bayerz help.
```

> [!TIP]
> Prima installa `minisign`, che si trova in quasi tutte le distribuzioni. All'installatore serve
> per controllare che la versione sia firmata con la chiave del progetto: se la firma è sbagliata, o
> se minisign manca, si ferma. Con `--no-signature` si accontenta della somma di controllo, che
> garantisce che il file non si sia rovinato durante il download, ma non dice chi l'ha creato.

> [!WARNING]
> Se l'archivio non corrisponde alla sua somma di controllo, non viene installato nulla e la
> versione che avevi resta com'era. Prova a scaricarlo di nuovo e, se l'errore si ripete,
> segnalacelo.

I file finiscono in `~/.local/share/bayerz`, in una cartella per ogni versione, e
`~/.local/bin/bayerz` punta a quella in uso. Se `~/.local/bin` non è nel tuo `PATH`, l'installatore
ti mostra la riga da aggiungere per bash, zsh o fish. L'installatore mette anche Bayerz nel menu
delle applicazioni, con la sua icona, e tra i programmi con cui aprire i file RAW
([launcher](../command-line/launcher.md)).

| Opzione | Cosa fa |
| --- | --- |
| `--version X.Y.Z` | Installa una versione precisa invece dell'ultima. |
| `--from DIR` | Usa i file che hai già scaricato: `SHA256SUMS`, `SHA256SUMS.minisig` e l'archivio. |

## Aggiornare e tornare indietro

Dalla finestra, apri il menu a ingranaggio e scegli **Cerca aggiornamenti** ([qui trovi i
dettagli](../darkroom/window.md#updates)). Da un terminale:

```console
bayerz update --check     # guarda soltanto
bayerz update             # installa la versione più nuova
bayerz update --rollback  # torna a quella che avevi
Back to 0.10.11; 0.10.12 is kept, and another --rollback returns to it.
```

Bayerz non cerca mai aggiornamenti di sua iniziativa. Quando ne chiedi uno, passa per gli stessi
controlli di un'installazione, sostituisce i due programmi in un colpo solo e conserva la versione
che avevi. Con `--rollback` la ritrovi subito, e con un altro `--rollback` torni a quella nuova.

## Dal codice sorgente

Puoi sempre compilare Bayerz dal codice sorgente. Ti serve solo il compilatore Zig, esattamente
nella versione 0.17.1, da `ziglang.org/download`; non ci sono librerie o altri compilatori da
installare.

```console
git clone --branch v0.16.10 https://github.com/pankaspe/bayerz.git
cd bayerz
zig build -Doptimize=fast       # circa 3 minuti la prima volta
./zig-out/bin/bayerz version
bayerz 0.16.10
```

> [!NOTE]
> Zig cambia ancora molto da una versione all'altra. Se ne usi una diversa, la compilazione si ferma
> subito e ti dice quale prendere: `Bayerz builds with Zig 0.17.1 exactly, this is Zig 0.17.0`.

I programmi compilati si trovano in `zig-out/bin/`. Tienili nella stessa cartella, perché `bayerz`
cerca l'altro accanto a sé. Per avviarlo da qualsiasi posizione, copiali entrambi in una cartella
del tuo `PATH`, per esempio `~/.local/bin`.

> [!WARNING]
> `bayerz update` non tocca una copia compilata da te (codice di uscita 4). Per aggiornarla, esegui
> `git fetch --tags`, passa al nuovo tag e compila di nuovo.

## La scheda grafica

Quando può, Bayerz sviluppa le foto sulla scheda grafica, attraverso Vulkan. Dovrebbe andare bene
qualsiasi scheda con un driver Vulkan che supporti il calcolo; noi lo proviamo su una AMD Radeon RX
6650 XT e su una Intel UHD 620. Se la scheda non c'è, o se si blocca, lo stesso lavoro lo fa il
processore, più lentamente.

```console
bayerz render photo.ORF -o photo.jpg
photo.jpg: jpeg, 3888 × 5184, 8-bit, 1785854 bytes (gpu: AMD Radeon RX 6650 XT (RADV NAVI23))
bayerz render photo.ORF -o photo-cpu.jpg --backend cpu
photo-cpu.jpg: jpeg, 3888 × 5184, 8-bit, 1785790 bytes (cpu)
```

Alla fine di ogni riga c'è scritto dove è stata sviluppata la foto. Tra le due immagini c'è al
massimo un livello di differenza su 8 bit.

## Controlla che funzioni

```console
bayerz version
bayerz info photo.ORF
bayerz darkroom photo.ORF
```

> [!TIP]
> Se hai usato l'installatore, per disinstallare Bayerz esegui `bayerz launcher --remove` e poi `rm
> -r ~/.local/share/bayerz ~/.local/bin/bayerz`. Le tue foto e le loro modifiche restano dove sono,
> ma le gallerie della Libreria spariscono, perché sono in quella cartella: se un giorno vuoi
> ritrovarle, prima copia `galleries.txt`.
