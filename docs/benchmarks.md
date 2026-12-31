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

### Micro-benchmarks — CPU

20 MP = 5184 × 3888 (OM-1 sensor), RGBA f32. "mt" = all 16 threads via `core.parallel.forRange`.

| Case | What it measures | 0.0.2 | 0.0.3 |
|---|---|---|---|
| `calibration.copy_64mib` | memory bandwidth (memcpy 64 MiB) | 7.22 ms | 6.94 ms |
| `kernel.scale_rgba_f32_20mp` | 1 multiply per pixel, 1 thread | 22.35 ms | 22.77 ms |
| `kernel.scale_rgba_f32_20mp_mt` | same, all threads | — | 27.29 ms |
| `kernel.matrix_log_20mp` | 3×3 matrix + log2 per pixel, 1 thread | — | 475.8 ms |
| `kernel.matrix_log_20mp_mt` | same, all threads | — | 63.9 ms (7.4×) |

#### RAW decoding primitives (from 0.1.1)

| Case | What it measures | 0.1.1 | 0.1.2 | 0.1.3 | 0.1.4 | 0.1.5 | 0.1.6 | 0.1.7 |
|---|---|---|---|---|---|---|---|---|
| `raw.bits_msb_12bit_20mp` | 20 M reads of 12 bits, MSB-first (30 MB) | 15.1 ms (1.3 G reads/s) | 15.1 ms | 15.2 ms | 15.2 ms | 15.1 ms | 15.1 ms | 15.1 ms |
| `raw.huffman_diff_20mp` | 20 M lossless-JPEG differences, table K.3, stuffing | 97.6 ms (4.8 ns each) | 96.9 ms | 96.2 ms | 96.6 ms | 64-79 ms (one lookup for code + extra bits; see note) | 79.8 ms | 79.0 ms |
| `raw.tiff_walk_10k` | 10 000 × open + walk a DNG-shaped TIFF (4 IFDs, 118 entries, every entry read as ints and reals) | — | 24.4 ms (2.4 µs per file) | 24.2 ms | 24.2 ms | 24.2 ms | 23.5 ms | 15.7 ms (see note) |
| `raw.om1_metadata_10k` | 10 000 × container + EXIF + Olympus maker note + its summary, OM-1-shaped ORF | — | — | 9.08 ms (0.91 µs per file) | 9.07 ms | 9.4 ms | 9.8 ms (EXIF CFA pattern and valid bits now read) | 9.7 ms |
| `raw.orf_decompress_20mp` | Olympus decompression of 20 MP (5220 × 3912, synthetic smooth pattern with grain) | — | — | — | 129.2 ms (6.3 ns per sample) | 130.5 ms | 128.9 ms | 130.1 ms |
| `raw.dng_ljpeg_24mp` | DNG, 5984 × 4000 CFA in one lossless JPEG strip, 14 bits: open + decode | — | — | — | — | 200 ms | 199.1 ms | 200.8 ms |

Note (0.1.5): `raw.huffman_diff_20mp` measured 64 ms, then 79 ms once `raw.dng_ljpeg_24mp`
was added to the same binary, with its own code unchanged (64 ms again when the new case is
removed): the tight loop is sensitive to code layout. A regression reported on this case
alone should be checked before it is believed.

Note (0.1.7): adding the pager branch to `ByteSource.slice` first made `raw.tiff_walk_10k`
27.7 ms (+15 %); marking that branch unlikely (`@branchHint`) brought it to 15.7 ms, well
under the 24 ms before. The parser's tight loops are sensitive to code layout; the case was
re-measured three times. Baseline saved at 0.1.7.

#### Corpus (from 0.1.2)

`zig build corpus -Dcorpus=FOLDER`, debug build, leak-checked.

| Version | Files | TIFF-like | IFDs walked | Failures | Leaks | Time |
|---|---|---|---|---|---|---|
| 0.1.2 | 1063 (12 extensions) | 1057 | 3229 | 0 | 0 | 225.6 s, 86 MiB/s (mostly cold cache: read-bound) |
| 0.1.3 | 1063 (12 extensions) | 1057 | 9377 (maker notes included) | 0 | 0 | 109.9 s, 176 MiB/s; all 1024 ORF/ORI with a complete Olympus maker note |
| 0.1.4 | 1063 (12 extensions) | 1057 | 9377 | 0 | 0 | 285.3 s (`safe`), all 1024 ORF/ORI decoded, identical to LibRaw |
| 0.1.5 | 1063 (12 extensions) | 1057 | 9377 | 0 | 0 | 287.0 s (`safe`), 1024 ORF/ORI + 6 DNG decoded, all identical to LibRaw |
| 0.1.6 | 1063 (12 extensions) | 1057 | 9377 | 0 | 0 | 315.1 s (`safe`, partly cold cache), all 1030 through `raw.load`: every ORF/ORI with pattern, levels, image area, white balance; all 1030 with a colour calibration (1024 from the camera database, 6 from the DNG). Load (decode + values) median 159.1 ms (`safe`) |
| 0.2.4 | 1063 (12 extensions) | 1057 | 9377 | 0 | 0 | 591.7 s (`safe`); every TIFF-like file also described by the helper (summary and structure, text and JSON) and its preview found there: all byte for byte the in-process ones. Load median 158.2 ms in memory, 157.1 ms through the sandboxed helper |
| 0.2.3 | 1063 (12 extensions) | 1057 | 9377 | 0 | 0 | 559.3 s (`safe`); second decode of all 1030 files through `isolate.Pool` (sandboxed process): identical, helper exited 0. Load median 160.0 ms in memory, **157.1 ms through the sandboxed helper from the file** |
| 0.2.2 | 1063 (12 extensions) | 1057 | 9377 | 0 | 0 | 621.4 s (`safe`, 31 MiB/s, read-bound); the second decode of all 1030 files through the sandboxed helper process (landlock + seccomp): identical, helper exited 0. Load median 159.3 ms in memory, 217.7 ms through the sandboxed helper |
| 0.2.1 | 1063 (12 extensions) | 1057 | 9377 | 0 | 0 | 604.6 s (`safe`, 32 MiB/s: cold cache, read-bound); every one of the 1030 decoded files decoded again through a helper on a socket pair: header and samples identical. Load median 157.6 ms in memory, 213.0 ms through the helper from the file |
| 0.2.0 | 1063 (12 extensions) | 1057 | 9377 | 0 | 0 | 321.5 s (`safe`), after the Phase 1 review fixes: same results as 0.1.8 |
| 0.1.8 | 1063 (12 extensions) | 1057 | 9377 | 0 | 0 | 296.2 s (`safe`); embedded JPEG previews found in 1045 files (every ORF/ORI, CR2, NEF, ARW, SRW, 5 of 6 DNG), the same when read on demand; most read on demand 320 KiB |
| 0.1.7 | 1063 (12 extensions) | 1057 | 9377 | 0 | 0 | 298.4 s (`safe`); every TIFF-like file also read on demand: metadata and IFD tree identical, median 64 KiB read per file, most 128 KiB |

#### ORF decoding (from 0.1.4)

OM-1 files of the author's archive, data already in memory, one thread. Bayerz from
`zig build corpus` (median over the files); LibRaw 0.22.3 `libraw_unpack` (C, `zig cc -O2`),
best of 15 on `_8310007.ORF`, file in the page cache.

| Decoder | Time per 20 MP file | Notes |
|---|---|---|
| Bayerz 0.1.4, `-Doptimize=fast` | **148.5 ms** median, 143.1 ms fastest (61 files) | |
| Bayerz 0.1.4, `-Doptimize=safe` | 161.2 ms median (1 024 files) | runtime safety checks cost ≈ 9 % here |
| LibRaw 0.22.3 | 370.2 ms | includes reading 16 MB from the page cache (≈ 5 ms) |

How the hot loop got there (synthetic benchmark): straightforward port 363 ms → one 32-bit
window per sample, plain-bit count from `@clz`, borders out of the loop, column pairs: 215 ms
→ prediction without branches: 129 ms. 32-bit arithmetic instead of 64: −1 %, not kept.
The stream has no restart points, so one file decodes on one core; files decode in parallel.
Measured split (0.1.4): reading the bit stream is 99 ms of the 129, rebuilding samples from
predictions 30 ms. Only the second part could move to other threads (even and odd rows are
independent), so a second core would bring one file to ≈ 100 ms at best (−23 %): not worth
it yet. Several files at once scale with the cores (helper pool, batch export).

Pixel-exactness: every sample of all 1 024 OM-1 files identical to LibRaw's (FNV-1a 64 of the
samples, `zig build corpus -Dcorpus-fingerprints=true` against a small C program on LibRaw).

#### DNG decoding (from 0.1.5)

The 6 DNG files of the author's archive, data in memory. Bayerz: one decode each from
`zig build corpus -Doptimize=fast -Dcorpus-fingerprints=true` (first run in the process:
fresh memory, no warm-up). LibRaw 0.22.3 `libraw_unpack`: best of 15, file in the page cache.
Samples identical to LibRaw's in every file.

| File | Layout | Bayerz 0.1.5 | LibRaw | |
|---|---|---|---|---|
| Samsung SM-S908U1 (phone) | linear raw, 3 components, 1 lossless JPEG strip, 12 MP | 198.6 ms | 654.8 ms | 3.3× |
| Leica M240 | CFA, 1 lossless JPEG strip, 24 MP | 149.2 ms | 510.7 ms | 3.4× |
| Leica M8 | 8-bit + linearization table, 10 MP | 8.4 ms | 86.5 ms | 10× |
| Samsung GX20 | 12-bit packed, 15 MP | 35.6 ms | 141.8 ms | 4.0× |
| Canon 350D (converted) | lossless JPEG tiles of 256, 8 MP | 9.0 ms | 166.7 ms | 18× (tiles in parallel) |
| DJI FC3170 | 16-bit, 48 MP | 65.7 ms | 183.2 ms | 2.8× |

A single lossless JPEG strip has no restart points: it decodes on one core, like an ORF.
Tiles and multiple strips decode in parallel.

From 0.1.6, an Adobe-written DNG: `fotografia/test/_8310007.ORF` (OM-1) converted by Adobe
DNG Converter 19.0 (`-c`, lossless JPEG tiles of 256 × 256, 20 MP). Its samples are identical
to those of the ORF through `raw.orf`, and to LibRaw's. Bayerz: median of 5 processes,
`-Doptimize=fast`. LibRaw: best of 15, three runs.

| File | Bayerz 0.1.6 | LibRaw 0.22.3 | |
|---|---|---|---|
| OM-1, Adobe DNG, lossless JPEG tiles | 16.9 ms | 435.0 ms | 26× (tiles in parallel) |

The same 20 MP decode from the ORF takes ≈ 148 ms: Olympus' stream has no restart points
and decodes on one core, a tiled DNG on all of them.

#### Lossless JPEG with the reader in registers (0.12.2, 2026-12-18; load ≈ 1.2)

`zig build decode-bench -Doptimize=ReleaseFast -- --runs 21 FILE...`, this version against
v0.12.1 built from a `git worktree` in the scratchpad, alternated, two rounds, medians averaged.
Hashes identical on every file.

| File | Kind | 0.12.1 | 0.12.2 | rawspeed | rawler |
|---|---|---|---|---|---|
| Leica M240 DNG | 24 MP, one lossless JPEG strip | 162.6 ms | **120.0 ms** | 133.1 | 213.3 |
| Samsung phone DNG | 12 MP, linear, one lossless JPEG strip | 220.0 ms | **165.3 ms** | 177.7 | 309.7 |
| Canon 350D DNG (converted) | 8 MP, lossless JPEG tiles | 8.4 ms | 7.2 ms | **3.7** | 11.2 |
| OM-1 `_A130029.ORF` | 20 MP | 165.8 ms | 165.0 ms | 220.7 | 307.7 |
| OM-1 `HR_C090008.ORF` | 80 MP High Res | 652.1 ms | 647.1 ms | 897.4 | 1131.6 |
| GH7 RW2 4:3 | 25 MP, format 8 | 89.7 ms | 90.2 ms | 146.2 | 208.6 |
| GH5 II RW2 4:3 | 20 MP, format 6 | 16.2 ms | 16.1 ms | 14.0 | 39.1 |
| G9 RW2 High Res | 82 MP, format 5 | 40.9 ms | 40.9 ms | — | — |
| GH4 / GH1 RW2 | format 4 | 91.1 / 66.5 ms | 90.6 / 66.2 ms | — | — |

rawspeed and rawler: M240/ORF/RW2 from 2026-12-18, the phone and the 350D from 0.10.12
(2026-12-04). Callgrind on the M240: 43 instructions a sample, `cache` and `fill` loaded and
stored around every table lookup because `refill` (not inline) and `decodeLong` took the
reader's address. With the fast path inline and the slow calls on scalars, 162 → 120 ms. Tried
and dropped: the 8-byte JPEG refill alone (no change), a difference table of 12/13/14 bits
(169/166/179 ms: no gain, slower at 14). GH7 uses its own reader: its ±1 ms is code layout.

#### RW2 and uncompressed DNG on every core (0.12.1, 2026-12-18; load ≈ 1.3)

`zig build decode-bench -Doptimize=ReleaseFast -- --runs 21 FILE...`, this version against
v0.12.0 built from a `git worktree` in the scratchpad, run one after the other. Medians. The
samples' hashes are identical on all 38 RW2 and DNG test files.

