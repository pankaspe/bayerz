# Releasing Bayerz

What a release is, how it is made, and how anyone checks it.

## What is published

For version `X.Y.Z`, on the GitHub release `vX.Y.Z`:

| File | What |
|---|---|
| `bayerz-X.Y.Z-linux-x86_64-v3.tar.gz` | Linux, x86-64 with AVX2 (processors from 2013 on: Haswell, Zen). The one to use. |
| `bayerz-X.Y.Z-linux-x86_64-v2.tar.gz` | Linux, x86-64 without AVX2 (older or low-power processors): same pictures, about half the speed on the CPU. |
| `CHANGELOG.md` | What changed in every version: the window shows the part that is new before an update. |
| `SHA256SUMS` | The SHA-256 of each archive and of `CHANGELOG.md`, in `sha256sum` format. |
| `SHA256SUMS.minisig` | The minisign signature of `SHA256SUMS`. |

Each archive holds one folder, `bayerz-X.Y.Z-PLATFORM/`, with `bayerz`, `bayerz-decode` and
`LICENSE`. Both programs need glibc 2.28 or later (`bayerz-decode` is static and needs none);
the GPU needs a Vulkan 1.2 driver, else the CPU is used.

One signature covers everything: it proves `SHA256SUMS` is ours, and `SHA256SUMS` proves each
file.

## Checking a download

