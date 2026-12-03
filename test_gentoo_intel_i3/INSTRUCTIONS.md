# Instructions for the Claude Code session on the Gentoo laptop (Intel i3, 8th generation)

You are a second Claude Code session, running on the author's laptop: Intel Core i3 (8th
generation, 4 cores), integrated Intel GPU (Mesa ANV), Gentoo, Zig 0.17.1 already installed. Your
job is to **run Bayerz's tests and benchmarks on this machine and write down exactly what
happened**, so that the author can hand the result to the Claude session that develops Bayerz on
the main machine (an AMD Ryzen 7 5700G with a Radeon RX 6650 XT, Void Linux). That session cannot
see this laptop: your report is the only way it learns anything about it.

## What Bayerz is, in five lines

A RAW photo developer in pure Zig (no libraries). `bayerz render FILE -o OUT` develops a RAW
file to PNG, TIFF or JPEG. It has a CPU path (the reference) and a GPU path (Vulkan compute,
kernels written in Zig and compiled to SPIR-V by `zig build`). `--backend auto|gpu|cpu` chooses;
`auto` uses the GPU if a suitable one exists and the CPU otherwise. The GPU path was written and
tested on **one** machine, AMD RADV; this laptop is the first test on another vendor.

## Rules

- **Do not change any file of the repository** (no source, no docs, no build files). Do not fix
  anything you find: report it. The only files you create are inside `test_gentoo_intel_i3/`
  (and scratch files under `/tmp`). Do not commit or push unless the author asks you to; a commit never carries Co-Authored-By or any AI attribution.
- Zig must be exactly **0.17.1** (`zig version`). Nothing else needs to be built or installed to
  run the CPU path. Never use `pkill -f` (it kills your own shell); stop a background job by PID.
- Benchmarks need a quiet machine: ask the author to stop video, streaming and heavy jobs before
  the benchmark step, and run it in the background (it takes a few minutes).
- Do **not** run `zig build corpus`, fuzzing (`--fuzz`), or anything that needs the author's
  photo archive. Remove the files you made in `/tmp` at the end (`/tmp/m.ORF.bz` and the like).
- Keep raw command output in the report (trimmed only when it is very long: then keep the first
  and last 40 lines and say you trimmed). Never summarise a failure without quoting it.

## Steps

Work from the repository root. Record every command you run and its exit code.

### 0. The machine

Collect: `git rev-parse HEAD` and `git describe --tags`; `zig version`; `uname -a`;
`lscpu | head -20`; `free -h`; the Mesa version (`vulkaninfo --summary` if installed, and `equery list mesa vulkan-loader`); `ls /usr/share/vulkan/icd.d
/etc/vulkan/icd.d 2>&1`; `echo $VK_ICD_FILENAMES $VK_LAYER_PATH`.

If `vulkaninfo` is missing, say so (package `dev-util/vulkan-tools`) and carry on.

### 1. The Vulkan facts the code depends on

If `vulkaninfo` exists, save its full output to `test_gentoo_intel_i3/vulkaninfo.txt` and quote
these lines in the report (they decide whether Bayerz accepts the device):

```sh
vulkaninfo 2>&1 | grep -iE "deviceName|apiVersion|driverName|driverInfo|deviceType|maxComputeWorkGroupCount|maxStorageBufferRange|maxMemoryAllocationSize|shaderInt64|bufferDeviceAddress |storageBuffer16BitAccess|maxComputeWorkGroupInvocations|memoryTypes|heapSize|DEVICE_LOCAL|HOST_VISIBLE"
```

### 2. Build and the tests

```sh
zig build 2>&1 | tail -20
zig build test --summary all 2>&1 | tail -60
zig build test -Doptimize=safe --summary all 2>&1 | tail -60
zig build golden 2>&1 | tail -20
zig build fmt-check 2>&1 | tail
```

Quote the build summary and any failure in full (the test name and its first 40 lines of output).
`zig build memcheck` needs valgrind: run it only if valgrind is installed, and say that the
GPU driver itself is known to be noisy under valgrind (the step renders on the CPU).

### 3. Were the GPU tests run, or skipped?

