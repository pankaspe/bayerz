# update

Installa l'ultima versione, firmata; si torna indietro con un comando.

```console
bayerz update [--check | --rollback]
```

Cerca una versione più nuova su GitHub, controlla la sua firma con la chiave contenuta in Bayerz e la sua somma di controllo, prova il nuovo programma, poi passa a quello: i due programmi cambiano insieme, in un solo passo, e la versione in uso resta. Non cambia niente se non passano tutti i controlli. Bayerz non cerca mai aggiornamenti da solo.

```console
$ bayerz update
Downloading bayerz-0.10.12-linux-x86_64-v3.tar.gz...
Updated to 0.10.12: signature and checksum verified. 0.10.11 stays for 'bayerz update --rollback'.
```

| Opzione | Che cosa fa |
| --- | --- |
| `--check` | Dice soltanto se c'è una versione più nuova. |
| `--rollback` | Torna alla versione conservata dall'ultimo aggiornamento; un altro `--rollback` torna a questa. |

> [!NOTE]
> Funziona su una copia installata dall'installer. Una copia che viene da un gestore di pacchetti, o compilata a mano, viene lasciata stare (codice d'uscita 4): aggiornala nel modo in cui l'hai installata. `--check` funziona su qualunque copia.

La finestra fa lo stesso, passo per passo, dal menu a ingranaggio: [Cercare aggiornamenti](../darkroom/window.md#updates).

Se GitHub smette di rispondere per 30 secondi lo scaricamento rinuncia, e non cambia niente. Se l'ultima versione su GitHub è più vecchia della tua, Bayerz lo dice invece di dichiararsi aggiornato. Due aggiornamenti non lavorano mai insieme: il secondo si ferma e dice perché. Se mentre questo scaricava è stata installata un'altra versione, non cambia niente nemmeno in quel caso.
