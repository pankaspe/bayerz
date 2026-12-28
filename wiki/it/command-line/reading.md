# Come leggere questa sezione

Che cos'è una riga di comando, come leggere i comandi di queste pagine, e tre da provare. Comincia da qui se non hai mai scritto un comando.

Tutto ciò che Bayerz fa nella camera oscura lo può fare anche da una **riga di comando**: una finestra dove scrivi un'istruzione e premi `Invio`. Per modificare le tue foto non ti serve mai. È utile per sviluppare un'intera cartella in una volta, per ripetere gli stessi passi su molte foto, o per far lavorare con Bayerz uno script o un assistente IA.

## Aprire un terminale

La riga di comando funziona dentro un programma che si chiama **terminale**. Su quasi tutti i desktop Linux, apri il menu delle applicazioni e scrivi «terminale»; su GNOME e KDE spesso `Ctrl` + `Alt` + `T` ne apre subito uno. Una riga che finisce con `$` aspetta che tu scriva.

## Come si legge un comando

Ogni comando comincia con `bayerz`, poi che cosa fare, poi su che cosa farlo:

```console
bayerz render photo.ORF -o photo.jpg
```

- `bayerz` è il programma.
- `render` è il **comando**: che cosa fare (qui, sviluppare una foto in un file).
- `photo.ORF` è il **file** su cui lavorare. Scrivi il nome del tuo; se il file è in un'altra cartella, scrivi il suo percorso, per esempio `~/Pictures/photo.ORF`.
- `-o photo.jpg` è un'**opzione**: qualcosa in più. Le opzioni cominciano con `-` o `--`. Qui, `-o` dice dove scrivere il risultato.

Nelle pagine di questa sezione, le righe che mostrano come si usa un comando seguono qualche convenzione:

| Scritto così | Vuol dire |
| --- | --- |
| `FILE` | Parole in maiuscolo: mettici il tuo valore, per esempio `photo.ORF`. |
| `[--json]` | Tra parentesi quadre: facoltativo, puoi ometterlo. |
| `FILE...` | Tre puntini: uno o più, per esempio più file. |
| `a\|b` | Una barra: l'uno o l'altro, per esempio `--backend gpu` o `--backend cpu`. |
| `# words` | Dopo `#` in un esempio: un commento per te, non fa parte del comando. |

Ogni riquadro di esempio ha un pulsante **Copia**: copia, incolla nel terminale (`Ctrl` + `Maiusc` + `V` in quasi tutti), cambia il nome del file, premi `Invio`.

## Tre da provare

Mostrare che cosa dice di sé un file RAW: la fotocamera, l'obiettivo, lo scatto.

```console
bayerz info photo.ORF
```

Svilupparlo in un JPEG, con le sue modifiche se ne ha.

```console
bayerz render photo.ORF -o photo.jpg
```

Schiarirlo di mezzo stop, e conservarlo nelle sue modifiche (lo mostrerà anche la camera oscura).

```console
bayerz edit photo.ORF set exposure.ev=0.5
```

## Farsi aiutare

Ogni comando si spiega da solo (in inglese):

```console
bayerz help            # tutti i comandi, una riga ciascuno
bayerz help render     # un comando per intero
```

## Bene a sapersi

- **Niente tocca i tuoi file RAW.** Le modifiche vanno nel piccolo file accanto a ogni foto, lo stesso che usa la camera oscura. Vedi [Modifiche e file delle modifiche](../editing/edits.md).
- **Gli errori non fanno danni.** Un comando che non si capisce dice perché e non cambia niente. `bayerz edit photo.ORF undo` toglie l'ultima modifica.
- **I nomi con degli spazi** vanno tra virgolette: `bayerz info "My photo.ORF"`.

Poi vai alla [Panoramica](overview.md), che elenca tutti i comandi e le opzioni che hanno in comune.