`zig build test` prints nothing about skipped tests. Run the GPU test binary yourself:

```sh
bin=$(grep -la "the whole chain to samples" .zig-cache/o/*/test | head -1)
echo "$bin"; "$bin" 2>&1 | tail -50
```

The last lines say `N passed; M skipped; K failed`. **Skipped means "no usable GPU was found"**,
which is itself the most important result on this machine: report it, with the reason from step 4.

### 4. What the CLI says about the GPU

You need one RAW file (an ORF or DNG). The author may have copied one for you (ask, and write down
its name); if there is none, skip this step and say so.

```sh
zig build -Doptimize=fast 2>&1 | tail -5
B=./zig-out/bin/bayerz
$B render FILE -o /tmp/gpu.png --backend gpu --json; echo "exit $?"
$B render FILE -o /tmp/auto.png --json;               echo "exit $?"
$B render FILE -o /tmp/cpu.png --backend cpu --json;  echo "exit $?"
$B render FILE -o /tmp/gpu.png --backend gpu --device 0 --json; echo "exit $?"
```

The JSON says `backend`, `device` and, when `auto` went to the CPU, `fallback` (the name of the
error). (The first run, `report-2026-11-23.md`, showed that the author's expectation here was wrong: Mesa
ANV reports 2^31-1 workgroups in x, so the UHD 620 is accepted and used. Report whichever happens.)

If the GPU *was* used, compare the two pictures (render both with `--depth 8`: TIFF is 16-bit by
default, and comparing the *bytes* of 16-bit samples makes a one-step difference look like 255; the
first report made that mistake)  (if ImageMagick is installed):
`magick compare -metric AE -fuzz 0.5% /tmp/cpu.png /tmp/gpu.png null:` (0 means no pixel differs by
more than 0.5 %), and note the file sizes.

### 5. Timing (quiet machine, after asking the author)

```sh
which hyperfine && hyperfine -N --warmup 3 --runs 10 \
  "$B render FILE -o /tmp/h.jpg --backend cpu" \
  "$B render FILE -o /tmp/h.jpg --backend gpu"      # the second one only if step 4 used the GPU
```

Then the micro-benchmarks, in the background:

```sh
zig build bench -- --save > /tmp/bench.txt 2>&1     # a few minutes; wait for it to end
```

This writes `bench/baselines/<hostname>.zon` (a per-machine baseline). Copy that file and
`/tmp/bench.txt` into `test_gentoo_intel_i3/`, and leave the repository otherwise untouched. The
`gpu.*` cases print "unsupported" when there is no usable GPU; that is not an error.

### 6. Where do the CPU and GPU pictures part ways? (round 2; skip if the first report has none)

The first report found the two pictures differ in 1.29 % of the 8-bit samples on this machine (a
few by 255), against about 0.001 % (never more than 1) on the AMD machine. A diagnostic tool now
compares the chain stage by stage on one RAW file. Pull the latest `main` first (`git pull`), then:

```sh
zig build gpu-diff -Doptimize=fast -- FILE --worst 8 2>&1 | tee test_gentoo_intel_i3/gpu-diff-FULL.txt
```

