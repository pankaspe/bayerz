# Laptop round 7 (Gentoo, Intel i3-8145U, UHD 620): instructions for Claude Code

You are a Claude Code session on the author's laptop: Intel Core i3-8145U (2 cores / 4 threads),
integrated Intel UHD 620 (Mesa ANV), 3.7 GiB RAM shared with the GPU, Gentoo, Wayland (niri,
screen at scale 1.25), Zig 0.17.1. Your job: **run what this file says and write down exactly what
happened**. The Claude session that develops Bayerz runs on another machine (Ryzen 7 5700G, RX 6650
XT, Void Linux) and cannot see this laptop: your report is all it learns.

Bayerz is a RAW photo developer in pure Zig: `bayerz render` develops a RAW file to an image,
`bayerz darkroom` is the editor's window. Each develop runs on the GPU (Vulkan compute) or on the
CPU (the reference); the two must give the same picture. Earlier rounds are in
`report-2026-11-23.md` … `report-2026-12-03.md` (round 6): read round 6's Summary first.

## Rules

- **Change no file of the repository** except inside `test_gentoo_intel_i3/`. Fix nothing: report.
  Scratch files go in `/tmp/r7/`; remove that folder at the end.
- Edits write a sidecar (`.bz`) next to the photo: work only on copies in `/tmp/r7/`.
- Never `pkill -f` (it kills your own shell); stop a background job by its PID.
- Timing needs a quiet machine: ask the author to close video, browsers and heavy jobs first.
- No `zig build corpus`, no fuzzing.
- Keep the raw output in the report (when very long: the first and last 40 lines, and say so).
  Never summarise a failure without quoting it.
- Commit only the report and the files this round names, and only if the author asks; a commit
  never carries Co-Authored-By or any AI attribution.

## Setup

```sh
git pull --rebase
git describe --tags; git rev-parse HEAD; zig version; uname -r
qlist -Iv mesa vulkan-loader
mkdir -p /tmp/r7
F=~/Documents/ORF/_1090016.ORF      # the 20 MP OM-1 file of round 6; name another if it is gone
cp "$F" /tmp/r7/a.ORF
zig build -Doptimize=fast 2>&1 | tail -5
B=./zig-out/bin/bayerz
```

## 1. Build and tests

```sh
zig build fmt-check --summary line 2>&1 | tail -3
zig build test --summary line 2>&1 | tail -3
zig build test -Doptimize=safe --summary line 2>&1 | tail -3
zig build golden --summary line 2>&1 | tail -3
bin=$(grep -la "the whole chain to samples" .zig-cache/o/*/test | head -1); "$bin" 2>&1 | tail -5
```

Quote each summary line. The last command runs the GPU tests alone: give its
`N passed; M skipped; K failed` (**skipped = no usable GPU**: then say why and skip to step 6).
Round 6 had 52 passed, 0 skipped.

## 2. Denoise and hot pixels on the UHD 620 (new since round 6)

Denoise works on the raw mosaic and needs several full-size planes: on a GPU that shares 3.7 GiB
this is the case most likely to run short of memory.

```sh
D="--no-sidecar --set denoise.enabled=true --depth 8"
for b in gpu cpu; do /usr/bin/time -f "$b: %e s wall, %M KB max" $B render /tmp/r7/a.ORF -o /tmp/r7/dn-$b.png $D --backend $b --timings; echo "exit $?"; done
$B render /tmp/r7/a.ORF -o /tmp/r7/dnr-gpu.png $D --region 1000,1500,800,600 --backend gpu
$B render /tmp/r7/a.ORF -o /tmp/r7/dnr-cpu.png $D --region 1000,1500,800,600 --backend cpu
$B render /tmp/r7/a.ORF -o /tmp/r7/hp-gpu.png --no-sidecar --depth 8 --backend gpu
$B render /tmp/r7/a.ORF -o /tmp/r7/hp-cpu.png --no-sidecar --depth 8 --backend cpu
```

Compare each GPU/CPU pair: `magick compare -metric AE -fuzz 0.5% A B null:` if ImageMagick is
installed, else with Python + PIL as in round 6 (count of samples differing, and the largest
difference). On the AMD machine: denoise GPU 234 ms for 20 MP, GPU ≡ CPU within one 8-bit step.
Quote both `--timings` tables in full (the line `gpu: normalize to demosaic` holds denoise).

## 3. Where a GPU render's time goes (round 6 left it open)

Round 6: a GPU `render` 3.18 s against 2.15 s on the CPU, 1.6 s of it in "normalize to demosaic",
while the bench's whole GPU chain is 527 ms. Run three times each, quiet machine:

```sh
for i in 1 2 3; do $B render /tmp/r7/a.ORF -o /tmp/r7/r.jpg --no-sidecar --backend gpu --timings; done
for i in 1 2 3; do $B render /tmp/r7/a.ORF -o /tmp/r7/r.jpg --no-sidecar --backend cpu --timings; done
```

