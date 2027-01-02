# Bug log

Anomalous behaviour, strange cases and open questions: things seen once, or not explained, or
explained only partly. A line here is a lead, not a verdict. When one is solved, move it to
"Solved" with the cause and the commit; when one is not reproducible after a real attempt, say
so and leave it open.

Entry format: **title**, date and version seen, area, what happened, what was tried, status,
what to do if it shows again.

## Open

### Panasonic FZ1000, FZ1000 II, CM1: the level under ISO 125 not seen on a file (2027-01-02, 0.16.10, raw)
Adobe keeps 4095 at ISO 80 and 100 on them (and on the Leica V-LUX Typ 114 and V-Lux 5), while the same kind of sensor stops lower there on the FZ2000, LX10 and TZ100 (Adobe's own values) and on the TZ200 family
(3521 at ISO 100, measured on a TZ220D; Adobe says 4095 there too). If theirs does as well, burnt highlights turn pink at ISO 80 and 100. To check with one file each.

### Panasonic LX2, LX3, LX5, FZ200, L1: values from the Leica twins (2027-01-02, 0.16.10, raw)
No CC0 sample of their own. Adobe gives the twins' files the same matrices once renamed; the Panasonic files themselves were never opened.

### ORF at LOW on the author's OM-1: not seen (2027-01-01, 0.16.7, raw)
The default exposure now comes from ImageProcessing 0x0805 (second number n: 0.5 + log2(256 / n), as Adobe's converter does on every sample and on files changed by hand). The E-M10 III and IV write 512 at ISO 100, a
stop under their 256. No OM-1 file under ISO 200 in the archive: to check with one at LOW 80 or 100.

### The E-M5's white is measured on one file (2027-01-01, 0.16.7, raw)
Clipped sites at 3789-3792 (ISO 200), Adobe's white 4000: the database has 3785. To check on a second E-M5 and at other sensitivities.

### Windows: 14 tests of the whole suite fail under Wine (2026-12-31, 0.16.5, port; 22 and 2 crashes before 0.16.6)
The first time the whole suite was run for Windows (`zig build test -Dtarget=x86_64-windows -fwine -j1`): 22 failed and 2 crashed. 0.16.6 wrote paths the same way on every system (`core.path`): the Library's folders,
index, scans and pairs work. Left, with their modules run again one by one on 2027-01-01:
- darkroom, 8: three of `sources` (`branch` joins with `\`: issue #2), two of `filing` (Wine: `Dir.access` with a relative path never finds the file), two of `logging` and one of `exports` (Wine: file locks are not implemented);
- library 2 and export 1 (`folderFor`): the tests expect `/` (issue #3); export's `fileBeside`: Wine's `Dir.access`;
- command line, 2: `batch` (Wine's `Dir.access` again); `dump --json` to a path that is not UTF-8, which Windows cannot have: the test should be skipped there.
The darkroom's tests take about seven minutes there with 20 s of processor: something waits, not looked for. Whether a real Windows does the same as Wine is not known.

### X-Trans: a burnt green in the very corner stays at its clip (2026-12-28, 0.14.17, kernels)
From the review before 0.15.0, by reading. Where the pattern puts four greens in the corner of the picture, a clipped one there finds no other colour beside it
(`highlights.siteIn`) and is not rebuilt. One site, the same on card and processor. Not fixed: the cure is in the inner loop of every highlight.

### A CR3 of a kilobyte can claim 200 megapixels (2026-12-28, 0.14.17, raw)
It decodes to a flat grey picture, 400 MB at most, in the isolated helper. Empty bands are legitimate and a dark C-RAW is tiny: no safe minimum is known.

### DNG: compressions not read, a phone's local brightening not followed (2026-12-27, 0.14.14, raw)
JPEG XL (52546: the S901E sample), lossy JPEG (34892), deflate and floating point are refused. ProfileGainTableMap, which the iPhone 12 Pro's and the S22 Ultra's
files carry, is not applied: Bayerz takes the default exposure (+3 EV on the Samsung) alone. Beside the JPEG in each
file Bayerz's picture is darker and flatter (mean 0.40 against 0.50, and 0.26 against 0.45).

### Files of several frames: only the first developed (2026-12-27, raw)
Pentax's Pixel Shift (four frames moved by a photosite; Adobe's converter merges them) and the two frames of Fujifilm's EXR bodies, X10, X-S1 and XF1 (half the
photosites each; Adobe's DNGs keep both). Said since 0.14.13. Merging them would give more detail and less noise, or more highlights.

### X-Trans: a site between two classes of the demosaic (2026-12-26, 0.14.10, kernels)
On noise alone (a test's picture) 4 pixels of 118 437 differ between card and processor, by up to 0.006 of white: a rounding puts the site in one class or the
other. In the plain develop too, so not of the denoise.

### Fujifilm X-A5: more of the picture than the camera's JPEG (2026-12-25, 0.14.9, raw)
With its zoom at the wide end Bayerz shows about 4 % more than the JPEG on each side (0.4 % on the X-A3): the camera enlarges more once the
distortion is undone. The shape was only checked against Adobe's (13 pixels apart at the corner of 7200, the scale put aside). Kept: nothing recorded is lost.

### Super CCD files are refused (2026-12-25, 0.14.9, raw)
Their photosites lie at 45 degrees: a demosaic of their own. 12 samples kept in the test folders (S2 Pro, S3 Pro, S5 Pro, S5000 to S9600, S100FS, DBP).

### Pentax: lens distortion not corrected (2026-12-25, 0.14.7, raw)
The lens is named since 0.16.9. The distortion is probably in the note's 0x0236: three groups of three 16-bit numbers and a power of two (10) from byte 7, the
first all zeros when Distortion Correction is off, the other two when the aberration's is off too. K-S2 with the DA* 50-135 at 50 mm: 52, -66, -151, and its
JPEG reads the photo at 0.9965 of the radius in the centre, 0.9907 at 0.875. One shot with the correction on is not enough to tell the formula:
more samples needed (any K body with it on, at several focal lengths). The Q writes another table there.

### Samsung NX1 and NX500: lens distortion not corrected (2027-01-01, 0.16.9, raw)
Their JPEGs are corrected (centre read at 0.989 and 0.990 of the radius, 0.998 at 0.875) but the fields of the other NX (0xA050, 0xA057) say nothing, and
Adobe's converter writes no correction either. Not found elsewhere in the note (0x00A0, 0x00C0 looked at by eye).

### Lens numbers shared by several lenses are not named (2027-01-01, 0.16.9, raw)
Pentax's 3 44, 3 255, 8 255 and 11 more, most of them Sigma's and Tamron's. The focal length and aperture of the shot could choose between some of them.

### Nikon Z 6II lossy files: not identical to LibRaw (2026-12-25, 0.14.6, raw)
Two lossy files have coded values past the end of the camera's curve, on clipped highlights. Bayerz gives the curve's last
value (4095 or 16383), LibRaw the coded value itself (1025, 4097: a dark dot in the highlight). Kept as it is; the page of
supported cameras says "not verified" for this body because of it.

### Nikon Coolpix P330: lens distortion not corrected (2026-12-25, 0.14.6, raw)
Its JPEG is corrected (up to 0.7 % at 0.625 of the radius), but the raw IFD has no private note (0xC7D5), where the B700, A1000, P950, P1000 and P1100 write their curve
(read since 0.16.9). The P7700's and P7800's samples were shot with the correction off.

### Canon PowerShots: some distortion left near the corners (2026-12-28, 0.14.17, raw)
The curves in 0x4015 give 93 to 100 % of what the cameras do. Left, at the wide end: G7 X Mark III 1.5 % of the radius at 0.78 (its true map lies halfway between
the curve read at the recorded and at the corrected radius; the SX70's does not), G9 X Mark II and G1 X Mark III 0.6 to 0.9 % at 0.85 (`r - d/(1 + f/2)` fits the first, the
second colour's curve the other). No one form fits all: `r/(1 + f)` kept. Two words after the size (43, -89 on a G7 X) are not the optical centre: moving it changes nothing.

### Canon: when the borders are kept is deduced, not read (2026-12-28, 0.14.17, raw)
The cameras enlarge the corrected picture to fill the frame, but not with the RF-S 18-45 and the RF 28 mm f/2.8, nor with a compact's barrel. No field was found that says it: Bayerz takes
an RF or fixed lens whose borders would need more than 1 %. An RF zoom with a strong barrel and the correction optional (24-105 L at 24 mm) may
come out cropped a little tighter than its JPEG. No sample to try. Also 0.26 % of zoom on an M6 Mark II (15-45 at 22 mm), cause not known.

### Canon R50, ISO 32000: the graphics card and the processor differ by up to 8 steps (2026-12-25, 0.14.8, gpu)
On a few 8-bit samples of one C-RAW file; 3 on the R100's, 2 on the 200D II's; 26 other files stay within one. Probably the same as the M3 below.

### One test failed once under load, not named (2026-12-25, before 0.14.8, tests)
Debug tests, safe tests and memcheck run together (load 20, 12 of 15 GB of memory used), the safe run stopped half way: the debug
run ended with 1 of 1501 tests failed and no name in its log. Run again alone, debug and safe: all passed. Cause not known. Run the
gates one at a time (`-j2`), and keep the whole log.

### Canon M3: the graphics card and the processor differ on 15 samples (2026-12-25, 0.14.5, gpu)
One EOS M3 file: 15 of 72 million 8-bit samples differ by more than one step, 22 at most; 11 other models have 1 to 3 such
samples. Probably a choice of the demosaic falling on the other side of a threshold, as on the OM-1. Not looked into
sample by sample.

### Canon white levels: the 40D is lowered by hand (2026-12-25, 0.14.5, raw)
Adobe's white is 16100 from ISO 200, but a file at ISO 200 clips at 13825. The database has 13600 (12600 at 160, 320…).
The 7D, 450D and others follow the file's own white when it is lower. To check with more clipped files.

### The window's own program has no tests (2026-12-23, 0.13.0 close, darkroom)
`App` in `darkroom/app.zig` is made only by its `run`, with its lanes, pool, developer and
platform: what it decides between frames (which tab closes, when a file request starts, what a
quit does) is tested only through the parts it calls. Five of the 0.13.0 review's findings were
there; two more in 0.13.12's (the keys behind the presets' sheets, a restart after the window was
closed), and one in 0.14.0's (a linked folder's exports). To do: an `App` made headless in a test (the `--png` paths already run it without a
window), then tests for `leaving`, `filing_next`, `quitSheet`, `showLibraryPhoto`, `closeTabsOf`.


### The Library viewer's backdrop is plain, not the blurred grid (2026-12-20, 0.12.18, library)
The quick look's design (mockup B) had the grid blurred behind the photo. The renderer paints
tile by tile, each pixel on its own, so a blur of what is under a float needs a pass of its
own over the finished frame. Since 0.12.19 the grid is not even built under the open viewer
(it slowed it); it only shows while the photo grows or shrinks. To do if the author wants it:
a backdrop pass in the renderer.

### Some clicks in the Library take 0.3-1 s to show (2026-12-18, 0.12.4, library)
The author's first live test (`--timings`, `fotografia/test`, thumbnails being made) logged
most clicks shown in 4-20 ms, but four at 290, 409, 513 and 959 ms ("frame handed over"; the
compositor, buffer and GPU waits all ~0, so the time is on the window's thread). The 290 ms
one opened a photo; the others are not known (going into a folder?). Suspects: listing a
folder on the disk, `listThumbnails` (an index lookup and a path join per photo), the grid's
first frame resampling every visible thumbnail (`Entry.at`). Also "155 photos ready in 25 s"
(161 ms a photo, against 112 measured alone): the darkroom was used meanwhile (paused), to
confirm. To do first in 0.12.5: time each of those steps (`--timings` lines) and move the slow
one off the window's thread.

0.12.5: every part of the window's turn is already timed ("slow turn" over 10 ms) and none was
logged, so the time was not spent on the window's thread. The measure itself was wrong: a click
that changes nothing on screen (one on a cell already chosen, the first of a double click
whose second opens) left the click waiting, and the next frame that changed anything (a
tooltip appearing after its delay, a thumbnail made, the progress line) was counted as its
answer. Now such a click logs "click: nothing to show" and is dropped. Also new lines: "library:
FOLDER listed in X ms", "thumbnails: N photos given in X ms". Here: 5 photos given in
< 0.1 ms. Left open until the author's next live test confirms no click above ~30 ms.

### Camera previews and Bayerz's thumbnails differ in brightness (2026-12-18, 0.12.4, library)
On the OM-1 the camera's JPEG (the provisional thumbnail) is visibly brighter and warmer than
Bayerz's own neutral start, so a thumbnail "jumps" when Bayerz's replaces it. Expected (the
camera's look vs AgX with the camera's exposure), but worth the author's eye: if it bothers,
the preview could fade into Bayerz's own. Not a defect.

### A Windows test binary stalled under Wine once (2026-12-18, 0.12.0 close, tests)
At the 0.12.0 close `test-windows -fwine` reported "test runner failed to respond for
1m47.273ms" for one test binary (which one is not named), right after a night of corpus and
fuzz. The rerun passed every step. Wine's start-up of a fresh prefix, or a GPU test meeting
winevulkan, are the suspects. If it shows again: run each test binary under `wine` by hand to
name it.
Again at the 0.13.0 close (2026-12-23), beside memcheck and a build: `bz_analysis`'s binary, 8
tests with no GPU in them, 1m59 without an answer; alone it passed in 23 s, almost all of it
Wine's start. The rerun of the gate passed. It is Wine starting under load.
Again at the 0.15.0 close (2026-12-28), beside the corpus and two fuzz runs: `bz_modules`' binary; alone its 12 tests take
12 ms once Wine is up, and the rerun passed. Start Wine before the gate, or run the gate alone.
Again at 0.13.12 (2026-12-24), twice while the corpus ran, another binary each time (`pipe`, `analysis`), each
passing alone in 2 s; on the quiet machine the step passed whole. Run it with nothing else going.
Again at the 0.16.0 close (2026-12-30), twice on a quiet machine: `describe`'s binary, then `edit`'s. Alone each passes in less than a second, and the
step with `-j1` passed whole: it is several test programs starting under Wine at once. **Run the gate with `-j1`.**

### Retouch workgroup weights are guessed (2026-12-18, 0.12.0 close, gpu)
The phase review found that a retouch spot's fill pass loops over up to 8192 path segments
and 128 ring points per pixel while its batches counted a flat 16 ns a workgroup: one batch
could run for seconds (the UHD 620 was reset at 640 ms). `retouch.groupWeight` now scales the
cost (one plain invocation per 8 loop steps), but the factor is not measured. To do on the
laptop's next round: a long lasso heal at full size, `--timings`, kernel log for resets.

### Chromatic aberration costs ~275 ms on the CPU (2026-12-17, 0.11.49, kernels)
At the 0.12.0 close `kernel.develop_20mp` (CPU, default options) read 946 ms against 509 at
0.11.0; benching tags alone put +275 ms at 0.11.21 (raw chromatic aberration, lateral and
fringe on by default), 29 % of the CPU develop. Its changelog measured the GPU only (+2-8 ms)
and the estimate on the CPU (~21 ms). The CPU is the fallback (the laptop's UHD 620 renders
≈ CPU): worth a look at the CA kernel's CPU path (threads? a per-pixel search?) before the
laptop's next round. To do: profile `develop` stage by stage on the CPU (`perf`).

0.14.16 (2026-12-28), stage by stage on two OM-1 photos (Ryzen 7 5700G): reading the shift 7-11 ms, correcting it 68 (only when there is one), purple fringe 79-111,
so ≈ 160 ms at most, not 275. The fringe now reads its neighbourhoods by vectors and takes logarithms only near an edge: 55-87 ms, same picture to the bit. What is
left is mostly memory (planes of 80 MB made and copied): copying them on every core gained nothing. Next, if it matters: bands that keep only the rows they need.

### Adobe's converter skips Panasonic's distortion on the newer bodies (2026-12-17, 0.11.48, raw)
On the GH5 Mark II, GH6, GH7, G9 Mark II and S5 files the DNG converter 19.0 writes an identity
WarpRectilinear for green (only red/blue lateral CA), though tag 0x119 says the correction is on
and its terms are large (GH7 12 mm: about 9 % at the corner). On the older bodies it applies
exactly Panasonic's model (Bayerz agrees within 0.1 px). Bayerz applies it everywhere: against
each body's own JPEG (edge maps, NCC) the corrected render lines up 15-30× better than the
uncorrected one on GH5, GH5 Mark II, GH6 and GH7. Why Adobe skips them is not known (its own
lens profiles?). If an author's photo looks over-corrected on one of those bodies: compare with
its JPEG at the corners first.

### Panasonic format 7 (S5) decodes slower than LibRaw (2026-12-17, 0.11.48, raw)
65 ms against LibRaw's 40 for 24 MP (`decode-bench`, the zero scan included, about 3 ms): the
plain chunk loop shifts a u128 per sample. Not MFT; to try if a full-frame user appears: a
per-chunk unrolled unpack, or rows on several threads.

### GF1, GH2, GH5, G9 white levels not measured (2026-12-17, 0.11.46, raw)
Their samples in the archive clip nowhere (GF1, GH2, GH5) or at 4095 (G9), so Adobe's white
is kept (GF1 3986, GH2 3800). The GH1, with the GF1's sensor size, clips at 3982: the GF1
probably does too, 4 below Adobe's value. To do: a clipped GF1/GH2/GH5 file each, then
measure like the GH1.

### A Hasselblad L2D-20c DNG says it is wider than its data (2026-12-17, 0.11.45, raw)
`test/DJI RAW IMAGES/Hasselblad - L2D-20c - 16bit (4_3).tiff`: ImageWidth 5376, but its one
strip holds 41 775 360 bytes, 5280 × 3956 × 2 (5280 = the ActiveArea's right edge). Refused as
"dng strip or tile too short", before and after 0.11.45. Possibly a rewritten sample, not the
camera's own file; LibRaw's reading not checked. To decide: read a strip shorter than the
declared width when it is exactly the active width, or ask for an original file.

### Frames wait ~1 s for a buffer on an integrated GPU (2026-12-15, 0.11.41, present)
- **Seen**: laptop round 2 (UHD 620, COSMIC): tab switches slow every few times, pan lags;
  `click: frame handed over` with `buffer 1000.4`/`1000.7`/`1001.1` ms and `gpu` 1-1.8 s.
- **Lead**: `awaitReaders` (dma-buf fence poll) times out at exactly 1 s: the compositor's
  read of our last buffer, and our own frame's copy (`gpu` 1-1.8 s: same queue), wait behind
  our develop batches on the one GPU.
- **0.11.42**: on a non-discrete device, recordings of other threads finish what they sent and
  hold their next batch while the window's thread makes a frame (≤ 100 ms a batch;
  `gpu: left to frames` under `--timings`). Global queue priority not tried: it would lower
  our own frames too (one queue). Not measurable here (discrete card). **Next**: round 3; if
  frames still wait, a single batch may itself be long on the UHD 620 (≈ 100 ms estimated):
  then smaller batches on integrated devices (`bench --gpu-batch-us` to price them).
- **Round 3 (2026-12-17, `report3-2026-12-17.md`)**: the author: "più reattivo, tutto sommato
  accettabile". Frame `gpu` 20-30 ms (was 1-1.8 s), one 579 ms; `buffer` waits 4 of 29 (one
  1000 ms, was 14 over 1 s of 58). `left to frames` up to 2.9 s a develop (the preview lands
  later while frames stream: the trade-off chosen). Batch size priced: 250/default/2000 µs
  equal within 1 % (so the `gpu.*` +13-18 % against round 1 is run order/heat, not batches).
  **Still open**: four hand-overs of 1.24-1.51 s with `buffer 0, gpu 20`, after a stream of
  34 ms "present" turns: the time is outside the parts the click line names; next laptop
  round, log the turns between the release and the hand-over (frames shown, build time)
  before guessing. Plain render GPU 6.2-6.4 s vs CPU 5.5-5.8 s on the UHD 620 (normalize to
  demosaic 2.4 s, input colour to AgX 2.3 s), pictures equal (481 px at 0.5 %): hardware,
  not chased.

### Laptop round 1 (Fedora COSMIC, 0.11.40): what stays open

- **After a lost device, `free` takes 1.6-3.5 s** (the UHD 620, i915): the clean-up of a
  context whose device was reset. Not reproducible here; look again if round 2 still loses it.
- **CPU `render` 5.3-7.0 s against Gentoo's 3.3 s** on the same laptop, shrinking run by run,
  with the performance governor; 3.7 GiB RAM with swap already in use (Firefox closed after).
  Not a bug of ours yet: compare in round 2 with nothing else open.
- **The `print` preset writes 16-bit TIFF in sRGB from `render`** (the window uses Settings'
  profile, `render` never reads `settings.zon`): as decided in 0.11.40, to confirm.
- **`vulkaninfo` warns the Intel ICD lacks two `VK_KHR_display` functions**: the driver's,
  nothing Bayerz calls.


### Export window: what was decided alone (0.11.40, to confirm)

- **Decided**: a sheet over the darkroom like Settings (Ctrl+E, gear menu "Export…"), laid out
  as `tb_export_dark.png`; built-in presets Web 2048 (JPEG 90, long edge 2048, screen),
  Instagram 4:5 (fit **within** 1080 × 1350, no crop: a landscape stays 1080 × 810), Full size
  (JPEG 95, Settings' profile, no sharpening), Print TIFF (16-bit, Settings' profile, print);
  saved presets in `export-presets.zon` beside `settings.zon`, with the recipe last exported
  with (`.last`), so the window opens as left; **an export never writes over a file** (`_2`,
  `_3` added) and the folder is made when missing; folder field: empty = beside the RAW,
  relative = under the RAW's folder, absolute or `~/`; name fields `{name}` `{variant}`
  `{date}` (an unknown field is refused, not written as is); names and folders ~~ASCII
  only~~ any printable UTF-8 since 0.11.41 (the author, 2026-12-15: "ovunque"); the export runs on the developing lane (previews wait for it,
  ≈ 0.1-0.5 s), with the edit as it was when Export was pressed; done or failed said in the
  bar under the photo for 8 s (failed 24 s), not a toast; no estimated file size (only what
  was written, measured); no ICC file in the profile menu (built-ins and CMYK); "Signed" is
  the Software tag only (no Artist field of our own yet); `render --export-preset` reads the
  same presets but uses **sRGB where the window uses Settings' profile** (render never reads
  `settings.zon`); `-o`'s extension wins over the preset's format.
- **Not checked live**: the window on the author's screen (one look at PNGs only), typing in
  the number fields (live, the linked side follows at once), the folder menu, a cold photo
  (its RAW let go) waits to be shown again before its export runs, an export whose tab is
  closed before it runs is dropped silently.
- **Fixed on the way**: the sidebar's keys (C, G, V…) no longer act behind an open sheet
  (Settings, shortcuts, the export window).

### Colour profiles: what was decided alone (0.11.39, to confirm)

- **Decided**: EXIF ColorSpace 0xFFFF (uncalibrated) is taken as Adobe RGB, anything else as
  sRGB (cameras offer no other; the InteropIndex R03 and Olympus' own 0x0507 not read); the
  JPEG beside the RAW is assumed made with the RAW's setting (its own EXIF not read); `render`
  does **not** follow Settings → Export colour profile (scripts give the same files on every
  machine; the export window will); the setting offers built-ins only (no `.icc` file yet);
  the Info tab's Colour group always shows Working/Screen/Export, the camera row only when the
  file says; PNG 16-bit by default only for prophoto/rec2020 (Display P3 and Adobe RGB stay 8);
  the banding note on stderr, not in `--json`.
- **Not checked**: Match's result on the author's Adobe RGB photos by eye (unit test only).

### CMYK: what was decided alone (0.11.38, to confirm)

- **Decided**: the word is `cmyk` (one generic press, "Bayerz Generic Coated (CMYK)"), not
  named after FOGRA39 since no FOGRA data was used (aims of ISO 12647-2 typed in, model ours);
  300 % total ink (FOGRA39 profiles allow 330 %: safer for unknown presses); medium GCR;
  perceptual intent with black point compensation, no choice of intent; the profile made at
  each run (≈ 0.14 s) rather than shipped as a file; 16-bit TIFF by default as for RGB (print
  shops often ask 8: `--depth 8`); ≈ 513 KB of profile in every CMYK file.
- **Not done**: a soft proof in the darkroom (paper white, black lifted, out-of-gamut marks);
  colorimetric/saturation intents; an ink limit or GCR of one's own; a profile's own
  `clrt`/`targ`; DeviceN/multi-ink, grey output; PNG cannot hold CMYK (refused).
- **Compared with lcms** (ImageMagick `-profile`): the same colour once printed (RMSE 0.04 %
  and 0.23 % back to sRGB) but ink splits 0.7-3 % RMSE apart, most in dark greys where black
  takes over (trilinear cube here, tetrahedral there; two interpolations each). If a print
  shop reports a K plate unlike Photoshop's, look here first; a tetrahedral cube is the lead.
- **exiftool -validate** on a CMYK TIFF adds "Invalid value for PhotometricInterpretation"
  (5, separated, an extension to baseline TIFF): libtiff, ImageMagick read it.

### Metadata in exports: what was decided alone (0.11.37, to confirm)

- **Decided**: metadata on by default for `render`/`preview`/batches, GPS off by default on
  the command line too (`--gps` to keep it; the roadmap only said "off in the export
  window"); `--no-metadata` drops Bayerz's name as well; no ModifyDate/DateTime written (the
  file would change with every run); serial numbers (body, lens) kept; Artist/Copyright copied
  from the camera, no field of one's own yet ("signature" in the export window).
- **Not done**: the darkroom's info panel does not show the position (only `info` does); no
  XMP (title, keywords, rating): none is read yet; maker notes are not copied.
- **exiftool -validate** on our TIFF says "Invalid value for IFD0 tag 0x0103 Compression"
  (8, Adobe Deflate): pre-existing, every reader we tried opens it; JPEG and PNG validate OK.

### Output profiles: the darkroom always shows sRGB (0.11.36, by design for now)

- **Seen**: `render --profile display-p3` (or wider) keeps colours sRGB clips, but the
  darkroom draws the photo in sRGB, so those colours are never seen while editing, and a
  wide-gamut screen shows the sRGB picture.
- **Next**: the author's screen (Asus PA278QV) is sRGB-gamut (EDID), so sRGB is right there;
  0.11.39 shows the spaces in the Info tab. A screen profile and soft proof wait for a
  wide-gamut screen (compositor colour management or a file in Settings).

### Output profiles: table curves encoded within 6e-5 (0.11.36, by nature)

- **Seen**: a profile file whose curves are tables (most measured display profiles) is
  encoded within 6e-5 of the exact inverse (four 16-bit steps), parametric curves within
  3e-6: the 4096 samples over √light miss the kinks between the table's own points. Below
  2^-12 of white a table's 16-bit stairs dominate (the exact inverse jumps).
- **If it matters**: more samples (8192 doubles the 65 KB table) or sampling at the table's
  own points.

### Black and white: no "+ Save" for a look of one's own (0.11.35)

- **Seen**: the agreed grid ends with "+ Save" (a look of one's own); 0.11.35 shows "+" with
  nothing changed and "Custom" once something moves, and saves nothing.
- **Next**: with module presets of one's own (one store for every module's looks), then the
  tile saves the layer's values under a name and shows it in the grid.

### Black and white: grain faint at Fit (0.11.35, by nature)

- **Seen**: the grain is fixed to the photo's pixels and its size is in full-size pixels, so a
  fitted view (13 % on a 20 MP photo) averages it out; it shows at 100 %. The look thumbnails
  show none.
- **If the author wants it**: a preview that keeps some grain at small scales (as Lightroom
  does) would no longer match the export; ask first.

### Retouch: no panning by drag while the tool is on (0.11.34, by design for now)

- **Seen**: 2026-12-12: with **Q** on, a drag on the photo draws around something (a lasso),
  so it no longer pans. Zooming with the wheel at the pointer still moves around; the wheel
  over a spot sizes the spot instead.
- **If the author wants it**: Space held to pan (as in other editors), or the middle button.

### Retouch: a spot's effect shows only once let go (0.11.34)

- **Seen**: 2026-12-12: dragging a spot or its source moves the outlines at once, but the
  photo is developed again only when the drag ends (one history entry). A held Feather or
  Opacity slider likewise.
- **If it feels slow**: show the moved spot as a pending change while held (as masks do).

### Retouch: "Show dust" not built yet (0.11.34)

- **Seen**: the agreed look has a "Show dust" switch (a high-pass view that makes specks stand
  out); it was left out of 0.11.34 rather than shown doing nothing.
- **Next**: a view of the develop (strong high-pass on luminance), GPU ≡ CPU, its switch in
  the strip and the row.

### Mask panel: the picker on a named mask reads the layer's stage (0.11.33)

- **Seen**: 2026-12-12, building the panel: a layer made of a named mask alone changes that
  mask in place, and **Pick from the photo** sets its ranges from the photo as the layer reads
  it (after the adjustments before it), while a named mask is read on the input picture
  (before any exposure). The same held already for **Save as a named mask** (ranges picked on
  the layer, kept as a named mask). Small when no exposure comes before the layer.
- **If it matters**: sample with the plan that reads named masks (`Making.named`'s picture)
  when the panel edits a named mask.

### Masks tab: Edit is greyed on a named mask no layer uses (0.11.33, by design for now)

- **Seen**: 2026-12-12: the panel always edits a layer's mask, so a named mask no layer uses
  cannot be opened in it (its tooltip says to pick it under Start from first).
- **If the author wants it**: a panel on the named mask alone (its picker reading the input
  picture), with no layer.

### The darkroom froze after undoing a straighten (0.11.28, not reproduced)

- **Seen**: 2026-12-12, by the author, ReleaseFast build from `zig-out` with `--timings`, crop
  tool on `test/selezionate/_6140049.ORF`: a level line drawn by mistake (34.66°), then (the
  sidecar says) undone at 09:16:51; the window kept showing 34.7° and answered nothing. Last
  log line `slow turn: present 56.2 ms`, then nothing (not even the click lines, logged only
  when a frame is shown). Ctrl+C did not end it (fixed in 0.11.29, see Solved), Ctrl+Z stopped it.
- **Read from `/proc`** (ptrace refused, `ptrace_scope` 1): 18 threads, main thread 0.33 s of
  CPU in 4 min: a wait, not a spin. Leads: the loop waiting for `frame_ready` with no timeout
  (`unshown and !ready`) when no frame callback comes; the lane; GPU context.
- **Tried**: `--drag-sweep crop.angle=34.66..0` on a copy: fine. ReleaseSafe build under gdb,
  the author undoing several times: fine. Reinstalled 0.11.28 ReleaseFast for more use.
- **If it shows again**: run under gdb from the start (`gdb --args bayerz darkroom …`,
  attaching later is refused), then `thread apply all bt`; or `sudo gdb -p PID`.

### Drawn masks: a path's feather is not drawn on the photo (0.11.29)

- **Seen**: 2026-12-12, building it: the ellipse shows its fade as dashed curves, the path
  only its line; its Feather is a slider on the strip (the yellow view shows it while dragged).
- **To decide** with the author: a dashed outline at the feather's distance (an offset of the
  curves, dragged to set it), or the slider is enough.

### Drawn masks: Alt to break a path's handle may be the desktop's (0.11.29)

- **Seen**: 2026-12-12, by design (as Illustrator); some desktops move windows on Alt+drag
  (KDE uses Meta by default, GNOME Super; older or tuned setups Alt).
- **If it is taken**: another modifier (Ctrl) or a double click on the handle.

### Drawn masks: only the edited shape shows its outline (0.11.27)

- **Seen**: 2026-12-12, building it: the other shapes of the open mask are rings at their
  centres; their outlines show only once picked (a press on the ring). The yellow view shows
  the whole mask while dragging.
- **To judge with the author**: faint outlines for all shapes, as Lightroom's pins, or rings are
  enough.


### Lens: vignetting ≈ 0.1 EV over-corrected? Shading compensation On (0.11.24)

The axis (gains at r = i / 15 of the crop's half-diagonal) is **confirmed** on two flat fields
by the author (17 mm f/1.8, `test/lens-correction/`, 2026-12-11): uncorrected −1.22 EV at
r 0.95, corrected flat from r 0.3 to the corner, but +0.12-0.15 EV above the centre; a radius
scale of 0.95 fits best (±0.07 EV). The shots' light is uneven by ≈ 0.2 EV (a slope top right
to bottom left, a slightly darker centre), so the 0.1 EV is not proven. Also unknown: whether
Shading Comp. On (`0x050c`) changes the RAW or only the JPEG (the gains are dropped when On).
Next: a RAW+JPEG with Shading Comp. On, any scene, 17 mm f/1.8: the camera's JPEG then shows
its own correction to compare radially, and the RAW tells whether it was touched.

### Lens: masked denoise reads its mask without the lens (0.11.24, minor)

A masked raw denoise (older edits only: no longer offered) reads its mask on a superpixel
picture placed by `rawPlace`, which ignores the lens's warp: its mask lies a few pixels off
the corrected picture near the corners. Masks drawn after the lens are right.

### Lens: half-size previews read a few more neighbours (0.11.24, minor)

With a distortion recorded, a superpixel (half) view develops a slightly larger part of the
sensor around its area (what the warp reads, kept on whole cells), so its pixels differ from
the same area in the whole half picture by ≈ 6e-6 at most. Not visible. Also: the developed
part grows by the lens's reach even with the distortion switched off (a few pixels more work).

### Crop: no turning by a drag outside the box; each toggle of the tool develops again (0.11.25)

The angle is set by the slider, R or the strip, not by dragging outside the rectangle as in
Lightroom (the drag there pans or does nothing). Taking up or putting away the crop tool
changes what is shown (the whole turned photo vs the crop), so the preview and the sharp view
are developed again (≈ 0.1 s GPU at 20 MP): a flash of the older view between. Ask the author
whether either matters.

### Graduated density: a drag away from the guide only pans (0.11.22, by design for now)

With the tool on, a press that is not on the line, its handles or its edges pans (zoomed) or
does nothing (fitted). Lightroom draws a new gradient with such a drag. If the author misses
it: a drag on the photo away from the guide, while fitted, places the line where it starts and
turns it towards where it ends. Also to watch: the strip covers the bottom of the photo when
the line is placed low (move it, or hide the strip while dragging).

### Purple fringe leaves the teal rims of the other side of focus (0.11.21, by design for now)

On `_C110011` (M.17 mm at f/2.8, beech branches before snow, centre crop `--region
2300,1700,400,400`) the out-of-focus branches show magenta rims, which Low greys, and teal /
cyan-green ones, which stay: they lie between the blue sky's hue and foliage's, so the purple
test cannot take them without those. If the author finds them disturbing on real photos: a
separate "green fringe" option tested on foliage against sky, or the rim's colour judged
against both sides of the edge (a fringe has the colour of neither).

### Chromatic aberration: the corners are extrapolated (0.11.21)

The tiles reach r ≈ 0.85 of the half diagonal; the model's r³ and r⁵ terms carry the shift
to the corners. On the 17 mm series the five fitted terms agree from photo to photo (red a
1.75-2.1, blue a −1.47 to −1.68), and the largest shift is read at r = 1 (1.9-2.2 px). If a
photo's correction looks wrong only in its very corners, add corner tiles (smaller, or
overlapping the crop's edge) or clamp the radial terms beyond the last tile.

### Local contrast on a zoomed view: the part is developed alone (0.11.18, by design for now)

A view at 100 % (or any part, `render --region`) develops only that part: at its border the
coarse band sees less of the photo, and the pyramid's grid moves with the part's origin. On
`bivacco_camposecco`, a 1100 × 800 part against the same crop of the whole, at +100 on all
three bands: ΔE2000 mean 0.35, 95th percentile 0.97 (×10 the difference shows faint braids
along the panels' edges). Invisible by eye at the defaults; if the author sees the zoomed
view shift while panning, develop the part with a margin of about four coarse-band sizes
(~256 pixels of the full photo) and crop.
Author 2026-12-10, at 100 % on their photos: no shift seen while panning.

### Local contrast on the CPU: +0.8 s at 20 MP (0.11.18)

The CPU leaves out the brightness rounds no pixel is near, and still pays the whole pyramids
of each one left: +0.8 s on `bivacco_camposecco`, against +90 ms on the RX
6650 XT (which runs all 37). If the CPU path matters: a coarser grid on the CPU's preview, or
each round's pyramid only where its pixels are.

### Match leaves a single colour's hue alone: the camera's sky stays the photo's (0.11.17, by design)

`_A220004` matched to its camera JPEG: the measured distance drops from 0.022 to 0.002 and
the rocks take the camera's cooler cast, but the camera's purple-blue sky stays the photo's
teal-blue. A grading has one tint and one gain per zone; moving one hue is the equalizer's.
If the author wants it: a Match for the colour equalizer (hue / saturation per hue sector).

### The small JPEG reader is single-threaded: 156 ms for a 20 MP camera JPEG (0.11.17)

Most of a match from a JPEG beside the RAW (0.30 s against 0.13 s from the embedded preview).
Camera JPEGs carry restart intervals: each could be decoded on its own thread. Worth it only if
matches get frequent (several photos matched at once).

### Colour grading's zone view reads through the mask's refine (0.11.16, by design for now)

While a ribbon edge is held, the zone is shown as the instance's mask intersected with a
brightness range; a feather or blur on that mask softens the zone's view too, while the grading
itself weighs zones without it. Small difference on a refined mask; if the author finds the
view misleading, show the zone through its own stage (a zone plane in the kernel) instead.

### Colour grading on the CPU: +270 ms at 20 MP (0.11.16)

Twice the equalizer's: each pixel goes through AgX's curve (for the zone brightness) and
Oklab there and back. If the CPU path matters (laptop without Vulkan), a table of the
brightness by luminance (one entry per 1/64 stop) would take the curve out.

### The colour equalizer's nodes are fixed slots (0.11.15, by design)

Six per curve in the parameters (`saturation_1` … `saturation_6`, each with `_at` and
`_width`), a free one being value 0 at its own colour. A node dragged back to exactly its free
place with value 0 vanishes from the graph (it is free again). If more nodes are wanted, or the
author finds the keys clumsy on the command line, a list type in the parameters (wanted for
Retouch anyway) would replace them; sidecars would need a schema step.

### A Highlights mask's thumbnail looked black (0.11.14, during the work)

2026-12-10, darkroom. On `_C090003` (dim alpine dusk) a layer masked `luminance 55 75 100 100`
showed a black thumbnail although the mask view lit the sunlit ridges: the mask takes only a
thin ridge, its mean over each thumbnail pixel stayed under 25 %. Read 4× finer, averaged and
shown on a square-root scale, the ridge shows. Open: whether the author finds the scale honest
(a faint mask now looks stronger in the row than in the mask view). If it misleads, try a
max-of-block instead of the mean.


### A denoise's mask moved costs a whole denoise again (0.11.10)
- **Seen**: 2026-12-07, by design of the first version. Each change of a masked denoise's mask
  (or of the white balance, which its mask reads) makes the base again: the demosaic and
  every denoise, ~250 ms each on the RX 6650 XT for 20 MP (half level only in the preview).
  While a range is held the mask view needs no denoise, so dragging stays quick; the cost
  comes once at release.
- **Lead**: keep each instance's denoised mosaic (keyed by its settings and the view) and
  the original, so a mask change redoes only the blend and the demosaic (80 MB each at
  20 MP).
- **To do**: time it on the laptop (UHD 620: a denoise there was 20 s at full size); if the
  author finds the release lag in the window, do the lead.

- **0.11.13**: masked denoise is no longer offered in the darkroom (Raw denoise is unmasked,
  in DEVELOP); this only touches older edits that hold one. Close it if nobody meets it.
### The mask view of a denoise reads the demosaiced view, its effect the half picture (0.11.10)
- **Seen**: 2026-12-07, by design. A masked denoise's mask is read on a half-size superpixel
  picture of the raw; shown in yellow, it is read on the view (demosaiced when zoomed in).
  Ranges on a noisy area can differ a little at single pixels between the two; feathered
  masks agree.
- **To do**: if the author sees the yellow and the effect part ways, show the half picture's
  mask scaled instead.

- **0.11.13**: masked denoise is no longer offered in the darkroom (Raw denoise is unmasked,
  in DEVELOP); this only touches older edits that hold one. Close it if nobody meets it.
### Capture sharpening's auto radius: few points read high, half the photos fall back (0.11.7)
- **Seen**: 2026-12-06, `bayerz analyze` on the 14 OM-1 photos of `fotografia/test/`: 7 read a
  radius (0.71-1.00 px), 7 have fewer than 100 sharp points and use Radius (0.7). The two
  read from barely more than 100 points (`_4090016` 1.00, `_4230051` 0.97) sit near the top
  clamp; those read from many (`_5070034` 1 094 points: 0.71, `_9010025` 669: 0.76) are near
  the old fixed 0.7. By eye at 200 % (`_4090016`, `_A130039`), auto is a little crisper than
  0.7, no halos or noise steps.
- **Lead**: with few points the sharpest 2 % may still hold noise peaks or slightly soft
  points; a minimum of points before trusting a high value, or blending toward 0.7 by the
  count, would temper it.
- **To do**: the author judges live; if a photo looks over-sharpened, run `analyze` on it and
  note its points and radius here.

### Denoise on the laptop's UHD 620: 20.8 s on the GPU, 47.8 s on the CPU (seen 0.11.4)
- **Seen**: laptop round 7 (`test_gentoo_intel_i3/report-2026-12-06.md`, `render --timings`,
  `_1090016.ORF` 20 MP, denoise on): GPU 20.8 s, of it **16.6 s in "normalize to demosaic"**
  (1.9 s without denoise: ~14.7 s is the denoise); CPU 47.8 s. The AMD machine: 234 ms. GPU ≡ CPU
  (853 of 60 M samples off by 1). No memory trouble (RSS 165 MB).
- **Expected from the hardware**: the RX 6650 XT has ~27× the compute and ~15× the bandwidth of
  the UHD 620; 63× slower is about twice worse than that, so even at its best a full-size
  denoise there would take seconds. Leads: the non-local pilot's register pressure / spilling
  on Gen9.5 (ANV), work-group size, the half level's passes; time each pass (`--timings`
  marks per denoise pass) on the laptop.
- **Not tried in the window there**: a preview develops the half level only, and AgX or
  exposure edits reuse the kept base, so only switching denoise on and moving its sliders
  pay it. The next laptop round: switch denoise on in the darkroom, time the preview and a
  100 % view.

### Denoise in the darkroom: capture sharpening on top of the grain (0.11.4)
- **Seen**: 2026-12-05, 0.11.4, by eye on `_C050005_ISO3200.ORF` at 200 %: with denoise
  on, capture sharpening (on by default) sharpens the grain left (Luminance 80 %) a little;
  0.11.3's flat patches it turned into hard steps (the author's "pasty" look was partly that).
  Its threshold does not know the noise model.
- **To do**: ask the author after the live test; if it shows, let the sharpening's threshold
  follow the noise read for denoise.

### The preview shows only the half level of denoise (0.11.3, still in 0.11.4)
- **Seen**: 2026-12-05: a photo shown at a quarter of its size or less runs only denoise's
  half level (cheaper); the finest noise is averaged by the scaling. The author asked whether
  the whole-photo look matches the zoomed one: to judge live.
- **To do**: if it does not, run the full chain for previews too (234 ms instead of 56 ms,
  only when a denoise slider moves: the base is kept).

### A hue range speckles on a noisy sky (0.11.2)
- **Seen**: 2026-12-05, 0.11.2: `exposure:sky` by hue alone on `_6140057.ORF` (ISO 200,
  dark blue sky) leaves pixels in and out at random: the noise moves their hue across the
  range's edge. "Follow edges" (feather 10-40) smooths it, as the wiki says.
- **To do**: judge with the author whether masked instances should start with some feather
  (the starts have none), or the hue read from a lightly blurred picture.

### `get` decodes the whole RAW for one number (0.11.1)
- **Seen**: 2026-12-05, 0.11.1: while an edit leaves the picture's own exposure to the camera,
  `bayerz get` reads the camera's (BaselineExposure, or the camera table's) by decoding the
  RAW in the helper: 250 ms on an OM-1 file (release), where `get` otherwise takes 2 ms. A
  file that cannot be read leaves `exposure.ev` out, with a note.
- **To do**: carry the baseline exposure in the facts the helper already reads cheaply
  (`bz_describe.Facts`, 3 ms), and read that instead.

### A module's on/off switch flips late after a pause (seen 0.11.2)
- **Seen**: 2026-12-05, by the author: an exposure instance with a mask, switched on, then off
  after waiting 1-2 s: the switch flips a moment after the click. Clicked again and again
  quickly, it does not lag. The held slider now feels fine to them.
- **Measured** (`darkroom --timings --drag`, exposure without a mask, 100 %, RX 6650 XT): edit →
  view landed median 6.9 ms (max 12.3) with 30 ms between steps, 8.5 ms (max 10.5) with 1.5 s.
  The develop barely slows after a pause: it does not explain a visible delay.
- **Measured live** (`--timings` click log, the author, folder of 13 ORFs opened): the first
  9 clicks 48-200 ms click → frame handed over, with no wait on the compositor, the buffer or
  the GPU (≤ 3 ms): the window's own turn. Every later click 4-7 ms (a few 14-28 ms waiting on
  the compositor's frame). Not reproduced here: tabs switched every 400 ms while the 13 RAWs
  are read stay ≤ 34 ms; no part of the turn over 10 ms with no click. Sidecar save 0.2-0.5 ms.
- **Retested live** (2026-12-06, the author, `test/` opened, masked photos): "no lag seems
  to be there". ~130 clicks: most 4-8 ms to the frame handed over, 14-30 ms when waiting on
  the compositor's frame. Outliers: two `slow turn: build` of 1.6 s (with their clicks), clicks
  of 1064, 810, 360, 157, 135 ms with no slow part logged, and runs of `slow turn: present`
  45-60 ms (some clicks then waited ~50 ms on a buffer). The author: the long ones were heavy
  AgX edits, where they felt a slight lag.
- **Timed** (2026-12-06, `_3120010.ORF` with denoise on, RX 6650 XT): AgX sliders held
  (`--drag-sweep agx.contrast/white/saturation`) 10 ms per step, preview and sharp view 7 ms
  each: not the lag. **AgX's "Auto range" was**: it developed the photo at half size on the
  CPU, on the window's thread, in `build`: 1.1 s of it the CPU denoise, 134 ms the counting on
  one core; ~0.3 s with denoise off. The two 1.6 s `slow turn: build` were it.
- **Fixed**: "Auto range" runs on the developing lane (a job before the views, which then
  follow the range it sets; "Reading the photo…" under the button meanwhile), its scene made on
  the GPU (`Pipeline.scene`, ≡ CPU in a test) and counted on every core: 170-190 ms off the
  window's thread. Same white and black as the CPU on three photos. Found alongside: with the
  mask view on, it read the picture shown (stopped at the masked instance, the yellow over it);
  it now reads the whole edit.
- **Still open**: the clicks of 360-1064 ms with no slow part logged (a click waiting on a
  develop of the lane? ask which control when it happens); `present` at 100 % with the mask
  view (the 50 ms runs). The switch itself: no lag left.
- **Laptop round 7** (the author on the laptop): "tutto fluido, si lavora molto bene", a very
  slight delay on "Pick from the photo" (logged picks: click shown in 40 ms, preview 51-68 ms:
  not what the log times). One click shown after 1.55 s, unknown which (gpu 9.9 ms, the turn
  itself: it right after a tab shown from warm in 382 ms). `drfit` GPU vs CPU PNG: 14 samples
  differ by up to 78 (the whole window: likely the split line or a mark; not examined).

### `test-windows`: "test runner failed to respond" once, then passed (seen 0.9.2)
- **Seen**: 2026-11-29, 0.9.2: with every module's Windows tests running under Wine at once,
  one binary (`bz_ui`'s) stopped answering the build runner for 60 s; 604/612 passed, 8 skipped.
  The same binary alone under Wine: 28/28 in 4.8 s; `test-windows` again: all passed.
- **Suspect**: Wine's start-up or scheduling under the load of the other test binaries, not
  the tests (they finish in seconds).
- **If it shows again**: note which binary and the load; run it alone with `time`.
- **Seen again**: 2026-11-29, 0.9.4: one binary (the edit module's, 10 tests) stopped
  answering for 60 s; 654/662 passed, 8 skipped. Alone under Wine it passes at once, and so
  does the platform's (64 tests, the new window tests included). Same pattern: load, not tests.

### `zig build memcheck` failed once, then passed (seen 0.6.2)
- **Seen**: 2026-11-27, the quick gates of 0.6.2: one memcheck step failed (56/58) while the
  website was being built and Firefox ran headless screenshots alongside; run again alone, all
  58 steps passed, and twice more.
- **Suspect**: a time limit or valgrind's slowness under load, not a leak (no valgrind report
  was kept: the gate output was cut to its last line).
- **Seen again**: 2026-12-04, after 0.10.15 (70/72 steps), right after `test` and `test
  -Doptimize=safe` in the same command; again cut to the last line. Run again: 72/72.
- **If it shows again**: keep the full output (`zig build memcheck 2>&1 | tee`), note the step
  and the load on the machine. Run the gates with `tee` to a file from now on.

### On the laptop's Intel UHD 620, `render` is slower on the GPU than on the CPU (seen 0.6.0)
- **Seen**: the laptop's round 4 (`test_gentoo_intel_i3/report-2026-11-26.md`, Python timing loop,
  warm-up 3, 10 runs, `render` of `_1090016.ORF`, 20 MP, to JPEG): GPU 3.18 s ± 0.04, CPU
  2.17 s ± 0.06; `preview` GPU 0.66 s, CPU 0.51 s. With masks the GPU wins (5.47 s against
  10.20 s). `auto` picks the GPU there. The pictures agree as on AMD (744 of 60 M samples off by 1).
- **Not comparable with round 1** (0.5.0): there the bench cases gave the GPU chain 2.49 s against
  2.91 s for the CPU chain (chain only, no reading or writing), and `render` to PNG took 4.7 s on
  either backend. Whether the GPU path got slower since is not known: the laptop's bench did not
  build at round 4 (fixed since), so its `gpu.render_20mp` / `kernel.develop_20mp` are to be
  measured again.
- **Measured again** (`report-2026-11-27.md`, bench at 0.6.0): `gpu.render_20mp` 552 ms against
  `kernel.develop_20mp` 1 621 ms: **the GPU chain is three times faster than the CPU's** there
  too (round 1: 2 493 / 2 912 ms; −78 % since, the kept base). `upload_20mp` 183 ms,
  `download_20mp` 189 ms. Yet the whole `render` still takes 3.17 s on the GPU against 2.13 s on
  the CPU: about 2.6 s of the GPU command is spent outside the chain and its transfers.
- **Start-up ruled out** (round 5, `report-2026-11-28.md`, 9b, quiet machine, 0.8.0, 5 runs
  after 2 warm-ups): `render --size 64` takes 0.38 s on the CPU and 0.64 s on the GPU, so the
  GPU's start-up is **0.26 s** with Mesa's shader cache warm; with
  `MESA_SHADER_CACHE_DISABLE=true` it is 4.97 s (~4.6 s of pipeline compilation). Mesa's cache
  (`~/.cache/mesa_shader_cache`, 4.4 MB) is reused across runs and does not grow. Full render
  to JPEG: GPU 3.19 s, CPU 2.18 s.
- **What is left**: GPU chain + transfers (0.92 s, bench at 0.6.0) + start-up (0.26 s) leave
  ~2.0 s of the GPU `render` outside them, against ~0.56 s of reading and encoding on the CPU
  path (2.18 − 1.62): **~1.4 s unexplained**, not in start-up. A pipeline cache of our own adds
  nothing over Mesa's; creating only the pipelines a develop uses would help a cold cache only.
- **Next**: time each phase of one `render` (read, decode, context, upload, chain, download,
  encode) inside the program and run it on the laptop; then decide. Before 0.10.1.
- **Instrument ready** (2026-12-03): `render --timings` prints every phase; the laptop's round 6
  has it as step 10e. On the AMD machine (20 MP OM-1 to JPEG, Mesa's cache warm): GPU 458 ms
  (decode in the helper 224, context 18, pipelines 3, survey 15, upload 14, normalize to
  demosaic 49, input colour to AgX 11, quantize 15, download 56, encode 35, free 20), CPU
  781 ms. A cold cache after a new build: pipelines 624 ms. Download is ~1 GB/s (60 MB through
  the 32 MiB staging buffer): a lead if the laptop shows it large.
- **Measured** (round 6, `report-2026-12-03.md`, 10e, `render --timings`, 3 runs): GPU 3.18 s =
  decode 0.30 + upload 0.29 + **normalize → demosaic 1.60** + input colour → AgX 0.38 +
  quantize 0.24 + download 0.12 + encode 0.14 + free 0.07; context and pipelines 15 ms. The
  time is in the device's work on the UHD 620 (user CPU 0.72 s: it waits), not in start-up.
  Left open: the bench's `gpu.render_20mp` (527 ms there) seems to time develops that reuse the
  kept base, so the first half (1.6 s here) is not in it: check what that case times, and
  whether the demosaic's six planes are what the iGPU struggles with (bandwidth). For the
  darkroom a view is ~1 MP, about a twentieth of this.
- **The darkroom too** (0.10.1): `darkroom --timings` logs each develop's phases; on AMD the
  first view spends 52 ms in the CPU's highlight survey and 17 ms uploading the raw samples,
  both now kept for the next views (20 ms, then 1 ms for the same view with another edit). The
  laptop's round should time `zig build darkroom -- FILE --timings --png-100 OUT` too.
- **Darkroom measured** (round 6, 10f, v0.10.1): a fitted preview 316 ms on the GPU (upload 98,
  normalize → demosaic 117) against **121 ms on the CPU**; 100 % view 176 ms; "before" 12 ms.
  GPU vs CPU PNG: 15 of 3.1 M samples off by 1. In the window (scale 1.25), sharp views of the
  larger regions (~2300 px wide) take 443-1081 ms. The author tried every key: all works, but
  zooming in, pausing, then zooming out has "un leggero delay". **Cause, known**: the sharp
  develop starts 150 ms after the view settles and runs on the UI thread, so the next zoom
  waits for it (up to ~1 s here, ~20-75 ms on AMD). **Done in 0.10.7**: views develop on a
  thread of their own; a sharp view the view has left is dropped when it arrives. To check on
  the laptop at the 0.11.0 close; still open: the CPU for previews on this iGPU.
- **Round 7** (0.11.4, 3 runs): GPU 5.1 s (normalize → demosaic 1.9 s, **input colour → AgX
  2.2 s**, was 0.38 s at round 6), CPU 3.3 s (2.15 s at round 6): both slower, the hot pixels
  (on by default since 0.11.4) and capture sharpening (on by default since 0.11.1) in now; the
  laptop's governor is `powersave` (`machine-specs.md`). The darkroom: fitted preview 330-420 ms,
  100 % view 270-290 ms, "before" 11 ms; tours 640-715 ms a switch from cold. Still open:
  what in the second half takes 2.2 s at full size (capture sharpening's RL on 20 MP is the
  first suspect: 37 ms on AMD).

### GPU demosaic differs from the CPU's at a few dozen values on real photos (seen 2026-11-23, both machines)
- `zig build gpu-diff` on a 20 MP OM-1 file: normalize and white balance equal; demosaic is the first
  stage to differ, at 22 to 28 values out of 80 million over 1e-6, at most 3.1e-4 on the AMD machine
  (the test file) and 4.3e-3 on the Intel one (another file), always in a few neighbouring pixels
  (a 3 × 3 patch); after AgX a few hundred values over 1e-6; as 8-bit samples 268 (AMD) and 744
  (Intel UHD 620) of 60 million one step apart (the Intel one by 2 at the worst pixel). The kernel
  tests on synthetic mosaics agree to 5e-7, so it takes real data to reach it: most likely a branch
  (the direction statistic's `>=`, the clamp of the green to its neighbours) that the CPU and the
  device take differently on a near tie. Harmless to the picture; not chased. To chase it: find the
  pixel with `gpu-diff --region`, and compare the planes of the passes.

### `zig build test` printed a "failed command" on the laptop yet passed (seen round 7)
- The first `zig build test` there printed `failed command: ./.zig-cache/o/…/test
  --cache-dir=./.zig-cache --seed=0x6e07398f --listen=-` before a summary of all passed; the
  safe run did not. Exit code not kept. Likely the test runner's process restarted after a
  crash or a timeout under memory pressure (3.7 GiB, compiling). If it shows again: keep the
  whole output and the exit code, rerun with that seed.

### One test run failed once on the laptop (seen 2026-11-23, not reproduced)
- `zig build test` (debug) there: the 36-test suite (the gpu tests) reported `35 pass, 1 fail`, test
  name lost to `tail`; 25 sequential and 20 parallel runs of the same binary afterwards all passed.
  The machine was compiling at the time, with 3.7 GiB of RAM and a GPU that shares it (one 1.85 GiB
  heap). Likely a memory-pressure failure (an allocation or an `OutOfDeviceMemory`) or a timing
  assumption; unknown. If it shows again, save the whole output.

### NaN on the device (0.5.0, review)
- `core.quantize.scaled` clamps with `@min` and `@max`; on the CPU a NaN becomes 0. On the GPU
  they are `FMin` and `FMax` of GLSL.std.450, whose result for a NaN the specification leaves
  open. RADV gives the CPU's samples (tested with NaN and infinities), other vendors may not. AgX's
  output has no NaN for finite input, so this matters only for a hostile picture. Check on
  another vendor's device when there is one.
- `Kernel.bind` rewrites a descriptor set a submitted recording may still use: safe while every
  `submit` waits on its fence; revisit when submits become asynchronous (batch export).

### Zig's SPIR-V backend crashes in release modes (seen 0.4.1, upstream)
- `zig build-obj -target spirv64-vulkan -ofmt=spirv -OReleaseFast` (and `-OReleaseSafe`)
  segfaults on any kernel, an empty `export fn main() callconv(.{ .spirv_kernel = ... }) void {}`
  included; `-OReleaseSmall` picks the LLVM backend, which has no `spirv_kernel`. Debug works,
  so `build.zig` builds the SPIR-V objects in Debug.
- Open: whether Debug output costs speed (the driver's compiler optimises the module; measure
  at 0.4.5 with the first real kernels). Retry the release modes on a newer Zig.

### The SPIR-V from Zig asks for physical storage buffer addressing (seen 0.4.1)
- The module declares `Shader`, `Int64`, `PhysicalStorageBufferAddresses` and the
  `PhysicalStorageBuffer64` addressing model even though the buffer is a plain `StorageBuffer`
  variable. RADV accepts it with the `bufferDeviceAddress` feature off and on; the validation
  layers (0.4.3) may not. `spirv-val` is not installed here. If a driver refuses it, enable
  the feature (Vulkan 1.2) and say so in the device selection.

### A refined mask may differ a hair at the border of a `--region` (0.5.9, by design for now)
- A part of the picture is developed with 16 real pixels around it, so it is the same pixels as
  in the whole. A mask's feather (guided filter) and blur read further than that when their radius
  is over 16 pixels (at the view's scale), so near the region's border they see the region's edge
  instead of the picture's next pixels. Ranges alone (no refinement) are exact.
- Capture sharpening (0.7.5) is the same: its deconvolution reaches 2·10·r pixels (r ≤ 5 taps),
  so a part's outer dozen pixels may differ slightly from the whole picture's (a test checks the
  inside matches to 1e-4).
- To do when the GUI shows parts at 100 %: grow the margin by the largest refinement radius of
  the edit, and capture sharpening's reach (the base cache's key then includes it).

## Not bugs, but they look like it

### Golden CRCs rest on `exp2` of f64
- `Input.withExposure` uses `std.math.exp2`, which can lower to libm; the result is cast to f32,
  so a last-bit difference between libm versions almost never changes a file. The CRCs were
  equal in debug, safe and fast builds. If a golden fails on another machine with no code
  change, look here first.

### Benchmarks that move without a code change
- 0.4.4: `kernel.matrix_log_20mp_mt` 68.7 ms against 61.8 ms on the 0.4.3 commit, the same
  day, no CPU kernel touched, `matrix_log_20mp` (one thread) unchanged: layout again.
- `raw.tiff_walk_10k`, `raw.huffman_diff_20mp`, `raw.bits_msb_12bit_20mp`,
  `raw.om1_metadata_10k` change with code layout. At 0.3.6 `om1_metadata` read 10.4 ms on the
  previous commit and 12.0 ms with the encoders added, `raw` untouched. Prove it by measuring
  the previous commit alongside (`git stash -u`).
- Memory-bound cases (`prepare_normalize_fresh`, `scale_rgba`) move with the machine: when
  `calibration.copy_64mib` itself reads +3-5 %, rerun first. A video playing or streaming
  disturbs them (seen 0.3.5 and 0.3.6): ask for it to be stopped before a baseline run.
- 0.7.1: `kernel.mask_shapes_20mp_mt` +7.6 % (31.7 ms against 29.5 ms) with no mask code
  touched, the machine in use. At 0.8.0: −0.2, +4.5, +6.7, −1.3 % in four runs, v0.7.0
  29.3 ms alongside: the machine, not the code.
- 0.8.0: `raw.om1_metadata_10k` +16 % in every run was real, not layout: v0.7.2 10.07 ms,
  v0.7.3 11.43 ms, benched alongside; 0.7.3 reads five more maker-note tags (camera presets).
- `zig build bench` runs every case (about 2 minutes): run it in the background, never together
  with another heavy job.
- The laptop runs the `powersave` governor (round 7, `machine-specs.md`): its bench moves
  with heat and clocks. Round 7: `kernel.agx_look_20mp` +90 %, `agx_srgb_20mp_mt` +26 %, no
  AgX kernel changed since round 6 but the auto range's histogram (not in those cases): rerun
  there with `performance` before believing it.

### A dma-buf of RADV's device memory cannot be mapped by the CPU (seen 0.8.6)

`mmap` of the file descriptor `vkGetMemoryFdKHR` gives for a buffer in VRAM fails on the RX 6650
XT (RADV, amdgpu). Nothing needs it: the compositor imports it on its GPU. Tests read such
buffers back through the device (`Context.download`) instead, and map them only where the
driver allows.

### valgrind reports errors inside the GPU driver (0.4.6)
- `bayerz render` on the GPU under memcheck: dozens of "conditional jump depends on
  uninitialised value" inside `libvulkan_radeon.so` (Mesa), from `vkEnumeratePhysicalDevices`
  and `vkCreateDevice`. Not ours; the `memcheck` step renders with `--backend cpu`. The GPU
  path's own leaks are caught by the leak-checking allocator of the debug and safe builds and
  by the `bz_gpu` tests (`std.testing.allocator`).

### PNG and TIFF files are 2 % larger than libpng at level 6
- On a 20 MP photograph the default level gives 15.44 MB against 15.12 MB from ImageMagick,
  and is about 100 times faster. `best` is 14.46 MB. This is the speed/size trade of the
  default chain length (16), measured and recorded in `docs/benchmarks.md`.

### valgrind reports "possibly lost" thread state in any command that uses threads
- Seen 0.3.7 (`bayerz render` under memcheck): 288 bytes per parked `std.Io.Threaded` worker,
  `pthread_create` -> `allocate_dtv`: glibc's TLS block of a stack still in use at exit. It
  is not ours; `tests/valgrind.supp` suppresses that exact path. If a *different* leak is ever
  reported next to it, it is real.
- Valgrind also warns "Can't handle line info entry" on the debug build; its messages go to a
  log file in the cache because a build Run step fails on any stderr.

### The interface's fuzz targets take hours at 1M (seen 0.10.0)
- **Seen**: 2026-11-30, the 0.10.0 close: `bz_ui`'s binary (the core's and the widgets'
  targets) ran 3 h at 100 % of one core under `--fuzz=1M` and had not finished; stopped by hand,
  no crash and no leak in that time. A 10K run: 30 789 runs in about 5 min (≈ 100 a second):
  every run builds whole frames, laid out and painted, with text measured.
- **Done**: `zig build test-module -Dmodule=ui` fuzzes it alone; at the close a 200K run went
  1 h 47 min (other fuzzing beside it) and was stopped too, clean: about 5 h of the interface's
  targets in all, none to its amount.
- **2026-12-23, the 0.13.0 close**: slower again: 6 to 7 runs a second (other work beside it),
  90 674 runs in 2 h, stopped by hand, no crash. The widgets' target builds more each version; a cheaper one is due.
- **To decide**: the amount for the interface at each close (50K ≈ 30 min at that rate), or a
  cheaper target (fewer frames a run).

### `raw.bits_msb_12bit_20mp` +89 % once (seen 0.10.0)
- **Seen**: 2026-11-30: 30.6 ms against 16.1 in one whole bench run, built from a tree with the
  review's edits (none in `src/raw`); the next run, from the commit, 16.1 ms. A case known to
  move with code layout (`lessons.md`), never by this much.
- **If it shows again**: rerun it alone (`bench --only raw.bits_msb`) and look at what else ran.

## Solved

### Sony's low sensitivities on 13 recent bodies went by analogy (2026-12-27, 0.14.13; solved 2027-01-02, 0.16.11, raw)
Adobe's converter did not follow the EXIF ISO on them. It follows 0x7316 of the raw image's IFD (SHORT): log2(v / 128) stops, 64 on the A7R IV's four files at ISO 50, 128 on the other 119 samples that have it. Found by
swapping blocks between an A7R IV at ISO 50 and an A7R IVA at ISO 160, then that field alone on every body. The A7 III and the compacts with an ISO rule write it, but Adobe goes by the ISO there. Left: files of the other
bodies at ISO 50 to 80, and what the field holds between 50 and 100 (only 64 and 128 seen).

### A RAW and a JPEG of one name paired by name alone in a folder never scanned (seen 2026-12-30, 0.15.6; fixed 2026-12-31, 0.16.2, library)
- **Seen**: by reading, in the review before 0.16.0. Outside the Library's places the two times were not known, and not known counted as the same: an unrelated `1.dng` and `1.jpg` were moved, trashed or
  deleted together.
- **Fixed**: both times must be known and within two seconds (`pairs.find`); outside the places they are read when the folder is listed (`darkroom/PairTimes.zig`). Before a file operation the size and
  modification time are checked against those read. Not known: two photos, nothing goes along.

### A TIFF with a palette of sixteen bits holding white stopped the helper (seen and fixed 2026-12-31, 0.16.0)
- **Seen**: the 0.16.0 close's fuzz, "integer overflow" in `tiff_picture.paletteOf`. Any palette entry over 65407 does it, so ordinary files too.
- **Cause**: `@min(65535, x)` of a u64 gives a u16 in Zig, and `+ 128` then passes its end. No other `@min` against a constant in the code is added to like this.
- **Fixed** with a test (failing before). `--fuzz` ends with exit code 0 after a crash: look for "terminated with signal" in its log.

### `open_uri` lets the portal go at its first reply (2026-12-24, 0.13.9, platform)
From the review, not seen: `platform/dbus/open_uri.zig` closes its connection right after the portal's
first answer. Where the desktop must first ask which program opens the address, the portal may drop
the request with its caller. To try on a desktop with no default browser.
**Solved in 0.14.16 (2026-12-28)**: The connection stays open until the next address is asked for, or Bayerz closes. Not tried on a desktop that asks for the program.

### `Thumbnails.busy` misses a re-look of a photo whose camera preview failed (2026-12-19, 0.12.10, library)
Writing the rating test: after `changed(path)` on a photo whose camera preview had failed
(the synthetic ORF has none), `busy()` returned false while the photo still waited to be looked
at again (`!camera_failed` in its condition), so a loop "until not busy" stopped early. The
window calls `step` every frame, so the look still happens there; only code that waits on
`busy()` (tests, a PNG render) is affected. The test steps until the entry is looked at. To
do if it matters: count `!looked` entries as busy whatever their camera preview.
**Solved in 0.14.16 (2026-12-28)**: An entry is waited for until nothing more is to be made of it; the rating test waits on `busy` again.

### A view at half size or less is denoised with no margin (0.11.3)
- **Seen**: 2026-12-05, 0.11.3, by reading the code: a view shown at half size or less
  (superpixels) develops its area with no margin, so its edges are denoised from mirrored
  sites, a little less than inside (the darkroom's whole-photo view is the whole: no edge).
  A part of a zoomed-out view then differs from the whole within ~30 px of its edge.
- **To do**: an even margin for superpixel views too (the scale step then cuts the area).
**Solved in 0.14.16 (2026-12-28)**: Such views get the margin of the others, on whole cells. Test: a part denoised at half size is the whole's within 1e-5.

### The GPU's locks spin while another thread holds them (0.11.0 review)
- **Seen**: 2026-12-05, the review at the 0.11.0 close: `gpu.Context.Locks.hold` spins and
  yields. `transfer` is held for a whole upload or download (fences included), so the
  interface's thread switching photos (`Developer.show`) while a lane uploads a 20 MP RAW
  (40 MB) spins for as long, one core busy. No deadlock (always `transfer` before `queue` or
  `memory`).
- **To do**: a futex wait (`std.Io.Mutex` or the like) in place of the spin; time a tab switch
  during a first open, before and after.
**Solved in 0.14.16 (2026-12-28)**: After 200 tries the wait sleeps 50 µs at a time. Tab switches not timed before and after.

### The sidebar keeps one action a frame (0.11.0 review)
- **Seen**: 2026-12-05, the review: `Sidebar.action` is one optional, so a Ctrl+Z in the same
  frame as a click in the History tab loses one; the queue of changes (8) drops any more in
  one frame. Not seen by hand.
- **To do**: if ever seen, a small queue of actions as for the changes.
**Solved in 0.14.16 (2026-12-28)**: A key and a click of one frame have a place each, the key's done first. Two clicks in one frame cannot be.

### A tab whose photo fails to be retired when memory runs out (0.11.0 review)
- **Seen**: 2026-12-05, the review: in `App.service`, `retire` failing for memory halfway
  through the closed photos leaves one off the map but not freed (a small leak, no crash).
- **To do**: retire before taking the photo off the map, or reserve the room first.
**Solved in 0.14.16 (2026-12-28)**: Room is asked for while the photo is still in the map, so a photo taken off it is always kept or freed.

### Waveform and parade show faint vertical stripes (seen 0.10.17)
- **Seen**: 2026-12-04, in the PNGs of the scopes: the waveform's 256 columns (the parade's
  128 a channel) are stretched to the scope's width nearest pixel, so some columns are drawn
  one pixel wider than their neighbours and the trace looks finely striped.
- **To do**: if the author minds, draw the image at the box's width in physical pixels
  (count columns from the box, or blend neighbouring columns when stretching).
**Solved in 0.14.16 (2026-12-28)**: Two causes. The trace is made at its size on the screen, cells blended by a tent; and each column is weighed by the
pixels it counted (a view 907 wide gives some columns two samples, others one). Test: an even grey 907 wide gives even columns.

### `bayerz-sign` says only `FileNotFound` (seen 0.7.0)
- **Seen**: 2026-11-27, signing 0.7.0: the key had moved to `~/chiave-bayerz/`, and `sign`
  printed `error: FileNotFound` with no file named; `verify` before signing said the same of
  the missing `SHA256SUMS.minisig`.
- **To do**: name the file and what it is (key, file to sign, signature) in each error, with a
  test per case. Next patch.
**Solved in 0.14.16 (2026-12-28)**: Each file is named with what it is (key, file, signature), with a test.

### Faint dark vertical lines over the darkroom's fitted preview (seen 0.11.15)

2026-12-10, darkroom, `--png-plain` of OM-1 `_C090003` (dim dusk, dark forest) at Fit 17 %:
thin darker vertical lines every few pixels across the whole photo, most visible in the dark
sky and forest. Present without any adjustment (a fresh copy, no sidecar), so not the colour
equalizer's. `render --size 907` of the same file (about the preview's size) shows none. Lead:
the preview path at a small scale (superpixels, then `scale` and the display kernel to the
viewport) rather than the develop; compare the preview's developed image with the render at
the same size, then the display step. Not looked into yet; ask the author whether the window
shows it too.
**Gone, cause not found** (2026-12-28, 0.14.15): the same photo, the same command: the darkroom's fitted view and `render --size 907` are the same picture, 0 pixels
apart, and no column of the sky stands out by more than 0.2 of 255.

### The scope and the clipped shares count the mask view (0.11.2)
- **Seen**: 2026-12-05, 0.11.2: while a mask is shown over the photo, the histogram and the
  bar's clipped shares are those of the grey-and-yellow view (shadows 0.95 % on
  `_6140057.ORF`, from 0.04 %), not of the photo. The clipping marks are hidden meanwhile.
- **To do**: keep the scope and shares of the last develop without the mask while one is
  shown, or say "mask" over the scope.
**Solved in 0.11.41** (the scopes keep the photo's while a mask is shown); left here by mistake until 2026-12-28.

### CR3: the middle preview read four bytes late (2026-12-25, found and fixed before 0.14.8)
The size of the PRVW box's JPEG is one word before it, not two as in THMB. Found by the test on a made file; on real ones the preview was
only missing.

### Lateral aberration: a lens past 6 sites is left as it is (2026-12-26, 0.14.11, kernels)
`chromatic.max_shift` is 6: a model asking for more is taken for a misreading. The X-T3's sample reads 5.997, and its camera says 6.1 at the corner: a
real lens can pass it. To look at: a higher limit when many tiles agree (it also sets how far the kernel reads).
**Solved in 0.14.13**: up to 8, past 6 only when a third of the tiles read agree. No file at hand passes 6 (the X-T3 reads 6.00 from 11 of 23 tiles): the longer
shift is tried on made pictures only.

### Capture sharpening: a few dark, very blue pixels differ between card and processor (2026-12-25, 0.14.10, kernels)
X-T10 at ISO 4000: 4 pixels of 16 million, up to 175 steps of 255 apart. Blues outside the working space, whose luminance is next to 0: the
deconvolution divides by it, and a rounding decides. With capture sharpening off, or the lens off, they agree. Not of X-Trans: any sensor's noisy,
saturated blue can do it. To look at: hold the change back where the luminance is near the floor.
**Solved in 0.14.13**: the change fades out where the luminance is under 5 % of the strongest colour and is none under 2 % (the purest blue of the working
space has 5.9 %). Same photo: at most 5 steps apart, no sample over 8 (before 62, 3 samples).

### Fujifilm EXR files: only the first of two frames (2026-12-25, 0.14.9, raw)
The EXR bodies (FinePix F550EXR to HS50EXR, S200EXR), the X10, X-S1 and XF1 write two frames of half the photosites. Bayerz develops the first,
as LibRaw does by default; Adobe's DNGs keep both. The photo has half the pixels the camera's JPEG can have, and the second frame's lower noise or
saved highlights are lost. Bayerz does not say so.
**0.14.13**: said now (`info`, Info tab, photo's tab). Putting the two frames together stays to do: see the open entry.

### DNG: burnt highlights pink on some cameras (2026-12-25, 0.14.7, raw)
Seen on camera-made DNGs of the PENTAX K-70 (a lamp) and the Leica M8 and M9 at 8 bits (a lit ceiling, the sky): the file states a white
of 16319 or 16383, the samples clip at 16315 and 16256, so the clipped sites are not known as clipped. Not new: DNGs are taken at their
word. To weigh: the highest value found in the file when many sites have it.
**Solved in 0.14.13**: `clipLevel` lowers the white to a pile of photosites (100 at least, 8 times the next level down and all above) within 10 % of the
stated one. 65 DNGs compared with 0.14.11: six change (K-70, M8 twice, M9, GX10, Q), all with such a pile.

### Pixel Shift files: only the first frame (2026-12-25, 0.14.7, raw)
A Pixel Shift PEF (K-1, K-1 Mark II, K-3 Mark III) holds four frames moved by a photosite: Bayerz develops the first, as an ordinary
photo, and does not say so. Adobe's converter merges them.
**0.14.13**: said now. Merging stays to do: see the open entry.

### Nikon: exposure at the extended low sensitivities (2026-12-25, 0.14.6, raw)
Adobe's default exposure is a stop lower at Lo 1 (D700 and D300S at ISO 100, D800 at ISO 50), where the camera exposes a stop
more. The database has the native sensitivities' value: those photos open a stop brighter than Adobe's. The same on Sony.
**Solved in 0.14.13**: Nikon by the maker note's ISOInfo (Lo 0.3 to Lo 1), Sony by a threshold per model in the database, Canon EOS a stop at ISO 50; measured
with Adobe's converter by changing the ISO of the samples.

### Sony: the default exposure of the A7R IV are inferred (2026-12-25, 0.14.4, raw)
Every A7R IV sample is at ISO 50, where Adobe's default exposure is a stop lower. The database keeps +0.35, that value
plus the stop, as the A7R IVA has. To check with a file at ISO 100 or more.
**Solved in 0.14.13**: Adobe gives the A7R IVA +0.35 even at ISO 50 and the A7R IV's ISO 50 samples -0.65: +0.35 is the native value.

### The reference PC's CPU boost is off (2026-12-24, 0.13.11, bench)
`zig build bench` failed 40 of 55 cases, +20-23 % on nearly every single-thread one. v0.13.0 measured the
same night reads the same (no case of 0.13.11 more than 2.5 % slower): `/sys/devices/system/cpu/cpufreq/boost` is 0 and the
CPU stops at 3.8 GHz (`amd-pstate-epp`, `powersave`). The author had turned it off on purpose and
turned it on again on 2026-12-25. The baseline was not saved. To do: the bench once more, on a free machine.
**Solved in 0.14.12**: bench run whole with the boost on, baseline saved.

### The Library's search field is hard to see in the light theme (2026-12-20, 0.12.17, library)
In the light theme's `--png-library` render only the magnifier shows in the header; the
field's box has almost the header's shade. Seen while checking the galleries' PNGs; not from
0.12.17's change.
**Solved (0.13.11)**: the outline had 1.02:1 on the header. `Theme.field` and `Theme.edge` for every field
to type in, the outline at least 3:1 in each theme (tested).

### The darkroom did not start without Vulkan (found reading the code 2026-12-24, solved 0.13.5)
`session` made its GPU context with a bare `try`: no loader, no driver or no suitable device ended
the program, though `render` fell back to the CPU. Never seen here (every machine used has a card).
**Solved in 0.13.5**: any failure but memory leaves the CPU, with a warning and the mark under the
photo. Tried with `VK_DRIVER_FILES=/nonexistent.json` in a headless weston.

### The bar under the photo runs out of room at 1280 px with the clipping shares shown (2026-12-20, 0.12.16, darkroom, solved 0.13.3)
In the `--png` render (1280 × 820, sidebar 320, the photo's caption, "Highlights 0.00 %" and
"Shadows 0.00 %" shown), the bar's last buttons are cut at the right edge: the colour
assessment and, since 0.12.16, the filmstrip's switch. The caption is clipped but the shares and
buttons are not; nothing shrinks. Without the shares (the normal case) all fits. To do: let
the caption give way first, or move the shares into the caption's room.
**Solved in 0.13.3**: worse with the interface at 125-150 %, where the caption alone did it, and in
the Library's header too. Caption, then shares, are cut inside the room the buttons leave; the path
drops its first folders (`crumbs.fit`). Test: every box within the window at 900, 500, 330 px.

### Rows lit under an open menu (seen by the author 2026-12-24 in 0.13.3, solved 0.13.4)
The gear's menu over the Library's sidebar: the folder beneath the pointer lit with the menu's row.
`listRow` and the grid's cells asked only whether the pointer was in their box (to stay lit over their
own buttons), not what lay over it. `Ui.pointerOver`: from the top of the last frame's hits, a
scrim (`Element.cover`) met first means no. Only the look: a click never reached them.

### Two commands lit at once (0.13.1, solved 0.13.2)
- **Seen**: 2026-12-24, the author, scrolling down over the commands' list with the touchpad; never
  going up.
- **Cause**: the row under the pointer became the chosen one while the rows were being drawn, top to
  bottom: the one above was already drawn lit, and nothing asked another frame.
- **Fix**: chosen before the first row is drawn, as the menus do; a test counts the rows lit.

### The Settings sheet is taller than a small window and does not scroll (2026-12-22, 0.12.26, interface)
In `--png-settings` (1280 × 820) the sheet runs past the bottom edge: "Animations" is the last
row in sight and what follows it (the Library's thumbnails) cannot be reached. It grew a row
at a time (language, thumbnails, animations); not from 0.12.26's change. On a taller window
all of it fits. **Fixed in 0.12.27**: Settings are a tab whose rows scroll.

### The quick look's motion asked for frames at once (2026-12-20, 0.12.18 → fixed 0.12.19, library)
Author's live test under gdb: opening and closing in jerks, the Library "less fluid", stars
seemingly not taking. `viewer.progress` called `requestFrame` on every motion frame, so the
window built `max_frames_per_turn` (16) frames a turn, showing only the last; and 0.12.18
built the whole Library under the open viewer. Fixed with `wakeAt` only and the Library
built under it only while it moves. A probe (frames fed with a clock) showed 16 builds a step
before, 1 after.

### The grid drew one frame with the list's old thumbnails after a filter (2026-12-20, 0.12.12, library)
Seen in `--png-library` pictures of the series stacks: names right, pictures each its old
neighbour's. `applyFilter` narrows the list while the grid is being drawn, but the thumbnails
follow `listing` in `serviceThumbnails`, before the drawing: one frame (every `--png-library`
with a filter or a stack) paired new entries with the old `Thumbnails.folder`. Fixed in 0.12.14:
the thumbnails are listed again right after `applyFilter`, and the PNG path filters first.

### Crash leaving the viewer (2026-12-19, 0.12.12, library)
The author, under gdb (`bayerz darkroom fotografia/test/ --timings`): SIGSEGV on the main thread
in `memcpy`, first on a stripped release after rating with 5 (so the rating was suspected), then
on a ReleaseSafe build: `memcpyFast` of 4 871 776 bytes from unmapped memory into fresh (0xAA)
memory. Cause: `App.stopViewing` (Space/Esc/Back, handled after `viewer.view` in the same frame)
freed the viewer's large pictures (`wantLarge(&.{})`) and its stand-in while the frame's paint
closure still pointed at their words; `Painter.image` copies them at `ui.end`. Reproduced in
`--png-viewer` by closing the viewer between `build` and `end`: same backtrace. Fixed:
`Thumbnails.letGoLarges` only marks them unwanted, `step` drops them; the stand-in let go of in
`App.service` (`viewer_closed`). Test in `thumbnails_test`. The rating played no part.

### A closed photo's thumbnail kept its old edit (2026-12-18, 0.12.5, library)
Author's live test: crop reset on `_3110006.ORF` (portrait), tab closed, the Library still
showed the old square crop. A fresh `--png-library` of a copy was right. Cause: on coming back
to the Library only the photos still open were re-looked (`th.changed`), and closing the tab
had removed it. Fixed: `App.retire` calls `changed`; `changed` on a busy entry marks it
`stale`, re-looked when its task is back (test). Fixed after 0.12.5 (in 0.12.6).

### The places test failed every time in the `safe` build (2026-12-18, 0.12.4, library)
`a place added is scanned, watched, saved, and read back` failed with "expected 1, found 0" on
`outcome.added` in `zig build test -Doptimize=safe` (three runs out of three, also on 0.12.3's
code), never in Debug. The test created `d.dng` and then wrote it: in the slower build the watch
saw the creation, a scan added the empty file, and the write's event made a second scan whose
outcome (the one checked) had nothing added. Cause: the test, not the scan (a file appearing
in two steps is counted once, as it should). Fixed by writing the file aside and moving it in
(one event). Seen while checking 0.12.4.

### RW2 formats 5 and 6 decoded on one core (2026-12-18, 0.11.49, raw) → fixed 0.12.1
- **Was**: GH5 II (format 6, 20 MP) 90.5 ms against rawspeed's 14.0 and rawler's 39.1: the
  independent chunks were read in one loop.
- **Fix**: formats 5, 6 and 7 split into runs of 16 KiB blocks over `std.Io` threads
  (`rw2.unpackConcurrent`); GH5 II 16.3 ms, G9 High Res 218 → 41 ms, S1 106 → 19 ms; samples
  identical to 0.12.0 on all 38 RW2/DNG test files. The rest against rawspeed is the fresh
  memory's page faults and 1.8 ms of metadata. Format 4 stays on one core: its blocks hold a
  varying number of samples.

### Uncompressed and packed DNG read 5-10× slower than rawler (2026-12-04, 0.10.12, raw) → fixed 0.12.1
- **Was**: DJI FC3170 (48 MP, 16-bit, one strip) 62.9 ms against rawler's 9.7; Samsung GX20
  (12-bit packed) 43.6 against 4.1; the work went by strip, and a file of one strip used one
  core; the linearization table on one core too (Leica M8).
- **Fix**: uncompressed data split by rows over every strip or tile, 16-bit in the machine's
  byte order copied, 12-bit read two samples per three bytes, the table applied on every core:
  DJI 10.5 ms, GX20 3.8, M8 4.1. Lossless JPEG DNG left for 0.12.2.

### Panasonic marks dead sites with a zero; not treated as such (2026-12-17, 0.11.46, raw) → fixed 0.11.48
- **Was**: a zero sample in a Panasonic file is a dead site (LibRaw's `zero_is_bad`); Bayerz
  kept it as black. The entry said none were seen on formats 4-6: wrong. Counted with LibRaw in
  0.11.48, the visible area of every format 4 file of the archive has some: GH1 14-21, GF1 10,
  GH2 19, GH3 48-76, GH4 66-86; the newer formats none.
- **Fix**: the loader fills each zero site of the active area with the mean of the non-zero
  sites of its colour within two (`dng_opcodes.fixConstant`, the DNG bad-pixel code), as
  LibRaw's `remove_zeroes` does (it rounds down; Bayerz to nearest). Costs about 3 ms on 17 MP.
  The corpus fingerprints of those files now differ from LibRaw's `raw_image`, which LibRaw
  fills only later.

### The darkroom quits on a High Res file: `cannot develop (TooLarge)` (2026-12-17, 0.11.43) → fixed 0.11.44
- **Was**: `bayerz darkroom` on a folder with HR files (81 MP) closed with exit 1: the view's
  `Pipeline.display` refused a picture over 2^26 px (`TooLarge`), the darkroom had no CPU
  fallback and `app.service` made every develop error fatal. A folder argument also failed as a
  file ("larger than any raw file").
- **Fix**: the GPU takes 2^27 px (buffers declared 4 × that, kernels' u32 indices stay below
  2^31); a device with fewer workgroups in x takes `Context.max_pixels`; `Developer.develop`
  and `autoRange` develop on the CPU on `TooLarge`/`OutOfDeviceMemory` (words uploaded into the
  device's slot), `renderPicture` also on `OutOfDeviceMemory`; any other develop error turns
  that tab into a message (`App.cannotDevelop`); a folder argument opens the Library. OM-1 HR
  on the GPU: 2.67 s render, the same picture as the CPU's. Untested: the UHD 620 (its buffer
  range and shared memory decide GPU or CPU).


### Mask view with no reading yet: blank histogram, no shares (2026-12-15, 0.11.41) → fixed 0.11.42
- **Was**: a view that starts in the mask (`--mask`) has no reading: mask develops are not read.
- **Fix**: the first preview with a mask shown and no scopes yet develops the picture plain
  once and reads it (`app.readsPlainFirst`). Headless on AMD: histogram and shares shown.

### Export folder default `~/Pictures`, not the XDG one (2026-12-15, 0.11.41) → fixed 0.11.42
- **Fix**: `XDG_PICTURES_DIR` from `user-dirs.dirs` beside Bayerz's folder
  (`bz_export.user_dirs`, fuzzed), `~/Pictures` as fallback; the menu names the folder.

### Export line hidden while a mask is edited; mask shown after its layer closed (2026-12-15, 0.11.41) → fixed 0.11.42
- **Was** (the author, round 2): the mask bar dropped the caption, the export's with it; M's
  overlay stayed after the row folded or the panel shut.
- **Fix**: the export line in the mask bar; `Sidebar.followMaskLayer` puts the mask away when
  its layer goes from open to closed.

### A full-size GPU develop was reset on the laptop's UHD 620 (0.11.40, fixed 0.11.41, to confirm)

- **Was**: every full-size develop on the Intel UHD 620 (Fedora 45, Mesa 26.2.8, kernel 7.3.8)
  died with `DeviceLost` right after white balance; `journalctl -k`: `Resetting rcs0 for
  preemption time out`, `GPU HANG: ecode 9:1:8ed9fff2`; `preempt_timeout_ms` 640. The darkroom
  at 100 % (913 × 681, denoise) passed once, the bench's synthetic `gpu.render_20mp` (466 ms)
  and the GPU tests (small pictures) always. On Gentoo the same machine developed (denoise
  20.8 s): older kernel or no compositor asking for the GPU.
- **Cause**: `Recording` was one command buffer, one `vkQueueSubmit`: normalize to demosaic
  (with denoise) in one go. Measured on the RX 6650 XT with timestamps: 6 ms plain, 30 ms
  denoised in one submission, single denoise dispatches up to 9 ms; the UHD 620 runs this
  ≈ 90× slower (Gentoo's denoise ratio), so 0.5 to 3 s. i915 preempts between submissions,
  evidently not between the dispatches inside one on this GPU.
- **Fix**: batches of bounded work (`Context.batch_ns`, `Kernel.Description.group_ns`,
  `vkCmdDispatchBase` for split dispatches); tests: piece arithmetic, many small batches equal
  the CPU, a denoised develop with a mask in thousands of batches equals one batch to the bit,
  a recording given back after batches waits for them. Round 2 on the laptop confirms it.

### The darkroom closed on a lost GPU (0.11.40, fixed 0.11.41)

- **Was**: `error: cannot develop (DeviceLost)`, exit 1 (window), `darkroom: DeviceLost`
  (headless); `render` fell back to the CPU already.
- **Fix**: `app.main` runs the session again on the CPU (`fallBack`, tested), saying so in the
  bar. Photos opened from the window are not reopened (only the command line's).

### Accented letters typed nothing (0.11.40, fixed 0.11.41)

- **Was**: on an Italian layout à è ì ò ù typed nothing in F2 rename and the export's name,
  symbols did. Not the keyboard: `widgets.labelChar` and `Recipe.Text` took printable ASCII,
  as the sidecar's strings (`zon.zig`).
- **Fix**: `core.text` (printable UTF-8, no invisible reordering), `Edit` by characters,
  `pipe.validLabel` by characters, `zon` strings UTF-8 validated per sequence (tests for bad
  sequences, overlong, surrogates, C1, bidi overrides, the byte limit). `Recipe.Text.set` lost
  a good character after a bad byte (found by its test): one byte skipped, then read afresh.

### The mask view changed the scopes (0.11.40, fixed 0.11.41)

- **Was**: with M the histogram turned to blocks and the bar said Shadows 0.00 %: the overlay
  was read for the scopes, the shares and the tab's thumbnail.
- **Fix**: `app.readsPicture`: a preview showing a mask is not read (tested).

### No scroll bar in the export window (0.11.40, fixed 0.11.41)

- **Was**: the Folder row lay just under the body's edge with no sign there was more.
  `Scroll.end` left the thumb out whenever `ui.popups > 0`, and the window is a sheet.
- **Fix**: left out only when a popup was written after the column opened (test: the thumb in
  a sheet drags; it fails with the old rule).


### Match "Like the camera" read an Adobe RGB camera JPEG as sRGB (0.11.17, solved 0.11.39)

- **Was**: the author shoots in Adobe RGB (`test/nuovi test/jpg in camera/_C1100*.JPG`:
  ColorSpace Uncalibrated, InteropIndex R03, no ICC; the ORF's preview has no tag at all);
  `kernels/colour_match.zig` decoded every reference as sRGB: duller reference, Match
  under-saturating.
- **Fix**: `raw.Exif.color_space`, carried by the summary JSON to `Facts.color_space`;
  `colour_match.Space` (sRGB / Adobe RGB 563/256 + primaries), the MatchJob's reference read
  in the RAW's space. Test: one picture encoded both ways measures alike.

### 8-bit wide spaces allowed without a word (0.11.36, solved 0.11.39)

- PNG in prophoto/rec2020 now 16-bit unless `--depth 8`; an 8-bit file in those spaces gets a
  note on stderr.

### Drawn masks: the Mask part sat low when DEVELOP was open (0.11.27, solved 0.11.33)

- **Was**: with DEVELOP open the adjustments kept only a few rows, so a Mask part's SHAPES
  needed a scroll. **Solved** by moving the mask out of the layer into the mask panel beside
  the sidebar (0.11.33).

### The darkroom froze while a path's feather was held on its strip (0.11.29, fixed 0.11.32)

- **Seen**: 2026-12-12, by the author (stylus, a path in subtract mode, the strip's Feather
  dragged): everything stuck. Under gdb the window's thread ran at 100 % in `Ui.end`
  (`draw.hash`), called from the frame loop in `app.main`: not a deadlock, frames for ever.
- **Cause**: held, `w.slider` recomputes its value from the pointer each frame (2.3456 %);
  the edit keeps `pathFeather` rounded to 1e-4 (2.35 %): `toolStrip` queued a
  `.path_feather` ask each frame, `askShape` found nothing to change, but `apply` asked a
  frame for every shape ask (since 0.11.28). The inner `while (ui.needsFrame())` in
  `app.main` never returned to `p.wait`, so the release never came. Subtract mode was not
  needed.
- **Fixed**: the strip asks only when the rounded value differs; `.path_feather` asks no
  frame; the inner loop builds `max_frames_per_turn` = 16 frames at most before reading
  events. Test in `sidebar_test.zig` (`NeverSettles` on 0.11.31). The straighten-undo freeze
  (open, above) may have been a loop of the same kind: the cap now keeps it from freezing.

### An edit with a named mask and a look or preset could not be read again (0.11.11, fixed 0.11.31)

- **Seen**: 2026-12-12, by the author, opening `test/iguana_fedez.ORF`: "its edit file cannot
  be read (no named mask of that name)"; the two named masks made the day before not shown.
- **Cause**: `Document.applyPreset` and `setParams` (looks, Low/Medium/High) record a
  `.preset` entry with the touched instance only and `.masks = .{}`; the instance's mask
  named `iguana_ok`; the reader checked that partial edit alone (`Reader.edit` → `Edit.check`)
  and refused the whole sidecar. The edit itself was intact.
- **Fixed**: both record `carryMasks` (the named masks the entry's instances use); the reader
  checks preset entries as parts (`Edit.Scope.part`), the named masks checked at replay by
  `merge`. Tests in `document_test.zig` and `sidecar_test.zig` (fail on 0.11.30).

### Guides cut at the canvas margin; nothing beyond the photo reachable (0.11.29, fixed 0.11.30)

- **Seen**: 2026-12-12, by the author (screenshots, a path drawn along a branch leaving the
  photo): above and below a photo that fills the height the path is not drawn ("two grey
  bands"), while it shows in the side margins; nodes beyond the window cannot be reached.
- **Cause**: `pathGuide` (and the other guides) clip to `Canvas.inner` (the canvas less its
  margin and frame); `View.zoomTo` never goes under the fitting scale and `clamp` stops panning
  at the photo's edges.
- **Fixed**: guides and pins clip to the whole canvas (margin included; side by side, the
  edit's half); zoom goes on past Fit down to a quarter of the fitting scale (wheel, pinch,
  Ctrl+−; crossing Fit stops on it); zoomed in, panning goes on until the photo's edge reaches
  the viewport's centre. Test in `canvas_test.zig` (fails on 0.11.29).

### Ctrl+C in the darkroom may not end it (0.11.28, fixed 0.11.29)

- **Seen**: 2026-12-12, with the frozen window (Open, above): two Ctrl+C, still alive.
- **Cause**: `onInterrupt` in `src/main.zig` called `std.process.exit`, which with libc is
  `exit()`: atexit handlers (Mesa's queues join their threads, stdio locks) ran inside a
  signal handler and could deadlock.
- **Fixed**: `std.c._exit(130)` there (no handlers run). Not reproduced on purpose: the freeze
  that showed it was never seen again.

### Done on a strip needed two clicks; a layer from the bar came late (0.11.27, fixed 0.11.28)

- **Seen**: 2026-12-12, by the author: Done on the graduated/vignette/shape strip had to be
  clicked twice; the bar's buttons took a while to show their layer; the crop looked fine.
- **Cause**: a frame draws the photo, the bar and the strip, then the sidebar, and only at its
  end `Sidebar.apply` takes `tool_ask`/`shape_ask`. Keys and sidebar widgets asked for the
  next frame; the bar's buttons and the strips' Done did not, so the change waited for the next
  event (a second click, pointer motion, a develop ending). The crop hid it: its new view's
  develop drew a frame.
- **Fixed**: `apply` asks the `Ui` for a frame whenever it takes an ask. Test in
  `sidebar_test.zig` (strip drawn beside the sidebar), fails on 0.11.27.

### Crop: thirds only while dragging; edge cursors only after a click (0.11.25, fixed 0.11.26)

- **Seen**: 2026-12-11, by the author: the crop tool's grid showed only while a side was
  dragged; the resize arrows over the sides and corners came only after a first click.
- **Cause**: the grid was drawn only with `CropFrame.sizing`; the canvas made no frame on
  pointer motion unless before/after was split (`track`), so the hover shape computed from
  `cropPartAt` was never asked for (graduated line and vignette oval alike).
- **Fixed**: the grid drawn whenever the crop guide is on and not levelling (faint
  `0x50ffffff`, `0x90ffffff` while held); the canvas tracks motion while a guide is shown.
  Test in `canvas_test.zig` (fails on 0.11.25 for both).

### Crop: the darkroom closed when the Crop row's eye showed the crop again (0.11.25, fixed)

- **Seen**: 2026-12-11, by the author with 0.11.25 (ReleaseFast, no message): a photo cropped
  with the tool, Done, the Crop row's eye pressed to hide it (the whole photo back), pressed
  again to show it: the window closed.
- **Cause**: the canvas took the size of the picture shown only while the window was drawn
  (`room`), but the developing lane chose its views (`next`) before that, after the edit had
  changed: the whole photo's preview region was asked of the smaller cropped picture,
  `framedView` answered `OutOfBounds` and the darkroom left with "cannot develop
  (OutOfBounds)" (on stderr only). Any change of the crop's size between two frames could do
  it: the eye, undo/redo, a slider, a sweep.
- **Fixed**: `next` resizes the canvas to `Photo.shownSize()` before reading its wants.
  Reproduced and checked live on the author's `_5070014` edit with
  `darkroom --drag 100 --drag-sweep crop.width=100..50` (and `50..100`, `crop.x`,
  `crop.angle`): exit 1 before, clean after. `--drag` now ends when the crop leaves the photo
  fitted (no sharp view to wait for). No App-level test harness exists (it needs a window).
- **Left open**: any develop error other than memory still closes the window
  (`App.service` → `return 1`) with only a log line: to discuss (drop the view and show a
  notice instead?).

### Vignette: measured on the whole photo, not on a crop (0.11.23, solved 0.11.25)
- **Seen**: 0.11.23, by design until crop existed: the oval placed on the whole upright photo.
- **Fixed**: 0.11.25: the oval is measured on the crop's rectangle (`Crop.framedPlace`), a
  post-crop vignette as Lightroom's; edits without a crop are unchanged. Masks and graduated
  lines stay on the whole photo.

### A held slider feels laggy at times (seen 0.10.14)
- **Seen**: 2026-12-04, by the author trying 0.10.14 (which slider, zoom, window size and
  machine not known yet).
- **Measured** (0.10.15, `darkroom --timings --drag 30`, 100 %, 40 steps, RX 6650 XT, window
  1280 × 820, 20 MP ORF): each step is shown 2.7 ms after it is made on the GPU (max 5.5),
  45 ms on the CPU (max 99); 8 ms steps: 3.6 ms GPU, 57 ms CPU. The develop does not explain a
  lag on this machine. Developing only the preview while held (the planned fix) was slower:
  5.3 ms GPU, 98 ms CPU, as the preview reads the whole sensor and its histogram is read back,
  while at 100 % the sharp view is a crop; developing only the view seen (C) was as today.
- **Tried again**: 2026-12-04, the author with 0.10.15: "very fluid now", perhaps only a
  feeling before; they recheck at each try and report.
- **To do**: if it comes back, ask when (slider, fitted or zoomed, maximised, laptop) and
  time that case with `--drag-sweep`; time a real drag to the frame presented, not only to the
  develop landed; the laptop.
- **Closed** (2026-12-11, 0.11.21): the author, after many sessions of editing: the lag is
  gone, "perhaps it was only my perception". Never reproduced by timing (a step of a held
  slider shown in 3-10 ms on the GPU); the one real stall found, AgX's "Auto range" on the
  window's thread, was fixed in 0.11.5. Reopen with the case (slider, zoom, machine) if seen.

### Colour speckles on fine detail: demosaic false colour, not lateral CA (seen 0.10.2)
- **Seen**: 2026-12-03, the author in the darkroom zoomed in on `_6140057.ORF` (Val Tignaga,
  Monte Rosa; OM-1, 12-100 mm f/4 at 66 mm, f/4, ISO 200): red and blue dots along the edges
  between snow and rock.
- **Checked**: 100 % crops of `render --region 3400,1500,700,700`: the dots are there with the
  default look (`--no-sidecar`), with capture sharpening on and off (sharpening is not the
  cause), and CPU ≡ GPU (one 8-bit step at most). darktable-cli 5.6 with its defaults (RCD,
  no CA correction) shows the same dots, a little stronger. Lateral CA measured by aligning
  the R and B gradients against G (4× upsampled, quarter-pixel steps) in five places: 0 at the
  centre, right, top right and bottom left, ±0.25 px at the left edge only: too small to make
  these dots. A 3×3 median on the chroma alone (Lab a/b, done on the 8-bit output) removes
  most of them without softening detail.
- **Cause (likely)**: demosaic false colour on detail near the sensor's resolution (the
  OM-1 has no low-pass filter), as in every RCD/PPG developer; Lightroom hides it with its
  default colour noise reduction, darktable does not.
- **To do**: a false-colour suppression (chroma median or a smoothing along edges, in
  linear light after the demosaic) with the raw CA module (roadmap 0.11.6), measured on this
  file and the corpus; meanwhile nothing to fix in the demosaic itself.
- **Fixed** (0.11.20): **False colours** on the demosaic (Low by default): medians of the
  colour differences over 3 × 3, green kept. On the 700 × 700 crop at 500 %: Off shows the
  red and orange dots, Low takes out most, High nearly all, the detail unchanged. Raw CA
  (0.11.8) still to measure on this file.

### A sub-module's header can push its switch past the sidebar's edge (0.11.10)
- **Seen**: 2026-12-07, in darkroom PNGs at the default sidebar width: "Denoise · shadows" in
  the Detail tab (indented 14 px, raw dots, mask icon, ×, ↺, switch) is wider than the panel,
  the switch cut at the right edge. The title is laid out at its full width (`fit_content`)
  when the raw dots follow it, so it never shrinks. The Masks tab (no indent) fits.
- **Lead**: let the title shrink and clip before the dots (a min width), or drop the indent
  when the header is crowded.
- **To do**: fix with the next sidebar change; check the longest names (`white_balance:` with
  a long instance name) at the narrowest sidebar.
- **Fixed** (0.11.13): the layer rows replace the headers; name, module, tag and value keep
  their width but give it back, cut short, when the row lacks room (a long name at 320 px
  checked in a PNG); chevron, icon, thumbnail and eye keep theirs.

### A masked denoise's mask reads the camera's exposure: "Highlights" selects nothing on a dark shot (0.11.11)
- **Seen**: 2026-12-07, by the author on `test/_5210094.ORF` (OM-1, 1/6400 s, ISO 200,
  brightened with the exposure and AgX white 1.73): "Denoise · highlights" (start L 55 75 100
  100) seemed impossible to switch off. The switch works (history and a UI test agree); on and
  off give bit-identical pictures (`--png-100` and `render`), and the mask view shows no
  yellow at all: the mask reads the half picture at the camera's exposure, where nothing
  reaches 55. The difference in the author's two screenshots is the quick half-size preview
  against the sharp view, not the denoise.
- **Fix agreed** (author 2026-12-07, next session, 0.11.12): read the denoise's mask with the
  main white balance **and the main exposure** (not AgX: its white/black would move the mask);
  a test on an underexposed, brightened picture; a note in the Mask part when a mask selects
  nothing in the photo.
- **Fixed** in 0.11.12: `Making.exposure` (the main exposure) in `rawInput`, in the cache key;
  the mask view (`raw` stage) and its picker read with it (`Options.prescale` 1); GPU ≡ CPU
  test with an exposure; `maskedShares` (CPU, 384 px, ~95 ms ReleaseFast on the lane after
  the views) feeds the "selects nothing" note. Test: `masked denoise: its mask reads the
  picture's own exposure…`. **On the author's edit itself nothing changes**: there the main
  exposure is at its default, and the brightening comes from a *masked* exposure
  ("exposure:highlights" +3.26) and AgX white, which the denoise's mask does not read (agreed:
  main exposure only); the note now says the mask selects nothing. Brightened with the main
  exposure (+3) instead, the sky turns yellow and on/off differ (checked with `render`).

### Sidebar: Sharpen's own row gone once a masked Sharpen is added while it is off (0.11.8) → fixed in 0.11.9
- **Seen**: 2026-12-06, the author in the darkroom: Sharpen off (never switched on), "+ Add a
  masked adjustment" → Sharpen: only the sub-module is listed, Sharpen itself disappears.
  Switched on first, then a sub-module added, then Sharpen off: both stay.
- **Cause**: `sidebar()` lists the unnamed instance "as absent" only when the edit has no
  instance of the module at all (`!shown`), so a named one hides it. Also
  `Edit.instanceFor` puts an unnamed instance of a non-main module after the named ones
  already there (sub-module listed above its module, and run before it).
- **Fix**: the unnamed instance always listed first (absent → its defaults); a new unnamed
  instance goes before the named ones of its module; a test for each.

### The mask view striped when zoomed out, on capture sharpening (0.11.2) → fixed (next patch)
- **Seen**: 2026-12-06, the author: capture sharpening with a luminance mask, the mask view on,
  Z from 100 % to the fitted view (24 %): vertical bands, some with a dotted pattern, some with
  no yellow at all.
- **Cause**: at that scale the sharpening's radius (0.79 × 0.24) falls under its minimum, so the
  GPU skipped the stage, and with it the mask; the mask view then read a plane never written
  (device memory left by the 100 % develop). The CPU always made the mask.
- **Fix**: the GPU makes the mask before deciding the sharpening vanishes; a GPU ≡ CPU test of
  the mask view on a view too small to sharpen, after a whole-size develop.

### Hot pixels survive denoise (0.11.3) → fixed in 0.11.4
- **Seen**: 2026-12-05, 0.11.3: on `_C050007_ISO12800.ORF` single red, blue or white sites
  stay after denoise (the author: "the red dots bother me"): impulses no similar patch
  matches, so the non-local mean keeps them.
- **Cause and fix**: not noise of the model's kind; the new Hot pixels module (on by
  default) fixes them before the highlights and denoise.

### Denoise made steps of edges and painted flats (0.11.3) → fixed in 0.11.4
- **Seen**: 2026-12-05, the author's live test at ISO 3200 and 12 800: cleaner but pasty,
  the fish's outline in steps; darktable's raw denoise looked better.
- **Cause**: each colour's sites were weighed on patches centred on themselves, so red,
  green and blue of an edge were smoothed differently and moved apart; the demosaic made
  steps of it, capture sharpening hardened them. PSNR, which the 0.11.3 tuning followed,
  favours the smoothest result.
- **Fix**: denoise on 2 × 2 cells, the four channels weighed alike, luminance and colour
  apart (Luminance 80 %: a grey grain left); judged by eye on 100 % crops.

### `bayerz help darkroom` and `help mcp` are behind the code (seen 0.10.12)
- **Seen**: 2026-12-04, writing the wiki. `help darkroom` breaks its lines in odd places
  ("the photos\nare read", "file\ndialog"): the text has hard line breaks that the wrapper
  then wraps again. It also lacks 0.10.11's options (`--assess`, `--frame PCT`, `--margin PX`,
  `--backdrop`, `--png-plain`), which the parser accepts. `help mcp` lists the tools of 0.10.4
  and earlier: `edit_reset`, `edit_paste`, `edit_pick_white` and `snapshots` are served but
  not named.