| File | Kind | 0.12.0 | 0.12.1 | rawspeed | rawler |
|---|---|---|---|---|---|
| GH5 II RW2 | 20 MP, format 6, 12-bit | 91.0 ms | **16.3 ms** | 14.0 | 39.1 |
| G9 RW2 | 20 MP, format 5, 12-bit | 55.7 ms | **10.7 ms** | — | — |
| G9 High Res RW2 | 82 MP, format 5 | 217.7 ms | **40.5 ms** | — | — |
| S1 RW2 | 24 MP, format 6, 14-bit | 106.4 ms | **18.5 ms** | — | — |
| S5 RW2 | 24 MP, format 7 | 64.7 ms | **12.3 ms** | — | — |
| GH5S RW2 | 10 MP, format 5 | 28.8 ms | **5.7 ms** | — | — |
| DJI FC3170 DNG | 48 MP, 16-bit uncompressed, one strip | 63.0 ms | **10.5 ms** | 57.8 | 9.7 |
| Samsung GX20 DNG | 15 MP, 12-bit packed | 43.9 ms | **3.8 ms** | 11.3 | 4.1 |
| Leica M8 DNG | 10 MP, 8-bit + linearization table | 6.3 ms | **4.1 ms** | 3.4 | 3.8 |
| Leica M240 DNG | 24 MP, one lossless JPEG strip | 162.0 ms | 160.2 ms | 133.1 | 213.3 |

rawspeed and rawler: GH5 II and M240 from the 2026-12-18 comparison below, the other DNGs
from 0.10.12's (2026-12-04); not run again. Formats 5 to 7 split in runs of eight 16 KiB
blocks a task (2 to 32 tried: within 1 ms). Of the GH5 II's 16 ms the decode is 13.4 (most of
it the fresh 41 MB's page faults), the metadata 1.8. Format 4 (GH1 to GH4) stays on one core.

#### Decoders compared per format (0.11.49+, 2026-12-18; quiet machine, load ≈ 0.3)

The 0.10.12 comparison again, now per format the 1.0 target reads (ORF, RW2, DNG), for the
website's one chart. Same method: the file's bytes in memory → 16-bit sensor samples with the
metadata, 2 warm-up runs then 21 timed, the median; two rounds, averaged (within 1 %). Each
decoder with its own threading (rawspeed OpenMP, rawler rayon, Bayerz `std.Io`, LibRaw one
thread except RW2 format 8's stripes).

- Bayerz: working tree after 0.11.49 (the 0.12.0 fixes), `zig build decode-bench
  -Doptimize=ReleaseFast -- --runs 21 FILE...`.
- rawspeed git `74821c0` (2026-12-18), CMake Release, OpenMP, GCC: the `rsbench` calls
  (`RawParser`, `getDecoder`, `checkSupport`, `decodeRaw`, `decodeMetaData`).
- rawler 0.8.0, `cargo build --release`, `-C target-cpu=native`: `rawler::decode` on
  `RawSource::new_from_slice`.
- LibRaw 0.22.3 (Void), `gcc -O2 -march=native`: `libraw_open_buffer` + `libraw_unpack`.

Harnesses in the scratchpad only (third-party code never enters the repo).

| File | Kind | Bayerz | rawspeed | rawler | LibRaw |
|---|---|---|---|---|---|
| OM-1 `_A130029.ORF` | 20 MP, Olympus compressed | **165.3 ms** | 220.7 ms | 307.7 ms | 415.6 ms |
| OM-1 `HR_C090008.ORF` | 80 MP High Res | **651.0 ms** | 897.4 ms | 1131.6 ms | 1568.6 ms |
| GH7 RW2 4:3 | 25 MP, format 8 | **89.8 ms** | 146.2 ms | 208.6 ms | 151.3 ms |
| GH5 II RW2 4:3 | 20 MP, format 6, 12-bit | 90.5 ms | **14.0 ms** | 39.1 ms | 90.2 ms |
| Leica M240 DNG | 24 MP, one lossless JPEG strip | 161.9 ms | **133.1 ms** | 213.3 ms | 508.4 ms |

Read: ahead on both ORFs and on RW2 format 8. Behind on RW2 formats 5/6, whose independent
chunks rawspeed and rawler spread over every core while Bayerz decodes them on one (buglog);
behind rawspeed on the DNG strip, as at 0.10.12. G9 High Res (format 5) left out: rawspeed
returned 10368 × 7776 in 18 ms, not checked further.

#### Decoders compared (0.10.12, 2026-12-04; the machine in use, load ≈ 0.5)

Bayerz's decoder against the ones other editors use: rawspeed (darktable), rawler (dnglab,
RapidRAW) and LibRaw (many; RawTherapee's own dcraw-derived code cannot be run apart). The
same work for each: the file's bytes already in memory → 16-bit sensor samples with the
metadata the decoder needs (no demosaic, no colour). Per file 2 warm-up runs, then 21 timed;
the median, two rounds averaged (rounds within 1 %). Each decoder with its own threading:
rawspeed OpenMP (16 threads), rawler rayon, Bayerz `std.Io` threads (tiles and strips in
parallel; an ORF or a single strip on one core), LibRaw one thread.

- Bayerz: `zig build decode-bench -Doptimize=ReleaseFast -- --runs 21 FILE...`
  (`tools/decode_bench.zig`: `raw.loader.load` on the bytes).
- rawspeed git `63a618a` (2026-12-03), `-DCMAKE_BUILD_TYPE=Release`, OpenMP, `-march=native`
  (its default), GCC 14.2: a small harness doing what `rsbench` times (`RawParser`,
  `getDecoder`, `checkSupport`, `decodeRaw`, `decodeMetaData`), timed with `steady_clock`.
- rawler 0.8.0 from crates.io, `cargo build --release`, `-C target-cpu=native`, rustc 1.99:
  `rawler::decode` on a `RawSource::new_from_slice`.
- LibRaw 0.22.3 (Void package), harness `gcc -O2 -march=native`: `libraw_init` +
  `libraw_open_buffer` + `libraw_unpack`.

The harnesses are not in the repository (scratch, like any third-party code); each is under
60 lines and prints `name width height median fastest`. All four agree on every picture's
size.

| File | Kind | Bayerz | rawspeed | rawler | LibRaw |
|---|---|---|---|---|---|
| OM-1 `_A130029.ORF` | 20 MP, Olympus compressed | **159.8 ms** | 220.1 ms | 282.9 ms | 416.6 ms |
| Leica M240 DNG | 24 MP, one lossless JPEG strip | 161.1 ms | **132.9 ms** | 209.6 ms | 505.5 ms |
| Samsung phone DNG | 12 MP, linear, one lossless JPEG strip | 218.5 ms | **177.7 ms** | 309.7 ms | 640.9 ms |
| DJI FC3170 DNG | 48 MP, 16-bit uncompressed | 62.9 ms | 57.8 ms | **9.7 ms** | 173.0 ms |
| Samsung GX20 DNG | 15 MP, 12-bit packed | 43.6 ms | 11.3 ms | **4.1 ms** | 136.4 ms |
| Canon 350D DNG (converted) | 8 MP, lossless JPEG tiles | 8.5 ms | **3.7 ms** | 11.2 ms | 165.2 ms |
| Leica M8 DNG | 10 MP, 8-bit + curve | 6.3 ms | **3.4 ms** | 3.8 ms | 84.2 ms |

Read: Bayerz leads on the ORF, the format it was tuned for (the Olympus stream has no restart
points: one core for everyone). On DNG rawspeed is ahead on all six files; rawler is 5 to 10×
faster than Bayerz on uncompressed and packed data, where Bayerz unpacks on one core (buglog).
LibRaw is the slowest everywhere. Against 0.1.4 (148.5 ms over 61 files) the ORF reads
≈ 160 ms here: a different file, and the machine in use.

#### `bayerz dump` (from 0.1.8)

`hyperfine -N --warmup 3 --runs 20`, `-Doptimize=fast`, warm cache, `fotografia/test/_8310007.ORF`
(OM-1, 20 MP), output to tmpfs.

| Command | Time (mean) | Notes |
|---|---|---|
| `bayerz dump FILE -o OUT.pgm` | 203.5 ms | read + decode (≈ 148 ms, one core) + 40 MB PGM written |
| `bayerz dump FILE --preview -o OUT.jpg` | 2.3 ms | 1 MB JPEG copied; mostly system time |

Note (0.2.4): the baseline saved at 0.2.3 came from a disturbed run (`raw.bits_msb_12bit_20mp`
39.5 ms for a case that has measured 15.1 ms since 0.1.1) and was replaced; a `--save` run
at 0.2.4 was disturbed too (`kernel.scale_rgba_f32_20mp` 26.8 ms). The 0.2.4 baseline is a
clean run checked against a second one and against history. `kernel.scale_rgba_f32_20mp`
(one thread, memory-bound) moved 21.3-26.8 ms between runs on unchanged code the same day:
its baseline is the median of those runs, 22.0 ms. Rule kept since: compare a saved baseline
with the previous run before committing it.

Note (0.1.8): `calibration.copy_64mib` measured 6.94-7.03 ms against a 6.61 ms baseline
(+5 to +6 %), with 6.67-7.02 ms in earlier runs of the same day on unchanged code: it is a
64 MiB `memcpy`, no Bayerz code, and a video was playing. Recorded as machine noise; the
baseline is kept. Again at 0.2.0 (7.00 ms, +5.9 %), video playing; every other case within 5 %.

#### Isolation protocol (from 0.2.1)

`zig build bench` (`-Doptimize=fast`). The same synthetic OM-1-sized ORF (5220 × 3912, 20 MP)
in a memory file, read through a file descriptor; the helper is a thread on a socket pair
(a process from 0.2.3: same messages, same shared memory).

| Case | What it measures | 0.2.1 |
|---|---|---|
| `raw.load_om1_20mp_file` | read on demand + decode + levels, areas, colour, in this process | 160.0 ms |
| `isolate.helper_om1_20mp` | the same through a helper: request, decode, samples copied into a sealed memfd, reply checked, payload mapped | 203.4 ms (+43 ms, +27 %) |

Where the 43 ms go (scratch measurement, 40 MB, 4 KiB pages): populating fresh shared
memory (shmem) pages 30 ms, against 20 ms for anonymous memory; the copy itself 4 ms;
freeing the shmem pages 9 ms. A sealed payload cannot be written again, so every request
pays for fresh pages; transparent huge pages for shmem are off on this machine
(`shmem_enabled = never`). Decoding straight into the memfd would save the copy and the
helper's own buffer (≈ 28 ms), not the page cost. The 0.2.3 target (< 2 %) needs payload
memory reused across requests: a design decision for 0.2.3.

#### Helper pool (0.2.3)

The isolated path as Bayerz runs it: `isolate.Pool` with one warm, sandboxed
`bayerz-decode` process (built `fast`, parsers `safe`, like the in-process case), the same
20 MP ORF in a memory file. `zig build bench`.

| Case | 0.2.3 | |
|---|---|---|
| `raw.load_om1_20mp_file` (in process) | 167.7 ms | |
| `isolate.pool_om1_20mp` (through the pool) | **166.2 ms** | **−0.9 %**: the target was < +2 % |
| same, gate run (quiet machine) | 165.4 ms vs 169.4 ms | −2.4 % |

How: the samples are decoded straight into the payload's memory file, and the next file's
pages are populated by a helper thread ahead of the request. Split, real process, same
build (scratch measurement): in process 152.7 ms load + 5.2 ms free; through the helper
148.5 ms request + 8.4 ms release (unmapping shared pages costs more than freeing private
ones, the decode itself finds its pages ready).

The helper-thread case of 0.2.1/0.2.2 (189.8 ms with these changes) understated the gain: a
thread shares the address space, so the two sides contend on its memory map locks.

#### GPU transfers and the first kernel (0.4.4)

`zig build bench`, `gpu.*` cases, RX 6650 XT (RADV), PCIe, a 20 MP picture of RGBA `f32`
(5184 × 3888 × 16 = 322.5 MB). Validation layer off.

| Case | 0.4.4 | |
|---|---|---|
| `gpu.upload_20mp` (host to device, through staging) | **70.3 ms** | 4.6 GB/s |
| `gpu.download_20mp` (device to host, through the cached readback buffer) | **80.7 ms** | 4.0 GB/s |
| `gpu.download_20mp`, first try (uncached staging) | 1 039.8 ms | 0.3 GB/s |
| `gpu.exposure_20mp` (kernel on a picture already on the device, submit to fence) | **3.02 ms** | |
| for scale: `kernel.scale_rgba_f32_20mp` (CPU, one thread / all 16) | 22.2 ms / 27.3 ms | not the same kernel: both multiply every pixel |

A picture is worth sending when the chain does more than a multiplication: a transfer costs
what 23 such GPU runs do. The measures of the whole pipeline come with 0.4.6.
The 0.4.4 changes touch no CPU kernel, yet `kernel.matrix_log_20mp_mt` read 68.7 ms against
61.8 ms on the 0.4.3 commit measured the same day (and 64.7 ms in the baseline): the
single-thread case is the same on both (473 vs 475 ms), and `raw.tiff_walk_10k` went the
other way on the older commit (+6.3 %). It is code layout, as at 0.3.0: the baseline was
saved with these numbers.

#### A second machine: Intel i3-8145U with a UHD 620 (v0.5.0 + 3 commits, 2026-11-23)

Gentoo laptop, 2 cores / 4 threads, 3.7 GiB of RAM shared with the GPU (Mesa 26.1.8 ANV, one 1.85 GiB
heap), measured by a second Claude Code session; the full report, with the commands, is
`test_gentoo_intel_i3/report-2026-11-23.md`. Single `zig build bench` run, machine idle; the
baseline file is that machine's own. Not the reference machine: shown to see how the numbers move.

| Case | i3 + UHD 620 | reference machine |
|---|---|---|
| `calibration.copy_64mib` | 14.9 ms | 6.8 ms |
| `kernel.develop_20mp` (CPU chain) | 2 912 ms (4 threads) | 481 ms (16 threads) |
| `gpu.render_20mp` (GPU chain, with transfers) | 2 493 ms | 111 ms |
| `gpu.exposure_20mp` (one kernel, on the card) | 55.5 ms | 3.0 ms |
| `gpu.upload_20mp` / `gpu.download_20mp` | 175 / 169 ms | 70 / 80 ms |

On that machine the GPU chain is only 14 % faster than its own CPU chain, and one kernel on the
UHD 620 takes as long as the same on the 4 CPU threads (55 vs 54 ms for `scale`). `render` of an OM-1
file to PNG took 4.7 s on either backend (single runs). The transfers are slow though the memory is
shared: a staging copy each way, where a unified-memory device could write the buffer directly. The
pictures agree as they do on AMD: `gpu-diff` finds 744 of 60 million 8-bit samples a step apart (one by 2); an earlier "1.29 %" was a comparison of the bytes of 16-bit TIFFs (see the bug log).

#### The laptop at the close of 0.5.x (round 4, 2026-11-26)

`test_gentoo_intel_i3/report-2026-11-26.md`: no hyperfine there, so a Python loop (warm-up 3, 10
runs), `render _1090016.ORF -o x.jpg`, `-Doptimize=fast`. Its `zig build bench` did not build at
that commit (fixed in 0.6.0): no bench table this round.

| Command | GPU (UHD 620) | CPU (i3-8145U, 4 threads) |
|---|---|---|
| `render`, no edit | 3.18 s ± 0.04 | 2.17 s ± 0.06 |
| `preview` | 0.66 s ± 0.01 | 0.51 s ± 0.00 |
| `render` with three masked exposures (ranges + feather, gradient + blur, ellipse) | 5.47 s ± 0.05 | 10.20 s ± 0.12 |
| batch of 8 copies (GPU; plan: 1 decoding, 2 waiting, memory limit 1.4 GiB) | 22.0 s (2.7 s each) | — |

The GPU is slower there for a plain develop and twice as fast with masks (bug log).

#### Presentation (0.8.6, 2026-11-28; the machine in use)

`zig build present-demo -Doptimize=fast -- --frames 300 [--mode shm] [--own-decorations]`: the
test pattern written by a kernel each frame, shown on umbriel (tiled window, 1264 × 1357
content; 1264 × 1385 with our 32 px bar), 300 frames, the first three left out. Times on the
UI's thread, medians (p95), two runs each agreeing within 3 %.

| Path | Writing + running the frame | Handing it over | CPU time a frame | Frames/s |
|---|---|---|---|---|
| dma-buf (device memory lent to the compositor) | 0.61 ms (1.1) | 0.007 ms (the commit) | ≈ 0.62 ms | 60.0 |
| shared memory (kernel writes cached host memory, CPU copies into the shm buffer) | 2.63 ms (3.0) | 0.47 ms (the copy, 6.9 MB) | ≈ 3.1 ms | 60.0 |

Both keep the screen's 60 Hz (frame callbacks 16.68 ms apart). dma-buf costs a fifth: the
device writes its own memory (≈ 280 GB/s) instead of host memory across PCIe (≈ 2.6 GB/s seen
here), and nothing is copied. Writing device memory and copying it to host memory with the
copy engine was no better (2.79 ms): the kernel writes host memory directly. Waiting for the
compositor's reads of a dma-buf before writing it again (its fences): 0.01 ms. The laptop
(UHD 620, shared memory both ways) is still to measure.

#### Font (0.8.7, 2026-11-29; the machine in use)

`zig build bench -- --only font.` (optimised build; `bz_font` keeps its safety checks), medians:

| Case | What it measures | 0.8.7 |
|---|---|---|
| `font.raster_ascii_13px` | the 95 printable ASCII glyphs of IBM Plex Sans Regular read and drawn at 13 px, quarter-pixel offsets in turn | 0.172 ms (1.8 µs a glyph) |
| `font.layout_1k_chars` | 1 000 characters of Italian and English interface text laid out: character map, advances, kerning | 0.195 ms (195 ns a character) |

A glyph costs its drawing once (then the atlas has it); layout is paid each time a line is laid
out, mostly in kerning: every pair is looked up in Plex's 12 pair-adjustment subtables (three
lookups of four) by binary search. A screen of 2 000 characters laid out anew each frame would
cost ≈ 0.4 ms: fixed labels can keep their layout. `font-demo -- --png`: the whole 1640 × 800
sheet, every glyph drawn on first use and blended per pixel on the CPU, in 26 ms.

