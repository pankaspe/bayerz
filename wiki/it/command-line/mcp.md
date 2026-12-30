# mcp

Permette agli agenti IA di usare Bayerz con gli stessi comandi che usi tu.

```console
bayerz mcp
```

Avvia un server Model Context Protocol sull'ingresso e sull'uscita standard. Ognuno dei suoi
strumenti è uno dei comandi di questa sezione. Accetta gli argomenti di quel comando e restituisce
quello che il comando scrive con `--json`. `preview` restituisce anche l'immagine, così l'agente può
vederla.

Strumenti: `info`, `modules`, `get`, `edit_set`, `edit_remove`, `edit_reset`, `edit_paste`, `edit_mask`, `edit_named_mask`, `edit_rename_mask`, `edit_delete_mask`, `edit_detach_mask`, `edit_retouch_add`, `edit_retouch_remove`, `edit_pick_white`, `edit_auto_range`, `edit_undo`, `edit_redo`, `edit_off`, `edit_on`, `variants`, `snapshots`, `rate`, `tag`, `preset_list`, `preset_show`, `preset_save`, `preset_apply`, `analyze`, `compare`, `render`, `preview`.

## Collegare un agente

Registra `bayerz mcp` come server stdio. In Claude Code:

```console
claude mcp add bayerz -- bayerz mcp
```

> [!NOTE]
> Ogni chiamata avvia il programma, quindi la scheda grafica va preparata ogni volta da capo. Un
> server che resta pronto tra una chiamata e l'altra arriverà più avanti.