- **To do**: in a patch, take the hard breaks out of the darkroom's help, add the options,
  and build `help mcp`'s list from the tool table so it cannot fall behind; a test per help
  that every option the parser accepts is named.
- **Solved** 2026-12-05 (0.11.0): the darkroom's help wrapped to 78 columns, every option
  named, its usage the window's own (`app.usage`, a test in `src/main.zig` keeps them equal and
  the lines within the width); `help mcp` lists the tools from the server's table.

### A text's own U+FFFD came out as three (found 0.10.18, fixed)
- **Seen**: 2026-12-05, writing the darkroom's Info tab: a camera name already cleaned once
  (a control character turned into U+FFFD) showed three U+FFFD when cleaned again.
- **Cause**: `bz_describe.Text` took a well-formed U+FFFD in its input for a decoding failure
  and moved on one byte, so each of its three bytes became a replacement of its own. Only
  texts holding a real U+FFFD were touched (`bayerz info` of such a file too).
- **Fixed**: a decoded U+FFFD is a character like any other; a test keeps it.

### AgX's auto range crushed the shadows (found 0.10.14, fixed)
- **Seen**: 2026-12-04, first auto range (white and black at the 99.95 % and 0.1 % light, a
  tenth further out): `_6240057.ORF` went from 3.2 % to 14-20 % of pixels near black.
