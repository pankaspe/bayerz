# Panoramica

Le opzioni che valgono per ogni comando, i risultati leggibili da un programma, i codici d'uscita.

```console
bayerz [OPTIONS] COMMAND [ARGS]
```

| Comando | Che cosa fa |
| --- | --- |
| `darkroom` | Apre le foto nella camera oscura, una finestra per svilupparle a occhio. |
| `info` | Mostra che cosa dice di sé un file RAW. |
| `dump` | Scrive in un file i dati del sensore di un RAW o l'anteprima che contiene. |
| `render` | Sviluppa file RAW in PNG, TIFF, JPEG o WebP, uno o molti. |
| `preview` | Sviluppa in fretta una piccola immagine di un file RAW. |
| `variant` | Elenca, crea, sceglie, rinomina o elimina le varianti delle modifiche di una foto. |
| `snapshot` | Elenca, fissa, nomina o toglie istantanee delle modifiche di una foto, o ne fa una variante. |
| `rate` | Mostra o dà la valutazione di una foto: da 1 a 5 stelle, scartata, o nessuna. |
| `preset` | Salva una parte delle modifiche con un nome, e la applica ad altre foto. |
| `edit` | Cambia le modifiche di una foto: imposta parametri e maschere, toglie o azzera istanze, incolla quelle di un'altra, annulla, ripete. |
| `get` | Mostra i valori delle modifiche di una foto. |
| `modules` | Elenca i moduli di sviluppo e i loro parametri. |
| `analyze` | Misura i pixel bruciati e i toni di una foto sviluppata. |
| `compare` | Mostra come le modifiche cambiano una foto. |
| `mcp` | Mette i comandi a disposizione degli agenti IA. |
| `update` | Installa l'ultima versione (`--check` guarda soltanto). |
| `help [COMMAND]` | Mostra l'aiuto di Bayerz o di un comando. |
| `version` | Scrive la versione. |

## Opzioni per ogni comando

| Opzione | Che cosa fa |
| --- | --- |
| `--json` | Un risultato leggibile da un programma: esattamente un documento JSON sull'uscita standard. Anche gli errori sono in JSON. |
| `-h, --help` | L'aiuto, del comando quando ne indichi uno. |
| `-V, --version` | La versione. |

## Codici d'uscita

| Codice | Che cosa vuol dire |
| --- | --- |
| `0` | Riuscito. |
| `1` | L'operazione non è riuscita (lettura o scrittura, memoria esaurita…). |
| `2` | La riga di comando non si è potuta capire. |
| `3` | Un file d'ingresso è rovinato o malformato. |
| `4` | Un file valido che Bayerz non gestisce ancora (il messaggio dice perché). |
| `70` | Una versione con i controlli di sicurezza ha perso memoria: è un bug di Bayerz, segnalalo. |

I file che Bayerz scrive (immagini, file delle modifiche) vengono sostituiti solo quando quello nuovo è completo: un comando interrotto non lascia mai mezzo file.
