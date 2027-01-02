# Install

How to install Bayerz, with the installer or from its source code, and how to update it or go back
to an earlier version.

Bayerz is made of two programs that have to stay together: `bayerz`, the one you run, and
`bayerz-decode`, the isolated helper that reads RAW files. For now it supports Linux on x86-64.

## With the installer

Download the script, have a look at it if you like, and run it. It never asks for root, because
everything goes in your home folder.

```console
curl -fsSLO https://raw.githubusercontent.com/pankaspe/bayerz/main/install.sh
less install.sh      # every step is explained at the top
sh install.sh
```

The script picks the build that suits your processor and downloads it over HTTPS only. It then
checks the release's signature and checksum, makes sure the archive contains nothing but Bayerz's
files, and tries the new program before switching to it. You get one line for each step:

```console
sh install.sh --from ~/Downloads/bayerz

  Bayerz installer

  › Computer   linux-x86_64-v3 (a processor with AVX2)
  ✓ Files      SHA256SUMS and its signature (from ~/Downloads/bayerz)
  › Release    Bayerz 0.10.12
  ✓ Archive    bayerz-0.10.12-linux-x86_64-v3.tar.gz (SHA-256 matches)
  ✓ Install    ~/.local/share/bayerz/versions/0.10.12 (previous: 0.10.11)
  ✓ Link       ~/.local/bin/bayerz → ~/.local/share/bayerz/current/bayerz
  ✓ Menu       Bayerz is in the applications menu
  Bayerz 0.10.12 is installed. Start with bayerz help.
```

> [!TIP]
> Install `minisign` first (most distributions have it). The installer uses it to check that the
> release was signed with the project's key, and stops if the signature is wrong or minisign is
> missing. With `--no-signature` it relies on the checksum alone, which tells you the file wasn't
> damaged on the way, but not who made it.

> [!WARNING]
> If the archive doesn't match its checksum, nothing is installed and the version you had stays as
> it was. Try downloading it again, and tell us if it keeps failing.

The files go in `~/.local/share/bayerz`, with one folder per version, and `~/.local/bin/bayerz`
points to the one in use. If `~/.local/bin` is not in your `PATH`, the installer prints the line to
add for bash, zsh or fish. The installer also puts Bayerz in the applications menu, with its icon, and
among the programs that open RAW files ([launcher](../command-line/launcher.md)).

| Option | What it does |
| --- | --- |
| `--version X.Y.Z` | A given release instead of the latest. |
| `--from DIR` | Files you already downloaded: `SHA256SUMS`, `SHA256SUMS.minisig` and the archive. |

## Updates and going back

From the window, open the gear menu and choose **Check for updates** ([more about
it](../darkroom/window.md#updates)). From a terminal:

```console
bayerz update --check     # only look
bayerz update             # install the newer version
bayerz update --rollback  # back to the one you had
Back to 0.10.11; 0.10.12 is kept, and another --rollback returns to it.
```

Bayerz never looks for updates on its own. When you ask for one, it goes through the same checks as
an installation, replaces both programs in one step and keeps the version you had. `--rollback`
brings that version back at once, and a second `--rollback` returns to the new one.

## From source

You can always build Bayerz from its source code. All it needs is the Zig compiler, version 0.17.1
exactly, from `ziglang.org/download`; there are no libraries or other compilers to install.

```console
git clone --branch v0.16.11 https://github.com/pankaspe/bayerz.git
cd bayerz
zig build -Doptimize=fast       # about 3 minutes the first time
./zig-out/bin/bayerz version
bayerz 0.16.11
```

> [!NOTE]
> Zig still changes a lot between releases, so the build stops at once with any other version and
> tells you which one to get: `Bayerz builds with Zig 0.17.1 exactly, this is Zig 0.17.0`.

You will find the programs in `zig-out/bin/`. Keep them in the same folder, because Bayerz looks for
its helper next to itself. To run it from anywhere, copy both to a folder in your `PATH`, such as
`~/.local/bin`.

> [!WARNING]
> `bayerz update` doesn't touch a copy you built yourself (exit code 4). To update it, run `git
> fetch --tags`, check out the new tag and build again.

## Graphics card

Bayerz develops on the graphics card whenever it can, through Vulkan. Any card with a Vulkan driver
that offers compute should work; we test on an AMD Radeon RX 6650 XT and an Intel UHD 620. If you
don't have one, or if the card fails, the processor does the same work more slowly.

```console
bayerz render photo.ORF -o photo.jpg
photo.jpg: jpeg, 3888 × 5184, 8-bit, 1785854 bytes (gpu: AMD Radeon RX 6650 XT (RADV NAVI23))
bayerz render photo.ORF -o photo-cpu.jpg --backend cpu
photo-cpu.jpg: jpeg, 3888 × 5184, 8-bit, 1785790 bytes (cpu)
```

The end of each line tells you where the picture was developed. The two pictures are the same to
within one 8-bit step.

## Check it works

```console
bayerz version
bayerz info photo.ORF
bayerz darkroom photo.ORF
```

> [!TIP]
> To remove a Bayerz put there by the installer, run `bayerz launcher --remove` and then `rm -r
> ~/.local/share/bayerz ~/.local/bin/bayerz`. Your photos and their edits stay where they are, but
> the Library's galleries go, because they are kept in that folder: copy `galleries.txt` first if you
> want them back one day.