If the machine runs out of memory (the picture is 20 MP and the GPU shares the RAM), rerun on a part
of the picture, away from the borders and then including a corner:
`-- FILE --region 1000,1000,1500,1000 --worst 8` and `-- FILE --region 0,0,1500,1000 --worst 8`
(the region is in the developed picture's coordinates). Put every output in the report, in
full: the table of stages, the worst positions, the "first stage with a difference" line and the
three 8-bit comparisons. Also run it once with the author's other RAW files, if there are any.
On the AMD machine the table shows normalize and white balance equal, demosaic differing at about
30 values by up to 3e-4, and 268 samples of 60 million differing by 1; compare yours with that,
and say which stage first differs by much more, and whether NaN or Inf counts are not zero.

### 7. Small pictures and parts of the picture (round 3, 0.5.6)

0.5.6 added two GPU kernels (`superpixel`: one pixel per 2 × 2 cell of the sensor, used for
pictures of half the size or less; `scale`: a part of the picture at a smaller size) and keeps the
first half of the chain in GPU memory between two develops. The gpu tests of step 2 cover them;
here the same on a real file. `git pull` first, rebuild with `-Doptimize=fast`, then:

```sh
$B preview FILE -o /tmp/pv-gpu.png --backend gpu --json; echo "exit $?"
$B preview FILE -o /tmp/pv-cpu.png --backend cpu --json; echo "exit $?"
$B render FILE -o /tmp/roi-gpu.png --region 1000,1500,800,600 --backend gpu --json; echo "exit $?"
$B render FILE -o /tmp/roi-cpu.png --region 1000,1500,800,600 --backend cpu --json; echo "exit $?"
$B compare FILE --set exposure.ev=0.5 --backend gpu --json; echo "exit $?"
```

The preview is 1568 pixels on its longest side. If ImageMagick is there, compare each pair as in
step 4 (`magick compare -metric AE -fuzz 0.5% ...`). `compare` develops the file twice in one
process (the second time only the second half of the chain runs): note its time, and whether the
machine ran short of memory. With hyperfine (quiet machine, ask first):
`hyperfine -N --warmup 2 --runs 5 "$B preview FILE -o /tmp/p.jpg --backend gpu" "$B preview FILE -o /tmp/p.jpg --backend cpu"`.

### 8. Closing 0.5.x (round 4, 0.6.0): masks, shapes, batches, presets

Since round 3 the GPU gained mask kernels (`mask_part`, `mask_refine`, `box`, `exposure_mask`:
ranges on brightness and colour, a guided filter, blurs, and gradient / ellipse shapes placed on
the upright picture), and the CLI gained batch export, `edit`, presets and switches. This round is
the full check at the close of the 0.5 block. `git pull` first, then **redo steps 0, 2, 3 and 5
in full** (tests in debug and safe, the GPU test counts, hyperfine and `zig build bench -- --save`
on a quiet machine), and then:

Work on a **copy** of the RAW file in `/tmp` (edits write a sidecar next to the picture; never
leave one in the repository):

```sh
zig build -Doptimize=fast 2>&1 | tail -5
B=./zig-out/bin/bayerz
cp FILE /tmp/m.ORF            # keep the extension of FILE (ORF or DNG)
$B edit /tmp/m.ORF named-mask sky add luminance 55 65 100 100 intersect hue 190 210 280 300
$B edit /tmp/m.ORF mask exposure:sky add mask sky feather 20
$B edit /tmp/m.ORF set exposure:sky.ev=-1
$B edit /tmp/m.ORF mask exposure:top add gradient 0.5 0.5 0.5 0 blur 4
$B edit /tmp/m.ORF set exposure:top.ev=-0.7
$B edit /tmp/m.ORF mask exposure:spot add ellipse 0.5 0.6 0.15 0.1 angle 30 soft 0.6
$B edit /tmp/m.ORF set exposure:spot.ev=1
$B get /tmp/m.ORF
$B render /tmp/m.ORF -o /tmp/mask-gpu.png --depth 8 --backend gpu --json; echo "exit $?"
$B render /tmp/m.ORF -o /tmp/mask-cpu.png --depth 8 --backend cpu --json; echo "exit $?"
$B preview /tmp/m.ORF -o /tmp/mpv-gpu.png --backend gpu; $B preview /tmp/m.ORF -o /tmp/mpv-cpu.png --backend cpu
$B render /tmp/m.ORF -o /tmp/mroi-gpu.png --region 1000,1500,800,600 --backend gpu
$B render /tmp/m.ORF -o /tmp/mroi-cpu.png --region 1000,1500,800,600 --backend cpu
```

Compare each GPU/CPU pair with `magick compare -metric AE -fuzz 0.5% A B null:` (if ImageMagick is
there) and say whether the shapes landed in the same place (a darker top, a lighter oval). On the
AMD machine the two agree to about 1.5e-4 (an 8-bit step is 3.9e-3). With hyperfine (quiet):
`hyperfine -N --warmup 2 --runs 5 "$B render /tmp/m.ORF -o /tmp/h.jpg --backend gpu" "$B render /tmp/m.ORF -o /tmp/h.jpg --backend cpu"`,
and the same two without the edit (`--no-sidecar`), so the cost of the masks shows.

Then switching off and presets (these run on the CPU side only; a quick functional check):

```sh
$B edit /tmp/m.ORF off exposure:spot && $B get /tmp/m.ORF exposure:spot
$B edit /tmp/m.ORF undo
XDG_CONFIG_HOME=/tmp/bzcfg $B preset save look /tmp/m.ORF
cp FILE /tmp/n.ORF && XDG_CONFIG_HOME=/tmp/bzcfg $B preset apply look /tmp/n.ORF && $B get /tmp/n.ORF
```

Then a batch on the GPU, which is where the shared 3.7 GiB of memory matters. Make eight copies of
the file in `/tmp/batch/` (`for i in 1 2 3 4 5 6 7 8; do cp FILE /tmp/batch/p$i.ORF; done`), then:

```sh
/usr/bin/time -v $B render /tmp/batch/*.ORF -o /tmp/batch-out/ --backend gpu 2>&1 | tail -30
```

Quote the first line (the plan Bayerz chose: decoders, queue, memory limit), the "Elapsed" and
"Maximum resident set size" lines, and whether all eight JPEGs were written. If it fails for lack
of memory, rerun with `--jobs 1` and say so.

### 9. Closing Phase 7 (round 5, 0.8.0): the new modules, and why the GPU starts slowly

Since round 4 the pipeline gained five things, each with a CPU and a GPU path: highlight
reconstruction (`highlights`), a default exposure per camera, white balance (presets,
temperature, auto, masked instances: kernel `matrix_mask`), AgX's look (`agx.contrast`,
`agx.saturation`) and capture sharpening (`capture_sharpening`, kernel `sharpen`, off unless
turned on). `git pull` first (the tag is `v0.8.0` or later), then **redo steps 0, 2, 3 and 5 in
full** (tests in debug and safe with the GPU test counts; timing and `zig build bench -- --save`
on a quiet machine, in the background), and then:

