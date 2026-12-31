# Benchmarks: macOS

Measurements taken on Macs, each with its model. Measurements on the main Linux machine
are in `docs/benchmarks.md`; the two are not compared number for number (different CPU, GPU,
memory), only in ratios (GPU against CPU on the same machine).

## How to measure

- Quiet machine, on mains power, nothing heavy running; note the macOS version.
- `zig build bench` runs every case and compares with `bench/baselines/<host>.zon`;
  `zig build bench -- --only PREFIX` runs a subset; `-- --save` stores a new baseline (compare
  with the previous run first; never with `--only`).
- For GPU work: report the first run (pipelines compiled, MSL compiled) and the median of the
  warm runs separately.
- A number that moves without a code change: run the previous commit alongside from a
  `git worktree` before calling it a regression (see `rules.md`).

## Machines

One row for each Mac that has measurements below.

| Model | Memory | macOS |
|---|---|---|
| (none yet) | | |

## Results

Newest first. Each entry: date, commit, what was measured, the table, one line of reading.

(none yet)
