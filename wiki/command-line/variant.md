# variant

List, create, switch to, rename or delete the variants of a photo’s edit.

```console
bayerz variant FILE [list | create NAME [--from VARIANT] | switch NAME | rename NAME NEW | delete NAME]
```

| Option | What it does |
| --- | --- |
| `list` | The default: the variants, the current one marked `*`. |
| `create NAME [--from VARIANT]` | A copy of the current variant (or of VARIANT), history included; it becomes current. |
| `switch NAME` | Makes NAME current. |
| `rename NAME NEW` | Gives it another name. |
| `delete NAME` | Removes it. The only one cannot be deleted; deleting the current one makes the first current. |

Names are 1 to 32 of `a-z 0-9 _ -`, starting with a letter. The picture must exist; the sidecar is created when needed.
