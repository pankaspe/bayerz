# Bayerz — Benchmarks

The performance record of Bayerz, version by version, and against other RAW developers.
Numbers here are meant to be shown publicly, so they follow strict rules.

## Rules

1. **Reproducible.** Every number states the machine, the version (git tag), the build mode,
   the input files and the command that produced it.
2. **Honest.** Same files, same output size and format, same machine, same cache state for
   every program compared. Results where Bayerz is slower are recorded too.
3. **Medians, not best runs.** Warm-up runs are discarded; the median is reported.
4. **Like for like.** A comparison only counts when the work is equivalent (e.g. full-size
   render with demosaic, colour, tone mapping and JPEG encode in both programs). Differences
   in the pipeline are written next to the number.

## Reference machine

| | |
|---|---|
| CPU | AMD Ryzen 7 5700G, 8 cores / 16 threads, 16 MiB L3 |
| GPU | AMD Radeon RX 6650 XT (RADV, Vulkan 1.4) |
| RAM | 16 GiB |
| Storage | Corpus on SATA SSD; build on NVMe (Samsung 980) |
| OS | Void Linux, kernel 6.18.63 |
| Toolchain | Zig 0.17.1 |

## Method

- Micro-benchmarks: `zig build bench` (built with `-Doptimize=fast`). Each case runs 3 warm-up
  times, then up to 31 times within a 3 s budget; the median is reported. Baselines per machine
  live in `bench/baselines/<host>.zon`; a regression over 5 % fails the gate.
- Process-level timings (startup, end-to-end renders): `hyperfine -N --warmup 50`.
- Corpus throughput: `zig build corpus`, warm page cache unless stated otherwise.

---

## History (reference machine)

### Micro-benchmarks — single thread, CPU

| Case | What it measures | 0.0.2 |
|---|---|---|
| `calibration.copy_64mib` | memory bandwidth (memcpy 64 MiB) | 7.22 ms (≈ 8.7 GiB/s) |
| `kernel.scale_rgba_f32_20mp` | one RGBA f32 multiply per pixel, 20 MP, 1 thread | 22.35 ms (≈ 900 Mpx/s) |

The second case is the floor for any per-pixel CPU kernel: it is bound by memory bandwidth
(20 MP × 16 B read + write ≈ 640 MB). The GPU backend (phase 4) and multi-threading (0.0.3)
are measured against it.

### Executables

| Metric | 0.0.2 |
|---|---|
| `bayerz` size, `-Doptimize=fast` / stripped | 3.7 MiB / 494 KiB |
| `bayerz-decode` size, `-Doptimize=fast` / stripped | 3.9 MiB / 538 KiB |
| `bayerz --version` startup (mean) | 0.74 ms |
| `bayerz-decode --version` startup (mean) | 0.81 ms |

Note: the static, libc-free `bayerz-decode` starts slower than the dynamically linked `bayerz`,
which is unexpected; to be investigated before the helper pool (0.2.3), where startup matters.

---

## Comparison with other RAW developers

Planned from 0.3.7 (first end-to-end render) and repeated at every minor version.

### Programs

| Program | Version | Headless? | Notes |
|---|---|---|---|
| darktable | 5.6.0 | `darktable-cli` | Scene-referred + AgX: the closest pipeline to ours. Primary reference for quality. |
| LightCraft | — | `lightcraft-cli` | Pure Rust, own RAW decoders, wgpu GPU pipeline checked against CPU. Closest in architecture; primary reference for speed. Published claims (Apple M4 Pro, 24 MP): slider update ~4 ms, full-size export ~0.3 s. Compressed ORF (OM-1) not decoded as of 2026-11. |
| RawTherapee | — | `rawtherapee-cli` | Not installed yet. |
| ansel | — | CLI (darktable fork) | Not installed yet. |
| RapidRAW | — | GUI only (Tauri + wgpu) | Timed through the GUI export, if feasible. |

### Metrics

| Metric | Definition |
|---|---|
| Decode | RAW file → linear sensor data in memory |
| Full render | RAW → full-size 8-bit JPEG, default look, from a cold process |
| Preview | RAW → 2048 px long edge |
| Batch | 100 ORF files → JPEG, wall time, all cores/GPU |
| Peak memory | Max RSS during full render |
| Interactive | Time from a parameter change to the updated preview (GUI, from 0.11.0) |

### Input set

- `fotografia/test/_8310007.ORF` — OM System OM-1, 20 MP (with the darktable export as reference).
- A fixed list of 100 OM-1 ORF files from the author's archive (list to be committed with 0.3.7).
- The multi-brand set in `fotografia/raw_test_photo_new/` for decode timings.

### Results

_None yet._