**9a. The new modules, CPU against GPU.** On a copy of the file (`cp FILE /tmp/m.ORF`, the
extension of FILE kept):

```sh
zig build -Doptimize=fast 2>&1 | tail -5
B=./zig-out/bin/bayerz
S="--set white_balance.preset=cloudy --set agx.contrast=40 --set agx.saturation=20 --set capture_sharpening.amount=150"
$B render FILE -o /tmp/p7-gpu.png --depth 8 --backend gpu $S; echo "exit $?"
$B render FILE -o /tmp/p7-cpu.png --depth 8 --backend cpu $S; echo "exit $?"
$B render FILE -o /tmp/p7r-gpu.png --depth 8 --backend gpu --region 1000,1500,800,600 $S
$B render FILE -o /tmp/p7r-cpu.png --depth 8 --backend cpu --region 1000,1500,800,600 $S
$B edit /tmp/m.ORF on capture_sharpening && $B edit /tmp/m.ORF set white_balance.preset=auto && $B get /tmp/m.ORF
$B edit /tmp/m.ORF mask white_balance:lamp add ellipse 0.5 0.5 0.2 0.2 soft 0.5
$B edit /tmp/m.ORF set white_balance:lamp.preset=tungsten
$B render /tmp/m.ORF -o /tmp/m-gpu.png --depth 8 --backend gpu; $B render /tmp/m.ORF -o /tmp/m-cpu.png --depth 8 --backend cpu
```

Compare each pair with `magick compare -metric AE -fuzz 0.5% A B null:` (if ImageMagick is
there; else say so). On the AMD machine they agree to a sample or two in 60 million.

**9b. Where the GPU's start-up goes.** Round 4 found `render` at 3.17 s on the GPU against
2.13 s on the CPU, although the GPU chain itself takes 552 ms (`gpu-diff`): about 2.6 s go
somewhere before or around the work, likely to the driver compiling the 16 compute pipelines
(Bayerz makes them all when the GPU starts). Time these, each 5 runs after 2 warm-ups
(hyperfine, or the Python loop of round 4), on a quiet machine:

