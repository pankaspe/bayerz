# Laptop round 2 on Fedora COSMIC: instructions for Claude Code

You are a Claude Code session on the author's laptop (HP Pavilion 14, Intel UHD 620, Fedora 45
COSMIC), the second test machine for Bayerz. Round 1 (`report-2026-12-15.md`, beside this file)
found that **every full-size develop on the GPU died with `DeviceLost`**: the i915 driver reset
the GPU (`Resetting rcs0 for preemption time out`) because Bayerz sent a whole develop in one
submission, seconds of work on this GPU. Version 0.11.41 sends the work in small batches. This
round checks that fix and finishes what round 1 could not do on the GPU. The Claude session
that develops Bayerz cannot see this laptop: your report is all it learns.

## Rules

The rules of `instruction.md` (round 1) hold: change no file except inside
`docs/fedora_laptop/`, fix nothing, scratch in `/tmp/f2/` (removed at the end), work on copies,
never `pkill -f`, quiet machine on mains power, quote raw output (first and last 40 lines of a
long one), one obvious variant at most when a command fails, ask the author for what you cannot
do, commit only if asked and never with Co-Authored-By or any AI attribution.

Before the timed steps ask the author to close Firefox and every other program, and set the
performance profile as round 1 did (the D-Bus call, `tuned-ppd`):

```sh
busctl set-property org.freedesktop.UPower.PowerProfiles /org/freedesktop/UPower/PowerProfiles \
    org.freedesktop.UPower.PowerProfiles ActiveProfile s performance
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor; free -h
```

## 1. Update and build

```sh
cd ~/dev/zig/bayerz && git pull --rebase && git describe --tags
zig build -Doptimize=fast 2>&1 | tail -5
zig build test --summary line 2>&1 | tail -3
bin=$(grep -la "small batches: a denoised develop" .zig-cache/o/*/test | head -1); "$bin" 2>&1 | tail -5
B=./zig-out/bin/bayerz; $B --version
```

`git describe` must say `v0.11.41` or later. Quote the summaries and the GPU tests' count
(`N passed; M skipped`).

## 2. Photos

As in round 1, from the author's disk: `a.ORF` (the same `_1090034.ORF` as round 1) and, **if
the author has one, a high-ISO ORF** (3200 or more) as `hi.ORF`. Ask for it.

```sh
mkdir -p /tmp/f2 && cp <a> /tmp/f2/a.ORF && cp <hi> /tmp/f2/hi.ORF
```

Before each GPU step, note the time, and after it run
`journalctl -k --since "<time>" | grep -iE "hang|reset|i915"` and quote what it prints
(nothing is the hoped-for answer).

## 3. GPU ≡ CPU

```sh
zig build gpu-diff -Doptimize=fast -- /tmp/f2/a.ORF 2>&1 | tail -40
```

Quote the whole table. Round 1 stopped after white balance.

## 4. Render phases

```sh
for i in 1 2 3; do $B render /tmp/f2/a.ORF -o /tmp/f2/r.jpg --no-sidecar --backend gpu --timings; echo "exit $?"; done
for i in 1 2 3; do $B render /tmp/f2/a.ORF -o /tmp/f2/r.jpg --no-sidecar --backend cpu --timings; echo "exit $?"; done
```

All six tables. Which lines take most of the time on the GPU now.

## 5. Denoise

```sh
D="--no-sidecar --set denoise.enabled=true --depth 8"
for f in a hi; do for b in gpu cpu; do /usr/bin/time -f "$f $b: %e s wall, %M KB max" $B render /tmp/f2/$f.ORF -o /tmp/f2/dn-$f-$b.png $D --backend $b --timings; echo "exit $?"; done; done
for f in a hi; do magick compare -metric AE -fuzz 0.5% /tmp/f2/dn-$f-gpu.png /tmp/f2/dn-$f-cpu.png null: ; echo; done
```

Gentoo's denoise on this GPU took 20.8 s; round 1's CPU 53 s. Skip `hi` if there is none.

## 6. Every module

The same edits as round 1's step 6 (`instruction.md`), on `/tmp/f2/m.ORF` and `/tmp/f2/bw.ORF`,
then both renders on each backend and the two `magick compare`. Quote them.

## 7. The darkroom

```sh
$B darkroom /tmp/f2/m.ORF --timings --png /tmp/f2/drfit.png 2>&1 | grep -E 'info:|warn|err'
$B darkroom /tmp/f2/m.ORF --timings --png-100 /tmp/f2/dr100.png 2>&1 | grep -E 'info:|warn|err'
$B darkroom /tmp/f2/m.ORF --mask exposure:shadows --png /tmp/f2/mask.png 2>&1 | grep -E 'info:|warn|err'
$B darkroom /tmp/f2/m.ORF --export --png /tmp/f2/export.png 2>&1 | grep -E 'info:|warn|err'
```

Look at each picture. The mask view's histogram should now look like the fitted view's (round 1:
blocks, Shadows 0.00 %), and the export window should show a thin scroll bar at its right. Copy
the four here as `round2-*.png`.

## 8. With the author

Ask the author to sit at the laptop.

```sh
$B darkroom /tmp/f2/m.ORF /tmp/f2/a.ORF --timings 2>&1 | grep -E 'click|slow turn|warn|err' | tee /tmp/f2/clicks.txt
```

1. **On the GPU this time**: does the window stay open? Does the photo appear, and how long
   does it take?
2. Z (100 %), pan, drag the Exposure slider: smooth or jerky (round 1 on the CPU: 75-105 ms a
   frame)?
3. M on the shadows layer; C and a corner, Enter; Q and a click.
4. Ctrl+E, Web 2048, Export: written? Then type a name with **à è ì ò ù** in the export name and
   rename a snapshot or layer with F2 using accented letters: do they appear and stay after
   Enter? Does the exported file carry the accented name (`ls /tmp/f2`)?
5. Switch tabs a few times.
6. If the window ever says "The GPU stopped: developing on the CPU", note when, and quote the
   kernel log.

Quote `clicks.txt` (first and last 40 lines) with the author's words for each point.

## 9. Bench

```sh
zig build bench -- --save > /tmp/f2/bench.txt 2>&1
```

Copy `bench.txt` and the baseline here as `bench-YYYY-MM-DD.txt` and `fedora-YYYY-MM-DD.zon`
(remove `bench/baselines/fedora.zon` afterwards, `git status` clean but `docs/fedora_laptop/`).
The previous one is `fedora-2026-12-15.zon`: give the deltas of the `gpu.*` cases by hand.

## The report

`docs/fedora_laptop/report2-YYYY-MM-DD.md`: **Summary** (five lines: build and tests, whether
any GPU develop still dies, denoise on the GPU, accents, what you could not do) · **Update and
build** (1) · **Photos** (2) · **GPU ≡ CPU** (3) · **Render phases** (4) · **Denoise** (5) ·
**Every module** (6) · **Darkroom** (7) · **With the author** (8) · **Bench** (9) · **Kernel log**
(every `journalctl -k` you ran, with its time) · **Anything odd**. Then delete `/tmp/f2/` and
tell the author the report's path.
