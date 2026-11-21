# Changelog

All notable changes to Bayerz are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project
uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html) (see `design_doc/roadmap.md`).

## [Unreleased]

## [0.0.1] - 2026-11-21

### Added
- Build: `build.zig` with modules `bz_core`, `bz_raw`, `bz_cli`; two executables:
  `bayerz` (dynamically linked, ready for GPU drivers) and `bayerz-decode`
  (static, libc-free sandbox helper); steps `run`, `test`, `fmt`, `fmt-check`.
- Version defined once in `build.zig.zon`, validated as semver at compile time.
- CLI: `--version`/`-V`, `--help`/`-h`, usage error with exit code 2.

### Changed
- Architecture: GPU (Vulkan compute) is the primary backend, CPU the fallback and reference;
  kernels are written once in Zig and compiled for both CPU and SPIR-V; ease of use is a
  core principle; the decoder helper is a separate static executable.
- Roadmap: new Phase 4 (GPU backend); later phases renumbered; sharpening and GPU
  presentation on Wayland (dma-buf) added.

## [0.0.0] - 2026-11-21

### Added
- Project idea (`design_doc/idea.md`).
- Architecture (`design_doc/architecture.md`): principles, module layout, RAW reading layers,
  process isolation, pixel pipeline, comptime-derived parameters, CLI, memory discipline,
  quality gates, versioning.
- Roadmap (`design_doc/roadmap.md`) from 0.0.1 to 1.0.0.
- License: AGPL-3.0-or-later.
