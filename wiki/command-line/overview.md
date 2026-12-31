# Overview

All the commands, the options they share, JSON output and exit codes.

```console
bayerz [OPTIONS] COMMAND [ARGS]
```

| Command | What it does |
| --- | --- |
| `darkroom` | Open photos in the darkroom, a window to develop them by eye. |
| `info` | Show what a RAW file says about itself. |
| `dump` | Write a RAW file’s sensor data or embedded preview to a file. |
| `render` | Develop RAW files to PNG, TIFF, JPEG or WebP, one or many. |
| `preview` | Develop a small picture of a RAW file, quickly. |
| `variant` | List, create, switch to, rename or delete the variants of a picture’s edit. |
| `snapshot` | List, pin, name or unpin snapshots of a picture’s edit, or make a variant of one. |
| `rate` | Show or set a photo's rating: 1 to 5 stars, reject, or none. |
| `tag` | Show a photo's tags, add some or take them away. |
| `preset` | Save part of an edit under a name, and apply it to other pictures. |
| `edit` | Change a picture’s edit: set parameters, masks, remove or reset instances, paste another’s, undo, redo. |
| `get` | Show the values of a picture’s edit. |
| `modules` | List the processing modules and their parameters. |
| `analyze` | Measure clipping and tones of a picture as developed. |
| `compare` | Show how an edit changes a picture. |
| `mcp` | Let AI agents use the commands. |
| `update` | Install the latest release (`--check` only looks). |
| `launcher` | Put Bayerz in the applications menu (`--remove` takes it out). |
| `help [COMMAND]` | Show help for Bayerz or for one command. |
| `version` | Print the version. |

## Options for every command

| Option | What it does |
| --- | --- |
| `--json` | Machine-readable output: exactly one JSON document on standard output. Errors are JSON too. |
| `-h, --help` | Help, for the command when one is given. |
| `-V, --version` | The version. |

## Exit codes

| Code | What it means |
| --- | --- |
| `0` | Success. |
| `1` | The operation failed (input/output, out of memory…). |
| `2` | The command line could not be understood. |
| `3` | An input file is malformed or damaged. |
| `4` | Valid input that Bayerz does not handle yet (the message says why). |
| `70` | A build with safety checks leaked memory: a bug in Bayerz, please report it. |

Bayerz replaces a file (a picture or a sidecar) only when the new one is complete, so an interrupted
command never leaves half a file.
