# Releasing Bayerz

What a release is, how it is made, and how anyone checks it.

## What is published

For version `X.Y.Z`, on the GitHub release `vX.Y.Z`:

| File | What |
|---|---|
| `bayerz-X.Y.Z-linux-x86_64-v3.tar.gz` | Linux, x86-64 with AVX2 (processors from 2013 on: Haswell, Zen). The one to use. |
| `bayerz-X.Y.Z-linux-x86_64-v2.tar.gz` | Linux, x86-64 without AVX2 (older or low-power processors): same pictures, about half the speed on the CPU. |
| `SHA256SUMS` | The SHA-256 of each archive, in `sha256sum` format. |
| `SHA256SUMS.minisig` | The minisign signature of `SHA256SUMS`. |

Each archive holds one folder, `bayerz-X.Y.Z-PLATFORM/`, with `bayerz`, `bayerz-decode` and
`LICENSE`. Both programs need glibc 2.28 or later (`bayerz-decode` is static and needs none);
the GPU needs a Vulkan 1.2 driver, else the CPU is used.

One signature covers everything: it proves `SHA256SUMS` is ours, and `SHA256SUMS` proves each
archive.

## Checking a download

With [minisign](https://jedisct1.github.io/minisign/) and the public key below:

```sh
minisign -Vm SHA256SUMS -P RW...   # the key in "Public key"
sha256sum -c --ignore-missing SHA256SUMS
```

Without minisign, `sha256sum -c` alone only proves the file was not damaged on the way, not who
made it: anyone who can replace the archive can replace `SHA256SUMS` too.

## Public key

Not yet generated (the first signed release is the first with `bayerz update`).

## The signing key

- Made once with `zig build sign -- keygen SECRET.key bayerz.pub`, on the machine that will
  keep it, encrypted with a password (scrypt at minisign's cost: 1 GiB, a few seconds).
- `SECRET.key` lives **offline** (a USB stick, kept unplugged), with a second copy elsewhere.
  It never enters the repository, a cloud folder, or a machine an AI assistant runs on.
- The public key goes into this file and into `src/dist/bayerz.pub`, built into the program (`bayerz update` checks with it).
- If the key is lost: a new key, announced in the README and on the website, and an update
  that carries it must be signed by the old one if it still exists; otherwise users have to
  install by hand once.

## Making a release

1. The version's gates are green and the commit is tagged `vX.Y.Z` (`CLAUDE.md`, workflow).
2. Build, from a clean checkout of the tag:

   ```sh
   zig build release -Drelease-time=$(git log -1 --format=%ct)
   ```

   This writes `zig-out/release/`: the archives and `SHA256SUMS`. The same commit gives the
   same bytes on any machine, in any folder (fixed file time, owner and modes; Zig 0.17.1,
   no build paths in the stripped programs).
3. **Reproduce** on a second machine (the laptop, or a fresh checkout in another folder with an
   empty `ZIG_GLOBAL_CACHE_DIR`): its `SHA256SUMS` must be the same file. If they differ, do
   not publish: find out why first.
4. Sign, with the key plugged in:

   ```sh
   zig build sign -- sign /path/to/SECRET.key zig-out/release/SHA256SUMS
   zig build sign -- verify src/dist/bayerz.pub zig-out/release/SHA256SUMS
   ```

   The signature is checked against the key before it is written, and once more here.
5. Unplug the key. Publish the four files on the GitHub release `vX.Y.Z`
   (`gh release create vX.Y.Z zig-out/release/*`), with the changelog's entry as its notes.
6. Download them back from GitHub into an empty folder and check them as a user would
   (`minisign -Vm`, `sha256sum -c`), then unpack one and run `bayerz version`.