#### Renderer (0.9.1, 2026-11-29; the machine in use)

`zig build bench -- --only render` (optimised build), median: `render.ui_cpu_1280x800` (a top
bar, a 900 × 600 picture, a panel, 200 rounded rectangles, 40 lines of text with their glyphs in
the atlas, 64 lines; sorted into tiles and drawn on 16 threads) **2.00 ms**.

`zig build render-demo -Doptimize=fast -- --frames 300 [--cpu]`: the mock darkroom (322
commands, 18 322 tile entries) animated in a tiled window, 1264 × 1357, the first three frames
left out, medians (p95):

| Path | CPU: sorting (+ drawing) | Device | Shown through |
|---|---|---|---|
| GPU (RX 6650 XT) | 0.26 ms (0.30) | 0.66-0.81 ms (1.07-1.25) in two runs, submit to end | dma-buf |
| CPU | 2.94 ms (3.24) | — | shared memory (+ the platform's copy) |

The device reads the commands, the atlas and the picture from host memory across PCIe (the
900 × 600 picture is 2.1 MB a frame): the darkroom's photo will stay on the device. Both keep
60 frames/s.

#### 0.16.0 (2026-12-31; quiet machine, boost on)

`zig build bench` against the baseline saved with 0.14.12: two cases over the 5 % limit, both explained by where the linker puts the code.

| Case | baseline (0.14.12) | 0.16.0 | |
|---|---|---|---|
| `kernel.matrix_log_20mp_mt` | 55.6 ms | 59.3 ms | a loop of the bench alone, not in the program: `log2f` sits 16 bytes elsewhere |
| `raw.dng_ljpeg_24mp` | 105.4 ms | 110.9 ms | 112.4 ms against 107.7 ms of v0.15.0 in turn; every function of the decoder identical, placed 16 bytes elsewhere |

`kernel.highlights_survey_20mp_mt` had come out 8 % slower than v0.15.0 with identical machine code: its three functions are now aligned to 64 bytes
(6.73 ms, as the baseline). The saved baseline stays 0.14.12's.

#### 0.15.0 (2026-12-28; quiet machine, boost on)

`zig build bench` against the baseline saved with 0.14.12: no case slower. Two cases flagged in single runs were repeated in turn with v0.14.12:

| Case | v0.14.12 | v0.15.0 |
|---|---|---|
| `kernel.highlights_apply_20mp_mt`, aligned | 15.6-16.0 ms (10 runs) | 15.1-16.8 ms (10 runs) |
| `raw.om1_metadata_10k` | 15.8-16.1 ms (6 runs) | 15.7-16.2 ms, one of 17.1 (6 runs) |

The highlights had come out 10 % slower (17.2 ms against 15.7, ten runs each, in turn) with the same machine code to the instruction: the linker had put a
loop 16 bytes off. That function is now aligned to 64 bytes. The saved baseline stays 0.14.12's.

#### Ahead of 0.15.0 (0.14.12, 2026-12-26; quiet machine, boost on)

`zig build bench` whole, twice, alternating with v0.13.0 built in a worktree; then once more on the final code and **saved**.
What 0.14.10 and 0.14.11 had slowed on Bayer: the pattern (2 × 2 or 6 × 6) was asked at every site instead of being known when compiling.

| Case | v0.13.0 | before | v0.14.12 | |
|---|---|---|---|---|
| `kernel.highlights_apply_20mp_mt` | 16.9 · 17.7 ms | 20.0 ms (0.14.10, the night before) | 16.2 ms | fixed |
| `kernel.white_auto_20mp` | 3.78 · 3.81 ms | 4.9 ms (0.14.10, the night before) | 3.90 ms | fixed, 3 % left |
| `kernel.capture_blur_20mp_mt` | 6.4-7.1 ms | 7.9-8.2 ms (0.14.11) | 6.4-7.1 ms | fixed |
| `raw.om1_metadata_10k` | 12.7 · 12.6 ms | 16.0 ms | 16.0 ms | kept: 0.3 µs a file, instructions + 5 %, nearly all copies of a larger `Metadata`; a path of its own for CR3 and RAF gained nothing |

Over the old baseline in the saved run but the same as v0.13.0 when alternated: `analysis.tones` (94.6-95.2 ms both), `kernel.mask_ranges`
(216-221 both), `codec.png_rgb8` (160-162 both), `codec.tiff_rgb16` (62.3-62.5 both, alone), `render.ui_cpu` (1.8-1.9 both).

#### Ahead of 0.14.0 (0.13.12, long gates the night of 2026-12-24)

`zig build bench` twice: 40 cases of 55 over the baseline, the single-thread ones by 20-23 %. The
processor's boost was off (`/sys/devices/system/cpu/cpufreq/boost` = 0, 3.8 GHz at most), so v0.13.0
was built in a worktree and measured the same night: the best of today's two runs is at most 2.5 %
slower than it (`kernel.capture_blur_20mp_mt`, 5.88 ms against 5.74). The machine, not the code;
**not saved**: to be run again with the boost on.

| Case | v0.13.0, that night | v0.13.11, two runs |
|---|---|---|
| `kernel.matrix_srgb_20mp` | 275.2 ms | 275.2 · 275.2 ms |
| `kernel.demosaic_rcd_20mp` | 488.3 ms | 489.9 · 486.5 ms |
| `kernel.agx_srgb_20mp` | 1199.3 ms | 1200.0 · 1199.5 ms |
| `kernel.agx_srgb_20mp_mt` | 138.1 ms | 138.5 · 141.4 ms |
| `kernel.unsharp_20mp_mt` | 181.2 ms | 180.2 · 176.8 ms |

Corpus (`safe`, by folder, beside other work: its times are no measure; the code of v0.13.11):
1 232 files, 0 failed, 1 204 decoded.

Fuzz (`safe`, four groups side by side, 2 h 19 min): every module but the interface at 1M a target,
about 64 million runs; the interface at 50K a target, 106,412 runs. No crash, no leak.

`test-windows -fwine`: 106/106 steps on the quiet machine; beside the corpus two runs each lost one
binary to the 60 s limit, a different one each time (buglog).

#### The close of Phase 12 (0.13.0, long gates 2026-12-23)

`zig build bench` twice on a quiet machine. Four cases a little over 5 % against the baseline of
0.12.0, while `src/kernels`, `src/modules`, `src/pipe` and the bench are the same bytes as at
v0.12.0; so v0.12.0 was built in a worktree and measured alone (`--only`) just before today's tree:

| Case | Baseline (0.12.0's day) | Suite today | v0.12.0 today | 0.13.0 today |
|---|---|---|---|---|
| `kernel.mask_blur4_20mp_mt` | 725.3 ms | 768.0 · 773.2 ms | 774.9 ms | 755.4 ms |
| `kernel.unsharp_20mp_mt` | 167.4 ms | 176.1 · 177.0 ms | 177.9 ms | 175.0 ms |
| `kernel.matrix_srgb_20mp_mt` | 37.5 ms | 39.8 ms, then within 5 % | 39.9 ms | 38.0 ms |
| `kernel.demosaic_bilinear_20mp_mt` | 117.5 ms | 123.2 · 123.5 ms | 122.9 ms | 122.5 ms |

The machine's day, not the code. Two hours later, after the fuzzing, `kernel.unsharp_20mp_mt` read
185-188 ms and v0.12.0, alone in turn with it, 186-190 ms; `kernel.highlights_survey_20mp_mt` 6.9-7.2 ms
against 6.7 (6.6 in the morning's suite, the same code). Saved then (`--save`, twice, the second
kept): the new baseline carries 187.5 ms and 7.1 ms for these two.

Corpus (the tool of `zig build corpus`, `safe`, run by folder, two or three folders at a time
beside the fuzzing, so its times are no measure): 1 232 files, 0 failed, 1 204 decoded.

Fuzz (`-Doptimize=safe`): engine, library, export, edit, darkroom, isolation and platform at 1M a
target, in three runs side by side: about 60 million runs, no crash, no leak. The interface's
targets, asked 50K each, were stopped by hand after 2 h at 90 674 runs, no crash (6-7 runs a
second: buglog).

`test-windows -fwine`: 106/106 steps after one fix (`bayerz rate`: Wine does not find a file by
`access` relative to a folder); one test binary did not answer in the first run and passed alone
(Wine's start, buglog).

#### The close of Phase 11 (0.12.0, long gates the night of 2026-12-17)

`zig build bench` three times on a quiet machine (Steam idle, nothing else), then once with
`--save`. The cases flagged in every run, benched alone (`--only`) on tags built in worktrees:

| Case | Baseline (0.11.0) | Alone, by tag | In the suite today | Reading |
|---|---|---|---|---|
| `kernel.develop_20mp` (CPU) | 509 ms | v0.11.0 520 · v0.11.1 508 · v0.11.5 551 · v0.11.10 552 · v0.11.15 557 · v0.11.20 662 · v0.11.22 937 · v0.11.40 948 · v0.11.48 946 · HEAD 956 | 938-961 ms | Phase 11's stages on by default: +43 ms by 0.11.5, +105 ms at 0.11.20 (false colours Low, +90 ms as measured then), **+275 ms at 0.11.21 (chromatic aberration, lateral + fringe on by default: the CPU cost was never measured; buglog)**; flat since. Saved |
| `raw.om1_metadata_10k` | 11.4 ms | v0.11.0 11.3 · v0.11.20 11.5 · v0.11.40 14.6 · v0.11.48 16.8 · HEAD 16.8 | 16.6-16.7 ms | the maker note's summary reads more (lens fields 0.11.24, old bodies' main-IFD values 0.11.43): 1.7 µs a file. Saved |
| `render.ui_cpu_1280x800` | 1.96 ms | v0.11.0 1.96 · v0.11.20 2.15 · v0.11.40 2.03 · v0.11.48 2.21 · HEAD 2.11 | 2.08-2.13 ms | 0.1-0.2 ms, moving between tags both ways: the machine and the UI's growth. Saved |
| `codec.tiff_rgb16_20mp` | 81.7 ms | 68.6-69.2 ms on every tag, HEAD too | 85.9-86.3 ms | alone faster than the baseline; slower only after the cases before it: order. Saved (suite reading) |
| `analysis.tones_rgb16_20mp` | 110.8 ms | 110.1-115.8 ms on every tag | 118.3-119.4 ms | the same. Saved |
| `kernel.scale_rgba_f32_20mp` | 22.2 ms | HEAD 22.2-22.3 ms (three runs) | 27.0 ms (the `--save` run) | the same; its line was cut from the first three runs' output (`zig build` keeps a failed step's tail). Saved |

Every other case within 5 %. The new baseline (`bench/baselines/void.zon`) carries the suite's
readings.

Corpus (`zig build corpus`, 1182 files, 22.2 GB, 1h54): 0 failed; 1176 read as TIFF, 1154
decoded (ORF 1110, ORI 6, DNG 6, RW2 32), 1149 with colour, 1169 previews; three old Panasonic
`.RAW` (LX1, D-LUX 3, FZ8: RW2 formats below 4) noted as unsupported. Load median 161 ms,
fastest 7 ms; raw prepare median 50.7 ms; RCD median 245 ms; through the sandboxed helper
median 160.5 ms.

Fuzz (`-Doptimize=safe`, engine modules and platform at 1M, UI at 50K, side by side): platform
and UI clean. The engine's campaign stopped on a crash in the DNG opcode reader: a GainMap
whose point and plane counts multiply beyond 64 bits (`integer overflow` in safe builds; a
wrapped size in fast ones, then refused by the bounds check). Fixed with a saturating product
and a test; the engine's campaign run again at 1M on its own after the fix: clean (1h17).

`test-windows -fwine`: one failure and one stall. The failure: a GPU recording's wait for
frames (0.11.42) had a clock and a sleep only on Linux, so on Windows it neither waited nor
counted (`yielded = 0`); now Windows reads the performance counter and sleeps with
`NtDelayExecution`, and the wait is bounded by time (100 ms) rather than by a count of pauses
(Windows rounds a sleep up to its tick). The stall ("test runner failed to respond" after
1m47 in one test binary) did not come back on the rerun: 106/106 steps, 948 tests passed
(buglog).

#### The close of Phase 10 (0.11.0, 2026-12-05)

`zig build bench` three times on a quiet machine, then once with `--save`; v0.10.0 built in a
worktree and its flagged cases benched alongside (three runs each).

| Case | Baseline (0.10.0) | v0.10.0 today | 0.11.0 today | Reading |
|---|---|---|---|---|
| `kernel.agx_look_20mp` | 1 565 ms | — | 3 405 ms, then 2 967 ms | the parametric curve since 0.10.14 (two sigmoids a channel, then one); saved |
| `ui.frame_widgets` | 0.359 ms | 0.358-0.360 ms | 0.380-0.383 ms | the thin sliders, drawers and [+]/[−] since 0.10.2; saved |
| `render.ui_cpu_1280x800` | 1.959 ms | 1.93-2.06 ms | 2.09, 2.09, 1.96 ms | noise; kept |
| `kernel.mask_shapes_20mp_mt` | 29.1 ms | 33.0 ms (+13.5 %) | 31.5-32.4 ms | the machine, as at 0.10.0; kept |
| `codec.tiff_rgb16_20mp` | 81.7 ms | — | 86.7-87.0 ms in the last two runs | untouched code; kept |

New in the baseline: `ui.scopes_count_1mp` 3.28 ms. Every other case within 5 %.

**Corpus** (`zig build corpus -Doptimize=safe`, 1 076 files): 0 failures; 4 219 s. Load median
158.7 ms in memory, 158.3 ms through the sandboxed helper; raw prepare median 50.7 ms;
demosaic median 244.8 ms. **Fuzz** (`test-module -Doptimize=safe`, three campaigns side by side): the eleven engine
modules' targets (the helper's facts too) 29.1 M runs in 72 min, the platform's 10.0 M in 26 min,
`bz_ui`'s targets 50K each (103 K runs) in 47 min; no crash and no leak. **Windows** (`zig build test-windows -fwine`): 785 of 793 pass, 8 skipped; 68 s. The laptop's round is left for the next
time on the laptop.

