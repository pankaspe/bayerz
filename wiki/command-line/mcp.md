# mcp

Let AI agents use Bayerz, through the same commands as people.

```console
bayerz mcp
```

A Model Context Protocol server over standard input and output. Each tool is one of the commands in this section: its arguments are the command’s, its result is what the command prints with `--json`, and `preview` also returns the picture, so the agent can see it.

Tools: `info`, `modules`, `get`, `edit_set`, `edit_remove`, `edit_reset`, `edit_paste`, `edit_mask`, `edit_named_mask`, `edit_rename_mask`, `edit_delete_mask`, `edit_detach_mask`, `edit_retouch_add`, `edit_retouch_remove`, `edit_pick_white`, `edit_auto_range`, `edit_undo`, `edit_redo`, `edit_off`, `edit_on`, `variants`, `snapshots`, `rate`, `preset_list`, `preset_show`, `preset_save`, `preset_apply`, `analyze`, `compare`, `render`, `preview`.

## Connecting an agent

Register `bayerz mcp` as a stdio server. With Claude Code:

```console
claude mcp add bayerz -- bayerz mcp
```

> [!NOTE]
> Each call is one run of the program: the graphics card is set up again every time. A server that stays warm between calls comes later.
