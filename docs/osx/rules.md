# Rules: principles, code, gates

These are the project's rules as the maintainer applies them; a pull request is reviewed
against them.

## Principles (in order: when two collide, the higher wins)

1. **Correctness and security.** No input, however malformed, may crash the main process,
   corrupt memory or exhaust the machine. Bounds are checked at every boundary.
2. **Performance, measured.** The GPU is the primary backend. A claim of speed comes with a
   number measured on real hardware; a guess is not a reason.
3. **Ease of use.** Sensible defaults; hard things made simple, never hidden.
4. **Leanness.** Few things, done very well.
5. **No redundancy.** Every fact (a parameter, a limit, a kernel) is defined once; any other
   form of it is derived at compile time. The pixel math of a kernel is written **once**, in
   Zig, and runs on the CPU and on every GPU backend.
6. **Automation first.** Everything works from the CLI, with machine-readable output.

## Dependencies

- **Zero third-party code.** Only Zig 0.17.1's standard library and the OS. On macOS that means
  libSystem, `libobjc` and the system frameworks (Foundation, Metal), reached through the
  Objective-C runtime with bindings we write ourselves. No MoltenVK, no metal-cpp, no SPIRV-Cross,
  no Swift or Objective-C source files, no Xcode project.
- External tools may be used to **compare** or check (e.g. `xcrun metal` to validate generated
  shading code by hand), never as a step of the build or a run-time dependency.
- Third-party *data* only with a licence compatible with AGPL-3.0-or-later, recorded in
  `THIRD_PARTY.md`.

## Code

- **Read the standard library's source** when unsure of an API
  (`$(zig env | grep std_dir)`); Zig 0.17 changed many APIs and memory of older versions is
  often wrong. Never guess.
- Style: the official Zig style guide. `camelCase` functions, `TitleCase` types, `snake_case`
  variables and fields; file-structs (`Foo.zig`) for types with methods.
- Errors are specific error sets per subsystem; no `anyerror` in public APIs.
- Every allocation goes through an explicit `Allocator` parameter; no globals. Ownership is
  stated on every function that returns memory: who frees it, with what.
- Doc comments (`///`) on every public declaration. Comments explain *why*, briefly; no
  references to documents, plans or step numbers in the code.
- `@setRuntimeSafety(false)` only in hot numeric loops whose indices were validated at the
  boundary, with a comment saying why.
- What only one system has goes in that system's file behind the common names (the table in
  `README.md`), not in a branch in the middle of shared code. Linux's system calls are reached
  through `core.linux` only: `std.os.linux` compiles on a Mac too, and would ask the wrong kernel.
- Paths are written with `/` on every system (`core.path`): join them with `core.path.join`, and pass
  what the system gives through `core.path.real` or `core.path.slashes`.
- Bindings to the OS: declared by hand with `extern`, typed as narrowly as possible (handles as
  distinct types, not `*anyopaque` everywhere), with a test that checks layouts or calls where
  one is possible. Objective-C objects follow the frameworks' ownership rules
  (retain/release); every object we own is released on every path, errors included.
- Source, comments, commit messages and documentation: **English**.

## Tests

- Tests live in a `tests/` folder of their module, pulled in with
  `test { _ = @import("tests/x_test.zig"); }`.
- Every test uses `std.testing.allocator`: **any leak fails the test.**
- Every GPU kernel has a test comparing the GPU output with the CPU kernel's within a stated
  tolerance (see `gpu.md`). A test that needs a device it cannot find is **skipped with a
  notice**, never passed silently and never failed.
- Code that reads untrusted bytes (anything from a file or another process) gets
  `core.testing.expectAllocationFailureSafe` (every allocation failed in turn: clean exit, no
  leak, `error.OutOfMemory` reported as such) and a `core.testing.fuzzParser` target.
- A bug fixed is a test added that failed before the fix.

## Quality gates

Every pull request, on the Mac:

| Gate | Command | Rule |
|---|---|---|
| Format | `zig build fmt-check` | clean |
| Tests | `zig build test --summary line` | all pass; skips listed in the PR |
| Release-safe tests | `zig build test -Doptimize=safe --summary line` | all pass |
| Other systems | `zig build check-ports` | builds, whatever system you are on |
| Golden | `zig build golden` | pass (CPU renders, exact hashes) or a `buglog.md` entry if `aarch64` differs |

When the GPU path changed, also:

- the Metal ≡ CPU tests of every kernel touched, with Metal's API validation on
  (`MTL_DEBUG_LAYER=1`, `MTL_SHADER_VALIDATION=1` in the environment): zero messages;
- the generated shading code, if any, compiles cleanly with the system compiler when checked
  by hand;
- `zig build bench` on a quiet machine (no video, no build in the background), compared with
  your baseline; a change over 5 % needs a written reason.

`zig build memcheck` needs valgrind (Linux only): the maintainer runs it. At the close of a
minor version the long gates also run (fuzz at 1M runs, the RAW corpus, benchmarks, Windows);
the maintainer will say when to run the Mac's share.

Keep tool output short in logs and PRs: `--summary line`, and only the lines that matter.

## Zig 0.17 traps already met

- `&(opt orelse return null)` is the address of a temporary copy: a slice into it dangles. Use
  `if (opt) |*p|`.
- `errdefer` does not run when a function returns normally after reporting a failure: free by
  hand there.
- `HashMap.getOrPut` returns the existing entry when its growth fails: in code under
  allocation-failure tests, look up with `getPtr` first.
- `ArenaAllocator.reset(.retain_capacity)` may ignore a failed allocation (returns `false`):
  report it as `error.OutOfMemory`.
- `std.meta.fields` is gone (`@typeInfo`); no `**` array repeat (`@splat` or a loop); `zig fmt`
  rewrites `@intFromEnum` to `@backingInt`.
- `@min(x, c)` narrows the result to fit `c`: annotate (`const n: usize = @min(...)`).
- A vector cannot be indexed at run time: copy it to an array first.
- `std.debug.print` inside a test makes its build step report a failed command: remove before
  committing.
- `inline for` over `.{ E.a, .b }` yields enum literals: iterate `[_]E{ .a, .b }` instead.
- Delete `.zig-cache` whole, never in part.
- Never `pkill -f` from a script (it can kill the calling shell); stop a job by its PID.

## Benchmarks

- Run on a quiet machine, plugged in, after a cold start of nothing heavy. Close browsers and
  video. Note the macOS version and whether the machine was on battery.
- Report medians; for GPU work report the first run (pipelines compiled) and the warm runs
  separately.
- Your machine's baseline lives in `bench/baselines/<host>.zon` (`zig build bench -- --save`
  stores it). Compare with the previous run before saving a new one.
- A case that moves without a code change: run the previous commit alongside (a
  `git worktree` of it) before calling it a regression.
