# Laptop round 1 on Fedora COSMIC: instructions for Claude Code

You are a Claude Code session on the author's laptop, the second test machine for Bayerz. It
was an HP Pavilion 14 (Intel Core i3-8145U, 2 cores / 4 threads, integrated Intel UHD 620,
about 3.7 GiB of RAM shared with the GPU) running Gentoo; it now runs **Fedora with the COSMIC
desktop**. Check the hardware rather than trusting this line. Your job is to **run what this
file says and write down exactly what happened**. The Claude session that develops Bayerz runs
on another machine (Ryzen 7 5700G, RX 6650 XT, Void Linux) and cannot see this laptop. Your
report is all it learns.

Bayerz is a RAW photo developer written in Zig with no outside libraries. `bayerz render`
develops a RAW file to an image and `bayerz darkroom` is the editor's window (native Wayland).
Each develop runs on the GPU (Vulkan compute) or on the CPU (the reference), and the two must
give the same picture. This is the first round on this system: everything about the machine is
new, so the setup and the machine's description matter as much as the numbers.

## Rules

- **Change no file of the repository** except inside `docs/fedora_laptop/`. Fix nothing. Report.
- Scratch files go in `/tmp/f1/`. Remove that folder at the end.
- Edits write a sidecar (`.bz`) next to the photo, so work only on copies in `/tmp/f1/`.
- Never `pkill -f` (it kills your own shell). Stop a background job by its PID.
- Timing needs a quiet machine. Ask the author to close browsers, video and heavy jobs first,
  and keep the laptop **on mains power**.
- No `zig build corpus`, no fuzzing.
- Keep the raw output in the report (when very long, the first and last 40 lines, and say so).
  Never summarise a failure without quoting it.
- When a command here does not work as written, do not improvise a fix. Quote the error, try at
  most one obvious variant, and say so in the report.
- Commit only the report and the files this round names, and only if the author asks. A commit
  never carries Co-Authored-By or any AI attribution.
- Anything you need and cannot do (installing a package with `sudo`, logging in to GitHub,
  choosing a photo), **ask the author** and wait.

## 0. The machine

Record all of this in the report's **Machine** section. Install the missing tools first.

```sh
sudo dnf install -y git vulkan-tools vulkan-loader mesa-vulkan-drivers wayland-utils time \
    python3-pillow ImageMagick lshw pciutils
cat /etc/os-release | head -5; uname -r
lscpu | grep -E 'Model name|^CPU\(s\)|Thread|MHz'
free -h; lsblk -o NAME,SIZE,ROTA,MODEL
lspci | grep -iE 'vga|3d|display'
vulkaninfo --summary 2>&1 | head -40
rpm -q mesa-vulkan-drivers vulkan-loader
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor
powerprofilesctl get 2>/dev/null
echo "$XDG_SESSION_TYPE $XDG_CURRENT_DESKTOP $WAYLAND_DISPLAY"
wayland-info 2>/dev/null | grep -E "^interface" | sort
```

Then ask the author to set the power profile to performance for the timed steps
(`powerprofilesctl set performance`) and record the governor again. Note the screen's size
and scale as COSMIC's settings show them (ask the author if you cannot read them).

## 1. Setup