Report all six tables. Say whether the GPU's "normalize to demosaic" is still ~1.6 s.

## 4. The darkroom without a window

Masks to show (on the copy):

```sh
$B edit /tmp/r7/a.ORF on capture_sharpening
$B edit /tmp/r7/a.ORF set capture_sharpening.amount=150
$B edit /tmp/r7/a.ORF mask capture_sharpening add luminance 36 69 85 95
$B edit /tmp/r7/a.ORF mask exposure:shadows add luminance 0 0 25 45
$B edit /tmp/r7/a.ORF set exposure:shadows.ev=-1
$B darkroom /tmp/r7/a.ORF --timings --png-100 /tmp/r7/dr100.png
$B darkroom /tmp/r7/a.ORF --timings --png /tmp/r7/drfit.png
$B darkroom /tmp/r7/a.ORF --cpu --timings --png /tmp/r7/drfit-cpu.png
$B darkroom /tmp/r7/a.ORF --timings --mask capture_sharpening --png /tmp/r7/mask-fit.png
$B darkroom /tmp/r7/a.ORF --cpu --mask capture_sharpening --png /tmp/r7/mask-fit-cpu.png
$B darkroom /tmp/r7/a.ORF --timings --mask exposure:shadows --png-100 /tmp/r7/mask-100.png
```

Report every `info:` line. Look at `mask-fit.png`: the photo in grey with yellow where the mask
is, **no vertical bands or dotted stripes** (that was a GPU bug fixed on 2026-12-06); compare it
with `mask-fit-cpu.png`. Copy `drfit.png`, `mask-fit.png` and `mask-100.png` into this folder as
`round7-*.png`.

## 5. Switching photos, warm and cold, and a held slider

```sh
for i in 1 2 3 4 5 6; do cp /tmp/r7/a.ORF /tmp/r7/t$i.ORF; done
$B darkroom /tmp/r7/t*.ORF --timings --tour 1500 2>&1 | grep -vE '^info:   ' | tail -60
$B darkroom /tmp/r7/t*.ORF --timings --tour 1500 --memory 50 2>&1 | grep -vE '^info:   ' | tail -60
$B darkroom /tmp/r7/a.ORF --timings --drag 30 2>&1 | tail -30
$B darkroom /tmp/r7/a.ORF --timings --drag 1500 2>&1 | tail -30
```

These open a window by themselves and end by themselves (the tour shows each tab twice; the
first round of switches is cold, the second warm). `--memory 50` keeps almost nothing in memory,
so every switch is cold. Report the lines, and the slowest switch of each run.

## 6. The window, with the author at the keyboard

Ask the author to sit at the laptop. Start:

```sh
$B darkroom /tmp/r7/a.ORF /tmp/r7/t1.ORF --timings 2>&1 | grep -E 'click|slow turn' | tee /tmp/r7/clicks.txt
```

Ask them to do, in this order, and to say what they saw after each:
1. Press **Z** (100 %), then Z again **at once**, before the sharp view arrives; then again
   slowly. Does the picture follow, does anything stay blurred or wrong?
2. Open Capture sharpening, press **M** (the mask view: the photo grey, the mask yellow), and
   switch **Z** between 100 % and the fitted view several times. Any bands, stripes, stale
   pieces? Then the same on "Exposure · shadows" (its mask icon in the header).
3. "Pick from the photo" on the shadows mask, a click on a dark rock: does the mask follow?
4. Switch the shadows instance off, **wait 2 seconds**, switch it on; repeat five times. Does
   the switch move at once or a moment after the click?
5. Hold and drag the shadows Exposure slider slowly for a few seconds: smooth or jerky?
6. Switch tabs between the two photos a few times.

Close the window; put `clicks.txt` in the report with the author's words for each point.

## 7. Bench (quiet machine, in the background)

```sh
zig build bench -- --save > /tmp/r7/bench.txt 2>&1     # a few minutes; wait for the end
```

Copy `/tmp/r7/bench.txt` and `bench/baselines/<hostname>.zon` here as `bench-YYYY-MM-DD.txt`
and `gentoo-YYYY-MM-DD.zon`, then `git checkout bench/baselines/` if `--save` changed a tracked
file. Quote the table, in particular the `gpu.*` and denoise cases.

## The report

`test_gentoo_intel_i3/report-YYYY-MM-DD.md` (today's date), sections in this order:
**Summary** (five lines: build, tests and GPU counts, the main finding, what you could not do) ·
**Machine** · **Build and tests** (1) · **Denoise and hot pixels** (2) · **Render phases** (3) ·
**Darkroom without a window** (4) · **Switching and dragging** (5) · **With the author** (6) ·
**Bench** (7) · **Anything odd** (a failure, a warning, a surprising number, something that
behaved otherwise than this file says). Then delete `/tmp/r7/` and tell the author the report's
path.
