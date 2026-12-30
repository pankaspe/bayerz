# update

Install the latest signed release, or go back to the previous version with one command.

```console
bayerz update [--check | --rollback]
```

Looks for a newer release on GitHub, checks its checksum and its signature against the key built
into Bayerz, and tries the new program before switching to it. Both programs change together in one
step, and the version you were using is kept. If any check fails, nothing changes. Bayerz never
looks for updates on its own.

```console
$ bayerz update
Downloading bayerz-0.10.12-linux-x86_64-v3.tar.gz...
Updated to 0.10.12: signature and checksum verified. 0.10.11 stays for 'bayerz update --rollback'.
```

| Option | What it does |
| --- | --- |
| `--check` | Only say whether a newer release exists. |
| `--rollback` | Go back to the version kept by the last update; another `--rollback` returns. |

> [!NOTE]
> This works on a copy installed by the installer. A copy from a package manager, or one you built
> yourself, is left alone (exit code 4), and you update it the way you installed it. `--check` works
> on any copy.

You can do the same in the window from the gear menu, step by step. See [Check for
updates](../darkroom/window.md#updates).

If GitHub stops answering for 30 seconds, the download stops and nothing changes. If the latest
release on GitHub is older than yours, Bayerz tells you. Only one update can run at a time, so a
second one stops and says why. Nothing changes either if another version was installed while this
one was downloading.
