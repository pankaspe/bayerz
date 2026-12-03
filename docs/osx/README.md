# Bayerz on macOS: start here

This folder is everything a contributor working on macOS needs: what the project is, how it is
built, how work reaches `main`, and the plan for the Metal backend. It is written for a person
and for the AI assistant they work with (Claude Code); both should read it in the order below.

## What Bayerz is

A RAW photo developer written entirely in Zig 0.17.1, with **no third-party code**: only the
Zig standard library and the operating system's own APIs. A RAW file is untrusted input: it is
parsed only in a separate, sandboxed executable (`bayerz-decode`). The pixel pipeline runs on
the **GPU first** (Vulkan compute on Linux and Windows), with a CPU backend that is both the
fallback and the reference every GPU kernel is checked against.

macOS has no Vulkan. The work described here gives Bayerz a **Metal** backend, so that the same
pipeline runs on Apple GPUs, measured and checked against the CPU like every other backend.

## Scope of the macOS work

| In scope now | Not now (ask first) |
|---|---|
| Building and testing natively on `aarch64-macos` | The window and the interface (Cocoa platform layer) |
| Objective-C runtime and Metal bindings, written by hand | Release archives and signing for macOS |
| The Metal backend: device, buffers, kernels, the developing chain | Changes to modules, edits, the CLI's behaviour |
| Getting the kernels' code to Metal (see `gpu.md`) | Anything in `site/` |
| Tests (Metal ≡ CPU), benchmarks on the M1, bug log | |

The decoder's sandbox on macOS is an open question (`plan.md`, step M5): ask before starting it.

## Reading order

1. This file.
2. [`workflow.md`](workflow.md): branches, pull requests, commits, review. **Binding.**
3. [`rules.md`](rules.md): principles, code conventions, quality gates, Zig 0.17 traps.
   **Binding.**
4. [`gpu.md`](gpu.md): how the GPU backend works today and what Metal must provide.
5. [`plan.md`](plan.md): the steps, in order, with their state.
6. [`buglog.md`](buglog.md) and [`benchmarks.md`](benchmarks.md): kept up to date as you go.

Project-wide documents that also apply: `README.md` (what the program does), `CHANGELOG.md`
(history), `docs/buglog.md` (anomalies on Linux and Windows, including "GPU surprises" in the
SPIR-V backend), `docs/benchmarks.md` (measurements on the main Linux machine).

## Setting up

1. **Zig 0.17.1 exactly**, `aarch64-macos` build from <https://ziglang.org/download/>. The build
   refuses any other version. Put it on `PATH`; `zig version` must print `0.17.1`.
2. Xcode Command Line Tools (`xcode-select --install`): needed for the system's SDK (Metal and
   Foundation frameworks, `libobjc`). No Xcode project, no Swift, no package managers in the
   build: the build is `zig build` only.
3. Clone, then check the build:
   ```sh
   git clone https://github.com/pankaspe/bayerz.git && cd bayerz
   zig build --summary line
   zig build test --summary line
   ```
   The whole tree already **cross-compiles** for `aarch64-macos` from Linux; it has never run
   on a Mac. What fails natively is the first thing to find out (step M0 in `plan.md`).
4. Test pictures: `*.ORF`/`*.DNG` files are not in the repository (photos have their own
   copyright, and the patterns are git-ignored). The maintainer sends the reference OM-1 file
   (`_8310007.ORF`) separately; keep it under `test/`, never commit it.

## Telling your Claude Code about the project

The project's own `CLAUDE.md` and notes are local to the maintainer's machine (git-ignored).
Create **your own** `CLAUDE.md` at the repository root (it stays untracked, `.gitignore`
already covers it) with this content:

```markdown
# Bayerz — macOS / Metal contributor

Read before any task: @docs/osx/README.md @docs/osx/workflow.md @docs/osx/rules.md
Read before GPU work: @docs/osx/gpu.md
Current plan and state: @docs/osx/plan.md
Converse with me in Italian; source, comments, commits and docs in English.
Never add Co-Authored-By or any AI attribution to commits or pull requests.
```

Keep personal, machine-specific notes there or in `.claude/notes/` (also ignored), not in
`docs/osx/`.

## Who does what

- **macOS contributor**: works on a branch, runs the gates and the benchmarks on the M1, keeps
  `plan.md`, `buglog.md` and `benchmarks.md` in this folder current, opens pull requests.
- **Maintainer** (owner of the repository): continues the main development on Linux, reviews
  every pull request (with Claude Code), merges, tags versions and makes releases. Only the
  maintainer signs releases; the release key never leaves their machine.