```sh
# 1. The work removed: a tiny picture. GPU minus CPU here is the start-up.
$B render FILE -o /tmp/t.png --size 64 --backend cpu
$B render FILE -o /tmp/t.png --size 64 --backend gpu
# 2. Mesa's own disk cache of compiled shaders off, then on (the default): if the second is much
#    faster, the cost is shader compilation and the cache is not being used across runs.
MESA_SHADER_CACHE_DISABLE=true $B render FILE -o /tmp/t.png --size 64 --backend gpu
$B render FILE -o /tmp/t.png --size 64 --backend gpu
# 3. Where the cache lives and whether it grows (run 1 again, then look).
ls -la ~/.cache/mesa_shader_cache* 2>&1 | head; du -sh ~/.cache/mesa_shader_cache* 2>&1
# 4. The full render, for reference (as in step 5).
$B render FILE -o /tmp/h.jpg --backend gpu
```

If `perf` is installed, also `perf stat -e task-clock $B render FILE -o /tmp/t.png --size 64
--backend gpu` and `strace -f -c -o /tmp/st.txt $B render FILE -o /tmp/t.png --size 64 --backend
gpu` (quote the top ten lines of `/tmp/st.txt`). If `INTEL_DEBUG` is honoured by this Mesa,
`INTEL_DEBUG=perf $B render FILE -o /tmp/t.png --size 64 --backend gpu 2>&1 | head -40` may name
the slow compiles. Report every number; do not guess the cause beyond what the numbers show.

### 10. Closing Phases 8 and 9 (round 6, 0.10.0): the window, the renderer, the interface

Since round 5 Bayerz gained its own Wayland client (no libwayland), a font rasterizer, a
renderer for the interface (GPU and CPU, the same pixels) and the interface's first pieces
(widgets, title bar, tabs, themes). `git pull` first (tag `v0.10.0` or later), then **redo steps
0, 2, 3 and 5 in full** (the bench now has `font.*`, `render.*` and `ui.*` cases). Then, in a
**Wayland session** (`echo $WAYLAND_DISPLAY $XDG_SESSION_TYPE $XDG_CURRENT_DESKTOP`: name the
compositor; under X11 the demos below cannot open a window, say so and do only the `--png`
lines). The demos with a window need the author at the keyboard: ask them, run each, and write
down what they say they saw.

```sh
# 10a. The presenter: GPU frames through dma-buf (zero copy) and through shared memory.
zig build present-demo -Doptimize=fast -- --mode auto --frames 300 2>&1 | tail -15
zig build present-demo -Doptimize=fast -- --mode dmabuf --frames 300 2>&1 | tail -15
zig build present-demo -Doptimize=fast -- --mode shm --frames 300 2>&1 | tail -15
# 10b. The renderer: a mock darkroom, GPU then CPU (medians printed), and one CPU frame to PNG.
zig build render-demo -Doptimize=fast -- --frames 300 2>&1 | tail -15
zig build render-demo -Doptimize=fast -- --cpu --frames 300 2>&1 | tail -15
zig build render-demo -Doptimize=fast -- --png /tmp/render.png 2>&1 | tail -5
# 10c. The interface: the author clicks the tabs, the gear menu, the sliders (drag, double click,
#      type a number), Tab (hides the bars), Ctrl+B, Ctrl+Shift+L, resizes and moves the window,
#      tries the touchpad (scroll, pinch) and the keyboard. Then the same on the CPU.
zig build ui-demo -Doptimize=fast 2>&1 | tail -15
zig build ui-demo -Doptimize=fast -- --cpu 2>&1 | tail -15
zig build ui-demo -Doptimize=fast -- --png /tmp/ui.png 2>&1 | tail -5
# 10d. The bare window and the font (scale: if the screen runs at scale 2, say so; if the
#      compositor can set an output to scale 2, try the window there too).
zig build window-demo -Doptimize=fast 2>&1 | tail -10
zig build window-demo -Doptimize=fast -- --system-bar 2>&1 | tail -10
zig build font-demo -Doptimize=fast -- --png /tmp/font.png 2>&1 | tail -5
```

