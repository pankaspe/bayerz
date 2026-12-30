# preset

Salva una parte delle modifiche con un nome e la applica ad altre foto.

```console
bayerz preset (list | save NAME FILE [--modules M,...] [--variant V] [--force] | apply PRESET FILE... [--variant V] | show PRESET | delete NAME)
```

| Opzione | Cosa fa |
| --- | --- |
| `save NAME FILE` | Conserva le regolazioni della variante attuale di FILE (o di `--variant V`) come preset NAME: tutte, o quelle di `--modules exposure,...`, con le loro maschere e le maschere con nome che usano. Per sostituire un preset che esiste già serve `--force`. |
| `apply PRESET FILE...` | Applica il preset a ogni foto, con una sola voce nella cronologia di ognuna. PRESET è un nome, o il file di un preset (un percorso, o un nome che finisce in `.bzp`). |
| `list` | Elenca i preset nella cartella. |
| `show PRESET` | Mostra il contenuto di un preset, con le parole di `bayerz get`. |
| `delete NAME` | Elimina un preset. |

I preset stanno in `$XDG_CONFIG_HOME/bayerz/presets`, o in `~/.config/bayerz/presets` se quella
variabile non è impostata. Se un preset non si può applicare a una foto, Bayerz prosegue con le
altre, e il codice d'uscita è quello del primo errore.
