# Panoramica

Tutti i comandi, le opzioni che hanno in comune, il risultato in JSON e i codici d'uscita.

```console
bayerz [OPTIONS] COMMAND [ARGS]
```

| Comando | Cosa fa |
| --- | --- |
| `darkroom` | Apre le foto nella camera oscura, una finestra per svilupparle a occhio. |
| `info` | Mostra le informazioni contenute in un file RAW. |
| `dump` | Scrive in un file i dati del sensore di un RAW o l'anteprima che contiene. |
| `render` | Sviluppa file RAW in PNG, TIFF, JPEG o WebP, uno o molti. |
| `preview` | Sviluppa in fretta una piccola immagine di un file RAW. |
| `variant` | Elenca, crea, sceglie, rinomina o elimina le varianti delle modifiche di una foto. |
| `snapshot` | Elenca, fissa, nomina o toglie istantanee delle modifiche di una foto, o ne fa una variante. |
| `rate` | Mostra o dà la valutazione di una foto: da 1 a 5 stelle, scartata, o nessuna. |
| `tag` | Mostra i tag di una foto, ne aggiunge o ne toglie. |
| `preset` | Salva una parte delle modifiche con un nome, e la applica ad altre foto. |
| `edit` | Cambia le modifiche di una foto: imposta parametri e maschere, toglie o azzera istanze, incolla quelle di un'altra, annulla, ripete. |
| `get` | Mostra i valori delle modifiche di una foto. |
| `modules` | Elenca i moduli di sviluppo e i loro parametri. |
| `analyze` | Misura i pixel bruciati e i toni di una foto sviluppata. |
| `compare` | Mostra come le modifiche cambiano una foto. |
| `mcp` | Permette agli agenti IA di usare i comandi. |
| `update` | Installa l'ultima versione (`--check` guarda soltanto). |
| `launcher` | Mette Bayerz nel menu delle applicazioni (`--remove` lo toglie). |
| `help [COMMAND]` | Mostra l'aiuto di Bayerz o di un comando. |
| `version` | Scrive la versione. |

## Opzioni per ogni comando

| Opzione | Cosa fa |
| --- | --- |
| `--json` | Risultato leggibile da un programma: un solo documento JSON sull'uscita standard. Anche gli errori sono in JSON. |
| `-h, --help` | L'aiuto, del comando quando ne indichi uno. |
| `-V, --version` | La versione. |

## Codici d'uscita

| Codice | Cosa vuol dire |
| --- | --- |
| `0` | Riuscito. |
| `1` | L'operazione non è riuscita (lettura o scrittura, memoria esaurita…). |
| `2` | Bayerz non ha capito la riga di comando. |
| `3` | Un file d'ingresso è rovinato o malformato. |
| `4` | Un file valido che Bayerz non gestisce ancora (il messaggio dice perché). |
| `70` | Una versione con i controlli di sicurezza non ha liberato della memoria: è un bug di Bayerz, segnalalo. |

Bayerz sostituisce un file (un'immagine o un file delle modifiche) solo quando quello nuovo è
completo, quindi un comando interrotto non lascia mai un file a metà.
