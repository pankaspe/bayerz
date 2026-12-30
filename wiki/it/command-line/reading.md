# Come leggere questa sezione

Cos'è una riga di comando, come si leggono i comandi di queste pagine, e tre da provare. Comincia da
qui se non ne hai mai scritto uno.

Tutto quello che fai nella camera oscura puoi farlo anche da una **riga di comando**, cioè una
finestra in cui scrivi un'istruzione e premi `Invio`. Per modificare le tue foto non ti serve mai. È
utile quando vuoi sviluppare un'intera cartella in una volta, ripetere gli stessi passi su molte
foto, o far lavorare con Bayerz uno script o un assistente IA.

## Aprire un terminale

La riga di comando funziona in un programma chiamato **terminale**. Su quasi tutti i desktop Linux
lo trovi scrivendo «terminale» nel menu delle applicazioni. Su GNOME e KDE spesso basta premere
`Ctrl` + `Alt` + `T`. Quando vedi una riga che finisce con `$`, puoi cominciare a scrivere.

## Come si legge un comando

Ogni comando comincia con `bayerz`, seguito da cosa fare e dal file su cui farlo:

```console
bayerz render photo.ORF -o photo.jpg
```

- `bayerz` è il programma.
- `render` è il **comando**, che indica cosa fare. Questo sviluppa una foto in un file.
- `photo.ORF` è il **file** su cui lavorare. Scrivi il nome del tuo. Se è in un'altra cartella,
  scrivi il suo percorso, per esempio `~/Pictures/photo.ORF`.
- `-o photo.jpg` è un'**opzione**, che aggiunge un dettaglio al comando. Le opzioni cominciano con
  `-` o `--`, e `-o` indica dove scrivere il risultato.

In queste pagine, le righe che mostrano come usare un comando seguono alcune convenzioni:

| Se vedi | Vuol dire |
| --- | --- |
| `FILE` | Una parola in maiuscolo sta per un tuo valore, per esempio `photo.ORF`. |
| `[--json]` | Quello che è tra parentesi quadre è facoltativo. |
| `FILE...` | Tre puntini vogliono dire uno o più, per esempio più file. |
| `a\|b` | Una barra vuol dire l'uno o l'altro, per esempio `--backend gpu` o `--backend cpu`. |
| `# words` | In un esempio, quello che segue `#` è un commento per te e non fa parte del comando. |

Ogni esempio ha un pulsante **Copia**. Copialo, incollalo nel terminale (con `Ctrl` + `Maiusc` + `V`
in quasi tutti), cambia il nome del file e premi `Invio`.

## Tre da provare

Vedere le informazioni contenute in un file RAW, come la fotocamera, l'obiettivo e l'esposizione:

```console
bayerz info photo.ORF
```

Svilupparlo in un JPEG, con le sue modifiche se ne ha:

```console
bayerz render photo.ORF -o photo.jpg
```

Schiarirlo di mezzo stop e salvarlo nelle sue modifiche, così lo vedi anche nella camera oscura:

```console
bayerz edit photo.ORF set exposure.ev=0.5
```

## Farsi aiutare

Puoi chiedere aiuto su ogni comando (le spiegazioni sono in inglese):

```console
bayerz help            # tutti i comandi, una riga ciascuno
bayerz help render     # un comando per intero
```

## Buono a sapersi

- **I tuoi file RAW non vengono mai cambiati.** Le modifiche vengono salvate nel piccolo file
  accanto a ogni foto, lo stesso che usa la camera oscura. Vedi [Modifiche e file delle
  modifiche](../editing/edits.md).
- **Puoi sbagliare senza rischi.** Se Bayerz non capisce un comando, spiega perché e non cambia
  nulla. Per annullare l'ultima modifica usa `bayerz edit photo.ORF undo`.
- **I nomi con degli spazi** vanno tra virgolette: `bayerz info "My photo.ORF"`.

Da qui puoi passare alla [Panoramica](overview.md), che elenca tutti i comandi e le opzioni che
hanno in comune.
