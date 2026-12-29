# Installazione

Due modi per avere Bayerz: con l'installatore, o dal codice sorgente con un solo compilatore; e come tenerlo aggiornato o tornare indietro.

Bayerz è fatto di due programmi che viaggiano sempre insieme: `bayerz`, quello che avvii tu, e `bayerz-decode`, il programma sigillato che legge i file RAW. Oggi è supportato Linux su x86-64.

## Con l'installatore

Scarica lo script, leggilo, avvialo. Non chiede mai i permessi di amministratore: va tutto nella tua cartella personale.

```console
curl -fsSLO https://raw.githubusercontent.com/pankaspe/bayerz/main/install.sh
less install.sh      # ogni passo è spiegato all'inizio
sh install.sh
```

Sceglie la versione adatta al tuo processore, scarica solo in HTTPS, controlla la firma e la somma di controllo, si assicura che l'archivio contenga soltanto i file di Bayerz, prova il nuovo programma e solo allora passa a quello. Ogni passo occupa una riga (i messaggi sono in inglese):

```console
sh install.sh --from ~/Downloads/bayerz

  Bayerz installer

  › Computer   linux-x86_64-v3 (a processor with AVX2)
  ✓ Files      SHA256SUMS and its signature (from ~/Downloads/bayerz)
  › Release    Bayerz 0.10.12
  ✓ Archive    bayerz-0.10.12-linux-x86_64-v3.tar.gz (SHA-256 matches)
  ✓ Install    ~/.local/share/bayerz/versions/0.10.12 (previous: 0.10.11)
  ✓ Link       ~/.local/bin/bayerz → ~/.local/share/bayerz/current/bayerz
  Bayerz 0.10.12 is installed. Start with bayerz help.
```

> [!TIP]
> Installa prima `minisign` (c'è in quasi tutte le distribuzioni): l'installatore controlla che la versione sia firmata con la chiave del progetto e si ferma se non lo è, o se minisign manca. `--no-signature` installa con la sola somma di controllo, che dimostra soltanto che il file non si è rovinato per strada, non chi l'ha fatto.

> [!WARNING]
> Se l'archivio non corrisponde alla sua somma di controllo non viene installato niente, e la versione che avevi resta com'era. Scaricalo di nuovo; se continua a fallire, segnalacelo.

I file vanno in `~/.local/share/bayerz`, una cartella per versione, e `~/.local/bin/bayerz` porta a quella in uso. Se `~/.local/bin` non è nel tuo `PATH`, l'installatore scrive la riga da aggiungere per bash, zsh o fish.

| Opzione | Che cosa fa |
| --- | --- |
| `--version X.Y.Z` | Una versione precisa invece dell'ultima. |
| `--from DIR` | I file che hai già scaricato: `SHA256SUMS`, `SHA256SUMS.minisig` e l'archivio. |

## Aggiornare e tornare indietro

Dalla finestra: menu a ingranaggio → **Cerca aggiornamenti** ([come funziona](../darkroom/window.md#updates)). Oppure da un terminale:

```console
bayerz update --check     # guarda soltanto
bayerz update             # installa la versione più nuova
bayerz update --rollback  # torna a quella che avevi
Back to 0.10.11; 0.10.12 is kept, and another --rollback returns to it.
```

Bayerz non cerca mai aggiornamenti da solo. Un aggiornamento viene controllato esattamente come un'installazione, cambia i due programmi in un solo passo e conserva la versione che sostituisce: `--rollback` la riporta subito, e un altro `--rollback` torna alla nuova.

## Dal codice sorgente

Bayerz si può sempre compilare dal codice sorgente. Serve una cosa sola: il compilatore Zig, esattamente nella versione 0.17.1, da `ziglang.org/download`. Nessun'altra libreria, nessun altro compilatore.

```console
git clone --branch v0.15.3 https://github.com/pankaspe/bayerz.git
cd bayerz
zig build -Doptimize=fast       # circa 3 minuti la prima volta
./zig-out/bin/bayerz version
bayerz 0.15.3
```

> [!NOTE]
> Zig cambia ancora da una versione all'altra, perciò qualunque altra versione viene rifiutata
> subito, con una riga che dice quale prendere: `Bayerz builds with Zig 0.17.1 exactly, this is Zig 0.17.0`.

I programmi finiscono in `zig-out/bin/`. Tienili insieme: Bayerz cerca l'altro programma accanto a sé. Per usarlo da qualunque posto, copiali tutti e due in una cartella del tuo `PATH`, come `~/.local/bin`.

> [!WARNING]
> Una copia compilata a mano la gestisci tu: `bayerz update` non la tocca (codice di uscita 4). Aggiornala come l'hai costruita: `git fetch --tags`, passa al nuovo tag, compila di nuovo.

## La scheda grafica

Quando può, Bayerz sviluppa sulla scheda grafica con Vulkan. Dovrebbe andare bene qualunque scheda con un driver Vulkan che offra il calcolo: è provato su una AMD Radeon RX 6650 XT e una Intel UHD 620. Senza, o quando la scheda si blocca, il processore fa lo stesso lavoro, solo più lentamente.

```console
bayerz render photo.ORF -o photo.jpg
photo.jpg: jpeg, 3888 × 5184, 8-bit, 1785854 bytes (gpu: AMD Radeon RX 6650 XT (RADV NAVI23))
bayerz render photo.ORF -o photo-cpu.jpg --backend cpu
photo-cpu.jpg: jpeg, 3888 × 5184, 8-bit, 1785790 bytes (cpu)
```

La fine della riga dice dove è stata sviluppata la foto. Le due immagini sono uguali a meno di un livello su 8 bit.

## Controlla che funzioni

```console
bayerz version
bayerz info photo.ORF
bayerz darkroom photo.ORF
```

> [!TIP]
> Per togliere Bayerz messo dall'installatore: `rm -r ~/.local/share/bayerz ~/.local/bin/bayerz`. Le tue foto e le loro modifiche non vengono toccate.