#### The close of Phases 8 and 9 (0.10.0, 2026-11-30)

`zig build bench` four times on a quiet machine (the fourth with `--save`) and the two flagged
cases five times alone; v0.8.0 built in a worktree and benched alongside.

| Case | Baseline (0.8.0) | v0.8.0 today | 0.10.0 today | Reading |
|---|---|---|---|---|
| `kernel.mask_shapes_20mp_mt` | 29.1 ms | 31.1 ms (+6.8 %) | 29.5-32.9 ms | flagged in six runs of nine (whole and `--only`); the same code reads the same: the machine |
| `analysis.tones_rgb16_20mp` | 110.8 ms | 117.9 ms (+6.4 %) | 110.6-123.0 ms | flagged in four runs of eight, same reading |
| `raw.bits_msb_12bit_20mp` | 16.1 ms | — | 30.6 ms once, then 16.1 ms | one run (buglog) |
| `codec.png_rgb8_20mp`, `codec.tiff_rgb16_20mp` | 182.0, 81.7 ms | — | +6.4 %, +5.8 % in the saved run only | the machine |

Nothing since 0.8.0 touched those cases' code. The saved run read the drift, so the
baseline keeps 0.8.0's values for every case it had and takes only the new ones:
`font.raster_ascii_13px` 0.172 ms, `font.layout_1k_chars` 0.201 ms, `render.ui_cpu_1280x800`
1.96 ms, `ui.frame_600_elements` 0.271 ms, `ui.frame_widgets` 0.359 ms, `ui.frame_shell`
0.042 ms.

**Corpus** (`zig build corpus -Doptimize=safe`, 1 063 files, the interface's fuzz running beside
it): 0 failures, every file loaded, developed and developed again with the edit; 3 865 s. Load
median 161.9 ms in memory, 160.6 ms through the sandboxed helper; raw prepare median 51.1 ms;
demosaic median 250.9 ms. **Fuzz**: every target at 1M or more but the interface's (`test-module`: the platform's 6.0 M runs in
24 min, the nine engine modules' 27 M in 73 min), no crash and no leak; `bz_ui`'s two targets
(≈ 100 runs a second) 3 h at 1M and 1 h 47 min at 200K, stopped, clean. **Windows** (`zig build test-windows -fwine`):
697 of 705 pass, 8 skipped; 66 s. The laptop's round 6 is left for the author.

#### Theme, keyboard and sidebar (0.9.6, 2026-11-30; the machine in use)

