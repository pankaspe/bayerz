# Laptop round 4 on Fedora COSMIC: instructions for Claude Code

You are a Claude Code session on the author's laptop (HP Pavilion 14, Intel UHD 620, Fedora
COSMIC), the second test machine for Bayerz. Since round 3 (`report3-2026-12-17.md`) Bayerz has
got High Res photos on the graphics card, a whole Library with thumbnails, a quick look and an
export queue, touchpad gestures and a log on disk. None of it has run on this laptop. The Claude
session that develops Bayerz cannot see it: your report is all it learns.

## Rules

The rules of `instruction.md` (round 1) hold: change no file except inside
`docs/fedora_laptop/`, fix nothing, scratch in `/tmp/f4/` (removed at the end), work on copies,
never `pkill -f`, quiet machine on mains power, quote raw output (first and last 40 lines of a
long one), one obvious variant at most when a command fails, ask the author for what you cannot
do, commit only if asked and never with Co-Authored-By or any AI attribution.

Performance profile and kernel log as in `round3.md`: set the profile before the timed steps;
note the time before each GPU step and quote `journalctl -k --since "<time>" | grep -iE
"hang|reset|i915"` after it.

## 1. Update and build

```sh
cd ~/dev/zig/bayerz && git pull --rebase && git describe --tags
zig build -Doptimize=fast 2>&1 | tail -5
zig build test --summary line 2>&1 | tail -3
B=./zig-out/bin/bayerz; $B --version
```

`git describe` must say `v0.13.0` or later.

## 2. Photos

`/tmp/f4/`: `m.ORF` and `a.ORF` of round 3, one OM-1 High Res file as `hr.ORF` (50 or 80 MP; ask
the author), and a folder `/tmp/f4/many/` with 200 to 300 ORF copies.

## 3. High Res on the graphics card

```sh
for b in gpu cpu; do $B render /tmp/f4/hr.ORF -o /tmp/f4/hr-$b.jpg --no-sidecar --backend $b --timings; done
magick compare -metric AE -fuzz 0.5% /tmp/f4/hr-gpu.jpg /tmp/f4/hr-cpu.jpg null: ; echo
```

A reset, `DeviceLost` or a fall back to the CPU is a finding, not a failure of the round. Then open
it in the darkroom (`$B darkroom /tmp/f4/hr.ORF --timings`): does it show, how long does a slider
take, what do the memory (`free -h`) and the log say?

## 4. Retouch with a long lasso

The batch weights of a retouch spot are guessed. With the author: on `m.ORF`, draw a lasso heal
with a long, winding outline over a large part of the photo, then export at full size with
`--timings`. The longest batch, and the kernel log (i915 resets at 640 ms).

## 5. The Library

```sh
$B darkroom /tmp/f4/many --timings 2>&1 | tee /tmp/f4/library.txt | grep -E 'thumbnails:|slow turn|warn|err'
```

1. Time from the start to every thumbnail made (cold), then again (warm).
2. While they are made, open a photo and drag Exposure: is the darkroom still responsive?
3. Scroll with the wheel and with two fingers. Does it glide and stop as it should? Pinch in the
   grid (thumbnail size) and on a photo (zoom).
4. Space on a photo: how long until it is sharp, then `Z` (1:1), after about a second of waiting
   and at once. Two fingers move it, a pinch goes back.
5. Select 100 photos, `Ctrl+E`, export at 2048 px. The time, and whether the darkroom stays
   usable. Quit half way with **Quit now**, start again: does it go on, and is every photo
   exported once?
6. Rate a few photos and at once move them to another folder: do the stars follow?

## 6. A disk that comes and goes

With an external disk of the author's: add a folder of it, unplug it (its photos stay, greyed),
plug it in again, and if possible mount it elsewhere. Say what the sidebar shows each time.

## 7. The log

Settings → Log → Detailed, use the darkroom for a minute, **Save the log…**, **Show its folder**.
Read the saved copy: does any photo name, folder or the author's name appear in it? Quote it if
so (with the name changed).

## 8. Bench

```sh
zig build bench -- --save > /tmp/f4/bench.txt 2>&1
```

Copy it and the baseline here as `bench-YYYY-MM-DD-r4.txt` and `fedora-YYYY-MM-DD-r4.zon` (then
remove `bench/baselines/fedora.zon`), with the deltas against `fedora-2026-12-17-r3.zon`.

## The report

`docs/fedora_laptop/report4-YYYY-MM-DD.md`: **Summary** (six lines) · one section per step above,
with numbers and the author's words · **Kernel log** (each command with its time) · **Anything
odd**. Then delete `/tmp/f4/` and tell the author the report's path.