With [minisign](https://jedisct1.github.io/minisign/) and the public key below:

```sh
minisign -Vm SHA256SUMS -P RWTnk4uApDJ/cyMnsKAUPtes+l3DawyVhuXJX6G+QoQWeVdbPnmZnXHJ
sha256sum -c --ignore-missing SHA256SUMS
```

Without minisign, `sha256sum -c` alone only proves the file was not damaged on the way, not who
made it: anyone who can replace the archive can replace `SHA256SUMS` too.

## Public key

```
RWTnk4uApDJ/cyMnsKAUPtes+l3DawyVhuXJX6G+QoQWeVdbPnmZnXHJ
```

Key ID `737F32A4808B93E7`, made 2026-12-31; it replaces `238D0F9875368EC6`, retired before the first public release. The same as `src/dist/bayerz.pub` and
`install.sh`'s `PUBKEY`.

## The signing key

- Made once with `zig build sign -- keygen SECRET.key bayerz.pub`, on the machine that will
  keep it, encrypted with a password (scrypt at minisign's cost: 1 GiB, a few seconds).
- `SECRET.key` lives **offline** (a USB stick, kept unplugged), with a second copy elsewhere.
  It never enters the repository, a cloud folder, or a machine an AI assistant runs on.
- The public key goes into this file, into `src/dist/bayerz.pub` (built into the program:
  `bayerz update` checks with it) and into `install.sh`'s `PUBKEY` line; `zig build test`
  fails while the two differ.
- If the key is lost: a new key, announced in the README and on the website, and an update
  that carries it must be signed by the old one if it still exists; otherwise users have to
  install by hand once.

## Making a release

1. The version's gates are green and the commit is tagged `vX.Y.Z` (`CLAUDE.md`, workflow).
2. Build, from a clean checkout of the tag:

   ```sh
   zig build release -Drelease-time=$(git log -1 --format=%ct)
   ```

   This writes `zig-out/release/X.Y.Z/`, one folder per version: the archives, `CHANGELOG.md` and `SHA256SUMS`.
   The same commit gives the same bytes on any machine, in any folder (fixed file time, owner
   and modes; Zig 0.17.1, no build paths in the stripped programs).
   It also keeps the same programs with their symbols in `zig-out/release-symbols/X.Y.Z/`: do
   not publish them, do not lose them. A crash in a user's log gives addresses (`bayerz
   0x1753350`), which `addr2line -Cfipe zig-out/release-symbols/X.Y.Z/bayerz-PLATFORM 0x1753350`
   turns into lines; the log's start says which processor type the program was built for.
3. **Reproduce** on a second machine (the laptop, or a fresh checkout in another folder with an
   empty `ZIG_GLOBAL_CACHE_DIR`): its `SHA256SUMS` must be the same file. If they differ, do
   not publish: find out why first.
4. Sign, with the key plugged in:

   ```sh
   zig build sign -- sign /path/to/SECRET.key zig-out/release/X.Y.Z/SHA256SUMS
   zig build sign -- verify src/dist/bayerz.pub zig-out/release/X.Y.Z/SHA256SUMS
   ```

   The signature is checked against the key before it is written, and once more here.
5. Unplug the key. Publish the five files on the GitHub release `vX.Y.Z`
   (`gh release create vX.Y.Z zig-out/release/X.Y.Z/*`), with the changelog's entry as its notes.
6. Download them back from GitHub into an empty folder and check them as a user would
   (`minisign -Vm`, `sha256sum -c`), then unpack one and run `bayerz version`.

## Installing: `install.sh`

POSIX `sh`, at the repository's root, short enough to read before running (each step is
explained at its top). Run as the user, never as root (it refuses):

1. Picks `linux-x86_64-v3` when `/proc/cpuinfo` lists AVX2, else `-v2`.
2. Downloads `SHA256SUMS` and `SHA256SUMS.minisig` from `releases/latest/download/` (or
   `releases/download/vX.Y.Z/` with `--version X.Y.Z`) with curl or wget, HTTPS only, redirects
   included. `--from DIR` takes the three files from a folder instead.
3. Checks the signature with `minisign` against the key in the script and stops (exit 3) when
   it does not hold. Without minisign (or a script with no key) it stops as well, says how to
   get minisign, and goes on only with `--no-signature`, after saying why the checksum alone
   does not prove who made the archive. `--no-signature` needs curl: wget cannot refuse a
   redirect away from HTTPS. wget's downloads are bounded by a file size limit.
4. Takes the one archive for its platform, checks its SHA-256 (exit 3 on a mismatch), and
   checks it holds exactly the folder and its three files.
5. Refuses a release older than the installed one unless it was asked for with `--version`.
6. Unpacks into `versions/.X.Y.Z.partial/`, renames it to `versions/X.Y.Z/` (a folder of that
   name, which `previous` may point to, is set aside and comes back if anything fails), runs
   `bayerz version` from there (anything but `bayerz X.Y.Z` removes it), points `previous` at
   the old `current` and `current` at the new version, then links `~/.local/bin/bayerz` (never
   over a file or link that is not its own), and tells how to add `~/.local/bin` to the PATH.
7. Runs `bayerz launcher`: the entry in the applications menu and its icon, embedded in the
   program (the archive keeps its three files). A version without the command is installed all
   the same. An update writes them at the new version's first window (`src/dist/launcher.zig`).

The root is `$XDG_DATA_HOME/bayerz` when that is set, else `~/.local/share/bayerz`. Run again on
the installed version, it changes nothing. Removing Bayerz: `bayerz
launcher --remove`, then `rm -r ~/.local/share/bayerz ~/.local/bin/bayerz` (the Library's galleries
are in the first folder). Its tests (`tests/install_sh_test.zig`, in `zig build test`) run it under
dash on releases signed with a test key.

## How `bayerz update` installs

The layout it changes (made by `install.sh`; the folder is `~/.local/share/bayerz`):

```
ROOT/versions/X.Y.Z/   bayerz, bayerz-decode, LICENSE
ROOT/current  -> versions/X.Y.Z        what runs; ~/.local/bin/bayerz -> ROOT/current/bayerz
ROOT/previous -> versions/A.B.C        what `bayerz update --rollback` goes back to
```

Bayerz finds its helper next to its real path, so both programs always come from the same
folder. An update, run only when asked:

1. Downloads `SHA256SUMS` and `SHA256SUMS.minisig` from `releases/latest/download/` over HTTPS
   (redirects followed by hand, each to HTTPS; sizes bounded) and checks the signature against
   the key built into the program (`src/dist/bayerz.pub`, read at build time; a build without
   it cannot update). Nothing in `SHA256SUMS` is read before the signature holds.
2. Takes the one archive listed for its own platform (`linux-x86_64-v3` or `-v2`, as it was
   built); stops unless that version is newer than its own, so an old release served again
   is never installed. A signed release older than its own is reported as such, not as "up to
   date": the release page may be stale.
3. Downloads the archive from `releases/download/vX.Y.Z/`, checks its SHA-256, and unpacks it
   in memory: exactly the folder and its three files, nothing else (no links, no other
   paths).
4. Takes `ROOT/.lock` (an update or rollback started meanwhile stops at once), writes
   `versions/.X.Y.Z.partial/`, syncs each file, renames it to `versions/X.Y.Z/` (an older
   folder of that name is set aside, to come back on failure), and runs
   `versions/X.Y.Z/bayerz version`: unless it answers `bayerz X.Y.Z`, the folder is removed and
   nothing changes.
5. Points `previous` at the current version, then `current` at the new one, each in one
   rename; versions neither link points to are then removed as well as they can be (one that
   cannot be is a warning: the update is done). Downloads give up after 30 s without a byte.

The window (gear menu → Check for updates) takes the same steps, after showing what
`CHANGELOG.md` says is new, checked against the signed `SHA256SUMS`.

`--check` stops after step 2; `--rollback` swaps the two links. A program whose real path is
not `ROOT/versions/NAME/bayerz` with `ROOT/current` a link to `versions/NAME` (a package
manager's, a copy by hand, a build) is never changed: `--check` still tells it about a newer
release. Releases must be downloadable without an account: the repository has to be public.
