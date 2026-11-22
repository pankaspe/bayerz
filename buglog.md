# Bug log

Anomalous behaviour, strange cases and open questions: things seen once, or not explained, or
explained only partly. A line here is a lead, not a verdict. When one is solved, move it to
"Solved" with the cause and the commit; when one is not reproducible after a real attempt, say
so and leave it open.

Entry format: **title**, date and version seen, area, what happened, what was tried, status,
what to do if it shows again.

## Open

### JPEG fuzz target leaks 64 bytes with more than one thread
- **Seen:** 2026-11-22, 0.3.6, `zig build test -Doptimize=safe --fuzz=200K`, twice.
- **Area:** `src/codec/jpeg.zig` (fuzz target `fuzz: any samples give a decodable file`).
- **What:** the test exits with code 1 after `leaked [len: 64, align: 8]`, empty stack trace;
  the input is saved in `.zig-cache/f/crash`. The target ran `encode` with `threads = 2`.
- **Tried:** the saved input alone, and 3000 random inputs of the same shape, in a plain
  `safe` test with 2 threads: no leak. The determinism test (1, 2, 5, 16 threads) is clean.
  With `threads = 1` in the target, 100K fuzz runs: clean. PNG and TIFF targets (2 threads)
  show nothing.
- **Status:** not explained. The JPEG writer is the only encoder that calls `gpa` from its
  tasks (each band copies its bits to an exact-size buffer); the target now uses 1 thread.
- **Suspects:** `gpa` used from several threads; `Io` task memory when the fuzzer stops a run.
- **If it shows again:** fuzz with `threads = 2` and a `DebugAllocator` with stack traces on;
  try making the JPEG tasks allocation-free (a size pass, or bands in a coordinator-owned pool).

## Not bugs, but they look like it

### Benchmarks that move without a code change
- `raw.tiff_walk_10k`, `raw.huffman_diff_20mp`, `raw.bits_msb_12bit_20mp`,
  `raw.om1_metadata_10k` change with code layout. At 0.3.6 `om1_metadata` read 10.4 ms on the
  previous commit and 12.0 ms with the encoders added, `raw` untouched. Prove it by measuring
  the previous commit alongside (`git stash -u`).
- Memory-bound cases (`prepare_normalize_fresh`, `scale_rgba`) move with the machine: when
  `calibration.copy_64mib` itself reads +3-5 %, rerun first. A video playing or streaming
  disturbs them (seen 0.3.5 and 0.3.6): ask for it to be stopped before a baseline run.
- `zig build bench` runs every case (about 2 minutes): run it in the background, never together
  with another heavy job.

### PNG and TIFF files are 2 % larger than libpng at level 6
- On a 20 MP photograph the default level gives 15.44 MB against 15.12 MB from ImageMagick,
  and is about 100 times faster. `best` is 14.46 MB. This is the speed/size trade of the
  default chain length (16), measured and recorded in `design_doc/benchmarks.md`.

### valgrind reports "possibly lost" thread state in any command that uses threads
- Seen 0.3.7 (`bayerz render` under memcheck): 288 bytes per parked `std.Io.Threaded` worker,
  `pthread_create` -> `allocate_dtv`: glibc's TLS block of a stack still in use at exit. It
  is not ours; `tests/valgrind.supp` suppresses that exact path. If a *different* leak is ever
  reported next to it, it is real.
- Valgrind also warns "Can't handle line info entry" on the debug build; its messages go to a
  log file in the cache because a build Run step fails on any stderr.

## Solved

### `isolation_test` counted the wrong number of descriptors (seen before 0.3.x, again 0.3.8)
- **Cause:** the helper of that test is a thread of the test process. It closes its copies of the
  file (a deleted temporary file) and of the payload (`memfd:bayerz-payload`) after it has sent
  the reply; the test counted descriptors right after the reply, and took its baseline the same
  way, so counts were off by two, in either direction. Found by running 24 copies of the test
  binary at once (it never failed alone in 60 runs) with a report of what each descriptor
  points to.
- **Fix (0.3.8):** a baseline taken when the count stops changing, then wait for it to come
  back (up to 2 s). 0 failures in 192 runs under the same load.

### `bayerz render` did not turn the picture (0.3.7)
- The OM-1 test shot has Orientation 8 and came out sideways. Fixed at 0.3.8 (`core.Orientation`,
  `SensorImage.orientation`, applied in `Raster.quantize`).
