# variant

List, create, switch, rename or delete the variants of a photo’s edit.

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

Names have 1 to 32 characters from `a-z 0-9 _ -` and start with a letter. The photo must exist, and
Bayerz creates the sidecar when it is needed.