- **Cause**: the slope per stop at the pivot is the polynomial's whatever the range, so a black
  brought near the darkest light leaves a short, hard toe that drops it to 0 (darktable's AgX
  does the same). The first read, at 512 px with area means, lifted the darkest light too.
- **Fixed**: read at half size (superpixels, no means), and white and black found by
  bisection on the curve itself so the darkest light lands at 4 % of the formed range and
  the brightest at 95 %. `_6240057` now 3.2 % → 1.25 %; six photos checked by eye.

### AgX's GPU kernel with a look failed `spirv-val` (found 0.10.14, fixed)
- **Seen**: 2026-12-04, gates of 0.10.14: `OpFunctionCall` argument type does not match the
  parameter (`toSrgbWith` taking the push block as a pointer). RADV ran it and the GPU test
  passed.
- **Fixed**: `toSrgbWith` is `inline`, as every function reading a push block through a pointer
  already was; `common.push` for the block. Lesson: spirv-val catches what RADV forgives.

### The darkroom crashed on closing while a lane worked (found 0.10.12, fixed)
- **Seen**: 2026-12-04, `zig build darkroom -- FILE --tour 400`: a segmentation fault in
  `Platform.wake` from `Lane.loop` every time the tour ended (also at v0.10.11, so since the
  lanes of 0.10.7).