`zig build bench -- --only ui.` (optimised build), median: `ui.frame_shell` **0.042 ms**,
`ui.frame_widgets` 0.36 ms, `ui.frame_600_elements` 0.28 ms: the same as 0.9.5 (the theme is a
copy per frame, the focus keys a look at the frame's one key).

#### Title bar and tab bar (0.9.5, 2026-11-30; the machine in use)

`zig build bench -- --only ui.frame_shell` (optimised build), median: **0.041 ms** for both
bars with five photos' tabs and the folder in the middle at 1280×800 (laid out, painted,
hashed, the title bar's regions for the platform); 0.009 ms at 0.9.4 for one bar and two tabs:
every tab is a measured name, a box, a close button and a painted border.

#### Window shell (0.9.4, 2026-11-29; the machine in use)

`zig build bench -- --only ui.` (optimised build), median: `ui.frame_shell` (the bar with the
logo, tabs, context, gear and window buttons over an empty workspace at 1280×800; laid out,
painted, hashed, its regions for the platform) **0.009 ms**; `ui.frame_widgets` 0.36 ms and
`ui.frame_600_elements` 0.28 ms, as in 0.9.3. The rounded corners on the GPU are one dispatch
of 4 r² invocations (64 at scale 1); not timed live on the compositor this time.

#### Widgets (0.9.3, 2026-11-29; the machine in use)

`zig build bench -- --only ui.` (optimised build), median: `ui.frame_widgets` (a 320 px
sidebar in a scrolled view: 12 open sections, each with its switch, 6 sliders, a dropdown and
a toggle; laid out, painted, hashed) **0.36 ms**; `ui.frame_600_elements` 0.27 ms, as in 0.9.2
(floating elements cost nothing when there are none).

#### Immediate-mode core (0.9.2, 2026-11-29; the machine in use)

`zig build bench -- --only ui.` (optimised build), median: `ui.frame_600_elements` (a sidebar
of 12 panels, each a title and 8 rows of a label, a value and a bar: 601 elements, 204 lines of
text measured, every row asked for its input and state; laid out, painted into the draw list,
hashed) **0.27 ms** (0.272 and 0.274 in two runs). Measuring text is paid each frame (layout
195 ns a character): fixed labels could keep their width if it ever matters.

#### The close of Phase 7 (0.8.0, 2026-11-28, quiet machine)

`zig build bench` three times and once with `--save` (the baseline dated from 0.6.0); v0.7.0,
then v0.7.2 and v0.7.3, built in worktrees and benched alongside the same night.

| Case | 0.6.0 baseline | v0.7.0 today | 0.8.0 today | Reading |
|---|---|---|---|---|
| `raw.om1_metadata_10k` | 9.80 ms | 9.80 ms | 11.38 ms (+16 %, every run) | v0.7.2 10.07, v0.7.3 11.43: the five camera presets 0.7.3 reads from the maker note (0.14 µs a file); kept |
| `kernel.mask_shapes_20mp_mt` | 29.5 ms | 29.3 ms | 29.1-31.5 ms | −0.2, +4.5, +6.7 and −1.3 % in the four runs (flagged once), v0.7.0 29.3 ms between them: the machine (0.7.1's +7.6 % too) |
| `kernel.demosaic_rcd_20mp` | 487.6 ms | 489.0 ms | 488.5 ms | +75.9 % in the first run only (858 ms), −0.3 % in the others: a disturbance |
| `kernel.highlights_survey_20mp_mt` | — | — | 6.69 ms | new (0.7.1) |
| `kernel.highlights_apply_20mp_mt` | — | — | 17.0 ms | new (0.7.1) |
| `kernel.white_auto_20mp` | — | — | 3.86 ms | new (0.7.3), one thread |
| `kernel.sharpen_20mp_mt` | — | — | 199.6 ms | new (0.7.5), 16 threads |
| `kernel.agx_look_20mp` | — | — | 1 565 ms | new (0.7.4), one thread (`agx_srgb_20mp` 1 201 ms: the look +30 %) |

Every other case within ±4 % of the baseline (`calibration.copy_64mib` −1.4 %). No regression
is Phase 7's beyond the metadata read; the baseline was saved again.

**Corpus** (`zig build corpus -Doptimize=safe`, 1 063 files): 0 failures; 1 030 loaded and
developed, then developed again with an edit (auto white, sharpening amount 200 % radius 1.5
threshold 0, a masked tungsten stage, +0.5 EV, a look), every value finite and in range;
3 844 s (two 20 MP CPU develops per file in a `safe` build; 0.6.0's run had one). Load median
159.2 ms in memory, 158.5 ms through the sandboxed helper; raw prepare median 51.1 ms;
demosaic median 249.5 ms.

**Fuzz 1M** (`zig build test -Doptimize=safe --fuzz=1M`): every target, no crash, no leak,
72 min. **Windows** (`zig build test-windows -fwine`): 509 of 517 pass, 8 skipped (seven install
tests that need Linux links and modes, one download), GPU tests on the real card through
winevulkan. The laptop's round 5 is left for the author.

#### Capture sharpening (0.7.5, 2026-11-28)

`bayerz render "piramide vincent/_7230001.ORF" -o x.tif` (hyperfine, warm-up 1, 5 runs,
`fast`), without and with `--set capture_sharpening.amount=100` (defaults: radius 0.7, 3 taps,
10 iterations): GPU 671.9 → 708.4 ms (+37 ms), CPU 995.6 → 1 212 ms (+217 ms). The CPU path
as first written (whole planes, one pixel at a time) cost +770 ms; tiles of 192 px with their
margin (the same bits) and rows/columns in 8 lanes brought it down (tiles of 64: +370, 128:
+237, 160: +220, 224: +228, 256: +300, 384: +477, 512: +524 ms; the 5700G has 512 KiB of L2
per core). Guards on the same file: local noise of a clear sky (3×3 σ, 16-bit) 299.2 unedited,
382.5 at threshold 0, 303.3 at 0.5, 299.2 at 1 (the default); on a rock face threshold 1
keeps 96 % of threshold 0's change (RMSE 858 vs 897), 2 keeps 88 %. Bench case
`kernel.sharpen_20mp_mt` added. CPU and GPU agree on the file at amount 150 (8-bit PNG: mean
absolute difference 7e-8 of full scale, a sample or two one step apart).

#### AgX look (0.7.4, 2026-11-28)

`bayerz render _8310007.ORF -o x.jpg` (hyperfine, warm-up 1, 5 runs, `fast`), without and with
`--set agx.contrast=40 --set agx.saturation=25`: GPU 463.0 → 462.6 ms (no cost), CPU 834.7 →
872.2 ms (+37 ms ± 21; as PNG 955.9 → 969.8 ms, +14 ms). The neutral look is skipped: no
cost and the same bytes. CPU and GPU agree with a look on the OM-1 file (8-bit PNG: under one
pixel in 20 M differs). Bench case `kernel.agx_look_20mp` added (one thread).

#### White balance (0.7.3, 2026-11-27)

A balance without a mask is folded into the input colour matrix: no cost. Auto reads at most
65 536 raw cells once, then 36 candidate lights and 4 windows over them: 6.5 ms on
`fotografia/test/_8310007.ORF` (best of 10, one thread, `fast`; 154 ms in a first version that
read the samples again on every pass). Against the camera's own auto white balance on the 148
OM-1 files of the archive shot with it (angle between the multipliers): 2.7° mean, 1.7° median,
7.6° 90th percentile, 15.3° worst (grey world in windows from daylight alone: 3.9° mean). The
OM-1's daylight preset is its as-shot picture to the bit. A masked instance costs one mask and
one matrix pass: to be timed by the 0.8.0 bench (`kernel.white_auto_20mp` added).

#### Default exposure (0.7.2, 2026-11-27)

No new cost: the default exposure is folded into the input colour matrix with the edit's.
`fotografia/test/_8310007.ORF` with `--size 1296` against its camera JPEG (`zig build
delta-e`, the JPEG `-auto-orient` and resized): 0.7.2 with `--ev -0.37` gives 0.7.1's
figures exactly; GPU and `--backend cpu` renders: ΔE 0.00.

| Render | ΔE 2000 mean | median | 95th percentile | mean L* difference |
|---|---|---|---|---|
| 0.7.1 (as `--ev -0.37`) | 3.95 | 1.85 | 17.13 | -3.47 |
| 0.7.2, default | 3.63 | 2.15 | 13.48 | -1.41 |

#### Highlight reconstruction (0.7.1, 2026-11-27; the machine was in use)

`zig build bench`, once, no `--save`: `kernel.highlights_survey_20mp_mt` 6.67 ms (12.6 ms before
the raw prefilter), `kernel.highlights_apply_20mp_mt` 17.3 ms. `kernel.mask_shapes_20mp_mt` read
+7.6 % against the baseline with no mask code touched: flagged once, to watch at 0.8.0.
`bayerz render _8310007.ORF -o x.jpg --no-sidecar` (hyperfine -N, warm-up 2, 10 runs), v0.7.0
built from a worktree alongside:

| Backend | 0.7.0 | 0.7.1 | Cost |
|---|---|---|---|
| GPU (RX 6650 XT) | 462.7 ms ± 2.2 | 474.2 ms ± 2.5 | +11.5 ms |
| CPU (Ryzen 7 5700G) | 811.4 ms ± 8.9 | 831.3 ms ± 10.1 | +19.9 ms |

**Exposure against the camera's JPEG**, for Adobe's BaselineExposure (+0.37 EV for the OM-1):
the 11 ORF files of the archive with a camera JPEG beside them, each rendered with `--size 1296`
and compared with `zig build delta-e` (camera JPEG `-auto-orient`, resized to the same size):

| `--ev` | ΔE 2000 mean (of the 11 means) | mean L* difference |
|---|---|---|
| 0 | 9.20 | -7.2 |
| +0.37 | 8.14 | -3.4 |
| +0.5 | 7.99 | -2.0 |

+0.37 lowers the mean ΔE on 10 of the 11 files (the 11th: 6.01 → 6.02); even at +0.5 nine of
them stay darker than the camera's JPEG. The rest of the gap is the camera's contrast curve.
Decided with the author: +0.37 per camera, from the camera database, in its own patch.

#### The close of 0.5.x (0.6.0, 2026-11-26, quiet machine)

`zig build bench` twice, then `v0.5.0` built in a worktree and benched alongside on the same day
(the rule for a suspected layout or machine effect). The baseline `void.zon` dated from 0.4.5.

| Case | 0.4.5 baseline | v0.5.0 today | 0.6.0 today | Reading |
|---|---|---|---|---|
| `kernel.demosaic_bilinear_20mp_mt` | 118.7 ms | 123.7 ms | 124.7-126.2 ms | the machine is slower today (v0.5.0 too); +2 % between the two: noise |
| `kernel.develop_20mp` (CPU chain) | 481.3 ms | 505.4 ms | 503.2-511.2 ms | likewise, +1 % |
| `kernel.prepare_normalize_20mp_mt` | 6.50 ms | 6.62 ms | 6.53-6.90 ms | memory-bound, moves with the machine |
| `gpu.render_20mp` | 111.0 ms | 123.0 ms | 60.4 ms | −51 %: the first half of the chain is kept between develops (0.5.6) |
| `kernel.mask_ranges_20mp_mt` | — | — | 260-277 ms | luminance and hue ranges intersected, CPU, 16 threads |
| `kernel.mask_feather12_20mp_mt` | — | — | 882-905 ms | the same with the guided filter |
| `kernel.mask_blur4_20mp_mt` | — | — | 746-776 ms | the same with a blur |
| `kernel.mask_shapes_20mp_mt` | — | — | 29.6-29.9 ms | a gradient less an ellipse: ~1.5 ns per pixel |
| `analysis.tones_rgb16_20mp` | — | — | 117-119 ms | `analyze`'s measures |
| `analysis.compare_rgb16_20mp` | — | — | 774-797 ms | `compare`'s ΔE 2000 per pixel (the CPU cost noted in the roadmap) |

No regression is Phase 5's; the baseline was saved again after these runs (`--save`).

**Batch export, 100 real OM-1 files** (20 MP each, from the photo archive, `--no-sidecar`, JPEG to
tmpfs, `-Doptimize=fast`; hyperfine, 3 runs on the GPU, 1 on the CPU):

| Backend | Plan chosen | Time | Per photo |
|---|---|---|---|
| GPU (RX 6650 XT) | 4 decoding, 8 waiting, 1 encoding; memory limit 6.9 GiB | 15.03 s ± 0.02 | 0.15 s |
| CPU (Ryzen 7 5700G) | 1 decoding, 2 waiting, 1 encoding; memory limit 6.7 GiB | 58.7 s | 0.59 s |

#### The cost of a mask (0.5.9, one-off; the machine was in use)

`hyperfine -N --warmup 2 --runs 8`, `render _8310007.ORF -o o.jpg` (20 MP OM-1), `-Doptimize=fast`,
one extra exposure instance with the mask shown; the bench cases `kernel.mask_*` are measured with
the block at 0.6.0. Desktop in use (not a baseline).

| Mask | GPU | CPU |
|---|---|---|
| none (plain render) | 452 ms | 829 ms |
| `add luminance 45 55 100 100` | +7 ms | +74 ms |
| luminance and hue intersected | +8 ms | — |
| the same with `feather 12` (guided filter: 3 passes + 2 boxes) | +63 ms | +500 ms |
| with `blur 4` (3 boxes) | +108 ms | +567 ms |

On the GPU a box over a 20 MP plane of four floats costs ~35 ms: one invocation walks a row (or a
column) with a running sum. Splitting lines into independent blocks (more invocations) and walking
rows as the columns of a transposed plane were both tried and measured slower (545 and 549 ms for the
feather against 515). Cheaper next: filter one float per pixel where four are not needed (the blur),
workgroup memory. On the CPU most of the refinement's cost is two fresh 320 MB planes.

#### `bayerz render` on the GPU and on the CPU (0.4.6)

`hyperfine -N --warmup 3 --runs 15`, the OM-1 file `_8310007.ORF` (20 MP, 5184 × 3888), output
to a file in the scratch directory, page cache warm, `zig build -Doptimize=fast`, RX 6650 XT and
Ryzen 7 5700G, no other load.

| Command | Time | |
|---|---|---|
| `render … -o x.jpg --backend cpu` | **822 ms** ± 10 | |
| `render … -o x.jpg --backend gpu` | **441 ms** ± 2 | **1.87×** faster |
| `render … -o x.png --backend cpu` | 922 ms ± 7 | |
| `render … -o x.png --backend gpu` | 560 ms ± 11 | 1.65× faster |

Where the 441 ms go (a timer in the process, three runs): the device and queue 18 ms, the pipelines
1–2 ms, the whole GPU render 141 ms (40 MB of raw samples up, the chain, 60 MB of samples back);
the rest is the file's decoding in the helper (about 167 ms, `raw.load_om1_20mp_file`), the
JPEG encode (23 ms) and the process. The chain alone is 3× faster than the CPU's on the GPU; the
program is now bound by what the GPU does not do. GPU and CPU pictures of that file: ΔE 2000
mean, median and 95th percentile 0.00 (`delta-e`), no pixel differing by more than 0.5 %
(`magick compare -fuzz 0.5%`).

#### The whole chain on the CPU and on the GPU (0.4.5)

`zig build bench`, a synthetic 20 MP sensor image (5184 × 3888, black levels, a crop of 4 pixels
all round, a calibration), RX 6650 XT and Ryzen 7 5700G. Validation layer off.

| Case | 0.4.5 | |
|---|---|---|
| `kernel.develop_20mp` (CPU: normalise, white balance, RCD, input colour, AgX; 16 threads) | **481 ms** | to sRGB-encoded `f32` |
| `gpu.render_20mp` (GPU: the same stages, quantised to 8-bit RGB) | **111 ms** | 4.3× faster, with the 40 MB of raw samples up and the 60 MB of samples back |

Not like for like in two ways: the GPU case includes the transfers and the quantisation (the CPU
case does not quantise), and the picture is synthetic. The real figure, a file to a JPEG, is for
0.4.6, when `bayerz render` can use the device. The 111 ms are not split by stage yet.

#### Runtime safety in release builds (0.2.2)

From 0.2.2 the code that reads untrusted bytes (`bz_raw`, `bz_isolate`) keeps its bounds and
overflow checks in `fast` builds. `zig build bench`, same machine and day, before (0.2.1,
everything `fast`) and after; baseline saved after.

| Case | `fast` | parsers `safe` | Cost |
|---|---|---|---|
| `raw.bits_msb_12bit_20mp` | 15.07 ms | 16.32 ms | +8 % |
| `raw.huffman_diff_20mp` | 79.7 ms | 86.5 ms | +8 % |
| `raw.tiff_walk_10k` | 15.6 ms | 37.6 ms | +140 % in this binary; +19 % alone (see note) |
| `raw.om1_metadata_10k` | 9.82 ms | 9.86 ms | 0 % |
| `raw.orf_decompress_20mp` | 130.3 ms | 143.8 ms | +10 % |
| `raw.dng_ljpeg_24mp` | 200.6 ms | 206.0 ms | +3 % |
| `raw.load_om1_20mp_file` | 160.0 ms | 171.5 ms | **+7 %** (a whole 20 MP ORF load) |
| `isolate.helper_om1_20mp` | 203.4 ms | 215.8 ms | +6 % |

0.3.0 (isolation review; `src/raw` and `src/core` unchanged): `raw.bits_msb_12bit_20mp` reads
16.1 ms against 15.07 (+7 %, three runs; one disturbed run read 35.8 ms), while the same
benchmark on the 0.2.4 commit, run alongside, reads 15.07 ms. The code of that loop is
identical: it is layout (the bench binary links the changed pool), so the baseline was not
replaced. `kernel.matrix_log_20mp_mt` swings 63.8-68.3 ms between runs of the same binary.
`isolate.pool_om1_20mp` 169.7-170.7 ms (+2 %), `raw.load_om1_20mp_file` +0.5 %. `bayerz info`
2.1 ms before and after (`hyperfine -N --warmup 50 --runs 500`).

0.3.1 (colour math, vectorised log2/exp2/pow): the same matrix + log2 kernel, `kernel.matrix_log_20mp`
(`@log2`, scalarised on vectors) 475 ms and `kernel.matrix_fastlog_20mp` (`core.fastmath.log2`)
148 ms, one thread, 20 MP: **3.2×**. The output stage (Rec.2020 → sRGB matrix and the sRGB
curve, `kernel.matrix_srgb_20mp`) takes 277 ms on one thread (13.7 ns per pixel, two `pow`) and
38 ms on 16 threads. Baseline replaced: three new cases, and `raw.bits_msb_12bit_20mp` at 16.2 ms
(+7 %, since 0.3.0, same code; the 0.2.4 commit measured alongside gave 15.07 ms).

0.3.2 (raw prepare, white balance; a synthetic 20 MP RGGB sensor, 12 bits): normalising to f32
(`kernel.prepare_normalize_20mp`) takes 6.1 ms on one thread and 6.9 ms on 16: it is bound by
memory (40 MB read, 80 MB written ≈ 20 GB/s), so threads do not help. With fresh memory every
time (`..._fresh_20mp_mt`) it is 18.9 ms: the 80 MB of page faults cost three times the
kernel, which is why `normalizeInto` writes into a kept buffer. As-shot white balance of the
mosaic (`kernel.white_balance_20mp_mt`): 6.1 ms. A first version of the normaliser (scalar loop
following the black pattern's phase) took 63.5 ms on one thread; the vector path for patterns
1, 2 or 4 columns wide made it 52 ms with fresh memory, 5.9 ms without.

0.3.3 (demosaic, a 20 MP RGGB mosaic with structure, into a kept image): `rcd` takes 66 ms on
16 threads and 487 ms on one (24 ns per pixel; 7.3× over one thread); bilinear 122 ms on 16
(the floor of quality, written simply: not tuned); the half-size `superpixel` 8.4 ms. Into fresh
memory the 320 MB of output cost page faults on top (247 ms in the corpus, in a `safe` build).
Quality, on real photographs (`zig build demosaic-eval`, truth: the half-size superpixel
mosaiced again; sRGB PSNR and mean ΔE 2000), 6 files (OM-1 ORF and 5 DNGs from 5 makers): over
every pixel `rcd` 40.8 dB, ΔE 1.67, bilinear 38.1 dB, ΔE 1.87; over the pixels with detail
(the truth changes by more than 0.04 to a neighbour; 1 to 29 % of the pixels) `rcd` 34.2 dB,
ΔE 3.53, bilinear 30.5 dB, ΔE 4.51. On one noisy file (DJI_0068) `rcd` is 0.1 dB under
bilinear over all pixels (42.68 against 42.78) and better on detail: a truth made by averaging
rewards smoothing. Not yet compared with darktable's or LibRaw's demosaicers.

0.3.4 (input colour): the 3 × 3 matrix on a 20 MP RGB image in place (`kernel.input_color_20mp_mt`)
takes 26 ms on 16 threads: memory-bound like the other single-pass cases (`scale_rgba` 22.7 ms).

0.3.5 (AgX and the output transform to sRGB, on a 20 MP RGBA image in place): 1.20 s on one
thread (60 ns per pixel) and 138-144 ms on 16. It is arithmetic, not memory: three `log2`, two
`exp2`, three matrices and the divisions of the log, per pixel, in 4-lane vectors. The CPU
backend is the reference; this is the kind of stage the GPU is for. (The same code built for
the native CPU is no faster: the default target already is.) A run that read 3-8 % slow on
memory-bound cases came with `calibration.copy_64mib` 3-5 % slow: the machine, not the code.

0.3.6 (encoders, 20 MP RGB written to a writer that drops the bytes; `zig build bench`, 16 threads
unless stated; the picture is synthetic, smooth fields with edges and grain):

| Case | Time |
|---|---|
| `codec.png_rgb16_20mp` (default level, adaptive filters, 16-bit) | 107 ms |
| `codec.png_rgb8_20mp` | 176 ms |
| `codec.tiff_rgb16_20mp` (Deflate + predictor) | 81 ms |
| `codec.jpeg_rgb8_20mp` (q90, 4:4:4, tables made for the image: two passes) | 21.6 ms |
| `codec.jpeg_rgb8_20mp_1t` (same, one thread) | 110 ms |
| `codec.webp_rgb8_20mp` (lossless; 0.15.1, 2026-12-29) | 120 ms |
| `codec.deflate_default_16mib` (one thread, bytes like filtered rows) | 295 ms (57 MB/s) |

**Lossless WebP (0.15.1, 2026-12-29)**, OM-1 photos developed by `render`, 8-bit sRGB, `zig build encode-eval -Doptimize=fast -- IN.ppm OUT --only webp,png`, median of 5,
16 threads; libwebp 1.6's `cwebp -lossless -m 4 -q 75` run once, alone, the whole process with reading the PPM (`-mt` changed nothing); its other two sizes through ImageMagick:

| Photo | Ours | libwebp, method 4 | Our PNG |
|---|---|---|---|
| `_C090002`, 5184 × 3888 | 21.46 MB, 145 ms (1.03 s on one thread) | 21.24 MB, 10.3 s | 28.31 MB, 155 ms |
| `_C090023`, 3888 × 5184 | 22.40 MB, 151 ms | 22.44 MB | 28.85 MB |
| `_C090002`, 2048 × 1536 | 4.29 MB, 95 ms | 4.30 MB | 5.14 MB |

**WebP with a quality (0.15.2, 2026-12-29)**, the same two 20 MP photos, `encode-eval ... --only webp-lossy,jpeg,jpeg-420 --quality Q`; errors on RGB with ffmpeg's `psnr` and `ssim`
after `dwebp`. The size beside another writer's at the same error, mean over qualities 60 to 95:

| Photo | `cwebp -m 4`, PSNR / SSIM | Our JPEG 4:4:4 | Our JPEG 4:2:0 |
|---|---|---|---|
| `_C090002` | -7.8 % / -2.9 % | -28.0 % / -24.5 % | -30.0 % / -29.9 % |
| `_C090023` | -10.2 % / -4.5 % | -24.9 % / -23.0 % | -30.8 % / -27.9 % |

At quality 90: 2.26 MB in 220 ms and 2.61 MB in 250 ms on 16 threads (1.89 s for the first on one); our JPEG 5.35 MB in 32 ms. `cwebp -m 4 -q 90` writes 3.31 MB in about 1.5 s, the whole
process with reading the PPM, with less error (39.8 dB against 38.9). 80 MP at quality 80: 0.64 s.

On a real photograph (`zig build encode-eval`, the OM-1 camera JPEG decoded to 20 MP, 8-bit):
PNG default 15.44 MB in 150 ms on 16 threads (about 1.0 s on one), `best` 14.46 MB,
`fast` 16.06 MB in 56 ms; ImageMagick's libpng at level 6 gave 15.12 MB and took 5.2 s for the
whole process (it includes reading the PPM; one thread), level 9 14.24 MB. JPEG q90 4:4:4: 1.90 MB
with our tables made for the image (27 ms), against 1.93 MB from libjpeg-turbo's `cjpeg
-optimize`; decoded by `djpeg` the PSNR is 46.55 dB. A 16-bit 3 MP darktable export:
PNG 16.82 MB (ImageMagick level 9: 16.83 MB), TIFF Deflate 17.00 MB (libtiff zip: 17.06 MB),
both identical pixel for pixel when read back by ImageMagick. The files do not depend on the
number of threads, so these sizes hold for one thread too.

Skipping ahead in runs without a match (`skip_shift`) cut PNG time 2.5× at the cost of 0.01 %
in size on a noisy 16-bit photograph; the default chain length (16) costs 2 % in size against
40 and saves 40 % of the time on a smooth 8-bit one. The cases that moved in this run
(`raw.om1_metadata_10k` +6 to +23 %, `kernel.prepare_normalize_fresh_20mp_mt` +5 %) were
measured the same way on the previous commit alongside: the second reads +5.0 % there too (page
faults, the machine), the first 10.4 ms there against 12.0 ms here with `raw` untouched:
code layout, as for `raw.tiff_walk_10k`. The baseline saved with this version has the 12.0 ms.

0.3.7 (`bayerz render`, OM-1 ORF `_8310007.ORF`, 20 MP, `hyperfine -N`, release build, 16 threads):

| Command | Time |
|---|---|
| `bayerz render _8310007.ORF -o x.jpg` (q90, 4:4:4) | 784 ms ± 11 |
| `bayerz render ... -o x.png` (8-bit) | 894 ms ± 5 |
| `bayerz render ... -o x.tif` (16-bit, Deflate) | 1.02 s ± 0.01 |
| `bayerz dump ... -o x.pgm` (decode + write the sensor) | 272 ms |
| `darktable-cli _8310007.ORF x.jpg --core --library :memory:` (5.6, default settings) | 3.60 s ± 0.04 |

From 0.3.8 the same command also turns the picture upright (OM-1 shot, Orientation 8): `x.jpg`
in 831 ms ± 15, 45 ms of it the turn. Not like for like, and not claimed as such: darktable's default pipeline has more modules and
its own look, and writes the whole 5208 × 3912 sensor area (Bayerz writes the camera's
5184 × 3888 crop); whether it used OpenCL on this machine was not checked. The Bayerz
figure is the CPU reference chain; the GPU backend (Phase 4) is not started. The comparable
numbers, on the same file and the same output, come with the benchmark set of Phase 4.

Fidelity against the camera's JPEG of the same shot (`zig build delta-e`, both reduced to
972 × 1296, 8-bit): ΔE 2000 mean 3.90, median 1.82, 95th percentile 17.3, mean L* difference
-3.51. Since 0.3.8 the render is compared as it comes, upright, with no `-auto-orient` on our side (its
camera JPEG still needs one: the file says Orientation 8). The darktable export in the reference set is an edited picture with another framing,
so it is not a reference for this: it is left out on purpose. A flat AgX base look differs
from a camera's contrast curve. The tail is not the clipped highlights, as thought here before:
with them reconstructed (0.7.1) the figures barely move (mean 3.95, 95th percentile 17.13, L*
-3.47; 0.7.0 rendered again the same day: 3.98, 17.32, -3.51).

Note: `raw.tiff_walk_10k` is the case already known to swing with code layout (0.1.7). The
same code built alone: 24.8 ms `fast`, 29.4 ms `safe` (`hyperfine`, +19 %); callgrind counts
46 % more instructions with the checks. Per file it is microseconds (a 10 000-file loop).

#### `bayerz info` (from 0.1.3)

`hyperfine -N`, `-Doptimize=fast`, warm cache, `fotografia/test/_8310007.ORF` (OM-1, 17 MB).
Not like for like: each program prints different things (exiftool all tags, exiv2 a summary).

| Program | Time (mean) | Notes |
|---|---|---|
| `bayerz info` 0.1.3 | 17.2 ms | 16.7 ms of it is system time: the whole file is read into memory; parsing is ≈ 1 µs |
| `bayerz --json info` 0.1.3 | 17.2 ms | |
| `bayerz info` 0.1.7 | **0.81 ms** (σ 0.07) | reads one 64 KiB block (`PagedFile`); process start alone is ≈ 0.72 ms. A video was playing during the run |
| `bayerz --json info` 0.1.7 | **0.81 ms** | |
| `bayerz info` 0.2.4 | **2.1 ms** (σ 0.1) | the file parsed in the sandboxed helper: starting it (static, 0.84 ms for `bayerz-decode --version`) and entering its sandbox cost ≈ 1.3 ms more than 0.1.7, in process |
| `bayerz --json info` 0.2.4 | **2.1 ms** | |
| exiv2 0.28.9 | 9.5 ms (9.4 ms at 0.2.4) | faster than Bayerz until 0.1.3; Bayerz 0.1.7 is 11.8× faster, 0.2.4 (sandboxed) 4.5× |
| exiftool 13.57 | 126.8 ms | Perl start-up and every tag decoded |

Done in 0.1.7: only the byte ranges needed are read, with `pread`, into a reserved region
the size of the file (not `mmap` of the file: a file truncated while mapped kills the process
with SIGBUS). `--structure` reads 256 KiB of the same file.

Done in 0.1.5: a combined table resolving code *and* extra bits in one lookup when they fit
in 11 bits (as the author's earlier C++ decoder did).

What these numbers say (0.0.3):

- **A trivial per-pixel kernel is bound by memory, not arithmetic.** One thread already moves
  ≈ 28 GB/s (640 MB read + written in 22.8 ms), close to what dual-channel DDR4 sustains in
  practice. More threads only contend for the same bandwidth (27.3 ms, slower). Consequence for
  the pipeline: fuse cheap operations into one pass and work on cache-sized tiles (see
  architecture §7); and the GPU (≈ 280 GB/s on the RX 6650 XT) is where such stages belong.
- **A kernel with real arithmetic scales with threads**: 7.4× on 8 cores / 16 threads.
- **`@log2` on vectors is scalarised** (a libm call per lane): ≈ 24 ns per pixel on one thread.
  A vectorised polynomial log2/exp2 in `core.simd` is needed before AgX (0.3.5).

### Library index (0.12.3)

`darkroom --place DATA/fotografia --png-library OUT` (ReleaseFast, reference machine, page
cache warm, one sandboxed helper): 1154 RAW files (ORF, ORI, RW2, DNG; 27 GB) listed, each
file's first 64 KiB hashed and its facts read by the helper, then the frame drawn.

| Run | Time |
|---|---|
| Whole place indexed (1154 files) | 515-518 ms (3 runs) |
| The same command with no place | 47 ms |
| `fotografia/test` alone (120 files) | 0.52 s |

About 0.4 ms a file with the disk's data in memory. Cold (a disk just plugged in) depends on
the disk: the helper reads only the metadata, the hash the first 64 KiB. A later start reads
nothing but the listing (size and modification time unchanged).

### Library file copies (0.12.7)

`bz_library.files.transfer(.copy)` (ReleaseFast, reference machine), four OM-1 ORF files
(74.4 MB together, one sidecar) from tmpfs. Each copy: a new file written, its date kept,
`fsync`, the pages dropped from the cache (`POSIX_FADV_DONTNEED`), read back and compared
byte for byte with the original.

| Destination | Time | Rate |
|---|---|---|
| DATA disk (ext4, SATA) | 374 ms | 199 MB/s |
| tmpfs | 56 ms | 1.3 GB/s |

To an external USB disk: to measure with the author's live test.

### Library viewer at 1:1 (0.12.25)

`--png-viewer`/`--png-compare --zoom` (ReleaseFast, reference machine, GPU), four OM-1 ORF
copies from `fotografia/test` (`_C090002`-`05`, 5184 × 3888), window 1280 × 820. Log lines
"viewer: N made in".

| Picture | Time |
|---|---|
| Fitted picture of the photo shown | 217-220 ms |
| Its 1:1 picture (8192 box: the whole 20 MP), made when asked until 0.12.24 | 419-445 ms |
| Compared four: each 1:1 picture (4096 box) | 363-411 ms |
| `Z` after 400 ms on the photo (made ahead since 0.12.25) | nothing left to make |
| Back to fitted (remade at every switch until 0.12.24) | nothing left to make |

Memory held ahead: a 1:1 picture is 80 MB (20 MP) to 200 MB (80 MP High Res, 8192 side);
single view keeps the shown and the next photo's, compare up to four at 4096 (≈ 50 MB each).

### Library viewer (0.12.5)

`--png-viewer` (ReleaseFast, reference machine, GPU), a copy of five OM-1 ORF files from
`fotografia/test` (two with sidecars), window 1280 × 820 (photo area ≈ 1256 × 750 px), one
sandboxed helper per photo. `--timings` line "viewer: 1 made in".

| Picture | Time |
|---|---|
| The photo shown (decode + develop at the view's size), 3 runs | 219-226 ms |
| Its neighbour, made next | 219-224 ms |

The neighbours are made while the photo is looked at: ← and → show them at once unless pressed
faster than about four times a second (then the thumbnail stands in until the picture is made).
Live window and a 2560 × 1440 screen: to measure with the author.

### Library thumbnails (0.12.4)

`DATA/fotografia/vero`: 163 OM-1 ORF files (2.9 GB), ReleaseFast, reference machine (RX 6650
XT, 16 threads), three sandboxed helpers. Thumbnails 384 px on the long side, developed on the
GPU with each photo's edit (sidecars present), denoise and lateral CA left out at that size.

| Run | Time |
|---|---|
| Window, cache empty (`--timings`: "163 photos ready") | 18.2 s (camera previews of all first, ≈ 3 s) |
| Window, cache warm | 177 ms |
| `--png-library` (no cache), disk cold / page cache warm | 32.5 s / 21.0 s → 17.5 s pipelined |
| Same, 5 helpers in place of 3 | 15.6 s (dropped: memory, 80 MP files) |
| One render batch of 3 (measured inside) | decode 156-204 ms, develop 150-180 ms |
| `render --size 384`, one OM-1, GPU / CPU, unedited | 366 / 499 ms (decode 237 ms of it) |
| The same with its sidecar (denoise on) | 470 / 1612 ms: why thumbnails leave denoise out |

About 110 ms a photo once decode and develop overlap: 500 OM-1 files in about a minute. The
develop is the floor (≈ 52 ms each, upload included). Cache: ≈ 330 KB a thumbnail (53 MB for
163).

### Darkroom canvas (0.10.1)

`darkroom --timings` on the reference machine (RX 6650 XT, Mesa's cache warm), the OM-1
reference (20 MP, upright 3888 × 5184), `--png-100` (a frame 1280 × 820: the canvas
955 × 729): one develop each, the time from asking to the photo in the renderer's buffer.

| Develop | Time | Where it goes |
|---|---|---|
| First view: 100 % of the centre, 955 × 729 | 75 ms | highlight survey (CPU) 52, raw upload 17, normalize → demosaic 5, the rest < 1 |
| Then the preview, the whole at 546 × 728 (superpixels) | 20 ms | normalize → superpixels 5, scale 1, shares read back ~12 |
| The same view, the other edit ("before") | 0.9 ms | the base kept: input colour → AgX → display |
| Before 0.10.1's caches, a second view | 73 ms | survey and upload done again for every view |

On the CPU (`--cpu`) the preview takes ~410 ms. The bar's clipping shares agree with `bayerz
analyze` (50.53 % vs 50.5 % shadows on the reference).

### Darkroom tab switch (0.10.8)

`bayerz darkroom A B C --timings --tour 1500 [--memory 50]` (ReleaseFast, three OM-1 files of
`piramide vincent`, RX 6650 XT, window 1280 × 820): from the tab switch to its preview in the
renderer's buffer. Cold photos show their thumbnail (≤ 512 px) at once.

| Switch to | Time | Where it goes |
|---|---|---|
| A warm photo (RAW in memory) | 26-37 ms | upload, survey and demosaic of the preview |
| A cold photo | 282-299 ms | the sandboxed read again 240-249 ms, then the preview ~45 ms |

`--png-cold`: cold → shown 285 ms (read 250 ms). Memory: an OM-1 RAW is ~41 MB decoded; a
cold photo keeps its edit and a thumbnail (≤ 1 MB).

### Darkroom held slider (0.10.15)

`bayerz darkroom _7230017.ORF --timings --drag MS` (ReleaseFast, OM-1 file of `piramide
vincent`, RX 6650 XT, window 1280 × 820, canvas 742 wide): zoomed to 100 %, exposure moved
40 steps as a slider held; from each step to the first view of it (or of a later step)
landed in the renderer's buffer. Two runs each, the same within 0.3 ms (GPU), 2 ms (CPU).

| What is developed while held | GPU, 30 ms steps | CPU, 30 ms steps | GPU, 8 ms | CPU, 8 ms |
|---|---|---|---|---|
| The view seen, then the preview (kept) | 2.7 ms (max 5.5) | 45 ms (max 99) | 3.6 ms | 57 ms |
| Only the preview (tried, not kept) | 5.3 ms | 98 ms | 5.9 ms | 102 ms |
| Only the view seen (tried, not kept) | 3.0 ms | 45 ms (max 55) | 3.7 ms | 61 ms |

`agx.contrast=0..20`: 2.6 ms GPU, 64 ms CPU, same order. A preview here: 741 × 556 of the
whole picture, GPU 1.2 ms of kernels + ~2.5 ms reading it back (histogram, thumbnail); CPU
60 ms (the whole sensor). The sharp view at 100 %: GPU 1.5 ms, CPU 31 ms.

### CMYK output (0.11.38)

`bayerz render bivacco_camposecco.ORF -o OUT.jpg --no-sidecar --profile P` (ReleaseFast, OM-1
20 MP, GPU, whole process, hyperfine 3 runs): **srgb 570 ± 2 ms, cmyk 777 ± 2 ms**: ≈ +140 ms
once per run to make the press's profile (the separation solved at 33³ + 17³ + 11⁴ points
and the gamut table, on every CPU: user time +1.4 s) and read it back into the 33³ cube, the
rest the JPEG's fourth full-size component and the 513 KB profile. On the GPU the cube adds
≈ 2 ms to "input colour to AgX" (59.4 ms). GPU ≡ CPU (16-bit TIFF RMSE 2.6e-6).

### Output colour profiles (0.11.36)

`bayerz render bivacco_camposecco.ORF -o OUT.jpg --no-sidecar --profile P` (ReleaseFast, OM-1
20 MP, GPU, whole process, three runs each): **srgb 571-574 ms, prophoto 602-607 ms, a P3
profile file 603-606 ms**: ≈ +33 ms once per run, the table of 4096 inverse samples (bisection
on each channel's curve); the GPU phase "input colour to AgX" is unchanged (57.5-58.0 ms, the
table read in place of sRGB's curve). GPU and CPU agree within 2 steps at 16 bits.

### Black and white (0.11.35)

`bayerz render bivacco_camposecco.ORF -o OUT.tif --timings` (ReleaseFast, OM-1 20 MP, a copy's
sidecar with one black and white: red filter, blue −0.5 EV, contrast 40, grain 30; three runs
each): GPU phase "input colour to AgX" **63.2-64.2 ms with it, 57.9-59.0 ms without** (≈ +5 ms
for the mix, its mask and the finish with grain). The seven look thumbnails (150 × 128,
developed by the GPU in the darkroom's spare slot): **22.7 ms** together. CPU not timed apart;
CPU and GPU agree within 2e-3 (tests, grain included).

### Retouch (0.11.34)

`bayerz render aereo.ORF -o OUT.tif --backend gpu --timings` (ReleaseFast, OM-1 20 MP, three
runs each): GPU phase "normalize to demosaic" **65.9-66.5 ms without spots, 67.2 ms with three**
(two circles and a lasso around a vapour trail: ≈ +1 ms). `bayerz edit FILE retouch add circle …`
with the source looked for: 1.9 s in all, of which ≈ 1.6 s is reading the RAW (the search
itself ≈ 0.3 s on the CPU: the neighbourhood developed, at half size past 1600 px). CPU develop
not timed apart (within its run-to-run noise). CPU and GPU agree within 1e-3 (tests).

### Drawn masks: path (0.11.29)

`bayerz render _C090002.ORF -o OUT.tif --backend gpu|cpu --timings` (ReleaseFast, OM-1 20 MP,
16-bit TIFF, a copy's sidecar), three runs each, one masked exposure (+1.5 EV) whose mask is an
ellipse, a small 4-node path (feather 3 %), or a 64-node smooth lasso (≈ 2 000 segments,
feather 3 %, ~40 % of the photo). GPU phase "input colour to AgX": **ellipse 60-64 ms, small
path 62-64 ms, lasso 73-75 ms** (+11 ms). CPU develop: ellipse 1193-1234 ms, small path
1218-1254 ms, lasso 1360-1370 ms (+140 ms) after each band row keeps only the segments that
row's feather reaches (2 291-2 553 ms before: every pixel read every segment). The GPU reads
all of a path's segments per pixel in its box; a row cull there too if lassos of 64 nodes show
in the darkroom. GPU against CPU on the exported TIFF: MAE 1.4e-6, PAE 0.011, the ellipse's own.

### Crop and straighten (0.11.25)

`bayerz render _C090002.ORF -o OUT.tif --timings` with the sidecar's crop (ReleaseFast, OM-1
20 MP, lens recorded so "gpu: lens" runs in every case; not a quiet machine, three runs each).
GPU totals: whole **750 ms**, `crop.width=height=70` **550 ms** (less to develop), `crop.angle=5`
(largest 3:2 crop of the turned picture) **681 ms**; "gpu: lens" 4.1-5.0 ms with or without the
turn. CPU (`--backend cpu`): whole 1582 ms, `crop.angle=5` 1470 ms. GPU vs CPU of a turned
60 % crop at 1200 × 900: RMSE 0.00057.

### Lens corrections (0.11.24)

`bayerz render _C110007.ORF -o OUT.tif --no-sidecar --set lens.enabled=true|false --timings`
(ReleaseFast, OM-1 20 MP, 17 mm f/1.8: distortion and vignetting recorded; not a quiet
machine, one run each). GPU phase "gpu: lens" **4.4 ms** (it replaces "gpu: scale", the view's
resampling); totals 803 ms with, 867 ms without (noise). CPU totals 1757 ms with, 1576 ms
without: ≈ +0.18 s. GPU vs CPU TIFFs: mean absolute error 4e-7, largest 89 / 65535.

### Vignette (0.11.23)

`bayerz render _C110003.ORF -o OUT.tif --no-sidecar [--set vignette.amount=-1] --timings`
(ReleaseFast, OM-1 20 MP, not a quiet machine), three alternated runs each. GPU phase "input
colour to AgX": **54.7-58.0 ms without, 56.9-59.6 ms with one vignette** (≈ +1-3 ms, within
the noise). CPU develop 996-1031 ms without, 1008-1056 ms with: within the run-to-run noise.
The totals differ by ≈ 30 ms on both backends, in "encode and write" (a 92 MB TIFF), the same
with a graduated density in place of the vignette: not the kernel.

### Graduated density (0.11.22)

`bayerz render _C110003.ORF -o OUT.jpg --no-sidecar [--set graduated_density:sky.density=-1.5]
--timings` (ReleaseFast, OM-1 20 MP, the quick gates running alongside: not a quiet machine),
three runs each on the GPU, five alternated on the CPU. GPU phase "input colour to AgX":
**55.7-56.0 ms without, 59.7-61.6 ms with one graduated density** (+4-5 ms). CPU develop
1202-1690 ms without, 1232-1526 ms with: within the run-to-run noise (≈ +30 ms by the
totals of a first, quieter run: 1419-1447 → 1461-1477 ms).

### Chromatic aberration (0.11.21)

`bayerz render "test/nuovi test/_C110013.ORF" -o OUT.png --no-sidecar --set
chromatic_aberration.… --timings` (ReleaseFast, `vincent`, OM-1 20 MP + M.17 mm f/1.8, a model
read: 1.9 px at most), three runs each. GPU phase "normalize to demosaic": **60.3-60.6 ms
(module off), 62.6-63.2 (lateral only), 64.6-65.3 (fringe Low only), 66.9-67.6 (both, the
default), 70.8-71.3 (lateral + High)**; the estimate on the CPU **21.3-22.7 ms**, once per photo
(kept by the pipeline). CPU develop **834-846 ms off, 921-942 lateral, 887-920 fringe Low,
986-1038 both, 1057-1085 lateral + High** (about +170 ms at the defaults, the estimate
included). GPU and CPU: 0 pixels differ by 1 % on `--region 4050,1250,260,260` and on
`_C110011` `--region 2300,1700,400,400`.

### False colours (0.11.20)

`bayerz render _6140057.ORF -o OUT.png --no-sidecar --set demosaic.false_colour=off|low|high
--timings` (ReleaseFast, `vincent`, OM-1 20 MP full size), three runs each. GPU phase
"normalize to demosaic" **53.4-53.5 ms (off), 58.7-58.8 ms (low), 69.8-70.1 ms (high)**;
CPU total **1154-1171 ms, 1251-1257 ms, 1382-1421 ms** (+90 ms low, +240 ms high). GPU and
CPU identical within one 8-bit step on the 700 × 700 crop `--region 3400,1500,700,700`
(`magick compare -fuzz 1%`: 0 differ).

### Local contrast (0.11.18)

`bayerz render bivacco_camposecco.ORF -o OUT.png --no-sidecar --timings` (ReleaseFast,
`vincent`, OM-1 20 MP full size), with and without one local contrast at its defaults
(`--set local_contrast:a.enabled=true`): GPU phase "input colour to AgX" **145.7-146.2 ms
against 55.1-56.8 ms** (two runs each: about +90 ms for 37 brightness rounds of an 8-level
pyramid); CPU develop **1560 ms against 760 ms** (+0.8 s; it skips the rounds no pixel is
near). In the darkroom at its fitted size (`--png`, 1280 × 820 window): ~6 ms. GPU and CPU
results identical within 1 % on every 8-bit sample (`magick compare -fuzz 1%`: 0 differ).

### Match (0.11.17)

`bayerz darkroom --timings --match colour_grading:camera --png OUT.png FILE` (ReleaseFast,
`vincent`, OM-1 20 MP `_A220004`, one grading added and matched), the "match: in" line
(develop at 400 px without the grading, then three develops with a guess, measuring each):
**302 / 300 ms** from its 13 MB camera JPEG beside it (read small in the sandboxed helper,
ReleaseSafe, a helper started), **132 ms** from the 3200 × 2400 preview inside the RAW, **491
ms** on the CPU (`--cpu`, preview). The small JPEG reader alone (scratch program, ReleaseFast,
one thread): **156 ms** for the 20 MP JPEG (648 × 486 out), PSNR 45.7 dB against ImageMagick's
`-filter box -resize 648x486!`. Debug build: 1.6 s.

### Colour grading (0.11.16)

`bayerz render _C090003.ORF -o OUT.tif --no-sidecar --timings` (ReleaseFast, `vincent`, OM-1
20 MP full size), with and without one grading (shadows and highlights tinted, vibrance 15):
GPU phase "input colour to AgX" **58-60 ms against 55-56 ms** (three runs each: about +4 ms);
CPU develop **981-1022 ms against 724-740 ms** (about +270 ms: the brightness through AgX's
curve and Oklab both ways per pixel). GPU and CPU 800 px JPEGs alike by eye.

### Colour equalizer (0.11.15)

`bayerz render _C090003.ORF -o OUT.tif --no-sidecar --timings` (ReleaseFast, `vincent`, OM-1
20 MP full size), with and without one equalizer of 5 nodes (`--set colour_equalizer:sky...`):
GPU phase "input colour to AgX" **56-60 ms either way** (three runs each: the stage is lost in
the noise, ~1-2 ms); CPU total **1259 ms against 1138 ms** without (about +120 ms for one
equalizer). GPU and CPU outputs (1600 px PNG): 113 of 5 760 000 samples differ, by 1.

### Mask thumbnails (0.11.14)

A layer's mask thumbnail (44 × 30 in the row, read 4× finer and averaged) is read on the
developing lane, off the window's thread: `bayerz darkroom FILE --timings --png-plain OUT`
(ReleaseFast, `vincent`), OM-1 `_C090003` with 3 masked exposures (luminance, luminance ∩ hue):
**3 thumbnails in 120-145 ms**, the photo made small (no denoise) included; it is kept for the
next read while the edit before the masks stays, so a moved mask pays only its own read.

### Darkroom scopes (0.10.17)

The sidebar's scopes are counted on the developing lane from each preview read back:
`zig build bench -- --only ui.scopes` (ReleaseFast), median for 1280 × 800 words:

| Counted | `ui.scopes_count_1mp` |
|---|---|
| Every pixel in every scope (tried, not kept) | 11.3 ms |
| Histogram every pixel, the other scopes one pixel in four (kept) | **3.3 ms** |

Fixed-point columns instead of two divisions a pixel changed nothing (11.3 → 11.3 ms): the
cost is the counters' increments. In the window (`--timings`, the OM-1 file of `piramide
vincent`, preview 907 × 680): 2.4 ms a preview. `--drag 30` as in 0.10.15: 2.4 and 3.3 ms
(two runs; 2.7 ms before), so a held slider is not slower.

### Denoise (0.11.3)

`bayerz render _C050007_ISO12800.ORF --set denoise.strength=100 --timings` (ReleaseFast, OM-1
20 MP, RX 6650 XT), the phase "normalize to demosaic" with and without denoise, two runs:

| | Without | With denoise | Denoise |
|---|---|---|---|
| Whole photo, full size (both levels) | 52 ms | 347 ms | **295 ms** (435 before the patch's centre was kept in registers) |
| `--size 1600` (half level only, `Depth.preview`) | 6 ms | 72 ms | **66 ms** |
| Noise model (CPU, once per photo) | | | 54 ms |

CPU (`denoise-eval`, 1 Mpx part, 16 threads of a Ryzen 7 5700G): ~0.75 s per megapixel
(full chain): ~15 s for a 20 MP export; the GPU is the path meant.

### Denoise on cells, hot pixels (0.11.4)

The same command and photo as 0.11.3 (`_C050007_ISO12800.ORF`, ReleaseFast, RX 6650 XT), the
phase "normalize to demosaic", two runs alike:

| | Without | With | Cost |
|---|---|---|---|
| Hot pixels, whole photo, full size | 52 ms | 55 ms | **3 ms** |
| Denoise, whole photo, full size (both levels) | 55 ms | 289 ms | **234 ms** (295 in 0.11.3) |
| Denoise, `--size 1600` (half level only) | 6 ms | 62 ms | **56 ms** (66) |

The cells' four channels sit side by side in memory and a patch distance is scaled by the
centre cell's noise: the first version of the cell kernel (channels in planes of their own,
a scale per tap) took 550 ms.

### Denoise with a mask (0.11.10)

`bayerz render _5070034.ORF --timings` (20 MP OM-1, ISO 200, ReleaseFast, RX 6650 XT), main
denoise on, a masked one (`denoise:sky`, luminance ∩ hue, feather 10, strength 150) on or off,
two runs alike:

| | Main denoise only | + one masked | Cost |
|---|---|---|---|
| Normalize to the denoise's end | 289 ms (with the demosaic) | 245 + 250 ms (masked: superpixels, mask, denoise, blend) | **+250 ms** |
| Whole render | 820 ms | 1 075 ms | +255 ms |
| CPU (`--backend cpu`), whole render | | 10.6 s | |

### Auto range off the window's thread; the laptop's denoise (0.11.5)

AgX's "Auto range", `_3120010.ORF` (20 MP OM-1) with denoise on, ReleaseFast, RX 6650 XT:

| | Before (CPU, in the window's turn) | 0.11.5 (GPU, developing lane) |
|---|---|---|
| Develop at half size | 1 112 ms (denoise ~1 s) | 63 ms (normalize to demosaic) |
| Input colour and stages | 50 ms | 13 ms |
| Download | — | 63 ms |
| Counting (histogram) | 134 ms (one core) | 22 ms (every core) |
| **Total** | **~1.3 s, window frozen** | **170-190 ms, window free** |

Same white and black on three photos. AgX sliders held at 100 %: 10 ms per step (preview and
sharp view 7 ms each).

Laptop round 7 (i3-8145U, UHD 620, `powersave` governor), `render --timings`, 20 MP: denoise
on **GPU 20.8 s** (normalize to demosaic 16.6 s) / CPU 47.8 s; plain `render` GPU 5.1 s / CPU
3.3 s; darkroom fitted preview 330-420 ms, 100 % view 270-290 ms, switch from cold 640-715 ms.

### Sharpening in three stages (0.11.7)

`_A130039.ORF` (20 MP OM-1), ReleaseFast, RX 6650 XT; GPU medians of five renders ("input
colour to AgX", which now includes the Sharpen stages):

| | GPU | CPU (bench, all threads) |
|---|---|---|
| Capture blur estimate (auto radius, on the CPU before the GPU work) | **7-13 ms** | 6.6 ms (`kernel.capture_blur_20mp_mt`) |
| Without Sharpen | 56 ms | — |
| Sharpen on, fine scale only | 63 ms (**+6.5 ms**) | — |
| Sharpen on, three scales and Edges | 70 ms (**+14 ms**) | 182 ms (`kernel.unsharp_20mp_mt`) |
| Capture sharpening, 10 iterations | — | 202 ms (`kernel.sharpen_20mp_mt`, 200 in 0.11.6) |

`--size 1600 --sharpen-for screen`: total 419 ms against 386 ms without (one run each; most
of the difference is noise between runs). CPU and GPU give the same picture (RMSE 1.6e-5 on
an 8-bit crop).

### Export presets (0.11.40)

`_C110003.ORF` (20 MP OM-1, no edit), ReleaseFast, RX 6650 XT, `render --export-preset NAME
--timings`, two runs each (they agreed within 25 ms). "Window" is what the darkroom's export
adds once the photo is open: the run less reading and decoding (≈ 226 ms) and setting up the
GPU (≈ 27 ms), both done already there.

| Preset | Written | Total | Develop on the GPU (input colour to AgX) | Encode and write | Window (estimate) |
|---|---|---|---|---|---|
| web | JPEG 2048 × 1536, 454 KB | 351-377 ms | 8 ms | 11 ms | ≈ 100 ms |
| full | JPEG 95 5184 × 3888, 4.9 MB | 538-549 ms | 57-59 ms | 38 ms | ≈ 290 ms |
| print | TIFF 16-bit 5184 × 3888, 97 MB | 745-761 ms | 63-65 ms | 177-195 ms | ≈ 490 ms |

Not timed in the window itself yet (no scripted click): the export runs on the developing
lane, so the previews wait for it.

### Work sent in batches (0.11.41)

`_C090002.ORF` (20 MP OM-1), ReleaseFast, RX 6650 XT (a discrete card: batches of ≈ 8 ms of
its work), `render --backend gpu --timings`, five runs each alternated with v0.11.40 built from
a worktree. "Stage" is the line `gpu: normalize to demosaic`. The pictures are the same bytes
(16-bit PNG, `magick compare -metric AE` 0).

| Edit | v0.11.40 stage | 0.11.41 stage | v0.11.40 total | 0.11.41 total |
|---|---|---|---|---|
| none | 64.1-65.9 ms (one batch) | 65.7-66.3 ms | 559-567 ms | 559-579 ms |
| every module (denoise, local contrast, grading, sharpen, vignette, crop, masked exposure, retouch) | 299.8-302.5 ms | 302.7-307.0 ms | 921-956 ms | 942-960 ms |

The same at 1 ms batches (what an integrated GPU gets): stage 66.7-68.2 ms and 318-325 ms,
total +1 % and +3 %. Measured kernel cost per workgroup on this card (worst of the runs):
denoise 117 ns, demosaic 7.2, input colour 2.2, every other ≤ 1.4; each dispatch ≈ 25 µs more
(local contrast's 610 small ones: ≈ 16 ms). The develop that hung the laptop's UHD 620 sent
6 ms (plain) to 30 ms (denoised) of this card's work in one submission, about 0.5 to 3 s there.

### High Res on the GPU (0.11.44)

`_C090009.ORF` (OM-1 Tripod High Res, 10 368 × 7 776 = 80.6 MP, 66 MB), ReleaseFast,
RX 6650 XT, `render --depth 8 --timings`, three runs each (within 70 ms). Until 0.11.43 the
GPU refused it (over 2^26 px) and the CPU developed it. Video memory: peak of
`mem_info_vram_used` over the run, less what was in use before.

| Edit | GPU total | GPU develop (normalize to demosaic + input colour to AgX) | CPU total | CPU develop | Video memory peak |
|---|---|---|---|---|---|
| none | 2.67 s | 241 + 221-228 ms | 6.16-6.23 s | 4.39-4.45 s | 4.6 GB (6.1 GB before the first half freed its planes early) |
| denoise + local contrast | 4.28 s | 1164 + 844 ms | 28.5 s | 26.9 s | 5.2 GB (6.6 GB) |

The rest of the GPU total: reading and decoding 0.89 s, quantize 0.22 s, download 0.19 s,
PNG 0.64 s. GPU against CPU: 97 (plain) and 90 (denoised) pixels of 80.6 million differ, by
≤ 2/255. Darkroom (`--png-100 --timings`): preview 510 × 680 of the whole photo 63 ms on the
GPU, 847 ms on the CPU; a 100 % view 912 × 680: 92-112 ms.

### RW2 formats 6 (14-bit) and 7, zero fill and distortion (0.11.48)

`decode-bench` (loader: metadata, decode, the zero fill and the distortion fit; median of 15,
ReleaseFast) against LibRaw 0.22.3 `unpack` (best of 15). Same samples on the new formats.

| File | Format | Size | Bayerz | LibRaw |
|---|---|---|---|---|
| DC-S1 | 6, 14-bit | 6072 × 4016 | 106.7 ms | 105.4 ms |
| DC-S1R | 6, 14-bit | 8448 × 5632 | 208.7 ms | 203.8 ms |
| DC-S5 | 7, 14-bit | 6048 × 4016 | 64.8 ms | 39.7 ms |
| DMC-GH4 | 4 | 4816 × 3472 | 90.9 ms (0.11.46: 87.8) | 103.7 ms |
| DC-GH5 | 4 | 5264 × 3904 | 111.8 ms (0.11.46: 108.4) | 150.2 ms |

### RW2 format 8 decode (0.11.47)

`decode-bench` (metadata + decode of a file in memory, median of 15 after two warm-up runs,
ReleaseFast) against LibRaw 0.22.3 `unpack` (`tools/references/libraw_time.c`, best of 15).
Both decode the stripes concurrently (Bayerz through `std.Io`, LibRaw with OpenMP). Same
samples (fingerprints equal).

| File | Size | Stripes | Bayerz | LibRaw |
|---|---|---|---|---|
| DC-GH6 4:3 | 5792 × 4352 | 2 | 95.2 ms | 149.0 ms |
| DC-GH7 4:3 | 5792 × 4352 | 2 | 85.6 ms | 153.2 ms |
| DC-GH7 3:2 | 5792 × 4352 | 2 | 85.4 ms | 153.2 ms |
| DC-GH6 High Res | 11560 × 8680 | 3 | 237.7 ms | 421.7 ms |
| DC-G9M2 High Res | 11560 × 8680 | 3 | 220.0 ms | 397.9 ms |

### RW2 decode (0.11.46)

`decode-bench` (metadata + decode of a file in memory, best of 15 after two warm-up runs,
ReleaseFast, one thread) against LibRaw 0.22.3 `unpack` (`tools/references/libraw_time.c`, best
of 15). Same samples (fingerprints equal).

| File | Format | Size | Bayerz | LibRaw |
|---|---|---|---|---|
| DC-GH5 | 4 | 5264 × 3904 | 108.4 ms | 152.0 ms |
| DMC-GH4 | 4 | 4816 × 3472 | 87.8 ms | 105.0 ms |
| DC-G9 | 5, 12-bit | 5280 × 3904 | 51.2 ms | 63.2 ms |
| DC-G9 High Res | 5, 12-bit | 10480 × 7794 | 204.8 ms | 249.8 ms |
| DC-GH5M2 | 6, 12-bit | 5264 × 3904 | 74.0 ms | 92.8 ms |
| DC-GH5S | 5, 14-bit | 3744 × 2776 | 26.6 ms | 22.6 ms |

Formats 5 and 6 are independent chunks: threads would divide them; format 4 is one stream
(each 14-sample group starts afresh, but a corrupt group shifts the rest).

### DNG opcodes (0.11.45)

`raw_test_photo_new/DJI_0068.DNG` (DJI FC3170, 8000 × 6000 = 48 MP, list 3: a 32 × 32 × 3
GainMap and WarpRectilinear), full-size `render` to PNG, ReleaseFast, `hyperfine -w 1 -r 5`.
"Off": `--set lens.vignetting=false --set lens.distortion=false` (as every version before
0.11.45 rendered this file).

| Backend | Corrections made | Off |
|---|---|---|
| GPU (RX 6650 XT) | 1.292 s ± 0.005 | 1.281 s ± 0.012 |
| CPU | 3.395 s ± 0.030 | 2.982 s ± 0.033 |

On the CPU the difference is the lens resampling at 48 MP (before, no lens step ran for this
file); the shading map adds a bilinear read per pixel. GPU and CPU outputs identical at 2 %
(`magick compare -fuzz 2%`: 0 pixels), also for the DJI FC220 (list 1 FixBadPixelsList with
2 169 sites, list 3 FixVignetteRadial).

### Executables

| Metric | 0.0.2 | 0.1.0 | 0.1.3 | 0.1.6 | 0.1.8 | 0.2.1 | 0.2.4 |
|---|---|---|---|---|---|---|---|
| `bayerz` size, stripped | 494 KiB | 518 KiB | 662 KiB (now with the RAW reading code) | 663 KiB | 799 KiB (`dump`, previews, the PNM encoder) | 803 KiB | 843 KiB (pool, checks; parsers `safe`) |
| `bayerz-decode` size, stripped | 538 KiB | 538 KiB | 538 KiB | 538 KiB | — | 676 KiB (now the decoders and the protocol) | 795 KiB (sandbox, describe; parsers `safe`) |
| `bayerz --version` startup (mean) | 0.74 ms | 0.75 ms | 0.77 ms | 0.72 ms (σ 0.07; a video was playing) | — | — | 0.79 ms |
| `bayerz-decode --version` startup (mean) | 0.81 ms | — | — | — | — | — |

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
