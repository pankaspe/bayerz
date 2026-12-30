# update

Installa l'ultima versione firmata, o torna alla precedente con un comando.

```console
bayerz update [--check | --rollback]
```

Cerca una versione più nuova su GitHub, controlla la somma di controllo e la firma con la chiave
contenuta in Bayerz, e prova il nuovo programma prima di passare a quello. I due programmi cambiano
insieme, in un solo passo, e la versione che stavi usando viene conservata. Se un controllo non
riesce, non cambia nulla. Bayerz non cerca mai aggiornamenti da solo.

```console
$ bayerz update
Downloading bayerz-0.10.12-linux-x86_64-v3.tar.gz...
Updated to 0.10.12: signature and checksum verified. 0.10.11 stays for 'bayerz update --rollback'.
```

| Opzione | Cosa fa |
| --- | --- |
| `--check` | Dice soltanto se c'è una versione più nuova. |
| `--rollback` | Torna alla versione conservata dall'ultimo aggiornamento; un altro `--rollback` ti riporta a quella attuale. |

> [!NOTE]
> Funziona su una copia installata dall'installer. Una copia che viene da un gestore di pacchetti, o
> che hai compilato tu, non viene toccata (codice d'uscita 4), e la aggiorni nel modo in cui l'hai
> installata. `--check` funziona su qualsiasi copia.

Puoi fare lo stesso nella finestra dal menu a ingranaggio, passo per passo. Vedi [Cercare
aggiornamenti](../darkroom/window.md#updates).

Se GitHub smette di rispondere per 30 secondi, lo scaricamento si interrompe e non cambia nulla. Se
l'ultima versione su GitHub è più vecchia della tua, Bayerz te lo dice. Può essere in corso un solo
aggiornamento alla volta, quindi un secondo si ferma e spiega perché. Non cambia nulla nemmeno se,
durante lo scaricamento, è stata installata un'altra versione.
