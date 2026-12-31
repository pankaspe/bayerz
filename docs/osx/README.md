# Bayerz on macOS: start here

This folder is for anyone who wants to help with Bayerz on macOS: what the project is, how it is
built, how work reaches `main`, and the plan for the port. Start from
[`CONTRIBUTING.md`](../../CONTRIBUTING.md): the small tasks, marked
[help wanted](https://github.com/pankaspe/bayerz/labels/help%20wanted), need only their own issue and
the rules here. Read the rest before a large piece of work. If you work with an AI assistant, have it
read these pages too.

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
| Tests (Metal ≡ CPU), benchmarks on your Mac, bug log | |

Several people may be at work: before starting a step of the plan, say so in its issue, or open one.
The decoder's sandbox on macOS is an open question (`plan.md`, step M5): its design is agreed in an
issue before any code.

## Where it stands

Both programs and every test **build** for `aarch64-macos`, from a Mac or from any other system:
`zig build check-ports` builds them all, for macOS and Windows, and is run before every version. They
have **never run** on a Mac. What to expect there today:

| | On macOS |
|---|---|
| Commands that read no RAW (`help`, `version`, presets…) | Should work |
| Reading a RAW file | Refused, with the reason: there is no sandbox for the decoder yet, and Bayerz never reads a RAW without one |
| The GPU | None found (no Vulkan): the CPU does the work |
| `bayerz darkroom` | Says it cannot open its window |
| The Library's folders | Not watched, and nothing goes to the trash |

What is different on each system sits in one place, behind the same names everywhere:

| What | Where | On macOS today |
|---|---|---|
| The decoder's isolation | `src/isolate/system.zig` (Linux: `src/isolate/linux/`) | `src/isolate/unsupported.zig` |
| Window, file dialog, file manager, browser | `src/platform/desktop/` | `src/platform/desktop/unsupported.zig` |
| Folders watched for changes | `src/library/Watch.zig` | `src/library/NoWatch.zig` |
| Linux's system calls | `core.linux`, empty on other systems | nothing to call |
| Files' permissions | `core.permissions(0o644)` | the same as on Linux |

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
   Both build from Linux; what fails when they run on a Mac is the first thing to find out (step
   M0 in `plan.md`).
4. Test pictures: RAW files are not in the repository, and git ignores them. The tests make their
   own. For a real photo take one from <https://raw.pixls.us> (public domain) and keep it under
   `test/`; never commit it.

## If you use an AI assistant

The project's own `CLAUDE.md` and notes are local to the maintainer's machine (git-ignored).
With Claude Code, create **your own** `CLAUDE.md` at the repository root (it stays untracked,
`.gitignore` already covers it) with this content; other assistants have a file of their own for it:

```markdown
# Bayerz — macOS / Metal contributor

Read before any task: @docs/osx/README.md @docs/osx/workflow.md @docs/osx/rules.md
Read before GPU work: @docs/osx/gpu.md
Current plan and state: @docs/osx/plan.md
Source, comments, commits and docs in English.
Never add Co-Authored-By or any AI attribution to commits or pull requests.
```

Keep personal, machine-specific notes there or in `.claude/notes/` (also ignored), not in
`docs/osx/`.

## Who does what

- **You**: work on a branch of your fork, run the gates on your Mac (and the benchmarks, when speed
  is involved), keep `plan.md`, `buglog.md` and `benchmarks.md` in this folder current for what you
  do, open pull requests.
- **Maintainer** (owner of the repository): continues the main development on Linux, reviews
  every pull request (with Claude Code), merges, tags versions and makes releases. Only the
  maintainer signs releases; the release key never leaves their machine.
