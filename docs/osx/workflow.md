# Workflow: from a branch to `main`

Two people develop at once: the maintainer on Linux (the interface, the modules) and the macOS
contributor (Metal). The rules below keep `main` always green and the conflicts small.

## Branches

- `main` is protected by habit: **never push to it**. It moves only by merging a reviewed pull
  request (or by the maintainer).
- One branch per step of `plan.md`, named `osx/<step>-<short-name>`, e.g. `osx/m0-native-tests`,
  `osx/m2-objc-runtime`.
- Before opening a pull request, and whenever `main` moves under you: `git fetch` and
  `git rebase origin/main`. No merge commits on the branch.
- Keep pull requests **small**: one step, or a part of one that makes sense alone and leaves
  every gate green. A pull request over ~1 500 changed lines (excluding generated bindings and
  tests) should be split.

## Files you own and files you share

| Yours (change freely) | Shared (keep the change minimal and say why in the PR) |
|---|---|
| `docs/osx/*` | `build.zig`, `build.zig.zon` |
| new code for macOS and Metal (e.g. `src/gpu/metal/`, `src/platform/desktop/macos.zig`, `tools/spirv_msl.zig`) | `src/gpu/*` (Vulkan backend) |
| their tests | `src/kernels/*` (the pixel math: CPU and GPU) |
| `bench/baselines/<your-host>.zon` | `src/cli/*`, `src/isolate/*` |

Never change: `CHANGELOG.md` (the maintainer writes it from your PRs), `README.md` (ask),
`site/`, versions in `build.zig.zon`, tags, releases.

A change to the pixel math (`src/kernels/`) must keep the CPU results **bit for bit** unless the
pull request says why not: the golden tests pin them.

## Commits

- English, imperative, concise subject; a body when the why is not obvious.
  Example: `Add the Objective-C runtime bindings: classes, selectors, msgSend by signature`.
- **No `Co-Authored-By` and no AI attribution of any kind** in commits or pull requests, even
  if a tool suggests it. Credit to the AI lives only in the README's "Credits".
- Every commit builds and passes `zig build test`; squash fix-ups before asking for review.
- Never commit RAW files, pictures, keys, `CLAUDE.md`, `.claude/`, `zig-out/`, `.zig-cache/`.

## Opening a pull request

Title like a commit subject. Body in this order:

1. **What**: the step of `plan.md` and what changed.
2. **Why**: decisions taken and alternatives rejected (one line each).
3. **Tests**: what is tested and how; the output summary of every gate (see `rules.md`),
   e.g. `zig build test: 812/820 passed, 8 skipped`. Say which tests are skipped and why.
4. **Measurements**: for anything on the GPU path, numbers from the M1 (median of several runs,
   cold and warm where it matters) and the CPU backend's number for the same work.
5. **Shared files touched**: list them, one line each on why.
6. **Open points**: what is left, what you are unsure of, anything added to `buglog.md`.

Update `plan.md` (the step's state), `benchmarks.md` and `buglog.md` **in the same pull
request**.

## Review and merge

- The maintainer reviews every pull request with Claude Code: correctness first (memory,
  bounds, error paths, leaks, behaviour against the CPU reference), then the rules, then style.
- Findings come back as review comments. Fix each one in a new commit on the branch (with a
  test when it is a bug), answer the comment, push; squash before the merge if asked.
- The maintainer merges once the review is clean and the gates pass on Linux too (the
  maintainer runs them: the Linux GPU, the golden tests, `memcheck`, the Windows build).
- Questions that need a decision (an API shape shared with the Vulkan backend, a new
  dependency on a system framework, anything in "Not now" of `README.md`): open a draft pull
  request or an issue **before** writing the code.

## Versions

The maintainer owns versioning. Your merged work goes into the next version's changelog with
the maintainer's wording. A step of `plan.md` is not a version by itself.