### 10e. Where a GPU `render`'s time goes (before the darkroom's canvas)

On this laptop a whole `render` takes ~3.2 s on the GPU and ~2.2 s on the CPU, though the GPU
chain alone is three times faster than the CPU's: ~1.4 s is unexplained. `render --timings`
now prints each phase on stderr. Use the same 20 MP file as in step 5 (a copy in `/tmp`, so no
sidecar is written next to the original), on a quiet machine:

```sh
zig build -Doptimize=fast
F=/tmp/round6.ORF    # copy of the step 5 file
for i in 1 2 3; do ./zig-out/bin/bayerz render "$F" -o /tmp/r.jpg --no-sidecar --backend gpu --timings; done
for i in 1 2 3; do ./zig-out/bin/bayerz render "$F" -o /tmp/r.jpg --no-sidecar --backend cpu --timings; done
# The same, timed from outside: what the phases do not cover is process start-up and exit.
for b in gpu cpu; do /usr/bin/time -f "$b: %e s wall, %M KB max" ./zig-out/bin/bayerz render "$F" -o /tmp/r.jpg --no-sidecar --backend $b; done
```

(No `/usr/bin/time`? Use the shell's `time` and report its `real` line.) Report the three
tables of each backend as printed (all lines), and the two `time` lines.
On the AMD machine (OM-1, 20 MP, Mesa's cache warm): GPU ≈ 460 ms in all (decode 220,
pipelines 3, normalize to demosaic 50, download 55), CPU ≈ 780 ms (develop 460).

### 10f. The darkroom's first photo (0.10.1)

The darkroom develops what is shown, at its size on screen, on the GPU. Time its develops
without a window, then (if the author is at the laptop) open it:

```sh
zig build darkroom -Doptimize=fast -- "$F" --timings --png-100 /tmp/dr100.png
zig build darkroom -Doptimize=fast -- "$F" --timings --png /tmp/drfit.png
zig build darkroom -Doptimize=fast -- "$F" --cpu --timings --png /tmp/drcpu.png
zig build darkroom -Doptimize=fast -- "$F"    # the window: Z, the wheel, a drag, J, Shift+J, \, Y
```

Report every `info:` line (each develop and its phases). On the AMD machine: the first view
at 100 % 75 ms (highlight survey 52, upload 17), the preview after it 20 ms, the "before"
of the same view 1 ms; the CPU's preview ~410 ms. Copy `/tmp/dr100.png` and `/tmp/drfit.png`
as `round6-darkroom-*.png`; with the window, the author's words (does the sharp view follow
quickly, does panning feel smooth, do the keys work).

Report every timing line the demos print, any error or validation message, and the author's
words on each window (did it open, look right, move, resize, respond to keys and touchpad, close).
Copy `/tmp/render.png`, `/tmp/ui.png` and `/tmp/font.png` into `test_gentoo_intel_i3/` as
`round6-*.png` (the only binary files you add). On the AMD machine: dma-buf ≈ 0.6 ms CPU per
frame, shm ≈ 3 ms; render-demo GPU ≈ 0.3 ms CPU + 0.8 ms device, CPU ≈ 3 ms.

## The report

Write it to `test_gentoo_intel_i3/report-YYYY-MM-DD.md` (today's date), with these sections, in
this order: **Summary** (five lines: did it build, did the tests pass, was the GPU used, the
main finding, what you could not do); **Machine** (step 0); **Vulkan facts** (step 1); **Build and
tests** (step 2 and 3, with the exact pass/skip/fail counts); **CLI and the GPU** (step 4);
**Timing** (step 5: the hyperfine lines and the benchmark table); **Small pictures and parts**
(step 7); **Masks, batches, presets** (step 8); **Phase 7 modules** (step 9a); **GPU start-up**
(step 9b); **Window, renderer, interface** (step 10a-d); **Phases of a render** (step 10e); **Darkroom** (step 10f); **Anything odd** (a failure, a
warning, a surprising number, something that behaved differently from what this file says).
Finish by telling the author the file's path. Do not commit it.
