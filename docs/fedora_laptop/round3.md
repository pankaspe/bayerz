# Laptop round 3 on Fedora COSMIC: instructions for Claude Code

You are a Claude Code session on the author's laptop (HP Pavilion 14, Intel UHD 620, Fedora 45
COSMIC), the second test machine for Bayerz. Round 2 (`report2-2026-12-15.md`, beside this file)
confirmed that the GPU is no longer reset, but found that **frames waited about a second**
(`buffer ≈ 1000 ms`, `gpu` 1-1.8 s in the click timings: tab switches slow every few times, pan
lagging), that the plain GPU render is no faster than the CPU's, and that the `gpu.*` bench
cases got 13-20 % slower with the batches. Version 0.11.42 makes a develop step aside while the
window makes a frame (on a GPU that is not a discrete card). This round measures that. The
Claude session that develops Bayerz cannot see this laptop: your report is all it learns.

## Rules

The rules of `instruction.md` (round 1) hold: change no file except inside
`docs/fedora_laptop/`, fix nothing, scratch in `/tmp/f3/` (removed at the end), work on copies,
never `pkill -f`, quiet machine on mains power, quote raw output (first and last 40 lines of a
long one), one obvious variant at most when a command fails, ask the author for what you cannot
do, commit only if asked and never with Co-Authored-By or any AI attribution.

Before the timed steps ask the author to close Firefox and every other program, and set the
performance profile as in rounds 1 and 2:

```sh
busctl set-property org.freedesktop.UPower.PowerProfiles /org/freedesktop/UPower/PowerProfiles \
    org.freedesktop.UPower.PowerProfiles ActiveProfile s performance
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor; free -h
```

Before each GPU step note the time, and after it run
`journalctl -k --since "<time>" | grep -iE "hang|reset|i915"` and quote what it prints.

## 1. Update and build

```sh
cd ~/dev/zig/bayerz && git pull --rebase && git describe --tags
zig build -Doptimize=fast 2>&1 | tail -5
zig build test --summary line 2>&1 | tail -3
B=./zig-out/bin/bayerz; $B --version
```

`git describe` must say `v0.11.42` or later.

## 2. Photos

The same as round 2: `m.ORF` and `a.ORF` with their sidecars (round 1's step 6 edits on `m`).

```sh
mkdir -p /tmp/f3 && cp <m and its .bz> <a> /tmp/f3/
```

## 3. Frames with the author (the main point)

Ask the author to sit at the laptop.

```sh
$B darkroom /tmp/f3/m.ORF /tmp/f3/a.ORF --timings 2>&1 | grep -E 'click|slow turn|left to frames|preview|warn|err' | tee /tmp/f3/clicks.txt
```

1. Switch tabs ten times, slowly. Any slow switch? (Round 2: every few times, cyclically.)
2. Z (100 %), pan gently, then hard. Smooth? (Round 2: smooth only on the first gentle pan.)
3. Drag the Exposure slider for a few seconds while the photo develops.
4. M on a masked layer: how long until the mask shows (round 2: about 3 s)? Then fold that
   layer's row: the yellow mask should go away.
5. Ctrl+E: open the Folder menu (the arrow beside it). What does the third choice say? It
   should name `~/Immagini`. Export with it, and while it runs open a mask's panel: the bar
   under the photo should still say "Exporting…", then what was written.

From `clicks.txt`, give: the `buffer` and `gpu` values of every `click: frame handed over` line
(how many over 100 ms, the largest), and every `gpu: left to frames` line with the develop
above it. Quote the first and last 40 lines, with the author's words for each point.

## 4. Mask view, headless

```sh
$B darkroom /tmp/f3/m.ORF --mask exposure:shadows --png /tmp/f3/mask.png 2>&1 | grep -E 'info:|warn|err'
```

The histogram should be the photo's (not blank, not blocks) and the bar should show
Highlights/Shadows. Copy it here as `round3-mask.png`.

## 5. Plain render, GPU against CPU

```sh
for i in 1 2 3; do $B render /tmp/f3/a.ORF -o /tmp/f3/r-gpu.jpg --no-sidecar --backend gpu --timings; done
for i in 1 2 3; do $B render /tmp/f3/a.ORF -o /tmp/f3/r-cpu.jpg --no-sidecar --backend cpu --timings; done
magick compare -metric AE -fuzz 0.5% /tmp/f3/r-gpu.jpg /tmp/f3/r-cpu.jpg null: ; echo
```

All six tables (round 2: GPU 6.2 s, CPU 5.4-6.1 s; normalize to demosaic 2.35 s, input colour to
AgX 2.29 s on the GPU).

## 6. What the batches cost

```sh
zig build bench -- --only gpu. > /tmp/f3/b-default.txt 2>&1
zig build bench -- --only gpu. --gpu-batch-us 250 > /tmp/f3/b-250.txt 2>&1
zig build bench -- --only gpu. --gpu-batch-us 2000 > /tmp/f3/b-2000.txt 2>&1
```

Check the kernel log after each (2000 µs is about 200 ms of this GPU a batch, under i915's
640 ms; stop if anything is reset). If the build step takes other arguments than these, read
`zig build --help` and the bench's usage line, and say what you ran. Give a table: case, default,
250, 2000.

## 7. Bench

```sh
zig build bench -- --save > /tmp/f3/bench.txt 2>&1
```

Copy `bench.txt` and the baseline here as `bench-YYYY-MM-DD-r3.txt` and
`fedora-YYYY-MM-DD-r3.zon` (remove `bench/baselines/fedora.zon` afterwards, `git status` clean
but `docs/fedora_laptop/`). Give the deltas of the `gpu.*` cases against
`fedora-2026-12-15-r2.zon` by hand.

## The report

`docs/fedora_laptop/report3-YYYY-MM-DD.md`: **Summary** (five lines: build and tests, frame
waits now, plain render GPU against CPU, what the batch sizes cost, what you could not do) ·
**Update and build** (1) · **Frames with the author** (3) · **Mask view** (4) · **Plain render**
(5) · **Batches** (6) · **Bench** (7) · **Kernel log** (every `journalctl -k` you ran, with its
time) · **Anything odd**. Then delete `/tmp/f3/` and tell the author the report's path.