- **Cause**: `main` frees the window (its `defer` runs first) before `App.deinit` stops the
  lanes and the file dialog's thread, which wake the window when done.
- **Fixed**: `App.stopThreads` runs in a `defer` after the window's, so before it; `deinit`
  calls it again harmlessly. Three tour runs closed cleanly.

### A tooltip never showed when another frame came first (found 0.10.7, fixed)
- **Seen**: 2026-12-04, writing the test of the busy tab's tooltip: the pointer rested on the
  tab, but the tooltip did not come.
- **Cause**: `widgets.tooltip` asked for a wake-up only on its first hovered frame, and every
  frame drops the wake-ups not asked again; the busy mark's frame (every 500 ms) came first
  and took it. Any other frame in between (a caret's blink) would have done the same.
- **Fixed**: the tooltip asks again on each frame while it waits (test: the busy tab's
  tooltip shows after the delay).

### Switching tabs showed stripes of another photo (seen 0.10.6)
- **Seen**: 2026-12-03, the author with six ORFs in tabs: on switching, grey horizontal
  stripes where the photo goes, until its preview came (screenshot in their Pictures).
- **Cause**: a tab's canvas kept its layers (offsets into the developer's slots) while
  another photo's develops overwrote those slots; the first frame after the switch drew them
  with the old width. The layers were dropped only when the next develop was chosen, after
  that frame.
