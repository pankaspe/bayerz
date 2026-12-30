# preset

Save part of an edit under a name and apply it to other photos.

```console
bayerz preset (list | save NAME FILE [--modules M,...] [--variant V] [--force] | apply PRESET FILE... [--variant V] | show PRESET | delete NAME)
```

| Option | What it does |
| --- | --- |
| `save NAME FILE` | Keeps the adjustments of FILE’s current variant (or `--variant V`) as preset NAME: all of them, or those of `--modules exposure,...`, with their masks and the named masks they use. Refuses to replace a preset without `--force`. |
| `apply PRESET FILE...` | Gives the preset to each picture: one change of each one’s history. PRESET is a name, or a preset file (a path, or a name ending in `.bzp`). |
| `list` | The presets in the folder. |
| `show PRESET` | What a preset holds, in the words of `bayerz get`. |
| `delete NAME` | Removes a preset. |

Presets are kept in `$XDG_CONFIG_HOME/bayerz/presets`, or in `~/.config/bayerz/presets` if that
variable is not set. If a preset can't be applied to one photo, Bayerz goes on with the others, and
the exit code is that of the first failure.
