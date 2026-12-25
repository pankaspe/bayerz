# update

Install the latest release, signed; go back with one command.

```console
bayerz update [--check | --rollback]
```

Looks for a newer release on GitHub, checks its signature against the key built into Bayerz and its checksum, tries the new program, then switches to it: both programs change together, in one step, and the version in use stays. Nothing changes unless every check passes. Bayerz never looks for updates on its own.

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
> It works on a copy installed by the installer. A copy from a package manager, or one built by hand, is left alone (exit code 4): update it the way it was installed. `--check` works on any copy.

The window does the same, step by step, from the gear menu: [Check for updates](../darkroom/window.md#updates).

If GitHub stops answering for 30 seconds the download gives up, and nothing changes. If the latest release on GitHub is older than yours, Bayerz says so instead of calling itself up to date. Two updates never run at once: the second stops and says why. If another version was installed while this one was downloading, nothing changes either.