- **Fixed**: `App.claim` drops them before the room is drawn; the canvas draws the picture's
  frame in the panel's grey while nothing is developed (test in `canvas_test.zig`).

### Ctrl+O crashed the darkroom: the dialog's thread refused by pthread (seen 0.10.6)
- **Seen**: 2026-12-03, the author pressed Ctrl+O in `zig build darkroom`: panic "reached
  unreachable code" in `std.Thread` (`pthread_create` → EINVAL), from `Dialog.start`.
- **Cause**: the thread asked for a 256 KiB stack. With libc, glibc counts the static TLS of
  every loaded library inside the stack, and the Vulkan driver (Mesa) brings a lot: the stack
  left was too small, so pthread said EINVAL, which Zig's std treats as unreachable. The
  platform's tests never caught it: `bz_platform` has no libc and loads no driver.
- **Fixed**: the default stack (`Dialog.zig`); test in `darkroom/tests/library_test.zig`
  (a GPU context, then a dialog's thread: crashed before the fix). Any other small stack on a
  libc thread in a process with a GPU driver loaded meets the same problem.

### White balance sliders jump after a preset is chosen (seen 0.10.2)
- **Seen**: 2026-12-03, the author's first test as a photographer: choosing "As shot" or
  another preset changed the picture, but temperature and tint kept their old numbers, so
  touching the tint slider jumped the picture warmer.
- **Cause**: the sliders showed the parameters `temperature`/`tint`, which only mean something
  for `custom`; a preset's light was never shown, and a slider moved set only its own
  parameter, so the other one (stale) came into play with `custom`.
- **Fixed** in 0.10.3: `white_point.temperatureTintOf` gives each preset's light in the photo,
  the sidebar shows it while a preset is chosen, and moving one slider first records the
  other at the preset's value; tests in `sidebar_test.zig` and `white_point_test.zig`.

### Darkroom: segmentation fault on a change in the sidebar (seen 0.10.2)
- **Seen**: 2026-12-03, by the author trying 0.10.2 live: after a few previews, a crash in
  `sidebar.zig` reading `doc.edit.instances.items`.
- **Cause**: the sidebar listed the edit's instances while its controls changed the document;
  a change replaces `doc.edit` (the old one freed), so the loop went on over freed memory. The
  tests passed: the freed memory was still readable there.
- **Fix**: the sidebar takes the document read-only (`*const Document`, a test checks the
  type) and queues its changes; `Sidebar.apply` makes them once the sidebar is drawn.

### Shortcuts fired while a number was typed (seen 0.9.6, from 0.9.5)
- **Seen**: 2026-11-30, writing 0.9.6's tests: typing in a slider, Ctrl+W closed the tab and
  `?` opened the shortcuts, though the slider takes every key while typing.
- **Cause**: the shell's keys are read in `shell.bar`, at the top of the frame, before the
  slider is written and takes the key.
- **Fix**: `Ui.typing()` (the field typing in this frame or the last holds the focus); the
  shell's keys wait while it is true. Test "while a number is typed the shell's keys wait".

### Typed text could be read from a copy that was gone (found 0.9.4)
- Found writing `peekText`: `textFor` took `&(ui.input.text orelse return null)`, the address
  of a temporary copy of the optional's payload, and returned a slice into it. It read fine in
  every test (the stack slot was not reused before the caller copied the bytes), but it was a
  dangling slice. Now through a pointer to the field itself (`if (ui.input.text) |*t|`).

### An event to a compositor's object we destroyed ended the connection (found 0.8.4)
- Found reading the code while adding the clipboard, never seen live: destroying an object the
  compositor made (a `wl_data_offer`) freed its id at once, so an event already on its way to
  it (an `offer` right behind a `data_offer` we refused) named an unknown object and broke the
  connection. libwayland keeps such ids as tombstones. Now a zombie until the compositor
  reuses the id; tests in `wayland_connection_test.zig` and `wayland_window_test.zig`.

### The OM-1's "shoulder from 4000" was not real (claimed 0.1.6, corrected 0.7.1)
- 0.1.6 counted 150 files and found values from 4000 up ≈ 1.65× denser than just below: read
  as a non-linear shoulder, with Adobe's white at 4000 as support. Counted per level on 40
  files at 0.7.1: flat up to 4085; clipped sites spread over 4086-4095 (noise on the clip).
  Their sum is what made the 4000-4095 bucket denser. The OM-1 now clips at 4080
  (`cameras.zon`); Adobe's 4000 is a prudent margin, not the sensor's.

### Pink centres in clipped lights (seen 0.3.5, fixed 0.7.1)
- A site clipped in one or two channels, scaled by white balance, came out pink. The
  `highlights` module rebuilds it from the colours that did not clip; seen gone on the
  author's `_3260151.ORF` (blown sky) and `_3260026.ORF` (sun against the light), at full size
  too (lit hair no longer fringed).

### `zig-out/release` kept older versions' archives (seen 0.6.4)
- Building 0.6.4's release left 0.6.0's two archives beside the new ones: the install step
  adds files and never removes any, and the procedure uploaded `zig-out/release/*`, so a
  release could have carried another version's archives (unlisted in its `SHA256SUMS`, still
  confusing, and a stale `SHA256SUMS.minisig` could sit next to a new list). Zig 0.17.1's build
  has no step that empties a folder. The release now goes to `zig-out/release/X.Y.Z/`, one
  folder per version, and the procedure uploads that folder.

