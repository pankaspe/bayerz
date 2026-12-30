# mcp

Let AI agents use Bayerz with the same commands you use.

```console
bayerz mcp
```

This starts a Model Context Protocol server on standard input and output. Each of its tools is one
of the commands in this section. It takes the arguments of that command and returns what the command
prints with `--json`. `preview` also returns the picture, so the agent can see it.

Tools: `info`, `modules`, `get`, `edit_set`, `edit_remove`, `edit_reset`, `edit_paste`, `edit_mask`, `edit_named_mask`, `edit_rename_mask`, `edit_delete_mask`, `edit_detach_mask`, `edit_retouch_add`, `edit_retouch_remove`, `edit_pick_white`, `edit_auto_range`, `edit_undo`, `edit_redo`, `edit_off`, `edit_on`, `variants`, `snapshots`, `rate`, `tag`, `preset_list`, `preset_show`, `preset_save`, `preset_apply`, `analyze`, `compare`, `render`, `preview`.

## Connecting an agent

Register `bayerz mcp` as a stdio server. In Claude Code:

```console
claude mcp add bayerz -- bayerz mcp
```

> [!NOTE]
> Each call runs the program once, so the graphics card has to be set up again every time. A server
> that stays ready between calls will come later.