Zig **0.17.1** exactly, from ziglang.org (not Fedora's package, which is another version):

```sh
mkdir -p ~/.local/opt && cd ~/.local/opt
curl -fLO https://ziglang.org/download/0.17.1/zig-x86_64-linux-0.17.1.tar.xz
sha256sum zig-x86_64-linux-0.17.1.tar.xz   # compare with the value on ziglang.org/download
tar xf zig-x86_64-linux-0.17.1.tar.xz
export PATH=$HOME/.local/opt/zig-x86_64-linux-0.17.1:$PATH
zig version
```

If the URL or the folder's name differs, quote it and use what ziglang.org/download lists for
0.17.1 (x86_64 Linux).

The repository is private. Ask the author to give this machine access (`gh auth login` or an
SSH key) if `git clone` asks for it.

```sh
cd ~ && git clone https://github.com/pankaspe/bayerz.git && cd bayerz   # or git pull --rebase
git describe --tags; git rev-parse HEAD
mkdir -p /tmp/f1
```

**Test photos.** Ask the author for one 20 MP OM System OM-1 `.ORF` (a landscape is fine) and,
if they have one, a second shot at **high ISO** (6400 or more). Copy them:

```sh
cp "PATH/TO/THE/FIRST.ORF" /tmp/f1/a.ORF
cp "PATH/TO/THE/HIGH-ISO.ORF" /tmp/f1/hi.ORF     # skip if none; say so
zig build -Doptimize=fast 2>&1 | tail -5
B=./zig-out/bin/bayerz
$B version; $B info /tmp/f1/a.ORF | head -20
```

## 2. Build and tests

```sh
zig build fmt-check --summary line 2>&1 | tail -3
zig build test --summary line 2>&1 | tail -3
zig build test -Doptimize=safe --summary line 2>&1 | tail -3
zig build golden --summary line 2>&1 | tail -3
bin=$(grep -la "the whole chain to samples" .zig-cache/o/*/test | head -1); "$bin" 2>&1 | tail -5
```

Quote each summary line. The last command runs the GPU tests alone. Give its
`N passed; M skipped; K failed`. **Skipped means no usable GPU**: then say why (quote
`vulkaninfo --summary`) and do the GPU steps below with `--backend cpu` only.

## 3. GPU and CPU give the same picture

```sh
zig build gpu-diff -Doptimize=fast -- /tmp/f1/a.ORF 2>&1 | tail -40
```

Quote it. On the AMD machine every stage agrees within one 8-bit step.

## 4. Where a render's time goes

On Gentoo a GPU `render` was **slower** than the CPU (5.1 s against 3.3 s, with the powersave
governor), and the GPU took ~2.6 s just to start. Run three times each:

```sh
for i in 1 2 3; do $B render /tmp/f1/a.ORF -o /tmp/f1/r.jpg --no-sidecar --backend gpu --timings; done
for i in 1 2 3; do $B render /tmp/f1/a.ORF -o /tmp/f1/r.jpg --no-sidecar --backend cpu --timings; done
```

Report all six tables. Say which lines take most of the time, and whether the GPU's start-up
(`gpu: context`, `gpu: pipelines`) is still in seconds.

## 5. Denoise on the integrated GPU

On Gentoo denoise took **20.8 s** on this GPU against 0.23 s on the AMD card. Time it again,
with its memory:

```sh
D="--no-sidecar --set denoise.enabled=true --depth 8"
for b in gpu cpu; do /usr/bin/time -f "$b: %e s wall, %M KB max" $B render /tmp/f1/a.ORF -o /tmp/f1/dn-$b.png $D --backend $b --timings; echo "exit $?"; done
magick compare -metric AE -fuzz 0.5% /tmp/f1/dn-gpu.png /tmp/f1/dn-cpu.png null: ; echo
```

If you have `hi.ORF`, run the same two renders on it. Quote the `--timings` tables in full (the
line `gpu: normalize to demosaic` holds denoise).

## 6. Every module at once

The modules added since the last round (lens, crop, retouch, local contrast, colour grading,
vignette, a masked exposure), on one copy:

```sh
cp /tmp/f1/a.ORF /tmp/f1/m.ORF
$B edit /tmp/f1/m.ORF set denoise.enabled=true local_contrast.enabled=true colour_grading.enabled=true sharpen.enabled=true vignette.enabled=true crop.angle=2
$B edit /tmp/f1/m.ORF mask exposure:shadows add luminance 0 0 25 45
$B edit /tmp/f1/m.ORF set exposure:shadows.ev=-1
$B edit /tmp/f1/m.ORF retouch add circle 0.5 0.5 0.02
cp /tmp/f1/a.ORF /tmp/f1/bw.ORF && $B edit /tmp/f1/bw.ORF set black_white.enabled=true
for b in gpu cpu; do $B render /tmp/f1/m.ORF -o /tmp/f1/m-$b.png --depth 8 --backend $b --timings 2>&1 | tail -25; done
for b in gpu cpu; do $B render /tmp/f1/bw.ORF -o /tmp/f1/bw-$b.png --depth 8 --backend $b 2>&1 | tail -1; done
magick compare -metric AE -fuzz 0.5% /tmp/f1/m-gpu.png /tmp/f1/m-cpu.png null: ; echo
magick compare -metric AE -fuzz 0.5% /tmp/f1/bw-gpu.png /tmp/f1/bw-cpu.png null: ; echo
```

## 7. Exports: profiles, CMYK, presets

```sh
$B render /tmp/f1/m.ORF -o /tmp/f1/p3.tif --profile display-p3 2>&1 | tail -1
$B render /tmp/f1/m.ORF -o /tmp/f1/cmyk.tif --profile cmyk --depth 8 2>&1 | tail -1
for p in web instagram full print; do /usr/bin/time -f "$p: %e s" $B render /tmp/f1/m.ORF -o /tmp/f1/x-$p.out --export-preset $p 2>&1 | tail -2; done
```

Quote each line (size, format, profile, bytes, the time).

## 8. The darkroom without a window

```sh
$B darkroom /tmp/f1/m.ORF --timings --png /tmp/f1/drfit.png 2>&1 | grep info:
$B darkroom /tmp/f1/m.ORF --timings --png-100 /tmp/f1/dr100.png 2>&1 | grep info:
$B darkroom /tmp/f1/m.ORF --cpu --timings --png /tmp/f1/drfit-cpu.png 2>&1 | grep info:
$B darkroom /tmp/f1/m.ORF --mask exposure:shadows --png /tmp/f1/mask.png 2>&1 | grep info:
$B darkroom /tmp/f1/m.ORF --export --png /tmp/f1/export.png 2>&1 | grep info:
```

Look at each picture: the fitted photo, the 100 % view, the mask view (grey photo, yellow
where the mask is, no bands or stripes) and the export window over the photo. Copy
`drfit.png`, `mask.png` and `export.png` here as `round1-*.png`.

## 9. Switching photos and a held slider

These open a window by themselves and close by themselves:

```sh
for i in 1 2 3 4 5 6; do cp /tmp/f1/a.ORF /tmp/f1/t$i.ORF; done
$B darkroom /tmp/f1/t*.ORF --timings --tour 1500 2>&1 | grep -vE '^info:   ' | tail -60
$B darkroom /tmp/f1/t*.ORF --timings --tour 1500 --memory 50 2>&1 | grep -vE '^info:   ' | tail -60
$B darkroom /tmp/f1/a.ORF --timings --drag 30 2>&1 | tail -30
$B darkroom /tmp/f1/a.ORF --timings --drag 1500 2>&1 | tail -30
```

Report the lines and the slowest switch of each run. If a window does not open at all on
COSMIC, quote the error and the `wayland-info` list of step 0, and skip to step 11.

## 10. The window, with the author at the keyboard

Ask the author to sit at the laptop. Start:

```sh
$B darkroom /tmp/f1/m.ORF /tmp/f1/t1.ORF --timings 2>&1 | grep -E 'click|slow turn|warn|err' | tee /tmp/f1/clicks.txt
```

Ask them to do, in this order, and to say what they saw after each:
1. **The window on COSMIC**: does it open at the right size, sharp (not blurred by scaling),
   with Bayerz's own title bar? Do move (drag the bar), maximise (double click), minimise
   and close work? Does the cursor change over the edges and over the photo?
2. Press **Z** (100 %), then Z again at once, before the sharp view arrives; then again slowly.
   Does the picture follow? Pan with the mouse.
3. Drag the Exposure slider slowly for a few seconds: smooth or jerky?
4. Open the shadows exposure's mask (its row in the layers), press **M**: the yellow view.
5. Press **C** (crop) and drag a corner, then **Enter**. Press **Q** (retouch) and click on a
   small spot of the photo.
6. Press **Ctrl+E**, the export window. Pick Web 2048, change the size, press **Export**. Does
   the bar under the photo say it was exported, and is the file in the folder it named?
7. Type text in a field (an export name, or F2 on a layer): do the keys come out right,
   including the author's own keyboard layout?
8. Switch tabs between the two photos a few times.

Close the window and put `clicks.txt` in the report with the author's words for each point.

## 11. Bench (quiet machine, in the background)

```sh
zig build bench -- --save > /tmp/f1/bench.txt 2>&1     # several minutes, wait for the end
```

Copy `/tmp/f1/bench.txt` and the baseline it wrote (`bench/baselines/<hostname>.zon`) here as
`bench-YYYY-MM-DD.txt` and `fedora-YYYY-MM-DD.zon`, then `git checkout bench/baselines/` if
`--save` changed a tracked file and `git status` to check nothing else changed. Quote the
table, in particular the `gpu.*` and denoise cases.

## The report

Write `docs/fedora_laptop/machine-specs.md` (step 0, plus the Zig and Mesa versions) and
`docs/fedora_laptop/report-YYYY-MM-DD.md` (today's date), sections in this order:
**Summary** (five lines: build, tests and GPU counts, the main finding, what you could not do)
· **Machine** · **Setup** (1) · **Build and tests** (2) · **GPU ≡ CPU** (3) · **Render phases**
(4) · **Denoise** (5) · **Every module** (6) · **Exports** (7) · **Darkroom without a window**
(8) · **Switching and dragging** (9) · **With the author** (10) · **Bench** (11) · **Anything
odd** (a failure, a warning, a surprising number, something that behaved otherwise than this
file says). Then delete `/tmp/f1/`, set the power profile back if the author wants, and tell
the author the report's path.