### `std.DynLib` does not build for Windows (Zig 0.17.1, seen 2026-11-27)
- "unsupported platform": 0.17.1's `std.DynLib` covers ELF and `dlopen` systems only, and
  `std.os.windows` declares no `LoadLibrary`. `src/gpu/library.zig` declares the three
  kernel32 calls itself (`LoadLibraryExW` with System32 only, `GetProcAddress`,
  `FreeLibrary`). Seen when the engine was first built for Windows; under Wine the GPU tests
  then ran on the real GPU (winevulkan) and passed.

### Phase 7 review (0.8.0): no serious defect, four smaller findings, all fixed with a test
- An independent read (a subagent, sonnet) of bb1a3f5..v0.7.5 (highlights, default exposure,
  white balance, AgX look, capture sharpening): no memory-safety, crash or untrusted-input
  defect; the maker-note presets, BaselineExposure and the camera database checked clean.
- **The tiled CPU sharpening had no test with more than one tile** (every test picture was
  smaller than 192 px): now 420×300, 193×40, 40×193, 385×386 at radius 0.3, 0.7, 1.5, masked,
  against every pass of `pixel` over whole planes: the same bits.
- **A part's sharpening reaches 2·10·r + 1 px, not the 12 the test checked**: the test now
  takes a part of 190×150 and checks the inside beyond 61 px to the bit, and that the border
  may differ (by design, as feathered masks; buglog "A refined mask may differ…").
