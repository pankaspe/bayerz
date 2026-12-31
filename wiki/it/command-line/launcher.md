# launcher

Mette Bayerz nel menu delle applicazioni, o lo toglie.

```console
bayerz launcher [--remove]
```

Di solito non serve: lo esegue già l'installatore, e dopo un aggiornamento ci pensa Bayerz al primo
avvio. Scrive due file nella tua cartella personale, la voce del menu
(`~/.local/share/applications/bayerz.desktop`) e la sua icona
(`~/.local/share/icons/hicolor/scalable/apps/bayerz.svg`). Da quel momento puoi avviare Bayerz dal
menu, ne vedi l'icona nella barra delle applicazioni e lo trovi tra i programmi con cui aprire un
file RAW.

```console
$ bayerz launcher
Bayerz is in the applications menu.
```

| Opzione | Cosa fa |
| --- | --- |
| `--remove` | Toglie la voce e l'icona, che non tornano finché non esegui di nuovo `bayerz launcher`. |

Se hai modificato la voce a mano, o ne avevi già una tua con quel nome, Bayerz non la tocca e te lo
dice.

> [!NOTE]
> Funziona con una copia installata dall'installatore (con le altre, codice di uscita 4).

> [!NOTE]
> Quasi tutti i desktop riconoscono i formati RAW, ma non gli SRW di Samsung, gli RWL di Leica e gli
> ORI di Olympus: per questi "Apri con" potrebbe non proporre Bayerz. Se non hai mai scelto un
> programma per i tuoi RAW, il desktop potrebbe cominciare ad aprirli con Bayerz. Puoi sceglierne un
> altro nelle sue impostazioni.
