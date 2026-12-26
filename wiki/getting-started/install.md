# Install

Two ways to get Bayerz: the installer, or from source with one compiler; and how to keep it up to date or go back.

Bayerz is two programs that always travel together: `bayerz`, the one you run, and `bayerz-decode`, the sealed helper that reads RAW files. Linux on x86-64 is what is supported today.

## With the installer

Download the script, read it, run it. It never asks for root: everything goes in your home folder.

```console
curl -fsSLO https://raw.githubusercontent.com/pankaspe/bayerz/main/install.sh
less install.sh      # every step is explained at the top
sh install.sh
```

It picks the build for your processor, downloads over HTTPS only, checks the release’s signature and checksum, makes sure the archive holds only Bayerz’s files, tries the new program, and only then switches to it. Each step gets one line:

```console
sh install.sh --from ~/Downloads/bayerz

  Bayerz installer

  › Computer   linux-x86_64-v3 (a processor with AVX2)
  ✓ Files      SHA256SUMS and its signature (from ~/Downloads/bayerz)
  › Release    Bayerz 0.10.12
  ✓ Archive    bayerz-0.10.12-linux-x86_64-v3.tar.gz (SHA-256 matches)
  ✓ Install    ~/.local/share/bayerz/versions/0.10.12 (previous: 0.10.11)
  ✓ Link       ~/.local/bin/bayerz → ~/.local/share/bayerz/current/bayerz
  Bayerz 0.10.12 is installed. Start with bayerz help.
```

> [!TIP]
> Install `minisign` first (it is in most distributions): the installer checks that the release was signed with the project’s key and stops if it was not, or if minisign is missing. `--no-signature` installs on the checksum alone, which only proves the file was not damaged on the way, not who made it.

> [!WARNING]
> If the archive does not match its checksum, nothing is installed and the version you had stays as it was. Download it again; if it keeps failing, tell us.

Files go in `~/.local/share/bayerz`, one folder per version, and `~/.local/bin/bayerz` points to the current one. If `~/.local/bin` is not in your `PATH`, the installer prints the one line to add for bash, zsh or fish.

| Option | What it does |
| --- | --- |
| `--version X.Y.Z` | A given release instead of the latest. |
| `--from DIR` | Files you already downloaded: `SHA256SUMS`, `SHA256SUMS.minisig` and the archive. |

## Updates and going back

In the window: gear menu → **Check for updates** ([how it goes](../darkroom/window.md#updates)). Or in a terminal:

```console
bayerz update --check     # only look
bayerz update             # install the newer version
bayerz update --rollback  # back to the one you had
Back to 0.10.11; 0.10.12 is kept, and another --rollback returns to it.
```

Bayerz never looks for updates on its own. An update is checked exactly like an installation, switches both programs in one step, and keeps the version it replaces, so `--rollback` brings it back at once, and another `--rollback` returns.

## From source

Bayerz can always be built from source. It needs one thing: the Zig compiler, version 0.17.1 exactly, from `ziglang.org/download`. No other libraries, no other compilers.

```console
git clone --branch v0.14.11 https://github.com/pankaspe/bayerz.git
cd bayerz
zig build -Doptimize=fast       # about 3 minutes the first time
./zig-out/bin/bayerz version
bayerz 0.14.11
```

> [!NOTE]
> Zig still changes from one release to the next, so any other version is refused at once,
> with one line saying which one to get: `Bayerz builds with Zig 0.17.1 exactly, this is Zig 0.17.0`.

The programs land in `zig-out/bin/`. Keep them together: Bayerz looks for its helper next to itself. To use it from anywhere, copy both to a folder in your `PATH`, such as `~/.local/bin`.

> [!WARNING]
> A copy built by hand is yours to manage: `bayerz update` leaves it alone (exit code 4). Update it the way you built it: `git fetch --tags`, check out the new tag, build again.

## Graphics card

Bayerz develops on the graphics card through Vulkan when it can. Any card with a Vulkan driver that offers compute should do: it is tested on an AMD Radeon RX 6650 XT and an Intel UHD 620. Without one, or when the card fails, the processor does the same work, only slower.

```console
bayerz render photo.ORF -o photo.jpg
photo.jpg: jpeg, 3888 × 5184, 8-bit, 1785854 bytes (gpu: AMD Radeon RX 6650 XT (RADV NAVI23))
bayerz render photo.ORF -o photo-cpu.jpg --backend cpu
photo-cpu.jpg: jpeg, 3888 × 5184, 8-bit, 1785790 bytes (cpu)
```

The end of the line says where the picture was developed. The two pictures agree to within one 8-bit step.

## Check it works

```console
bayerz version
bayerz info photo.ORF
bayerz darkroom photo.ORF
```

> [!TIP]
> To remove Bayerz installed by the installer: `rm -r ~/.local/share/bayerz ~/.local/bin/bayerz`. Your photos and their edits are not touched.