- **A file preset no picture can be balanced for failed the whole develop** (a broken maker
  note: red 4096 times green, or near 0): now the standard light of that preset is used.
- Auto and the picker read one white level for every colour, as `prepare` does: a comment says
  so (no change).
- Found alongside: `tools/corpus.zig` no longer compiled since 0.7.4 (`agx.apply` takes a look)
  because no gate built it. Fixed; `zig build test` now builds the corpus tool and the
  benchmarks (not run), and the corpus also develops every file with auto white, sharpening
  everywhere, a masked tungsten stage and a look.

### Phase 6 review (0.7.0): one serious defect and eleven smaller ones, all fixed with a test
- **A failed clean-up after the switch removed the version just installed.** `activate` pointed
  `current` at the new version, then synced and pruned; an error there (a stale folder that
  cannot be removed, an I/O error on the sync) sent `update` to `unstage`, which deleted the
  folder `current` now pointed to: `bayerz` on the PATH dangling, no `--rollback`. Reproduced by
  the reviewer. Pruning is now best effort and `unstage` never touches the current version.
- **`install.sh` installed without a signature check when minisign was missing**, trusting an
  unsigned `SHA256SUMS`; the first install is where `bayerz update` gets its key. It now stops,
  unless `--no-signature` (the author's choice).
- Smaller: re-staging the version `previous` points to deleted it before the new copy was
  checked; no lock between two updates; no timeout on downloads (std's HTTP client has none on
  reads: a watch task cancels after 30 s without a byte); a stale `.current.new` followed by GNU
  `ln`; `install.sh` downgrades without `--version`; an older signed release reported as "up to
  date"; wget without a size bound; `readLink` truncating silently; buffers sized from a tar
  header; the signing tool's key and scrypt memory not wiped, echo left off on Ctrl-C.
- Left as is: `install.sh` takes no lock (POSIX sh has no `flock`); the trusted comment's
  timestamp is not compared with the build's (an older release is reported instead).
- Lesson: after the step that cannot be undone, nothing may fail the whole operation; a
  clean-up that runs on error must check what it removes against the live state.

### Phase 5 review (0.6.0): seven defects found by an independent read, all fixed with a test
- **A hostile sidecar or preset could hang Bayerz for hours.** The reader checked an object's
  fields for duplicates pairwise, before refusing unknown names: two million fields in a 16 MiB
  sidecar meant ~10¹² comparisons. The ZON reader now takes 64 fields per object and 2 M values
  per document (`zon.max_fields`, `max_values`; a module may not have more than 64 parameters,
  checked at compile time).
- **A batch could free memory under its running threads** when writing to stdout or stderr
  failed (`render a b c -o out/ | head -1`, a full disk): the report loop returned before awaiting
  the stages. It now stops the batch, drains, awaits, then returns the error.
- **`preset` history entries were not folded**: each holds a whole edit, but only `replace`
  counted against the 16 kept, so a few large presets could make a sidecar unsaveable for good.
  Both now count (`Variant.holdsEdit`).
- **MCP `preview` and `compare` said they were read-only** while their `output` writes a file;
  and a positional argument starting with `-` became an option. Both fixed; a test checks that no
  tool with `output` is read-only.
- **`edit set` leaked its text when the edit refused the change** (`errdefer` does not run when a
  command reports a failure and returns an exit code): debug builds then exited 70.
- **The batch's JSON message lost the start of a file name** (`trimStart` takes a set of
  characters, not a prefix: `bear.ORF` became `.ORF`).
