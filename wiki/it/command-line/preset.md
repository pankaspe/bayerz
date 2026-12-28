# preset

Salva una parte delle modifiche con un nome, e la applica ad altre foto.

```console
bayerz preset (list | save NAME FILE [--modules M,...] [--variant V] [--force] | apply PRESET FILE... [--variant V] | show PRESET | delete NAME)
```

| Opzione | Che cosa fa |
| --- | --- |
| `save NAME FILE` | Conserva le regolazioni della variante attuale di FILE (o di `--variant V`) come preset NAME: tutte, o quelle di `--modules exposure,...`, con le loro maschere e le maschere con nome che usano. Si rifiuta di sostituire un preset senza `--force`. |
| `apply PRESET FILE...` | Dà il preset a ogni foto: una sola modifica nella cronologia di ognuna. PRESET è un nome, o il file di un preset (un percorso, o un nome che finisce in `.bzp`). |
| `list` | I preset nella cartella. |
| `show PRESET` | Che cosa contiene un preset, nelle parole di `bayerz get`. |
| `delete NAME` | Elimina un preset. |

La cartella è `$XDG_CONFIG_HOME/bayerz/presets`, altrimenti `~/.config/bayerz/presets`. Una foto che non riesce non ferma le altre; il codice d'uscita è allora quello del primo errore.