- **Shapes of a denormal size gave infinite slopes and NaN weights**: gradients need two points
  0.0001 apart, ellipses radii of 0.0001 at least.
- Lesson: `errdefer` after `return ctx.fail(...)` never runs; a bound on every container of an
  untrusted format, not only on its bytes.

### `compare` reported ΔE ~20 for any change, even +0.01 EV (seen 0.5.5, fixed 0.5.9)
- **Seen:** by the tester subagent at 0.5.9: a one-step change gave a large ΔE, and the GPU's
  `compare` with a blurred mask looked far from the CPU's.
- **Cause:** `analysis.lab.Converter` built its 65 536-entry table from encoded to linear values
  four lanes at a time, and `srgbDecode` leaves lane 3 (alpha) alone: one table entry in four
  stayed encoded, so a sample one step brighter could jump to a very different linear value.
- **Fix:** the table is built three lanes at a time. Tests check every entry against the scalar
  decode and that a picture one step brighter gives ΔE < 0.1. Lesson: a helper that skips alpha
  must not be used on four data lanes.

### History folding counted `replace` entries in a 1-bit sum (seen and fixed 0.5.4)
- **Cause:** `Variant.apply` started the count of `replace` entries as
  `@intFromBool(a) + @intFromBool(b)`: two `u1`, whose sum overflows when both are true (a
  change made by hand, then a `replace` change). No caller applied a `replace` yet, so it never
  ran; seen while reworking `apply` for undo.
- **Fix:** the sum is taken in `usize`. Zig: a sum of `@intFromBool`s needs a cast first.

### The fuzzer stopped on a "leak" in the CR3 codec's target (2026-12-26, after 0.14.10, tests, fixed)
- **Seen**: the long gates, module raw: `SafeAllocator` reports 72 bytes (align 8) and no stack trace, and the target stops. `zig build`
  still ended with exit code 0: read the log, not the code.
- **Cause**: the race of `std.Io.Threaded` below ("JPEG fuzz target leaked 64 bytes"), here through `parallel.forRange`: 48 bytes of the task
  and 24 of its arguments (a pointer, begin, end) are the 72. The input kept, run again 200 000 times under the leak check: nothing leaks.
- **Fix**: the fuzz targets that decode or encode take `core.testing.fuzz_io`, an `Io` with no threads. The other tests keep the threads.

### The corpus tool failed every X-Trans file (2026-12-26, 0.14.10, tools, fixed)
- `NotBayer` on 76 files: the tool called the Bayer demosaic itself; `develop` was right. It now takes the demosaic of the pattern.
- The corpus no longer fits in three hours: `-Dcorpus-part=K/N` runs it in pieces.

### JPEG fuzz target leaked 64 bytes with more than one thread (seen 0.3.6, explained 0.4.0)
- **Cause (from the standard library's source, not reproduced):** in `std/Io/Threaded.zig`,
  `Group.Task.start` signals that the group has finished (`fetchSub`, futex wake) and only then
  calls `task.destroy` on the task's own allocation. The thread awaiting the group can return and
  the test's leak check can run before the worker frees it. The allocation is the task header plus
  the 16-byte argument tuple of `forWorkers` (a pointer and an index): about 64 bytes, align 8, no
  useful stack trace, only with more than one thread. It was never the encoder.
- **Handling:** the fuzz target keeps `threads = 1`; the same race could in principle hit the
  exit-70 leak check of `ProcessAllocator` if a process ended right after its last `await`.
  Seen again with a different size or alignment, it is something else.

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

### Zig's SPIR-V is version 1.0 but needs 1.3 (seen and fixed 0.4.3)
- The 0.4.1 blob passed on RADV and was invalid: `spirv-val --target-env vulkan1.2` said
  "operand StorageBuffer(12) requires one of these extensions". Raising the version word to 1.3
  makes it valid; `tools/spirv_fix.zig` does it in the build. Found only once the validation
  layer ran (0.4.3): a driver accepting a module proves little. Check new kernels the same way
  (`spirv-val --target-env vulkan1.2 blob.spv`, or the layer through the tests).

### GPU surprises of 0.4.5 (all worked around, kept here for the next kernel)
- **Run-time indexing of push constants reads wrong on RADV**: `push.factors[(y & 1) * 2 + (x & 1)]`
  returned element 0 whatever the index (white balance applied the red factor to every site).
  The validation layer says nothing. Choose among constant indices instead (`if`/`else`).
- **Copying an array out of the push constants needs SPIR-V 1.4**: whole-structure reads, and
  making a vector of an array (`const v: Pixel = push.cols[0]`), emit `OpCopyLogical`, which the
  validator refuses below 1.4 (and 1.4 changes the entry point's interface rules). Read lane by
  lane.
- **`@intCast` between `u32` and `i32` is broken in the SPIR-V backend of Zig 0.17.1**: the
  unsigned value is stored in the signed variable without a conversion (`spirv-val`: "OpStore
  type does not match"). Use `@bitCast` (values below 2^31).
- **`@max(i32, 0)` narrows to `u31` (seen 0.11.3)**: with a comptime 0 the result type is
  `u31`; assigned back to an `i32` the SPIR-V backend stores it untyped (`spirv-val`: "OpStore
  type does not match"), and RADV crashed compiling the pipeline. Clamp with branches
  (`if (r < 0) r = 0`).
- **Vectors in `extern struct`** are refused on the CPU target; push structures use arrays of
  `f32` and the entry point makes the vectors.
- **The device is not bit for bit**: it fuses `a * b + c` and reassociates where the CPU does
  not, even around an explicit `@mulAdd`; a grey 16-bit sample came out one step off. Tests of
  kernels that round to integers allow one step; the float kernels agree to a few ulps.
- Dispatches are one-dimensional: devices that allow fewer than 2^20 workgroups in x are
  skipped at selection.
- **Division is not exact on the device (seen 0.5.6, RADV)**: `61.0 / 61.0` is not 1 there, so
  the `scale` kernel's area borders (`ox * src / dst`) fell a hair early and let a neighbour into
  the mean with a weight of ~x·1e-7 (7e-6 off at the identity). Work out positions in whole
  numbers (in units of `1 / dst`) and take one scalar reciprocal at the end; never derive an
  index or a border from a float quotient.

### `@field` with a `comptimePrint` name crashes Zig's SPIR-V backend (seen 0.7.5, Zig 0.17.1)
- **Seen**: 2026-11-28, the capture sharpening kernel: reading push fields `w1`..`w5` as
  `@field(p, std.fmt.comptimePrint("w{d}", .{t}))` in an `inline for` made `zig build-obj
  -target spirv64-vulkan` die with SIGSEGV (no message). The same loop reading `p.w1` compiled.
- **Worked around**: a comptime `switch (t) { 1 => p.w1, ... }`. Not reduced further or
  reported upstream yet.

### "CPU and GPU pictures differ in 1.29 % of the samples, a few by 255" on the laptop (2026-11-23, not a bug)
- The first laptop report compared two TIFFs "as 8-bit samples": 120 932 352 of them, which is
  twice the 60 466 176 samples of the picture, because `render` writes 16-bit TIFFs by default and
  the comparison read their *bytes*. A 16-bit sample one step apart differs in its low byte, and by
  255 when the step crosses a byte boundary (0x0100 against 0x00FF). Run properly (`gpu-diff`, 8-bit,
  same file, same machine) the UHD 620 gives 744 differing samples of 60 million (0.001 %), by 1 but
  for one by 2: the same as the AMD machine. Compare 8-bit renders (`--depth 8`) or `gpu-diff`.

### `bayerz get` shows `enabled` only when an instance is off (seen 2026-11-28, laptop round 5)
- **Seen**: after `edit FILE on capture_sharpening` printed `capture_sharpening.enabled = true`,
  `get` listed the module's parameters without `enabled`; after `off` it shows
  `enabled = false`. `get` prints every other value, defaults included, so the switch should
  be listed both ways for modules that can be switched off. Small fix for a patch, with a test.
- **Not a bug, same report**: `mask ... add ellipse ... soft 0.5` echoes without `soft 0.5`
  because 0.5 is the default feather; the sidecar stores it, and `soft 0.2` is echoed.

### A step in the bar above the Library's grid while scrolling (seen and fixed 2026-12-23)
- **Seen** (the author, 0.12.29, two screenshots): by date, just before the next outing reaches
  the top, a grey band covered the lower part of the header, or the filters' last line, but not
  its margins.
- **Cause**: the header kept at the top is a float, and floats were cut by nothing: pushed up,
  it left the grid. The same for the stars, the series' marks and the sidebar's row bars.
- **Fixed in 0.12.30**: `Float.within` cuts a float as the element it is written in.

### The quick look's wheel did nothing (found by reading and fixed 2026-12-23)
- **Cause**: the photo's element was not `scrollable`, so the veil behind it took the wheel.
- **Fixed in 0.12.30**. To confirm live: the wheel and a pinch, one photo and several.

### `zig build release` fails on 0.12.28 (seen and fixed 2026-12-22)
- **Seen**: "not the code of ...: its symbols would name the wrong lines": the build with debug
  information had `.text` 0x90 bytes shorter than the stripped one, though a 300 KB test program gave
  the same functions in both. No release was published from that tag.
- **Fixed in 0.12.29**: one build with symbols; the shipped program is it without them.
