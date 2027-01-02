# Changelog

All notable changes to Bayerz are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project
uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- **RawDB beside raw.pixls.us**, in the tab of a photo Bayerz can't develop, in the report it prepares and in the wiki: a second place to give a sample photo, for when the first doesn't answer.

## [0.16.11] - 2027-01-02

Sony: photos at the extended low sensitivities open as bright as they should, on every recent body.

### Fixed
- **Sony's extended low sensitivities** (ISO 50 to 80 on most bodies, ISO 40 to 64 on the A7S III). The camera exposes these photos more than the sensitivity says and expects them to be opened darker. The recent bodies
  write by how much in the file, in a field nobody had documented as far as we know (0x7316 of the raw image's directory: 128 is nothing, 64 a stop less), and Bayerz now reads it there. Until now it went by the sensitivity:
  a guess on thirteen full-frame bodies (A1, A1 II, A7C, A7C II, A7CR, A7 IV, A7 V, A7R III, A7R IIIA, A7R IVA, A7R V, A9 and A9 II), and nothing at all on the A7S III, A9 III, RX1R III, FX2, FX3, FX30, ZV-E1 and the
  APS-C bodies from the A6400 and A6100 on, the RX10 IV, HX95 and HX99, whose photos would have opened too light. Found by changing copies of our samples a field at a time and looking at what Adobe's converter makes of them, and checked on four
  files of the A7R IV taken at ISO 50. The A7 III, the other compacts and the older bodies still go by their sensitivity, as Adobe does.

### Changed
- The Library makes its thumbnails again, once, so that none is left with the old brightness.

### Known gaps
- Apart from the A7R IV, no recent body has been seen on a file of its own taken at a low sensitivity.

## [0.16.10] - 2027-01-02

Panasonic: the compacts and the recent full-frame bodies open with their own colours.

### Added
- **Colours of 36 more Panasonic cameras.** Full frame: S1H, S1 II, S1 IIE, S1R II, S5 II (and IIX) and S9. Compacts: L10, LX2, LX3, LX5, LX10, LX100, LX100 II, FX150, CM1, FZ28, FZ35, FZ45, FZ50, FZ70, FZ80, FZ100, FZ150, FZ200,
  FZ300, FZ1000, FZ1000 II, FZ2000, TZ60, TZ70, TZ80, TZ90, TZ95, TZ100 and TZ200; and the Four Thirds L1. Under their regional names too (ZS, TX, FZ2500, FZ330, LX15, TZ99, ZS300…). Every value is identical to
  LibRaw's on one sample file or more for each, but for the LX2, LX3, LX5, FZ200 and L1: no free sample was found, and their values come from the Leica D-LUX 3, 4 and 5, V-LUX 4 and Digilux 3, which are the same cameras.

### Fixed
- The files of the recent full-frame bodies hold 12 or 14 bits a sample, and Bayerz took them all for 16: with their colours alone they would have opened nearly black. The depth is now the one the file states.
- **Leica D-LUX (Typ 109), D-Lux 7 and C-Lux**: at the sensitivities under the sensor's own, burnt highlights could turn pink, and the Typ 109's photos opened a stop too light.
- **Leica Digilux 3**: its burnt highlights could turn pink. The level where its sensor stops is now measured.
- Adobe's converter gives a level too high for the TZ200 family at ISO 100 and for the FZ28: measured on their files instead.

### Changed
- The Library makes its thumbnails again, once, so that none is left with the old colours.

### Known gaps
- On the FZ1000, FZ1000 II and CM1 the level under ISO 125 is Adobe's, never seen on a file.

## [0.16.9] - 2027-01-01

Lenses: names for Pentax and Samsung, distortion undone on Samsung, on the recent Coolpix and on the older PowerShots.

### Added
- **Names of the lenses on Pentax and Samsung NX cameras**, on the Ricoh GR III and on the Samsung GX bodies, whose files only give a number: 266 lenses. They show in Info, in the Library's filters and in exported photos. A
  number that several lenses share is left without a name, not guessed.
- **Lens distortion undone** on the Samsung NX bodies, NX mini, Galaxy NX, EX1 and WB2000; on the Nikon Coolpix B700, A1000, P950, P1000 and P1100; on the Canon PowerShot S95, S100, S110 and G1 X. As for the other
  brands, only when the camera corrected its own JPEG. Measured against those JPEGs on 19 files, most photos
  line up within about 0.1 %, the A1000's within 0.2 %, a few Samsung ones within 0.4 %. The WB2000's formula is the EX1's, not compared: its sample's JPEG is cut to 16:9.

### Changed
- Photos of these cameras open with straight lines and a slightly different framing, edits made before included. To have them as they were, turn off Distortion in the Lens row.
- The Library reads its photos again, once, to know their lenses, and makes its thumbnails again.

### Known gaps
- Pentax's distortion, and that of the Samsung NX1 and NX500, is not corrected yet: their numbers are not understood.

## [0.16.8] - 2027-01-01

Eight more looks in Colour grading, inspired by film and cinema.

### Added
- **Eight looks in Colour grading**: Golden hour, Tungsten night, Cinema print, Muted cinema, Soft portrait, Vivid slide, Vintage slide and Faded print. They are our own settings of the module's sliders, tuned by eye on real
  photos: inspired by known films, not measured copies of them.
- **The Look menu is in groups**: Base, Cinema and Film.
- **Amount works on a look too**, and on a grading made by hand: it is always there under the Look menu, and lowers the whole effect together. A look at 40 % is still shown by its name.

### Changed
- `colour_grading.amount` also scales brilliance and vibrance when the grading does not come from a match. After a match nothing changes: it scales tints and saturations only. An edit is developed differently only if
  the amount had been lowered from the command line, without a match, on a grading with brilliance or vibrance.

## [0.16.7] - 2027-01-01

Micro Four Thirds: nearly every Olympus, OM System and Panasonic body with interchangeable lenses now opens with its own colours.

### Added
- **Colours of 58 more cameras.** Olympus and OM System: PEN-F, E-M1, E-M1 Mark III, E-M1X, E-M5, E-M5 Mark III, E-M10 Mark II to IV, E-P1, E-P2, E-P3, E-P7, E-PL1, E-PL2, E-PL3, E-PL5 to E-PL10, E-PM1, E-PM2, OM-1 Mark II,
  the OM System PEN, and the Four Thirds E-3, E-5, E-300, E-330, E-400, E-410, E-420, E-450, E-500, E-510 and E-620. Panasonic: G2, G3, G5, G6, G7, G8, G10, G95, G100, GF2, GF6 to GF10, GM1, GM5, GX1, GX8, GX9 and GX85, under
  their regional names too (G80, G81, G85, GX80, GX7 Mark II and III, G90, G91, G99, GX800, GX850, GX880…). One sample file or more for each, every value identical to LibRaw's. Before, their photos opened without
  the camera's colours.

### Changed
- **The default exposure of an ORF is read from the file**, where the camera writes it, and no longer taken from the model alone. At the sensitivities under the sensor's own (LOW, ISO 100) Olympus and OM System
  photos opened too light, by nearly a stop on the E-M10 Mark IV; now they open as they should. From ISO 200 up nothing changes for the cameras already supported.
- On the Panasonic G8, GX85, GX9, GF9 and GF10 the level at which the sensor clips, and on the GX85 the exposure, follow the sensitivity under ISO 200, as in Adobe's converter.
- The Library makes its thumbnails again, once, so that none is left with the old colours or exposure.

### Fixed
- The E-M5's sensor clips lower than Adobe's converter says: with that value its burnt highlights would have turned pink. Measured on one file.

## [0.16.6] - 2027-01-01

Groundwork for Windows: the Library can keep folders of a Windows disk. Nothing changes for who uses Bayerz on Linux.

### Changed
- **A path is written the same way on every system**, with `/` between names: `C:/Photos/2026` and `//server/share/Photos` on Windows. What the system gives is turned into that form as it comes in, and into
  Windows' own when it goes out (the clipboard, the file dialog). The rules are in one place, `src/core/path.zig`, and those of Windows are tested on Linux too.

### Fixed
- On Windows, as far as Wine can tell: no folder could be added to the Library, which took only paths starting with `/`; galleries and the export queue refused every photo for the same reason; a RAW's JPEG was not
  found beside it; and the log did not recognise a folder's path such as `C:/Photos`, so a copy made to be shared could have shown its name.

## [0.16.5] - 2026-12-31

Groundwork for macOS and Windows: everything builds for them. Nothing changes for who uses Bayerz on Linux.

### Added
- **`zig build check-ports`** builds both programs and every test for macOS and Windows, on any machine and running nothing. It is run before every version, so that neither falls behind again. `zig build check
  -Dtarget=…` does the same for one system. Bayerz still has nothing to download there, and has never run on a Mac or on a real Windows.

### Changed
- What depends on the system sits in one place for each thing, behind the same names: the decoder's isolation (`src/isolate/system.zig`), the window with its dialogs, file manager and browser
  (`src/platform/desktop/`), the folders watched, files' permissions.
- **On a system without a sandbox for the decoder no RAW file is read**, and Bayerz says why: no helper is started at all.
- Linux's system calls can be named only when building for Linux. The standard library's compile everywhere, and on another system would have asked its kernel for something else.
- The instructions for macOS (`docs/osx/`) say what builds and what works there today.

### Fixed
- The tests for Windows did not build since 0.16.2.

## [0.16.4] - 2026-12-31

The interface's English written again, and every RAW format offered to Bayerz by the desktop.

### Added
- **"Open with" for Samsung's SRW, Leica's RWL and Olympus' ORI**, which most desktops have no name for: the menu entry now comes with a small file that names them
  (`~/.local/share/mime/packages/bayerz.xml`). An update writes it at the first start, unless the menu entry was removed by hand; `bayerz launcher --remove` takes it away too.

### Changed
- **The English of the whole window is plainer**: hints, messages and descriptions, more than 540 of them, are shorter and say what a button does. A few names change with them: "Flip" (crop) is "Swap", "Grade on the
  photo" is "Adjust on the photo" as in the other modules, a retouch's "patch" is the "copied area". The command line and the Italian are as they were.
- The English wiki names buttons, menus and messages as the window now does.

### Fixed
- Saving an edit scanned its folder in the Library twice: a file still being written is now waited for, and scanned once. The log no longer has a line for a scan that found nothing new.

## [0.16.3] - 2026-12-31

The interface's Italian written again.

### Changed
- **The Italian of the whole window reads as Italian**: hints, messages and descriptions, more than 550 of them, were translated word by word from the English and are now written from what they mean. A few names change
  with them: "Rendi propria" (a mask) is "Scollega", "Gradua sulla foto" is "Regola sulla foto" as in the other modules, "Forma" and "Gira" (crop) are "Formato" and "Inverti", "Dimensione piena" (export) is
  "Dimensioni originali". The English is as it was.
- The Italian wiki names buttons, menus and messages as the window now does.

### Fixed
- In Italian, clipped highlights and shadows had two names, and the log was called "log" in one message and "registro" in the others.

## [0.16.2] - 2026-12-31

Bayerz in the applications menu, and a RAW never takes along a JPEG that is not its own.

### Added
- **An entry in the applications menu**, with the icon: it opens the Library, and RAW files can be opened with Bayerz from the file manager. The window has its icon in the taskbar. `install.sh` writes it,
  without root; after an update from an older version the first start does. An entry changed by hand is left as it is, and one taken away is not put back.
- `bayerz launcher` writes the entry when asked, `bayerz launcher --remove` takes it away (before uninstalling, too).

### Changed
- **A RAW and a JPEG of one name are one photo only when both say when they were taken, within two seconds.** Where either does not say, they are now two photos, in every folder.

### Fixed
- **In a folder outside the Library's own, an unrelated JPEG with a RAW's name was moved, put in the trash or deleted with it**: the name alone paired them. Their times are now read as soon as the folder is
  opened; until then they are two photos, and what is done to one is not done to the other.
- A file replaced by another of the same name since it was read is no longer taken for the one before when photos are moved or deleted.
- Deleting for good asks again when more JPEGs would go than the question said.
- The instructions to remove Bayerz say that the Library's galleries go with its folder.

### Known limits
- "Open with" does not offer Bayerz for SRW, RWL and ORI files on desktops that have no name for them.
- The update from the window, from one published release to the next, is still to be tried.

## [0.16.1] - 2026-12-31

The first public release: 0.16.0 with a new signing key.

### Added
- `SECURITY.md`: how to report a security problem in private.

### Changed
- **The key that signs the releases is new** (ID `737F32A4808B93E7`), in the program and in `install.sh`. A Bayerz built before this version cannot update by itself: install this one by hand.

## [0.16.0] - 2026-12-31

Phase 15 closed: pictures other than RAWs (0.15.1-0.15.6). WebP export, JPEG, PNG, TIFF and WebP files in the Library and the viewer, a RAW and its JPEG as one
photo, and tags. This version holds what the review of all that code found, and the long tests.

### Added
- Forms for GitHub issues (a camera, a system, anything else) and a **Community testing** section in the README.

### Changed
- The README has buttons to the website, the wiki and the news.
- The README is shorter and easier to read: the brands read instead of every model (those are in the wiki), what each part of the program is for, how to help.

### Fixed
- **A rating or tags taken away in the Library came back** with the next change in the darkroom, when the photo was open in a tab and its sidecar held nothing else.
- A RAW deleted or put in the trash whose JPEG could not follow was told as not done, although it was gone: now it is told done, and the JPEG left behind is told apart with the reason. A JPEG already gone is no failure.
- A rating or tags that could not be written stayed in the filters until the next scan: the sidecar is read again at once.
- WebP with a quality near 100: parts of a picture asked for smoothing between blocks that no reader did, when its smoothest part needed none.
- MCP: tags, or a variant's or snapshot's name, given without saying the action could be read as the action (`tags: ["clear"]` cleared them all). Refused now.
- `bayerz tag` and `bayerz rate` on a photo that does not exist say so.
- **A JPEG cut short or damaged keeps what it holds**: past the cut the rest is grey, where it was made-up stripes, and between restart markers only the damaged part is lost, where the whole picture was refused.
  On a 20 MP photo cut, with restart markers, and with damage between them: the same pixels as libjpeg's.
- Made-up files that kept the isolated helper busy for minutes (a JPEG of empty scans, a TIFF of hundreds of millions of tiles) are refused; a WebP that made it stop with an error is read.
- A TIFF that packs nothing but still names a predictor opens with its own values.
- Info calls a JPEG of a kind not read by its reason, not damaged.
- A JPEG with both JFIF's and Adobe's markers takes its colours from the first, as libjpeg does; one with stray bytes between its segments is read, where it was refused.
- A TIFF whose bytes are written from their lowest bit (`FillOrder` 2) opened as noise or not at all.
- **A TIFF with a palette of sixteen bits holding white, or nearly, did not open**: the isolated helper stopped with an error (found by the long fuzz).
- An animated WebP whose first frame is smaller than the whole is shown at its full size, the frame in its place on white.

### Tests
- New fuzz seeds (PNG of 16 bits with every filter, TIFF in tiles and in floating point, small lossless WebP) and a target over a whole picture with its EXIF and profile.

### Checked
- The code since 0.15.0 was read again by three reviewers: what they found is above, but for a RAW and a JPEG of one name in a folder never scanned, left in the bug log.
- The whole corpus (2230 files, none failed) and the Windows tests under Wine: clean. The long fuzz found the TIFF palette above; run again on the readers after the fix, clean, as were the other parts (the interface for 103,000 runs).
- Speed: two cases of the bench read 5-7 % slower than the saved figures, with the same machine code as 0.15.0 placed elsewhere in memory (`docs/benchmarks.md`).

### Known limits
- Tags, and a RAW with its JPEG as one photo, were not tried by hand in the window yet. Nothing since 0.14.0 was tried on the laptop by hand.
- A real update from the window waits for a published release.

## [0.15.6] - 2026-12-30

Tags in the Library.

### Added
- **Tags**: words of your own given to photos, kept in their sidecars beside the rating (at most 32 characters each, spaces allowed; capitals make no difference).
- The chosen photo's tags in the sidebar, each with a × and a line to add more. **`T`**, or **Tags…** in the menu, opens a box over the selected photos, or the one viewed large: a tick for the tags all of
  them have, a dash and "2 of 4" for those only some have; typing finds a tag or makes a new one.
- **A row of tags in the filters**: the eight most used, the others behind +N, and Untagged. Typed: `tag:rosa`, `tag="Monte Rosa"`, `tagged`, `-tagged`; plain words look in the tags too.
- Tags in Info; `bayerz tag FILE [add TAG... | remove TAG... | clear]`, with `--json`, and the MCP tool `tag`.

### Changed
- Sidecar format 17 and index version 4. An older index is read as it is, and the sidecars are read again once for their tags; the photos are not.
- A photo with only tags does not count as edited, as with a rating alone; its sidecar goes with its last tag.
- `--png-menu`, `--png-rename` and the new `--png-tags` work with `--place` alone.

### Checked
- In drawings of the window on copies of 28 real photos tagged from the command line, dark and light, in Italian; the box by its keys in a test.

### Known limits
- Tags are not written in exported pictures, nor read from other programs' files. A tag cannot be renamed everywhere at once.
- An older Bayerz does not write over a sidecar of format 17.
- Not tried live in the window. For the minor's close: a long fuzz of `edit` and `library`, the Windows tests.

## [0.15.5] - 2026-12-30

A RAW and its JPEG are one photo.

### Added
- **A RAW and the JPEG of the same shot are one photo in the Library**: the RAW is shown, with a dark **+JPG** tag at the lower right of its thumbnail and beside its name in the image viewer;
  Info names the JPEG. A pair is one RAW and one JPEG with the same name in the same folder; when both say when they were taken and it is more than 2 seconds apart, they stay two photos.
  Two RAWs or two JPEGs under one name pair with nothing.
- The sheet of **Delete permanently…** says how many JPEGs go too.

### Changed
- **The JPEG goes with its RAW** when it is renamed, copied, moved, put in the trash or deleted. Renamed, copied and moved it is both files or neither: a name taken by either leaves both where
  they are.
- A pair counts as one photo everywhere: All photos, the folders' and dates' numbers, the bar under the grid, the filters, what a folder holds before it goes to the trash. The type filter lets
  it through as a RAW and as a JPG.
- Series are recognised with the cameras' JPEGs between their frames.

### Checked
- In drawings of the window, on copies of seven real pairs of an OM-1, a RAW alone and a JPEG alone, in the three themes and in Italian.

### Known limits
- A JPEG exported beside its RAW with the same name is taken for its own. The JPEG of a pair is not shown by itself.
- A rating given to such a JPEG in 0.15.3 or 0.15.4 stays in its own sidecar and is not shown.
- Not tried live in the window. For the minor's close: a long fuzz of `raw` and `isolate`, the Windows tests.

## [0.15.4] - 2026-12-29

PNG, TIFF and WebP in the Library.

### Added
- **PNG, TIFF and WebP files in the Library and in the image viewer**, as JPEGs are since 0.15.3: the light blue strip and a tag of their own (**PNG**, **TIF**, **WEBP**); looked at, compared,
  rated, marked, moved; not developed nor exported. The type filter has **Others** for them (`type=other` typed).
- **Three readers of our own**, run in the isolated helper: PNG (`raw.png`: every colour type and depth, interlaced too), TIFF (`raw.tiff_picture`: strips and tiles, 1 to 32 bits, floating
  point, LZW, deflate, PackBits, JPEG) and WebP (`raw.webp`: lossy with its loop filter, lossless, see-through, an animation's first frame).
- Rows are averaged down as they come, so a thumbnail of a large PNG or TIFF never holds the whole picture. 16-bit and floating point files keep their depth until the colours are sRGB.
- `bayerz info` names the format of a PNG, a WebP or a finished TIFF and reads its shooting data.

### Changed
- What is see-through is laid on white.
- A PNG or a WebP given to the darkroom is refused as such.

### Checked
- WebP: pixels identical to libwebp's `dwebp` on 133 real files, on 40 made ones of every kind and on a lossless one of 20 MP.
- PNG (31 kinds) and TIFF (30): identical to ImageMagick's, but for half a step of rounding where something is see-through, half a step in a palette, and the values outside black and white a
  floating point file can hold, which are cut.
- 519 RAW files, most built as TIFFs: none taken for a finished picture. A short fuzz of `raw` (1.4 million runs) found nothing.
- 20 MP on one core: PNG 0.33 s, TIFF 0.32 s (LZW, 8 bits) and 0.59 s (ZIP, 16 bits), WebP 0.34 s lossy and 0.40 s lossless.

### Known limits
- CMYK and Lab TIFFs are refused, those Bayerz exports for print too. A PNG's `gAMA`, `cHRM` and `cICP` are not looked at: without a profile it is sRGB.
- Not tried live in the window, nor on the laptop. For the minor's close: a long fuzz of `raw` and `isolate`, the Windows tests.

## [0.15.3] - 2026-12-29

JPEGs in the Library.

### Added
- **JPEG files in the Library and in the image viewer**, beside the RAWs: a light blue strip on the left edge and a **JPG** tag tell them apart. They are looked at, compared, rated, marked,
  put in galleries, renamed, copied, moved and trashed; not developed, not exported, not in the filmstrip. A double click or `Enter` shows one in the viewer.
- Filter by **type** (RAW, JPG; `type=raw`, `type=jpg` typed), shown when a folder holds more than one kind.
- **A JPEG reader of our own** (`raw.jpeg`), run in the isolated helper: baseline and progressive, grey or colour, whole or at a half, a quarter, an eighth. Colours are brought to sRGB
  from the profile in the file, or from Adobe RGB when a camera only notes it.
- `bayerz info` reads a JPEG's shooting data.

### Changed
- The numbers beside the folders, **All photos** and **By date** count the JPEGs too. A JPEG beside its RAW is a photo of its own for now.
- A JPEG given to the darkroom is refused as such, no longer as a damaged RAW.

### Checked
- At full size, pixels identical to `djpeg`'s on 30 made kinds and on 60 real photos.
- 62 camera JPEGs of 20 MP: thumbnails in 2.7 s, files already in memory (about 11 s the first time, from the disk, with other work going on); one in the viewer in 0.16 to 0.17 s,
  at 1:1 in 0.41 to 0.44 s.
- Drawn to pictures with real files: grid, filters, viewer, compare; `info` through the isolated helper.

### Known limits
- CMYK, 12-bit and arithmetic-coded JPEGs are refused. TIFF, PNG and WebP are not listed yet.
- Not tried live in the window, nor on the laptop. For the minor's close: a long fuzz of `raw` and `isolate`, the Windows tests.

## [0.15.2] - 2026-12-29

Export to WebP with a quality.

### Added
- **WebP with a quality** (the lossy kind), with a writer of our own (`codec.vp8`): in the export window WebP is now **Lossless** or **Smaller**, with the same Quality slider as JPEG;
  in the presets, the exports in the background, `bayerz render --quality N` with `.webp`, and the MCP server. The colour is kept at half the size of the picture, as the format wants.
- Each block of the picture takes the prediction and the levels that cost the least, error and bits weighed together; smooth parts are kept finer than busy ones. The file is the same
  whatever the number of threads.

### Unchanged
- A WebP nobody asked a quality for stays lossless: `render` without `--quality`, and the presets and queued exports saved by 0.15.1.
- Presets files stay readable by the versions before, unless they hold a WebP with a quality.

### Checked
- On two 20 MP OM-1 photos, at the same error (PSNR) the file is 8 and 10 % smaller than `cwebp -m 4`'s, and 25 to 31 % smaller than our JPEG's; by SSIM 3 and 4.5 %, and 23 to 30 %
  (`docs/benchmarks.md`). By eye, beside `cwebp` at the same size, on a snowy mountain and a dark blurred background: no difference worth telling.
- 0.22 to 0.25 s for 20 MP. A quality number leaves about the error it leaves in `cwebp`, somewhat more from 90 on (0.9 dB).
- A reader written for the tests from the format's description rebuilds the very pixels the writer counted on, fuzzed too (short run of the whole `codec`: 4789 distinct inputs). libwebp 1.6 opens the files, one of 80 MP among them.
- The format gives the modes 512 KB for a whole picture: past that, larger blocks are chosen (tested, and met at 80 MP).

### Known limits
- Not tried live in the window, nor on the laptop. For the minor's close: a long fuzz of `codec`, the baseline of the new `codec.webp_lossy_rgb8_20mp`, the Windows tests.

## [0.15.1] - 2026-12-29

Export to WebP, lossless. Phase 15 begins.

### Added
- **WebP**, lossless, with a writer of our own (`codec.webp`, `codec.vp8l`): in the export window, its presets, the exports in the background, `bayerz render` (`.webp`,
  `--format webp`, folders too) and the MCP server. The colour profile and the shooting data go along. The file is the same whatever the number of threads.
- What a WebP cannot hold is said before writing in the window, and refused by the command line: CMYK, 16 bits, a side over 16383 pixels.

### Checked
- Whole pictures read back by libwebp 1.6, every pixel the same as our PNG's: two 20 MP photos (sRGB, Adobe RGB), one in black and white, one High Res of 80 MP.
  `webpinfo` and `exiftool -validate` find nothing wrong.
- On two 20 MP OM-1 photos the file is 24 and 22 % smaller than our 8-bit PNG, 7 % in black and white. Beside `cwebp -m 4` one is 1.1 % larger, the other 0.2 % smaller;
  0.15 s against 10.3 s (`docs/benchmarks.md`).
- Every written picture is read back by a reader of the tests, fuzzed too (short run: 4112 distinct inputs).

### Known limits
- No WebP with a quality yet (the lossy kind): the next version.
- Not tried live in the window, nor on the laptop. For the minor's close: a long fuzz of `codec`, the baseline of the new `codec.webp_rgb8_20mp`, the Windows tests.

## [0.15.0] - 2026-12-28

Phase 14 closed: the RAW files of other brands (0.14.1-0.14.17). Sony, Canon, Nikon, Fujifilm with X-Trans too, Pentax, Samsung, Leica and Ricoh
now develop beside OM System, Olympus and Panasonic, with linear DNGs, small raws and monochrome sensors.

### Added
- **The wiki in Italian**, all 80 pages (`wiki/it/`).
- Wiki: the system requirements, measured on the two test computers; a page on how fast Bayerz is, and the light of a real photo in Scene-referred.

### Fixed
Found by the review of everything since 0.14.0.
- **Uncompressed NEFs and Nikon's small raws** were read from the disk by many threads at once, through a reader made for one: the same blocks could be read twice, and a disk
  unplugged meanwhile stopped the helper instead of giving the reason. The same reason is now given for ORFs and the oldest RAFs.
- Hostile files that stopped the isolated helper are refused with a reason: Sony small raws with tiles a few rows high or a black over white, Canon slices and aspect ratios
  of 64 bits, the structure of a RAF or CR3 with 64-bit offsets, lossless JPEGs with thousands of code tables, compressed RAFs too short for their size.
- Library: the photo's place in the viewer ("3 of 12") and the number in the Export menu no longer count RAWs of formats not read yet.
- "Open raw.pixls.us" with no browser said that a report was in the clipboard: it is the page's address.
- A Pixel Shift DNG is no longer read whole to describe it; a JPEG inside a CR3's first box is no preview; Pentax's blacks by place for patterns that start with green.

### Tests
- **The fuzzer's starting files were cut**: Zig takes a seed's first four bytes as a length, so every file reached the readers without its mark and was refused at once. The
  shared helper now writes the length, and a seed over the limit is an error (four targets had some). The long fuzz runs before this one saw far less than believed.

### Checked
- The code since 0.14.0 was read again by four reviewers: what they found is above, but for two small things left in the bug log.
- The whole corpus, every sample camera against LibRaw (up to eight files each), a million fuzzed inputs per reader, and the Windows tests: clean.
- Speed beside 0.14.12, in turn on a still computer: no case slower, once a loop of the highlights (processor only) was given a fixed place in memory.

### Known limits
- The fuzz of the interface was stopped after two hours, before its end, with nothing found.
- Not tried on the laptop. A real update from the window waits for a published release.

## [0.14.17] - 2026-12-28

### Added
- **Canon's lens corrections** (CR2 and CR3): distortion and darker corners are undone as the camera did for its own JPEG, by the Lens row. The maker
  note holds the curves for EF, EF-S, EF-M and RF lenses, and which corrections were on, by how much (0x4015, worked out on the cameras' JPEGs). On an EOS R100 at 18 mm points
  were 38 px off (median) and are 1 px off; R50 V 17 to 2, 80D 6.5 to 1.1, M50 16 to 0.9. The RF lenses made to be corrected keep the camera's framing.
- **PowerShots**: the distortion of those that write CR3, and of the CR2s from the G16, S120 and G1 X Mark II on (G5 X 22 px to 0.5, SX60 6.6 to 0.2).

### Changed
- Canon photos already edited can look a little different: straighter, with brighter corners. The Lens row turns both off.

### Notes
- With the camera's own Distortion correction off, the distortion is left, as in the JPEG; so for the corners' light. Of 200 EOS samples 52 have a distortion to undo and 127 a falloff; the others had it off, or record nothing.
- Left near the corners, up to 1.5 % of the radius: G7 X Mark III, G9 X Mark II, G1 X Mark III at the wide end (bug log). Still uncorrected: PowerShots before the G16.
- Graphics card and processor within three 8-bit steps, on a handful of samples, on five files. Not tried live, nor on the laptop.
- To cover at the close of 0.15.0: what 0.14.16 left; fuzzing of the new field (`canon_lens`) at 1M.

## [0.14.16] - 2026-12-28

### Fixed
- **Raw denoise at the edge of a zoomed-out part**: a view at half size or less was denoised a little less along its edges, for want of the
  neighbours around it. It now has the margin every other view has, and is the same as in the whole photo.
- **Waveform and parade** no longer show faint vertical stripes, and the parade no longer leaves some columns out: the trace is made at the size it has
  on the screen.
- **Links on desktops that ask which program to use**: Bayerz stays on the bus while the choice is open, where the portal could drop the request.
- A key and a click in the same frame of the History tab are both done (the click could be lost, or the key).
- A closed photo is no longer left in memory when memory runs out at that very moment.
- A thread waiting for the graphics card's transfers sleeps instead of keeping a core busy.
- `bayerz-sign` names the file it cannot read, and what it is.

### Changed
- **Purple fringe is quicker on the processor**: 79 to 55 ms and 111 to 87 ms on two 20 MP photos, the same picture to the bit on both.
- **Nikon's High Efficiency files** stay out for now, since their compression (TicoRAW) is covered by patents: said in the README and the wiki, with what to set
  on the camera instead.

### Notes
- The dark vertical lines once seen over the fitted photo are gone: that view and an export of the same size are the same picture, 0 pixels apart.
- Not tried live: a link on a desktop that asks for the program, the scopes on a fractional scale.
- To cover at the close of 0.15.0: what 0.14.15 left; tab switches while a photo is being uploaded, on the laptop.

## [0.14.15] - 2026-12-27

### Added
- **The cameras' small raws develop**: Canon's sRAW and mRAW (CR2, 40D to 5D Mark IV and 1D X Mark II), Sony's lossless M and S (A1 II, A7 IV, A7R V,
  A7CR, A9 III, FX2, RX1R III) and Nikon's small raw (D4S, D810). They hold pixels, not photosites, already multiplied for the camera's white balance, two or
  four sharing their colours. That balance is undone, so white balance, presets and camera colours are the full-size photo's, and so is the exposure.
- As on linear DNGs, what needs the sensor's mosaic is not used on them and says so in its row.

### Notes
- Canon: 31 files, each value LibRaw's before its own scaling; on the 50D and 7D the colours' zero is the later bodies', as in Adobe's converter: LibRaw's leaves the
  shadows purple. A 5D Mark II with firmware up to 1.0.6 follows LibRaw's rule: no file to try.
- Sony: 19 files, within 2 of LibRaw's 15-bit values where a pixel has its own colours; between them Bayerz takes the mean, LibRaw repeats.
- Nikon: curve and colour weights measured by having Adobe's converter read files of known values; the same on both bodies.
- Checked beside full-size photos of the same scene: exposure and colours agree within what the light changed between two shots.
- To cover at the close of 0.15.0: what 0.14.14 left, small raws in the corpus and on the laptop, a long fuzz of their three readers (30K here).

## [0.14.14] - 2026-12-27

### Added
- **Linear DNGs develop**: files whose pixels are already demosaiced, as Apple's ProRAW, Samsung's Expert RAW and Adobe's converter write them. They have a
  path of their own, on the card and on the processor: levels, white balance and burnt highlights in one pass, then false colours, purple fringe, retouch,
  lens and everything after as ever.
- **Monochrome sensors develop**, as a grey photo: Leica M Monochrom (the first and the Typ 246), Pentax K-3 Mark III Monochrome (DNG and PEF).
- What needs the sensor's mosaic is not used on these photos and says why in its row: hot pixels, lateral chromatic aberration, raw denoise and
  capture sharpening's auto radius (Radius is used); on a monochrome sensor also white balance, purple fringe and false colours. The Sensor row reads
  *Already done* or *Monochrome* where it names the demosaic.
- Automatic white balance, the neutral picker, and the count of burnt photosites work on linear files too.

### Fixed
- Shutter speeds phones write as a long decimal read as a fraction: 1/120 s, no longer 0.008333333 s.

### Notes
- Six files compared with LibRaw, every sample identical: iPhone 12 Pro, Galaxy S22 Ultra, both Monochroms, the K-3 III Monochrome's DNG and PEF. Card and
  processor differ by one step of 255 at most on all.
- An OM-1 photo converted by Adobe both ways, linear and Bayer: the two develops are 50 dB apart (Adobe's demosaic against Bayerz's).
- 20 MP, on the RX 6650 XT: 17 ms for the linear pass with its false colours and purple fringe.
- Not read yet: DNGs compressed as JPEG XL (a Galaxy S22's sample), as lossy JPEG, or in floating point. The local brightening some phones ask for
  (ProfileGainTableMap) is not followed: those photos open darker and flatter than on the phone.
- To cover at the close of 0.15.0: what 0.14.13 left, linear files on the laptop, a bench of the linear pass.

## [0.14.13] - 2026-12-27

### Fixed
- **Burnt highlights came out pink on some cameras' DNGs** (Pentax K-70, Leica M8 and M9 at 8 bits): the file states a white a little above the
  value where its photosites really stop. When many photosites pile up on one value within 10 % of the stated white, with next to nothing above,
  that value is the white. Of 65 DNGs tried, six change (also a GX10 and a Leica Q at 12 bits), the other 59 do not.
- **Photos at the extended low sensitivities opened too bright** (Nikon's Lo, Sony's ISO 50 to 80, Canon EOS at ISO 50): the exposure now opens as
  much darker as the camera exposed more, a third of a stop to one stop, by the values Adobe's converter gives. A photo taken so and
  already edited opens darker than before.
- **Capture sharpening on dark, very blue pixels**: colours outside the working space with next to no luminance are left as they are. The card and
  the processor could part there by up to 62 steps of 255 on an X-T10 at ISO 4000; now by 5 at most.
- **Lateral chromatic aberration past 6 pixels** is corrected too, up to 8, when at least a third of the tiles read agree on it.
- **Several frames in one file are said**: a Pentax Pixel Shift photo (PEF, or the camera's own DNG) and one of a Fujifilm EXR body, X10, X-S1 or
  XF1 say in `info`, in the Info tab and on the photo's tab that the first frame is the one developed.

### Changed
- The Library reads its photos again once, for the new modes; stars, marks and edits stay.

### Notes
- The A7R IV's default exposure, inferred so far, is confirmed. For 13 recent full-frame Sony bodies the low sensitivities go by the others' rule,
  not checked: no file of theirs settles it.
- Looking for a DNG's real white takes about 5 ms on 36 MP.
- To cover at the close of 0.15.0: what 0.14.12 left, the bench of DNG reading, lateral aberration on the laptop (its kernel reads 2 sites further).

## [0.14.12] - 2026-12-26

### Changed
- **Bayer photos no longer pay for X-Trans on the processor**: clipped highlights rebuilt, auto white balance and capture sharpening's auto
  radius again have the mosaic's pattern fixed when compiling, one version of each loop per pattern. On 20 MP: highlights 20.0 to 16.2 ms and auto
  white balance 4.9 to 3.9 ms (0.13.0: 16.9 and 3.8), auto radius 8.0 to 6.9 ms (0.13.0: 6.8). The same operations as before; the graphics card's
  kernels are not changed.

### Notes
- Reading a file's metadata stays slower than in 0.13.0, 1.6 µs a file instead of 1.3: its record now has room for the parts of CR3 and RAF files.
- Bench run whole and its baseline saved; no other case slower than 0.13.0 measured the same evening.
- To cover at the close of 0.15.0: what 0.14.11 left (the corpus on the X-Trans files, the laptop).

## [0.14.11] - 2026-12-26

### Added
- **Raw denoise on X-Trans**: the mosaic is taken as cells of 3 × 3 sites, nine channels each, and goes through the same passes as Bayer's.
  The noise model is read from the photo, masked denoise and previews work. On two photos of known colours, strong noise added: 27.7 to 36.6 dB
  (a Bayer pattern of the same photos: 28.3 to 36.8).
- **Lateral chromatic aberration on X-Trans**: read from the photo and undone on the mosaic. Checked against the correction Fujifilm's cameras write
  in their files: the same shape on most of the bodies whose sample shows enough detail. On known colours, detail goes from 31.7 to 36.1 dB
  (Bayer: 32.1 to 37.1).
- **Auto radius on X-Trans**: capture sharpening reads it from points of light centred on the lone greens, one site in nine. Photos with
  fewer than 100 such points, more common than on Bayer, use Radius.
- `zig build xtrans-fit -- denoise | shift FACTOR:FILE...`: both measured on photos of known colours, X-Trans beside Bayer.

### Changed
- The darkroom's rows no longer say "Not yet" on X-Trans photos. An X-Trans photo edited in an earlier version can look a little different:
  lateral chromatic aberration and the auto radius are on by default.

### Notes
- Bayer photos are the same to the bit as in 0.14.10 (four files, card and processor, with and without denoise).
- Card and processor: at most 1 step of 255 apart on an X70 at ISO 6400, denoised.
- On the RX 6650 XT denoise adds 0.87 s at 40 MP (OM-1, 20 MP: 0.24 s): about twice Bayer's for as many pixels.
- To cover at the close of 0.15.0: the corpus on the X-Trans files, the bench, the laptop (the batches of the X-Trans denoise).

## [0.14.10] - 2026-12-25

### Added
- **Fujifilm X-Trans**: the X-Pro1 to X-Pro3, X-E1 to X-E5, X-T1 to X-T5, X-T10 to X-T50, X-H1, X-H2, X-H2S, X-S10, X-S20, X-M1, X-M5,
  X100S to X100VI, X70, X20, X30, XQ1 and XQ2 develop, on the graphics card and on the processor. Told from the file: nothing to choose.
- A demosaic made for the 6 × 6 pattern: each photosite's two missing colours come from the 81 around it, weighed by which way the detail
  runs there. The weights are fitted on 24 public photos of high-resolution cameras (`zig build xtrans-fit`). On 7 other photos of known colours it gives
  39.8 dB, where Markesteijn's in three passes gives 38.7 and a Bayer sensor with Bayerz's RCD 40.3.
- 37 models in the camera database (Adobe DNG Converter's matrices and default exposure, white measured).
- Highlights, hot pixels, false colours, purple fringe, white balance (auto and picker), lens, thumbnails and clipping counts work on X-Trans too.
- DNG files with an X-Trans pattern develop.

### Not ready on X-Trans
- **Raw denoise**, **lateral chromatic aberration** and capture sharpening's **auto radius** read Bayer sensors only. On an X-Trans photo they
  are not offered, and their rows say why; `render` leaves them out.

### Changed
- The exposure of an X-Trans photo follows the camera's to the hundredth of a stop, at the sensitivities below the sensor's own too.
- The wiki is ordered by what Bayerz does: the Library (its one page now nine), the image viewer, the darkroom with its modules by category. New **study diary**:
  the project, the X-Trans demosaic, things learned. The screenshots of the modules are out, to be taken again; README and website show one photo.

### Notes
- Samples identical to LibRaw's on all 75 files of the 37 bodies. Graphics card and processor, one file per model: the same within a few 8-bit
  steps (9 at most, on one sample) but for the X-T10 at ISO 4000, 4 pixels of 16 million, in capture sharpening (bug log).
- On the RX 6650 XT, from the raw samples to full colour: 0.19 s at 26 MP and 0.29 s at 40 (a Bayer sensor of 24 MP: 0.08 s).
- A photo opened from Adobe's DNG has quieter colours than from its RAF: the DNG carries a second set of matrices, part of Adobe's profile, that
  Bayerz does not redistribute. It is so for every brand.
- To cover at the close of 0.15.0: the corpus on these files, the bench.

## [0.14.9] - 2026-12-25

### Added
- **Fujifilm RAF, the bodies with a Bayer sensor**: the GFX from the 50S to the 100RF, X-A1 to X-A10, X-T100, X-T200, XF10, the first X100,
  X10, X-S1, XF1 and the FinePix F, HS, S and SL that write RAF. Uncompressed, lossless and lossy compressed, 12, 14 and 16 bits.
- The samples of the X-Trans bodies are read too, not developed yet. Samples identical to LibRaw's on all 131 files read, Bayer and X-Trans,
  from raw.pixls.us.
- 30 models in the camera database (Adobe DNG Converter's matrices and default exposure).
- From the file: borders, black per photosite, white balance as shot, the stops saved by a dynamic range of 200 or 400 %, and the lens's
  distortion and light falloff, both corrected.
- `info --structure` shows the EXIF of a RAF and the directory of its sensor data.

### Changed
- RAF files are photos in the Library like the others, no longer grey cards.

### Not read yet
- **X-Trans** sensors: the photo does not develop, and its tab says why. They come next.
- Super CCD sensors, with photosites at 45 degrees (FinePix S2 Pro to S5 Pro, S5000 to S9600, S100FS): refused with the reason.
- The FinePix EXR bodies, X10, X-S1 and XF1 hold two frames of the same shot: Bayerz develops the first.

### Notes
- Adobe's converter leaves the lens uncorrected on the GFX 100S, 100 II, 100RF and 50S II. Bayerz corrects it from the file's tables: laid on
  the camera's own JPEG at 1000 pixels wide, it agrees to the pixel on the 100S, 50S II and 50R, and to 3 pixels at the corners on the 100RF.
- White is measured where Adobe's is above the value at which the sensor clips (FinePix S1, X-A, X-T100, X-T200, XF10, the GFX): burnt skies would open pink.
- Graphics card and processor, one file per model (30): the same within one 8-bit step but for a few dozen samples; the farthest, one on the X-T100, is 6 steps away.
- To cover at the close of 0.15.0: the RAF container and decoder at one million fuzz runs, the corpus on these files, the bench.

## [0.14.8] - 2026-12-25

### Added
- **Canon CR3**: the EOS R bodies from the R and RP to the R5 Mark II and R6 Mark III, 1D X Mark III, 90D, 250D, 850D, M50, M50 Mark II,
  M200, M6 Mark II, PowerShot G5 X Mark II, G7 X Mark III, SX70 HS and V1. RAW and C-RAW, whole sensor and 1.6 crop. Samples identical to
  LibRaw's on all 110 files tried, from raw.pixls.us.
- 26 models in the camera database (Adobe DNG Converter's matrices and default exposure), and their names in America and Japan.
- From the file: borders, black and white levels, white balance as shot and the camera's presets, Highlight Tone Priority, lens name, and the
  three JPEGs inside. Picture area, black, white balance and default exposure agree with Adobe's converter on all 110.
- `info --structure` shows each of a CR3's parts.

### Changed
- Canon's CR3 files are photos in the Library like the others, no longer grey cards.

### Not read yet
- The distortion of the lenses is not corrected: it shows on the RF lenses made to be corrected by the camera, and on the compacts.
- A CR3 whose data is laid out in a way no sample has: refused with the reason. The file of a whole RAW burst was not
  tried. The R1, R5 C and other bodies
  without a sample are read, but have no colours yet.

### Notes
- Where Adobe gives 16384 as the white and the file less (R5, R5 Mark II, R6, R7, R8, R10, R50, R50 V, 1D X Mark III), the file's is
  used: the R8 and R6 Mark II share a sensor, and Adobe gives the R6 Mark II the file's.
- Graphics card and processor, one file per name (29): within one 8-bit step on 26, within 8 on a few samples of the R50 at ISO 32000, 3 on the
  R100, 2 on the 200D II.
- To cover at the close of 0.15.0: the CR3 container and decoder at one million fuzz runs, the corpus on these files, the bench.

## [0.14.7] - 2026-12-25

### Added
- **Pentax PEF**: the *ist D, DL, DS and DL2, the K series from the K100D to the K-1 Mark II, K-3 Mark III and KF, and the 645D and
  645Z: compressed, packed and plain, 12 and 14 bits. Samples identical to LibRaw's on all 35 colour files read.
- **Samsung SRW**: the NX bodies from the NX10 to the NX1 and NX500, the Galaxy NX, NX mini, EX1, EX2F and WB2000, in five layouts, and the
  GX-1L and GX-1S, which write Pentax's PEF. Samples identical to LibRaw's on 24 of the 25 SRW read; on the EX2F LibRaw halves the
  values, and there they are identical to Adobe's DNG.
- **Leica RWL** and the first RW2 without a raw format number (Leica D-LUX 3, Panasonic LX1 and FZ8): Panasonic's formats under other
  names. Samples identical to LibRaw's on all 24 files.
- 68 models in the camera database (Adobe DNG Converter's matrices and default exposure): 30 Pentax, 24 Samsung, 12 Leica, 2 Panasonic;
  K-m, *ist DL2, GX-1S, NX100 and NX300M without a sample of their own.
- From the file: black level, white balance as shot, borders, and the setting that saves the highlights by exposing a stop less (Pentax's
  Highlight Correction, Samsung's Smart Range), given back when the photo opens.

### Fixed
- DNG: the colour pattern is counted from the corner of the active area, as Adobe's converter writes it. Files whose active area starts on
  an odd row or column (the Pentax 645D's) had their colours exchanged.

### Not read yet
- The K-3 Mark III Monochrome, whose sensor has no colours: the tab says so. Of a Pixel Shift file the first of the four frames is
  developed.

### Notes
- The lens of a Pentax, and of a Samsung that records only a number for it, is not named, and its distortion is not corrected.
- Graphics card and processor, one file per model (63, at 1600 px): within one 8-bit step on all.
- To cover at the close of 0.15.0: the PEF and SRW decoders at one million fuzz runs, the corpus on these files, the bench.

## [0.14.6] - 2026-12-25

### Added
- **Nikon NEF and NRW**: the D series from the D1H to the D6, the 1 series, the Z bodies, and the Coolpix that write RAW
  (A, A1000, B700, P330 to P7800, P950, P1000, P1100, E8400, E8800): packed in seven ways, lossless and lossy, 12 and 14 bits. 89
  models are in the camera database (Adobe DNG Converter's matrices and default exposure; D1, 1 S2 and P340 without a
  sample). Samples identical to LibRaw's on 246 of the 248 NEF and NRW read, from raw.pixls.us and the author's; the other two,
  lossy files of the Z 6II, differ only on clipped highlights, where LibRaw leaves a dark value.
- From the file: borders, black level, white balance as shot (the D50's is ciphered), and on the Z bodies the **lens
  distortion** the camera records, undone within a pixel of Adobe's converter on 25 photos.
- The ISO of the first bodies (D50, D70, D100…), which only Nikon's own note has.
- A lens the file does not name is told by its range ("18-55mm f/3.5-5.6"), in Info, `info` and the Library.

### Not read yet
- **High Efficiency** files (Z 8, Z 9, Z f, Z6III, Z5II, Z50II), the small raw of the D4S and D810, the D1X, and the E5700,
  whose sensor is not red, green and blue: the tab says which.

### Notes
- The lenses of the Coolpix are not corrected, and Nikon's recorded vignetting is not applied.
- Graphics card and processor, one file per model (83, at 1600 px): within one 8-bit step on all.
- To cover at the close of 0.15.0: the NEF decoder at one million fuzz runs, the corpus on Nikon files, the bench.

## [0.14.5] - 2026-12-25

### Added
- **Canon CR2**: the EOS bodies from the 20D to the 5D Mark IV and 1D X Mark II, the EOS M to M6 and the PowerShot G, S
  and SX that write it. 71 models are in the camera database (Adobe DNG Converter's matrices and default exposure),
  with their other names (Rebel, Kiss). Samples identical to LibRaw's on all 107 full-size files read, from
  raw.pixls.us and the author's. On the EOS-1D Mark III LibRaw starts two samples late: there they are identical to
  Adobe's DNG.
- From the file: borders, black level (measured under the covered columns on the 20D, 350D and G9, which do not say it),
  white balance as shot and the camera's presets, the aspect ratio set in the camera, Highlight Tone Priority, and the
  lens name from Canon's own note on the bodies that leave it out of the Exif.
- The white level follows the sensitivity: Canon's sensors clip lower at the base ISO and at 160, 320, 640…

### Not read yet
- sRAW and mRAW (already demosaiced by the camera), and the raw dumps the CHDK firmware names CR2: the tab says why.

### Notes
- The lens distortion of Canon's compacts (PowerShot G, S, SX) is not corrected: the file does not say it in a form
  Bayerz knows.
- Graphics card and processor, one file per model (95): within one 8-bit step on 83, and 1 to 15 isolated samples beyond
  it on the other 12, out of tens of millions.
- To cover at the close of 0.15.0: the CR2 decoder at one million fuzz runs, the corpus on Canon files, the bench.

## [0.14.4] - 2026-12-25

### Added
- **Sony ARW**: compressed (lossy, 8 to 14 bits), uncompressed (12 and 14 bits, packed or not), lossless and the
  first bodies' own compression, with the R1's SR2. 98 models are in the camera database (Adobe DNG Converter's
  matrices and default exposure), from the A100 to the A1 II. Samples identical to
  LibRaw's on all 171 files read (raw.pixls.us and the author's), but for the last rows of the A100 and A350, which
  LibRaw leaves at zero. The graphics card and the processor give the same picture on one file per model.
- From the file: black level per site, white balance as shot and the camera's presets, the crop, the aspect ratio set
  in the camera, and the **lens distortion** the camera records, undone as the camera's JPEG has it.
- ISO above 65535 is read (Exif keeps it in a second field), and a lens that only says `----` is no lens.
- The **Supported cameras** page has a status for a camera some of whose files are not read.

### Not read yet
- Sony's reduced-size lossless files (M and S: already demosaiced by the camera), the A7 V's new compressed files and
  the F828's SRF: the tab says which.

### Notes
- Sony's recorded vignetting table is not applied: on 38 files the samples already have the light fall-off undone.
- To cover at the close of 0.15.0: the ARW decoder at one million fuzz runs, the corpus on Sony files, the bench.

## [0.14.3] - 2026-12-25

### Added
- **RAW files not read yet are in the Library's grid** (ARW, RAF, CR2, NEF…), as a grey card with their kind and
  "not read yet" in words. Opening one shows the tab that names the camera and offers the report. They can be
  renamed, copied, moved and put in the trash; they are not rated, marked, exported, compared or shown in the
  filmstrip. With a filter on, only words typed that are in their name keep them.
- **Open photo…** lists every kind of RAW, those not read yet too.
- A DNG that holds a picture already made (a linear DNG, as some phones write) says so in its tab, with the report
  offered; so does a photo of a sensor that is not Bayer.

### Fixed
- The **Supported cameras** page called the Samsung SM-S908U1 verified: its DNG is read but cannot be developed. The
  tool now develops every sample file, and a camera whose photos do not develop is not called verified.

### Known limits
- **All photos**, By date and the counts beside the folders hold only the files Bayerz reads.

## [0.14.2] - 2026-12-25

### Added
- **Panasonic GX7 and LX7** develop: their colours are in the camera database (Adobe DNG Converter's matrices, white
  level and default exposure). Samples identical to LibRaw's on four GX7 files and one LX7 file.

### Known limits
- Their white levels are Adobe's: no sample of the GX7 has clipped sites to measure it on.

## [0.14.1] - 2026-12-25

First step of the phase on other brands' RAW: what is not supported is said, and easy to report.

### Added
- **A camera not supported yet is named in its tab**, with what is missing: the file cannot be read, or its
  colours are not known. **Report on GitHub** opens the browser on an issue already filled in (camera, kind of
  file, reason, version; never the photo nor its name), **Open raw.pixls.us** the site that collects samples.
  With no browser the address goes to the clipboard.
- The camera is recognised in Fujifilm RAF, Canon CR3 and Minolta MRW files too, which are not TIFFs;
  Sigma X3F by its format. `bayerz info` shows it, with a warning that the format is not read yet.
- The Library says how many RAW files of a folder are of formats not read yet, and which; such a folder looked empty.
- Wiki page **Supported cameras**, written by `zig build cameras` from what sample files gave: 58 entries, 32 of
  them verified (every sample identical to LibRaw's, colours known). A test keeps the page in step.

### Changed
- The maker is said once in a camera's name when the model repeats it (Canon EOS R5, not Canon Canon EOS R5).
- `bayerz info` on a RAF, CR3, MRW or X3F ends well with what is known; it refused them (exit code 4).

### Known limits
- Only up to three files of each camera and format were compared for the page.
- The two buttons were not tried on a real browser; they use the same way out as the crash report.

## [0.14.0] - 2026-12-25

Phase 13 closed: a solid base for people to try Bayerz (0.13.1-0.13.13).

### Fixed
- **Photos dragged in the Library**: with the wheel turned until the photo the drag began on was out of
  view, letting go did nothing and the photos stayed on the pointer. The drag goes on, wherever it began.
- A folder partly hidden under the Library's header or bottom bar no longer takes photos let go of over
  the header or the bar, where it could not be seen.
- A folder reached through a link is no longer renamed, or put in the trash, while the darkroom exports a
  photo in it.

### Checked
- What changed since 0.13.12's review (folders and dragging) was read again: the three above. The first two have a
  test; the third is in the window's own code, which has none yet (buglog).
- Corpus and fuzz are those of 0.13.12: nothing that reads files or develops has changed since. Windows tests run again.

### Known limits
- The bench was not run: 0.13.12 was measured with the CPU's boost off, no slower than 0.13.0 the same
  night. The saved baseline is still 0.13.0's.
- Not tried yet: a fourth round on the laptop, and an update from the window with a published release.

## [0.13.13] - 2026-12-25

### Added
- **Photos dragged onto a folder move there**: onto a row of the Folders tab, or a folder in the
  grid; with `Ctrl` they are copied. A label by the pointer says what would be done and where. A closed
  folder rested on opens, the list goes on at its edges, and `Esc` gives the drag up. As with Move to
  folder…, the edit goes with the photo and nothing is written over.
- **Folders made, renamed and put in the trash** from the Library: a right click on a folder (in the
  tab or in the grid) or on the empty space of the grid, `Ctrl+Shift+N` for a new one, `F2`, `Delete`. A folder with
  something in it asks first, saying what; a folder is never deleted for good. A folder of Folders that is
  renamed stays in Folders.
- The mark of a photo the camera made of several exposures (HR, ND64, HDR…) is **violet**, as those modes
  are on the camera: on the photo's tab and, new there, beside the Mode in both Infos.
- **Megapixels** have a row of their own in the darkroom's Info, right after how the photo was made.

### Changed
- The Folders tab lists folders with no photo too (a new one is empty), without a count.
- While photos are dragged the sidebar stays on Folders; it went to Galleries by itself, so that no folder
  could be reached. Rest on **Galleries** to go there. From By date it still shows the galleries.

### Known limits
- Folders cannot be dragged, only photos. A move has no undo: drag them back, or press `Esc` before letting go.
- The Library's Info has no megapixels: the index does not hold the photo's size.
- Dragging, making, renaming and the trash were tried in a real window driven by a script, on test folders;
  that part of the application has no automatic test.

## [0.13.12] - 2026-12-25

An independent review of everything since 0.13.0, and the long gates run ahead of 0.14.0.

### Fixed
- **Updates**: a version offered in the window, or the one to go back to, was the one seen when the
  sheet was opened. With another one installed from a terminal meanwhile, Install could put an older
  version back and Back could go to another than the one named. Now nothing is changed, and the
  sheet says so.
- An update no longer takes away the folder of an older version still running, which starts its
  decoder from there. A step that fails half way puts the links back as they were.
- **Your presets of a module**: a preset saved under a name that another window had taken meanwhile
  was written over it with no question: it is now asked. One deleted or renamed in another window is
  taken off the list, where it gave a false error each time.
- With the sheets of those presets open, the darkroom's keys went on working on the photo behind them
  (`G` added a layer, `Ctrl+Z` undid, the arrows changed photo). They wait, as `Tab` does.
- **Crash reports**: a line written by another part of Bayerz, or another window, in the middle of a
  crash cut the report's first lines off, the reason among them. Once the crash is dismissed, or its
  report saved, copied or opened, Report a problem… is on the session under way, as it said.
- The photo stayed soft and did not follow the sliders when the navigator went away while its frame
  was held (`N`, `Ctrl+0`), until the photo was pressed.
- Restart now, then Wait, then the window closed: Bayerz started again. It quits.
- A restart that fails is written in the log.
- `Ctrl+K`: the small words of the chosen row are easier to read in the dark and medium themes; the
  list was the wrong one for one frame; hiding the panels is not offered while photos are compared,
  where it went to the next photo. In Italian, "1 stelle".

### Known limits
- Two windows saving a preset in the very same instant can still lose one of the two.

### Checked
- Review by three subagents (updates, reports and files; the darkroom and the Library; the interface
  and the platform): 17 findings, of which 2 the same and 1 not a defect. Fixed with a test, but for what
  is in the window's own program (the keys' guard, the restart), which no test can build yet (buglog).

### Measured
- **Fuzz** (`safe`): every module but the interface asked 1M runs a target, about 64 million in all; the
  interface asked 50K a target, 106,412 runs, to the end this time. No crash, no leak.
- **Corpus** (`safe`): 1,232 files, 0 failed, 1,204 decoded, as at 0.13.0. Run just before the fixes
  above, which touch no decoder and nothing of the picture.
- **Windows** (`test-windows -fwine`): 106/106 steps on a quiet machine. Twice before, beside the
  corpus, one test binary did not answer in time, a different one each time, and passed alone (buglog).
- **Bench**: 40 of 55 cases read slower than the saved baseline, up to about 23 %: the processor's boost
  was off that night (3.8 GHz at most). 0.13.0 measured the same night reads the same: no case of today's
  code is more than 2.5 % slower. The baseline is not saved again.

### Left for 0.14.0
- The round on the laptop, the author's live tests, and the bench with the boost on. What this version
  changes in the window is tested in code, not yet by hand.

## [0.13.11] - 2026-12-24

### Added
- `Ctrl+F` in the Library goes to the search field (in `Ctrl+K` too). `Enter` goes back to the
  photos; `Esc` or the new × empties the field, `Esc` again leaves it.

### Changed
- The Library's buttons say what they do: **Up**, **Filters** and **Sidebar** have their word beside
  the icon, and a tick while on, so that being on is not told by colour alone. In a narrow window
  they keep the icon alone.
- Small grey words are darker in the light theme and lighter in the medium one: at least 4.5:1 on
  every panel. Some words shown as if switched off (a mask no one uses, notes) are now read as text.

### Fixed
- The Library's search field could not be seen in the light theme (1.02:1). Every field to type in
  now has an outline of at least 3:1 in the three themes; the search says "Search photos" when empty.

## [0.13.10] - 2026-12-24

### Added
- **A crash is offered as a report at the next start**: a line under the bars says that Bayerz
  stopped because of an error, with See the report and Dismiss; each crash is offered once, and a
  session killed or cut off by the power is not one. The report is shown whole: version, system,
  graphics card, where in the program it stopped and the last lines before, without the names of
  photos and folders or the user's. A line can be added on what one was doing.
- From there: **Save with the whole log…**, **Copy**, or **Open GitHub**, which opens the browser on
  a new issue already filled in, to be read and sent by the person. Bayerz sends nothing by itself.
  A report too long for an address loses its oldest lines first.
- **Report a problem…** in the gear menu, in `Ctrl+K` and in Settings → Log: the same sheet on the
  session under way, for what goes wrong without a crash.
- `darkroom --png-report OUT`: the sheet, on a crash made up.

### Known limits
- GitHub needs an account, and the issues can be reached only while the repository is public.
- A crash of the driver that takes the whole program with it (killed by the system) leaves no
  trace to offer.

### To cover at the close of 0.14.0
- The fuzz of the report at full length.

## [0.13.9] - 2026-12-24

### Added
- **Updates from the window**: gear menu → Check for updates (or `Ctrl+K`) looks for a newer
  version, only when asked, and lists what is new since the one in use. Install does what
  `bayerz update` does, step by step the same code: signature, checksum, the new program tried,
  then the switch. The download shows how far it is and can be stopped; the sheet can be closed
  meanwhile. Restart now starts the version installed and opens the photos in the tabs again,
  asking first when exports are left. Back to the version before is one click in the same sheet.
- A release now publishes `CHANGELOG.md` beside its archives, listed in the signed `SHA256SUMS`:
  what the window shows as new is checked as the programs are.
- `darkroom --png-updates OUT`: the sheet, offering a version made up.

### Fixed
- **Documentation**, in the same menu, did nothing: it opens the wiki of the version in use in the
  browser, through the desktop's portal; without one its address goes to the clipboard.
- **Check for updates** did nothing.

### Known limits
- The list of changes is in English. A release published without it can be installed all the same.
- The wiki opens only while the repository is public.

### To cover at the close of 0.14.0
- The fuzz of the list of changes at full length; an update from the window between two published
  releases, and back.

## [0.13.8] - 2026-12-24

### Added
- **Your presets of a module**: the list button in an open module's row (beside ↺) opens a menu:
  Defaults, the presets you saved for that module, Save these values…, Rename or delete…. A preset
  holds the module's values, not its mask; applying one is a single change of the history and
  switches the module on. A closed row says the preset's name where it said Custom or nothing (AgX,
  Denoise, Sharpen, Local contrast, Colour equalizer, Colour grading, Black and white). At most 20
  a module, names of up to 32 characters in any script. Low, Medium, High and the looks stay.
- They are kept in `module-presets.zon` in Bayerz's folder, checked as a sidecar is; two windows
  open together keep each other's; a file that cannot be read whole is never written over.

### Changed
- **The shooting data stand under the histogram**, on every tab of the darkroom's sidebar: focal
  length, aperture, shutter and ISO, then the camera and the lens. The bar under the photo, where
  they were cut short in a narrow window, no longer has them.

### Known limits
- Crop, Retouch and the parts of the Sensor row take no presets of their own.
- The history writes a preset's name without accents; one in another script reads "Your preset".
- With the sidebar hidden the shooting data are not in sight.

### To cover at the close of 0.14.0
- The fuzz of the module presets file at full length.

## [0.13.7] - 2026-12-24

### Added
- **Navigator**: while the photo is zoomed in, the whole of it, small, in its bottom right corner,
  the part in view framed and the rest dimmed. A press or a drag moves the view there, the wheel
  over it zooms around the middle of the view. `N`, `Ctrl+K` or Settings → Darkroom hide it.
  `settings.zon` schema 18: `navigator` (`.shown`, `.hidden`).
- **History, looked at before going there**: the pointer resting on a change, a snapshot or another
  variant (or the focus moved there with the keys) shows the photo as it was there, its name over
  it, until the pointer leaves; nothing is changed or saved. With before and after shown, that point
  takes the place of "before". A click then goes there without the photo blinking. With the RAW
  already on the graphics card such a view took 2 ms (OM-1, 907 × 680, RX 6650 XT).
- `darkroom --png-history OUT`: the photo as it was two changes ago, the pointer on that change.

### Known limits
- A point looked at keeps the crop of the edit shown, and the histogram stays the edit's.

### To cover at the close of 0.14.0
- The fuzz of the settings file, with its new field.

## [0.13.6] - 2026-12-24

### Added
- **Density** (Settings → Appearance): normal or compact. Compact sets the sidebar's sliders, layer
  rows, buttons and an open module's rows closer: at 1280 × 820 five of AgX's sliders are whole in
  sight where three were. The text keeps its size and nothing to press is under 24 pixels.
  `darkroom --density normal|compact`.
- **Sidebar** (Settings → Appearance): at the right or the left, of the photo and of the Library's
  photos alike; the mask panel goes with it, between the sidebar and the photo.
  `darkroom --sidebar-side right|left`.
- `settings.zon` schema 17: `density` (`.normal`, `.compact`) and `sidebar_side` (`.right`,
  `.left`).

### To cover at the close of 0.14.0
- The fuzz of the settings file, with its two new fields.

## [0.13.5] - 2026-12-24

### Added
- **Graphics card** (Settings → Darkroom): automatic, off (all on the CPU), or one of the
  machine's cards by name; under it, what is in use now. It takes effect at the next start.
  `settings.zon` schema 16 (`graphics_card`: `.automatic`, `.off` or the card's numbers, as
  "1002:73ef"). A card chosen and no longer in the machine leaves the best one in use, and the
  settings say it was not found.
- **A mark in the bar under the photo** when the CPU develops it, saying why: the card is off,
  `--cpu`, no card to use, the card stopped, or this one photo is too large for it. A click opens
  the setting.

### Fixed
- `bayerz darkroom` did not start on a computer with no Vulkan driver, or none good enough,
  unless given `--cpu`. It now develops on the CPU.

### Changed
- A software Vulkan driver (the CPU posing as a card) is no longer used by the darkroom, which
  takes its own CPU path. `render --backend` is as it was.

### To cover at the close of 0.14.0
- The choice on a computer with two graphics cards: only one here, so tried with one card and
  with a card not there.

## [0.13.4] - 2026-12-24

### Fixed
- With a menu open, the row of the sidebar or the thumbnail beneath the pointer lit up too, as if
  it were being chosen. Nothing under a menu or a sheet is lit any more.

## [0.13.3] - 2026-12-24

### Added
- **Interface size** (Settings → Appearance): 90, 100, 110, 125 or 150 % of the size the screen
  asks for, at once. Text, buttons and panels change; the photo keeps its pixels.
  `darkroom --interface-size PCT`; `settings.zon` schema 15.
- **Fractional scales** on Wayland (`wp_fractional_scale_v1` with `wp_viewporter`): on a screen at
  125 or 150 % the window is drawn at that very scale, where it was drawn larger and shrunk by the
  compositor.

### Fixed
- The bar under the photo pushed its last buttons out of a narrow window. The shooting data give
  way first, then the clipped shares, never the switches.
- The Library's header did the same with its buttons. In less room the path leaves out its first
  folders, and keeps the one shown.

### To cover at the close of 0.14.0
- A fractional scale on a real screen (only a test's compositor so far), and the interface size
  on the laptop.
- The fuzz of the platform's events, which now include the fractional scale's.

## [0.13.2] - 2026-12-24

### Fixed
- Commands by name: moving down the list with the pointer, or scrolling under it, left the row
  before lit beside the new one. The row is now chosen before any is drawn.

## [0.13.1] - 2026-12-24

### Added
- **Commands by name** (`Ctrl+K`, or the gear's Commands…): everything that can be done where you
  are, found by a few letters, each with its key. A command with a key is run by pressing it, so
  it does what the key does. Also without a key: a module of DEVELOP brought in sight, a new layer
  of any adjustment on the whole photo, the sidebar's tabs, a section of the settings, a theme,
  the tabs open by the photo's name. What cannot be done yet stays in the list, dimmed, saying
  why. Capitals and accents do not count, and the English names are found in Italian too.
- `darkroom --png-commands OUT` with `--find TEXT`.

### Changed
- The shortcuts' sheet and the commands are one table: each row carries the press it stands for,
  where it works and what it needs. A test keeps the words and the press the same.

### To cover at the close of 0.14.0
- The commands' search in the user's round, and in the Windows build.

## [0.13.0] - 2026-12-23

Phase 12 closed: the Library (0.12.1-0.12.31), with the settings' tab, the motion, the touchpad
and the log that came with it, reviewed and put through the long gates.

### Fixed
- **Folders on a disk mounted at several points** (btrfs subvolumes, bind mounts): a folder of
  the Library was looked for under the last of them, so `/home/me/Foto` could become
  `/var/log/me/Foto` and show nothing. It is where it was added while its disk is there, else
  under the whole file system's mount.
- **Edits and ratings made while photos are moved, trashed or deleted** could stay behind
  without their photo. A photo in such a request can no longer be opened or rated until it is
  done; a request waits for the ratings asked before it; between two disks, a sidecar written
  after it was copied is copied again before the original goes; a tab whose photo is still being
  read closes too.
- **Two windows**: each kept its own idea of the galleries, the marks and the saved filters and
  wrote it over the other's. What the other window changed is now taken in. Each window has its
  own export queue (they exported the same photos twice), and takes over what a closed one left.
- A galleries' file this Bayerz cannot read (a newer version's, a failing disk) was taken for an
  empty one and written over at the first mark. It is left as it is, and Bayerz says so; a
  change that could not be written (disk full) is tried again.
- One folder that cannot be read (`lost+found`) kept deleted photos in the Library for its whole
  place and left the folders after it unwatched. Only what is inside it is kept as it was.
- Photos with only a rating showed as edited after an update of Bayerz.
- A photo copied or moved into a folder holding a `.bz` of its name left by another one took
  that edit: it is now refused, as a name already there.
- A gallery could list one photo twice when a moved photo was found where the gallery already
  had one; in rows, two sizes of its thumbnail could read freed memory.
- The filmstrip's arrows dropped an export still to begin with the tab they closed: the tab now
  stays.
- "Wait, then quit" with the last export finished while the question was open never quit.
- A move whose original cannot be deleted left two photos; the copy is taken away again. A
  sidecar that cannot follow a photo to the trash is no longer told as the photo's failure.
- Moving, renaming and the trash on file systems with neither a rename that refuses to replace
  nor hard links; the trash of a photo reached through a linked folder is at the top of its own
  disk.
- Reading a gallery of tens of thousands of photos at the start took minutes (quadratic).
- The keyboard shortcuts were taller than a 1080p window, their last rows out of reach: they
  scroll.
- The anonymous copy of the log could keep the name of a photo with a space before its
  extension (`Anna .ORF`); a line cut inside a three-byte character kept a part of it; two
  windows finding the log full at once could throw away the old one.
- Out of memory while quitting could free the last exported photo twice.
- `bayerz rate` on Windows (under Wine) did not find the photo.

### Checked
- Independent review of everything since 0.12.0 (three subagents: files, untrusted bytes and
  the log; the Library and the darkroom; the interface, the platform and the command line):
  the findings above. Those in the libraries have a test, but for three that need a file system
  this machine has not, or a sidecar written at the right instant (the rename without hard links,
  folders of no stated kind, the second copy of a sidecar). The five in the window's own code (a
  photo leaving, the waiting request, the filmstrip's tab, the quit, the tab being read) have
  none: the window's program cannot be built in a test yet (buglog).

### Measured (the close's gates; `docs/benchmarks.md`)
- Bench: no case slower than 0.12.0 measured the same day (four read 5-7 % over the baseline,
  0.12.0 too). Baseline saved.
- Corpus (1 232 files, `safe`): 0 failed, 1 204 decoded.
- Fuzz (`safe`): everything but the interface at 1M a target, about 60 million runs, clean.
  The interface's stopped by hand at 90 674 runs of about 100 000, no crash.
- Windows (`zig build test-windows -fwine`): every step passes after the `bayerz rate` fix.
- Left for the laptop's round 4 (`docs/fedora_laptop/round4.md`): High Res on the UHD 620, the
  retouch's batch weights, the Library's thumbnails and exports, the touchpad, a disk that comes
  and goes. Not measured again: rawspeed and rawler on the DJI and GX20 DNGs.

## [0.12.31] - 2026-12-23

### Removed
- The theme button in the title bar and `Ctrl+Shift+L`: the theme is changed in Settings →
  Appearance.

## [0.12.30] - 2026-12-23

### Added
- **Touchpad**: lists, the filmstrip, the tabs and a zoomed photo go on when the fingers lift,
  slowing down in about a third of a second (to 1/e), and stop at an end, at a press, a key, or
  when fingers rest on the touchpad (`zwp_pointer_gesture_hold_v1`, where the compositor has
  it). Not with Animations reduced. Lists go 1.75 times as far as the fingers; a photo stays
  under them.
- The direction is the system's (natural scrolling or not). What sets a value follows the
  fingers in both: with natural scrolling, fingers up on a slider's knob now raise it, and
  with `Ctrl` make the thumbnails larger; before they did the opposite (wl_pointer 9).
- `Ctrl` with two fingers zooms the photo in the darkroom, as the wheel does.
- Quick look: two fingers move a photo at 1:1, a pinch goes to 1:1 and back.

### Fixed
- Library, by date: the outing's name at the top, pushed up by the next one's, went over the
  bar above the grid and left a step at its sides; the stars, the series' marks and lines and
  the sidebar's row bars could go over it too. They are now cut where the list is (`Float.within`).
- That name no longer covers a photo's tooltip.
- Quick look: the mouse wheel did nothing, though it was said to show the photo at 1:1.
- Quick look at 1:1: dragged past the photo's edge, the way back began late.

### Changed
- New screenshots in the README.

### Tests
- The speed of a gesture and the way it goes on, across the device clock's wrap; a list that
  coasts, stops by itself, by rest, press and end; nothing drawn over the bar above the grid
  while an outing's name is pushed up; the window's hold, inverted and stop events.
- For 0.13.0's long gates: the fuzz of `ui` and `platform`; the laptop's touchpad.

## [0.12.29] - 2026-12-22

### Fixed
- `zig build release` failed in 0.12.28: the program built again with its symbols was not the
  one shipped (the compiler makes slightly other code). Each program is now built once, with its
  symbols; the one shipped is that one without them, everything loaded the same byte for byte,
  and the one with them is kept in `zig-out/release-symbols/VERSION/`. The darkroom is as in
  0.12.28.

## [0.12.28] - 2026-12-22

### Added
- **A log on this computer**, never sent anywhere: `bayerz.log` in `$XDG_STATE_HOME/bayerz`
  (else `~/.local/state/bayerz`) and the one before it, half a megabyte each, for their owner
  alone. The darkroom's errors and warnings, until now on the terminal only, each session's
  start (version, system, graphics card) and end are always written.
- **A crash leaves a trace**: a panic or a bad memory access is written with the addresses of
  the calls that led there, those in a graphics driver by the library's name, before the
  program ends as it did.
- Settings → **Log**: *Errors only* (the default) or *Detailed*, which adds the modules and
  tools used, each edit's step, how long each develop and its phases took, slow turns of the
  window and its waits for the graphics card; it applies at once. **Save the log…** writes a
  copy where you choose, never over a file, in which photos are `photo-1.ORF`, folders
  `folder-1`, and your home folder and name are left out; **Show its folder**.
- `settings.zon` is schema 14 (`log = .errors | .detailed`); `--section log`.
- `zig build release` keeps each program with its symbols in `zig-out/release-symbols/VERSION/`
  (never shipped), after checking that it holds the same functions at the same addresses as the
  one released, so that a log's addresses can be read.

### Changed
- Every command reports a bad memory access with its addresses, not only the test builds.

### Tests
- Lines, names between quotes, control characters, cuts at whole characters, the turn to a new
  file with two windows writing; the copy: names, folders and user left out, the same photo
  always the same, memory running out, a fuzz target that the home folder is never in it;
  the Log section with the pointer; two programs' code compared.
- For 0.13.0's long gates: the fuzz of `log_copy`; the crash on the laptop's driver.

## [0.12.27] - 2026-12-22

### Changed
- **Settings are a tab**, no longer a sheet: `Ctrl+,` or the gear's menu opens it, or goes back
  to it; × or `Ctrl+W` closes it and the tab before comes back; `Esc` does not leave it. The
  sections are at the left (Appearance, Darkroom, Library, Export), the settings at the right,
  scrolled when the window is small. As before, each change takes effect at once and is kept.
- The choices are all in sight instead of in lists (but the export profile's, six of them);
  what lies behind the photo is chosen from its own colours, each with its name.

### Added
- A **sample photo** beside Appearance and Darkroom (over the settings in a narrow window)
  follows each choice: the backdrop, the space around the photo, the assessment's frame, the
  clipping marks in colour or stripes, with their meaning under it. The frame is shown as in the
  darkroom, on its own 18 % grey, by a switch or by choosing its width.
- `--section` picks the section `--png-settings` shows.

### Fixed
- In a window 820 pixels tall the last settings could not be reached.

### Tests
- One settings tab, from the keys, the menu and over a sheet; every setting changed with the
  pointer, sections and choices from the keyboard; the sample following each choice, pixel for
  pixel in its box; a narrow window scrolled to its last row; the sample read whole, memory
  running out while it is read.

## [0.12.26] - 2026-12-22

### Added
- **Motion in the darkroom**, short (0.15 s, fast then settling) and never in the way: a module
  or a group slides open and closed under its row, Advanced, Refine and DEVELOP too, and the
  module brought to the top of the list travels there instead of jumping; the mask panel slides
  in beside the photo, which makes room for it (over the photo, in a narrow window, it fades);
  menus, lists and sheets fade in and out, in the Library too.
- What is closed is gone at once for the pointer and the keys; only its last picture lingers.
- The photo is never developed for a step of a motion: the ready picture is scaled, and
  developed once at its new size when the motion is over.
- Another photo's tab is shown as it stands: its modules do not slide from the last one's.

### Changed
- Settings → **Animations: Reduced** turns all of it off, not only the quick look's.

### Tests
- Unfolding, folding and turning back half way; what is beside a sliding panel giving way;
  fades with nothing left to press; one step of a motion per turn of the window however long a
  frame takes; nothing kept once over; memory running out in the middle of a motion; the real
  sidebar ending with animations exactly where it ends without.

## [0.12.25] - 2026-12-21

### Changed
- **1:1 in the quick look without waiting**: a photo looked at for 400 ms has its 1:1 picture
  made in the background, and the next photo's after it, so `Z`, a double click or the wheel
  show it at once (measured on the OM-1 files: 1:1 was developed when asked, 420-445 ms on
  this machine, several seconds on the laptop; now nothing is left to make). Photos flicked
  through faster are not held up by pictures nobody zooms into.
- **Back to fitted makes nothing again**: a photo keeps its fitted picture beside its 1:1 one
  (each was made again at every switch); the histogram is counted on the fitted picture, not
  on the 1:1 one's many more pixels.
- **Comparing**: up to four photos compared are made at 1:1 ahead (with Zoom together, or
  the one in focus); five to nine, the one in focus.

### Added
- `--zoom` with `--png-viewer`/`--png-compare`: the photos looked at a second, then at 1:1
  around the middle (the log says what was still made after 1:1 was asked: nothing).

### Tests
- A photo's 1:1 picture kept beside its fitted one, in and out of 1:1 with nothing to make;
  the 1:1 picture made ahead only after the photo was looked at 400 ms, the wait starting over
  on another photo and on opening.

## [0.12.24] - 2026-12-21

### Changed
- **The filter bar as a panel**: on the sidebar's grey with a thin line under it, pulled down
  over the photos (picked from PNGs in the three themes). Its values read in the plain text
  colour, chosen ones with their tick, bold words and accent line; a value that would show
  nothing in the dim grey on a fainter background. Headings and notes use the dim grey only
  where it reads at 4.5:1, else the text's (medium theme).
- **The quick look in the dark**: the backdrop behind the photo is near black (#141414) and
  its bar, Info column, counter and round buttons dark in every theme, like Lightroom's lights
  out (picked from PNGs). The keys' line under it reads at 4.5:1.
- **The Info column closes from its corner**: a round × at its top right (tooltip "Close its
  Info (I)"); `Esc` now closes the Info column first, then the viewer; `I` as before.
- **The mask row's arrow points left** (‹), the side its panel opens to.

### Tests
- Contrast measured in tests: the filter bar's words 4.5:1 on its panel and chips in every
  theme, the faded values 3:1 and set apart by their words; the quick look's words 4.5:1 on its
  panels and its keys' line on the backdrop.

## [0.12.23] - 2026-12-21

### Added
- **ISO speeds as choices**: every speed of the photos shown, lowest first, each with its count;
  several can be chosen at once (photos at any of them). The ten most common are shown, the
  rest in a `+N` list. In a filter's line: `iso=200,400` (typed too). A range typed or from an
  older saved filter (`iso=200..6400`) shows as one more choice, a click letting it go.
- **Focal lengths as a histogram**: a bar for each length (or for lengths sharing a step of a
  logarithmic scale when there are more than 16), as tall as the photos it would show. Two
  handles under it stop at the bars' edges: drag the nearer, `←` `→` move the low one and
  with `Shift` the high one, a double click takes them all; a click on a bar takes only it (a
  second click all again). Beside it, the lengths chosen and how many photos they show.
- **The chosen photo, docked** under the sidebar: its name and an (i), the histogram of its
  thumbnail (the Info tab's scopes, counted once), five bigger stars, its mark with the word
  **Mark** / **Marked**, the camera and lens on one line and the exposure on the next.

### Changed
- **The filter bar's look**: every value on a small background; one chosen has a tick, bold
  words and an accent line under it (never colour alone); one that would show nothing is
  faded. Groups headed STARS, MODE, CAMERA and LENS, DAY, ISO, FOCAL, SAVED, one a line.
- **Save… and Clear** moved to the saved filters' line, always shown.
- The ISO and focal range sliders are gone (the choices and the histogram replace them).

## [0.12.22] - 2026-12-21

### Added
- **The Folders tree**: the Library's Folders tab shows each folder added (a pin after its
  name) with a chevron that opens it on the folders inside it, each with its photos counted
  (those below included), as deep as they go. The folders come from the index (only those
  holding photos somewhere below), so a disk not connected can be browsed too, greyed. A
  folder shown in the grid opens the folders holding it and is lit; with one of them closed,
  the row in sight that holds it is lit.
- **Keys in the tree**: `↑` `↓` move, `Home` `End` the first and last, `→` opens a folder or
  goes into it, `←` closes it or goes to the one holding it, `Enter` shows it.
- **Only pinned folders**, a switch under the tree: the folders added alone, as a short list.
  Kept in the settings (`folders = .tree | .pinned`, schema 13); `--folders tree|pinned` for
  the darkroom.

### Changed
- The settings are written through a 1 KiB buffer (512 bytes no longer held every setting at
  its longest once the new one was added; the tests caught it).

## [0.12.21] - 2026-12-21

### Added
- **The filmstrip's size**: its pictures go from 40 to 200 pixels tall (54 by default). Drag the
  strip's top edge, turn the wheel with `Ctrl` held over it, or press `Ctrl+↑` / `Ctrl+↓`; a
  double click on the edge puts it back. Kept in the settings (`filmstrip_size`, schema 12).
- **Open folder…** above the Library's grid shows any folder chosen in the desktop's dialog.
- `--filmstrip-size PX` for the darkroom, for checks.

### Changed
- **Places are now Folders** ("Cartelle" in Italian), everywhere: the sidebar, the buttons
  (**Add to Folders**, **Remove from Folders**), the Info rows, the messages.
- **The Library's sidebar in tabs**: **All photos** and **Marked** always at the top, then
  **Folders · By date · Galleries**; **Add a folder…** and **New gallery** close their tabs.
  While photos are dragged from the grid, the galleries show by themselves.
- **The line above the grid**: an arrow up (`Backspace`) in place of "Up", the folder as a path
  of links (from the folder of Folders that holds it, a disk before it; elsewhere the start left
  out past four parts), **Open folder…**, **Add to Folders** with a pin, the funnel and a button
  for the sidebar (`Ctrl+B`). Single photos open with `Ctrl+O` or the gear menu.
- The Library's bottom bar no longer has the sun and moon: the theme switch is in the title bar.
- Buttons can carry an icon before their words.

## [0.12.20] - 2026-12-20

### Added
- **Exports from the Library**: `Ctrl+E`, **Export…** in the gear menu or **Export N
  photos…** in the right-click menu opens the export window on the photos selected (a series'
  frames all included). The window is the darkroom's, with the number of photos in place of
  sizes; each photo is written with the edit saved in its sidecar and keeps its own
  proportions. **Export** closes it at once and the photos go out in the background, one at a
  time, never over another file.
- **The exports' mark** in the title bar: an arrow out of a tray, "Exporting 12/40" in words
  and a thin line of how far, "Paused", "Waiting" while the darkroom works, "Exported 40" and
  how many failed at the end. A click or `Ctrl+Shift+E` opens its panel: the photo in hand, how
  many are left, the folder last written, **Pause** / **Resume**, **Cancel the rest**, **Open
  the folder** (the last file shown in the file manager) and each photo not exported with why.
- Thumbnails of the photos waiting to be exported show the same arrow, and say so in their
  tooltip.
- **The darkroom first**: no export begins while a photo is developing or being read in the
  darkroom; the one in hand finishes.
- **Nothing lost on quit**: what waits is kept in `export-queue.txt` in Bayerz's data folder
  and goes on at the next start. Quitting while photos wait asks first: **Wait, then quit**,
  **Quit now** (the photo in hand finished, the rest next time) or **Stay**; a second quit
  quits now.
- `--png-exports` and `--png-export-batch` draw the mark with its panel, and the window on three
  photos, for checks.

### Notes for the 0.13.0 close
- Fuzz the new queue file parser (`export: fuzz: any bytes are read, and what is read reads
  back`) with the rest; time a 100-photo export from the Library on the laptop (three
  developers share its GPU: thumbnails, darkroom, exports).

## [0.12.19] - 2026-12-20

### Fixed
- The photo shown large opened and closed in jerks and the Library felt slower while it was
  open: each step of its motion asked for a frame at once, so the window made up to sixteen
  frames before showing one. It now asks for the next when the screen can take it.
- Nothing of the Library is made under a photo shown large any more (its grid only shows while
  the photo grows out of it or goes back), so its thumbnails no longer slow the making of the
  photo; the backdrop behind it is now plain.

## [0.12.18] - 2026-12-20

### Added
- **Quick look**: `Space` shows the chosen photo floating over the Library, the grid dimmed
  behind it; the photo grows out of its thumbnail and goes back into it. A bar under it holds
  its histogram, name and date, camera, lens and shooting values, five stars to click, its mark,
  **(i)** and **Open**; a round **×** closes it, round arrows at the sides go to the photo
  before and after. `I` shows its Info in a column beside it, `Z` (or a double click) shows it
  at 1:1, dragged to move, the wheel between fitted and 1:1.
- **Compare**: with two or more photos selected, `Space` shows them side by side (2 beside
  each other, 4 in two rows, up to 9 a page), each with its name, stars and shooting values,
  those that differ from the others in the accent. The one in focus is outlined; `Tab`, `←`
  `→` or a click move the focus, `Delete` takes it out of the comparison. `Z` shows them all at
  1:1 and, with **Zoom together**, a drag moves them all to the same spot.
- Settings → **Animations**: shown or reduced (settings schema 11).
- `--png-compare`; `--png-viewer` with `--info`.

### Changed
- The shortcuts sheet lists `M` and `B` in the Library, and that `Delete` in a gallery takes
  the photo out.

## [0.12.17] - 2026-12-20

### Added
- **The Library's sidebar is one list**, its control centre, in place of the Places, Timeline
  and Info tabs: LIBRARY (All photos, Marked), BY DATE (years, folded, and their months),
  PLACES (a **+** asks for a folder to add), GALLERIES (**+** makes one; the saved filters
  listed with a funnel, a click shows what they let through). Each section folds; each row an
  icon, a name and a count, the one shown lit with an accent bar. The chosen photo sits under
  the list: stars, mark, shooting data, the galleries it is in, and an **(i)** for its Info
  (with **Back to the list**).
- **Galleries**: photos put together under a name, in their own order, a photo in as many as
  wanted; references only (`galleries.txt` in the data folder: path + size, first bytes, time
  taken, camera serial), so a photo moved or renamed is found again by its fingerprint. Photos
  go in by dragging them onto a gallery's name, `B` (the last gallery used; the first time a
  new one is named) or the menu; in a gallery they are dragged into order (an accent line shows
  where), `Delete` takes them out (the files stay), **Copy to folder…** in the header copies
  them all. Rename or remove one by a right click. Only photos of a place go in.
- **Marked photos**: `M`, the ribbon beside the chosen photo's stars or **Mark** in the menu
  marks a photo to come back to; a white ribbon on its thumbnail; **Marked** shows them all.

### Changed
- Places are added with the **+** of PLACES too; the years under BY DATE start folded.

## [0.12.16] - 2026-12-20

### Added
- **A filmstrip in the darkroom.** Under the bar under the photo, the Library's photos in a row
  as the Library shows them (filtered, a series as its cover), the photo shown outlined in the
  accent and kept in view; the wheel scrolls it. A click shows another photo **in the same
  tab**, in place of the one there (its edit and history are in its sidecar); a photo with a
  tab of its own is shown in that tab. `F` or a button at the right of the bar shows or hides
  it, remembered in the settings (`.filmstrip`, schema 10). `--png-filmstrip OUT` draws it.
- **`←` `→` in the darkroom** show the Library's photo before or after, the same way, unless a
  control has the focus (then they move its value, as before).

### Changed
- The Library's tab shows its four squares in the accent, the one tab that never closes.
- `Esc` never leaves the darkroom (it cancels there); a photo closes with its tab, `Ctrl+W` or
  its ×, and `Ctrl+1` or the Library's tab goes back to the Library with the photo left open.
  `Enter` and a double click in the Library open a photo, or show its tab when it is open.

## [0.12.15] - 2026-12-20

### Added
- **Info in the Library's sidebar.** A third tab beside Places and Timeline (the grid keeps
  its places or timeline) shows the chosen photo: its stars to click; the scopes of its
  thumbnail (histogram, waveform, RGB parade, vectorscope; the line under them says whether
  they come from Bayerz's thumbnail or still from the camera's preview); its shot as the index
  has it (taken, camera, lens, focal length, aperture, shutter, ISO, the camera's mode and its
  series); its file: name, folder, size on disk, edited or not, its place, the place's disk
  connected or not and the disk's ID. A photo outside every place says to add its folder as a
  place. `--info` opens the Library on it too (with `--scope`).

## [0.12.14] - 2026-12-20

### Added
- **Series in the Library.** The frames of a bracket, a burst or a Pro Capture series (as the
  camera wrote them: drive mode, frame number, one camera, frames one after another) are shown
  as one stack: the cover, the frame given most stars (else the first), with two cards behind
  it and the series' sign and frame count at its top right. A click on the count, `S`, or the
  menu's **Open the series** opens it in place: its frames one after another under an orange
  line, numbered `1/5`…`5/5`; a click on `‹ 1/5`, `S` again or **Close the series** closes it.
  Opening, copying, moving or deleting a closed stack takes all its frames; stars given to it
  go to the cover. Filters see every frame (one frame left: shown alone); the bar, the outings'
  headers and the timeline count every frame. Which series are open is not kept between runs.

### Fixed
- After a filter changed what the Library shows, the grid could draw one frame with the
  thumbnails of the list before (each cell its old neighbour's picture); `--png-library` with
  `--filter` showed it every time. The thumbnails now follow the list before the cells are
  drawn.

## [0.12.13] - 2026-12-19

### Added
- **Stars at the pointer.** Over a thumbnail, five stars show at its bottom left in place of its
  rating's tag: lit up to the one under the pointer, a click gives that photo that many stars
  (its own stars again: none), the selection unchanged. The bar of a photo shown large has the
  same five stars to click, and the sidebar shows the chosen photo's stars and shooting data
  at its bottom, under the places or the timeline.

### Changed
- **The filter bar's stars are five stars**: a click shows the photos with exactly that many
  (again: any), **and more** beside them that many or more; the count after them is the one
  of the star under the pointer, or of the one chosen. Typed and saved, `stars=3` is exactly
  three and `stars>=3` at least three (filters saved before keep meaning at least).
- Given stars are drawn in the accent colour everywhere (the viewer's bar drew them in the
  text's colour).

### Fixed
- **Leaving a photo shown large could crash the Library** (Space, Esc or Back): its picture and
  stand-in were let go of while the frame being drawn still read them. They are let go of
  between frames now. It was first seen after rating a photo; the rating played no part.
- A star clicked in the viewer showed fixed only at the pointer's next move.

## [0.12.12] - 2026-12-19

### Added
- **A filter bar in the Library**, under its header (on a folder's photos, its folders always
  shown; on the timeline, an outing without a photo left goes). Choices are plain words with
  their count as a small superscript, the chosen bold and underlined in the accent, the empty
  faint; each count says how many photos a click would show, the other groups as they are:
  - **Stars**: Any, 1+ to 4+, 5; **Not rejected**, **Rejected**; **Edited**, **Not edited**.
  - **Mode**: Single, High Res, Live ND, HDR, Focus stack, Bracket, Burst (Other when there are
    some), several at once.
  - **Camera** (shown by its model, the full name in the tooltip) and **Lens**: the five most
    common, the rest behind **+N** in a list; **Day**: the newest five, the rest likewise.
  - **ISO** and **mm** ranges with two ends between the lowest and highest seen (ISO by thirds
    of a stop, focal length by millimetres; ← → the low end, Shift the high one, a double click
    all); photos without the value left out once narrowed.
- **Search** in the header: words looked for in the name, camera and lens, and terms:
  `camera:om`, `lens:"12-40"`, `camera="OM-1"`, `iso>=3200`, `focal<=50`, `f<=4`,
  `iso=200..800`, `stars>=3`, `day=2025-04-23`, `mode=high_res`, `edited`, `rejected`, a `-`
  before any to turn it round.
- **Saved filters**: Save… keeps the filter under a name (its line shown), a Saved row brings it
  back with a click (bold while in use), a right click removes it; kept in
  `filters.txt` in Bayerz's data folder (one a line: name, tab, filter), read as untrusted
  (bounded, fuzzed). **Clear** lets everything go.
- The funnel in the header shows or hides the bar (settings schema 9, `library_filters`); hidden,
  the header says how many choices narrow, with Clear. The bar under the grid says "12 of 118
  photos"; "No photo here answers the filter." when none does.
- `--filter LINE` (the darkroom): the Library narrowed as a saved filter would.

### Changed
- **The index reads each photo's sidecar** (index version 2): its rating, whether it holds an
  edit, its time, and the camera's model alone. A photo whose sidecar alone changed has only the
  sidecar read again (on the Places lane, no helper); a rating given in the Library reaches the
  index at once. An index of version 1 is read, its photos read again whole by the next scan
  (once, in the background).

### For the close of 0.13.0
- Live test by the author: the bar's look and room (five rows at most), counts while rating,
  the ranges' feel, the search terms, saving; whether the filter should be kept between runs
  (not now) and whether the bar starts shown.
- Long gates: fuzz of `filter line`, `saved filters file`, `index file` (v1 and v2) at 1M.

## [0.12.11] - 2026-12-19

### Added
- **The Library in three layouts**, chosen by the first buttons of its bar and remembered:
  **rows** (the new default: every photo in its own shape, side by side in rows of one height,
  each row as wide as the window, nothing cropped), **columns** (every photo in its own shape in
  columns of one width, each going to the shortest) and the **grid** of cells of one size. The
  thumbnail size sets the rows' height and the columns' width. Order, keys and Shift ranges
  follow the photos' order; up and down go to the photo nearest across (rows) or in the same
  column (columns), across outings too. A photo's shape comes from its thumbnail; until known,
  the shape most of the others have.
- A button shows or hides the photos' names (remembered).
- On the timeline, the outing at the top keeps its header (and its folder link) in view while
  scrolled through, until the next one pushes it away.
- The bar shows the photo under the pointer (else the chosen one) with its shooting data from the
  index: name, camera, lens, focal length, aperture, shutter, ISO, decimals as the language
  writes them.
- `--library-view grid|rows|columns` and `--no-names`; `--png-library` chooses the first photo.

### Changed
- **The Library looks like the darkroom** (author 2026-12-19): the photos on the darkroom's
  backdrop (18 % grey unless Settings choose another), names smaller, light and centred under
  them (dark on a white backdrop), a selected photo a lighter shade with the accent round it;
  the bar under them is the darkroom's (its height, colour, icon buttons): layouts, names, the
  count and selection ("27 photos · 1 selected") at the left, the photo in the middle, work in
  progress, the thumbnail size (a compact slider and its number) and the light and dark themes
  at the right.
- The header is one line: what is shown ("All photos · by date · 16 outings", or Up, the
  folder's name and path), an (i) whose tooltip holds the help that was a line of text, "Add as
  place", and "Open photos…" at the right; the room between is the filters'. The thumbnails'
  progress moved to the bar (a small bar, its words in the tooltip).
- Stars on a dark tag at the thumbnail's lower left, in the accent; the camera mark at the top
  left.
- Settings schema 8 (`library_view`, `library_names`).
- Sliders have a compact form (`compact`, the track alone) for bars.

### For the close of 0.13.0
- Live test by the author: the three layouts while culling, the shapes arriving on a cold
  folder (rows may reflow once as the thumbnails tell portraits apart), sticky headers, the
  bar's data, sun/moon beside the title bar's theme button, names on the black and white
  backdrops.

## [0.12.10] - 2026-12-19

### Added
- **Ratings in the Library.** `1` to `5` give the selected photos that many stars, `0` takes
  the rating away, `X` rejects them (again: takes the rejection back; over several photos it
  rejects them all unless all were rejected). Stars and a rejection never go together. The
  keypad's digits work too, and the same keys rate the photo shown large in the viewer.
- The grid shows the stars at the bottom right of each thumbnail; a rejected photo is dimmed
  and marked with a crossed circle; the tooltip says it in words ("3 stars", "Rejected"). The
  viewer's bar shows five stars, those given filled, the rest outlined.
- The rating is the photo's, whatever its variants: kept in its sidecar (schema 16, a
  `.rating = 3` or `.rating = .rejected` line), so it goes with the photo when it is renamed,
  copied or moved. A photo only rated gets a sidecar holding nothing else, which is not marked
  as edited and does not make its thumbnail again; taking the rating away deletes it.
- Ratings are written on a lane of their own: the grid shows the new rating at once, then reads
  the sidecar again; the ones still to write are written before the window closes. A sidecar
  that cannot be read, or one from a newer Bayerz, is never written over: the bar says why.
- `bayerz rate FILE [1-5 | reject | none]` shows or sets a rating (`--json` too), and the MCP
  server has a `rate` tool.
- The `?` sheet lists the three new keys.

### Changed
- Sidecar schema 16 (a sidecar written by this version cannot be read by an older one, as with
  every schema).
- A thumbnail's edit key leaves the rating's line out, so a rating never makes a thumbnail again.

### Fixed
- The README and the wiki's install page still named 0.12.8.

### For the close of 0.13.0
- Live test by the author: rating while culling (grid and viewer), the look of the stars and of
  a rejected photo, X over a mixed selection. The darkroom has no rating keys yet (they come
  with its filmstrip, 0.12.14); the photo's menu has no rating entries.

## [0.12.9] - 2026-12-19

### Added
- **The Library's timeline.** A **Timeline** tab beside **Places** in the Library's sidebar
  shows every place's photos together, by the day they were taken (the camera's clock), grouped
  into **outings**: an outing ends after 3 hours without photos. The newest outing comes first,
  each one's photos in the order they were taken, the photos with no date last.
- Each outing has a header: its day named as people say it (Today, Yesterday, Tuesday within
  the week, else Saturday 23 April, with the year when it is not this one), its photos counted
  as a small superscript, the date in full beside Today/Yesterday/a weekday, the times
  ("07:55–09:24") when one day holds more than one outing, and the folder most of its photos
  are in: a click on that name goes to the folder.
- The sidebar lists **All photos** with their count, then the years (the newest open, the others
  folded) and their months, each counted; a click on a month brings its newest outing to the top
  of the grid, and the month in view is lit. A photo on a disk that is not connected stays,
  dimmed, its outing's header greyed.
- Everything the grid does works on the timeline: selection, keys (the arrows go from outing
  to outing, keeping the column), Space to view, Enter to open, the menu, F2, copy, move, trash.
  The timeline follows the index as files come and go, keeping what was selected.
- `bayerz darkroom --timeline` opens the Library on the timeline (`--png-library` with it
  writes it to a PNG).

### For the close of 0.13.0
- Live test by the author: the 3 hour gap, the order (newest outing first, photos inside it
  oldest first), the headers, the months in the sidebar, on the DATA disk and the external one.

## [0.12.8] - 2026-12-19

### Added
- **The interface speaks Italian.** Every word of the window (about 1090) has its Italian
  beside the English, following one glossary (`docs/i18n/glossary-it.md`: the informal "tu",
  the terms of Italian photographers, "color grading" and "preset" kept). **Settings →
  Language**: Automatic (the default: the system's language from `LC_ALL`, `LC_MESSAGES`,
  `LANG`, or `LANGUAGE`'s list; English when it names no language Bayerz has), English,
  Italiano; the change is immediate and kept (`settings.zon` schema 7, `.language`).
  `bayerz darkroom --language auto|en|it` for one run.
- In Italian, numbers are written with a decimal comma (`+0,37 EV`, `Ombre 15,56 %`, sliders,
  history, export sizes) and typed with either; keys are named as on an Italian keyboard
  (Maiusc, Invio, Canc, Spazio). The words built in code are words too: the file dialogs'
  titles, the reasons a file could not be opened or developed, the file operations' reports,
  the built-in export presets' names (the command line keeps `web`, `print`…).
- A missing translation fails the build; a test checks that each one fills the same places
  (`{0}`, `{1}`) as the English and keeps the export name's fields (`{name}`) untranslated.
  `zig build strings-review -- it` writes every word in English beside its Italian as a
  Markdown table, to read a translation through.

### Changed
- The Info tab's names take the width of the longest in the language (Italian "Bilanciamento
  del bianco" was cut); the Library's hint wraps instead of running off the edge.

### Not yet
- What the RAW file itself says in Info (program, metering, flash, white balance, the
  exposure compensation's decimal point) comes from the decoder in English.
- The command line, its messages and the logs stay in English; the wiki and the site too
  (the wiki will be translated later).
- Windows reads the language from `LANG` only: its own setting (`GetUserDefaultUILanguage`)
  later.

### For the close of 0.13.0
- The author reads the Italian through (`zig build strings-review -- it`) and in the window:
  terms, tone, words that do not fit.

## [0.12.7] - 2026-12-19

### Added
- **Working with files from the Library, as in a file manager.** A right click on a photo (or
  the Menu key, Shift+F10) opens its menu: Open, Show in the file manager (the desktop's own,
  through `org.freedesktop.FileManager1`, the photo selected in its folder), Copy path, Rename…,
  Copy to folder…, Move to folder…, Move to the trash, Delete permanently…; on a selection it
  acts on all of it, on a folder it opens, shows and copies its path. Whatever is done to a
  photo, **its sidecar goes with it** (the author's choice: only the `.bz`; an `.xmp` or the
  camera's JPEG stays a file of its own); a photo open in a tab is closed first (but for a copy).
- **F2 renames** the chosen photo: the name typed keeps the photo's extension; a name already
  in the folder (or a sidecar left there by another photo) is refused and nothing changes; a
  sidecar that cannot follow puts the photo back.
- **Copy and move to a folder**, chosen in the desktop's dialog (the portal's folder chooser,
  `FOS_PICKFOLDERS` on Windows): done on a lane of their own while the window keeps working,
  "Copying 3 of 12" and a bar under the grid with **Stop** (after the photo in hand), then a
  line saying how many were done, already there, not done and why. Nothing is ever overwritten
  (a file created new, never over one); each copy is written to the disk, read back from it
  and compared byte for byte (a copy that differs is deleted), and keeps the original's date.
  A move on one disk is a rename; to another disk, a checked copy and then the original
  deleted. Four OM-1 files (74 MB) copied and checked in 0.37 s to the reference machine's SATA
  disk.
- **Delete moves the selection to the trash** (author 2026-12-19), the desktop's own
  (freedesktop.org Trash specification): the home trash for a photo on the home's disk, else
  the disk's own (`.Trash/UID` when usable, else `.Trash-UID`), a `.trashinfo` written for each
  file with the local time, so the file manager can put it back. **Shift+Delete deletes for
  good** after a sheet that asks (Cancel has the focus: Enter keeps the photos).
- `--png-menu OUT` and `--png-rename OUT`: the Library's menu on its first photos, and the
  rename sheet, written to a PNG.

### For the close of 0.13.0
- Live test by the author: menu, F2, Delete/Shift+Delete, copy/move to an external disk,
  restore from the file manager's trash, Show in the file manager on COSMIC.
- The Windows build (test-windows): the folder dialog's `FOS_PICKFOLDERS`; the trash is Linux
  only.

## [0.12.6] - 2026-12-18

### Added
- **Selecting many photos in the Library, as in a file manager.** A click selects one,
  Ctrl+click adds or takes one away, Shift+click selects the range from the last one clicked
  (Ctrl+Shift adds it to what is selected); Shift with the arrows, Home, End and the pages
  does the same from the keyboard, Ctrl with them moves without selecting and Ctrl+Space
  selects or lets go the one reached. Ctrl+A selects everything, Esc nothing, a click on the
  empty space too. A **rectangle** dragged from the empty space selects what it meets (with
  Ctrl or Shift, added to what is selected), the grid scrolling on when it reaches the top or
  the bottom. Enter opens every selected photo in tabs; the bar under the grid counts them
  ("12 selected").
- **Ctrl and the wheel, or a pinch on a touchpad, size the thumbnails**, the photo under the
  pointer staying under it. The `?` sheet and the wiki list the new keys.

### Fixed
- A photo's thumbnail kept its old edit when its tab was closed before going back to the
  Library (the author's live test: a crop taken off, the grid still showing it square): the
  photos open when the Library came back were looked at again, but a closed one was no longer
  among them. Closing a tab now has its thumbnail looked at again; an edit changed while its
  photo is on the thumbnails' lane is looked at again once it is back.
- `Ctrl++` did nothing on an Italian or German keyboard (`+` on its own key): it now zooms in
  as `Ctrl+=` does, in the Library and the darkroom.

## [0.12.5] - 2026-12-18

### Added
- **The Library by keyboard.** The arrows choose the photo or folder beside, above or below
  (the grid scrolls to it), Home and End the first and last, Page Up and Page Down a screen
  in the same column; Enter opens the chosen photo or goes into the chosen folder, Backspace
  goes up. The `?` sheet and the wiki's shortcuts page have a Library group.
- **Space shows the chosen photo large**, filling the Library: Bayerz's own picture made at the
  view's size with its edit (about 0.22 s for a 20 MP OM-1 in a 1280 × 820 window), the photos
  before and after it made meanwhile so that ← and → show them at once; until a picture is
  made, the thumbnail stands in, made large smoothly, and the bar says "Making it sharp…". Home and End
  the first and last photo, Enter or a double click opens it in a tab, Space or Esc go back to
  the grid on the photo reached. These pictures live in memory only (three at most), never in
  the cache; they follow the camera's previews setting.
- **Thumbnail size** slider in a bar under the grid (96 to 320 px wide, Ctrl+= and Ctrl+-),
  kept in `settings.zon` (schema 6, `.thumbnail_size = 172`); the bar also counts the folder's
  photos and folders.
- `--png-viewer OUT` writes the Library's first photo shown large; `--timings` logs how long a
  folder takes to list, to hand to the thumbnails, and each large picture.

### Changed
- Enter and Space no longer act on a focused thumbnail: they are the Library's keys (open,
  view).

### Fixed
- `--timings` counted a click that changed nothing on screen until the next frame that did (a
  tooltip appearing, a thumbnail made meanwhile): the 0.3-1 s clicks of the Library's first
  live test with no slow part logged. Such a click is now logged as "nothing to show".

## [0.12.4] - 2026-12-18

### Added
- **The Library shows a grid of thumbnails.** The folder's folders, then its photos, in rows
  as wide as the window allows; only the rows in view are drawn. A double click (or Enter)
  opens a photo or goes into a folder.
- **Thumbnails are Bayerz's own pictures**: each photo developed small (384 px on its long
  side) with its edit, or its neutral start, on the GPU (the CPU without one), denoise and
  lateral chromatic aberration left out at that size. Until it is made, the **camera's
  preview** (the RAW's JPEG read at an eighth, turned upright) stands in, marked with a small
  camera. The photos on screen come first; "Making previews, 120 of 500" and a bar at the top
  right say how far the folder is. Three helpers decode the RAWs while the ones before are
  developed: 163 OM-1 photos in 18 s on the reference machine (500 in about a minute).
- **A disk cache**, `~/.cache/bayerz/thumbs` (or under `$XDG_CACHE_HOME`): one file per photo,
  found by its size and first bytes (a moved photo, or one on an unplugged disk, keeps its
  thumbnail), holding the key of the edit it shows; a changed sidecar makes it again. The same
  163 photos come back in 177 ms. Its own format (`BZTH`, a CRC-32), with allocation-failure
  tests and a fuzz target; a damaged file is made again. Deleting the folder loses nothing.
- **Marks that are shapes**, each with a tooltip: two sliders for an edited photo, a camera for
  the camera's preview, a crossed-out frame for a file Bayerz cannot read; a photo whose disk
  is not connected is dimmed.
- **Settings → Library thumbnails**: Bayerz's own (default) or the camera's previews (nothing
  developed). `settings.zon` schema 5, `.thumbnails = .bayerz | .camera`.
- The helper's small picture now says the RAW's orientation (`SmallReply.orientation`).

### Changed
- While the darkroom develops, opens or exports, the Library's thumbnails wait (only the cache
  is read): the darkroom never slows down for them. Coming back to the Library makes the
  thumbnails of the photos edited meanwhile again.

### Fixed
- The places test could see a file added while it was being written as two changes and fail
  in the `safe` build (it did every time here): the file is now written aside and moved in.

### For the 0.13.0 close
- Fuzz 1M the thumbnail file (`library` module; 100K clean here). Laptop round: a folder of a
  few hundred photos on the UHD 620 (time, the darkroom's frames while thumbnails are made,
  memory with 80 MP High Res files), an unplugged disk's thumbnails.

## [0.12.3] - 2026-12-18

### Added
- **The Library keeps an index of your photos.** Folders added as **places** (the internal
  disk, an external one) are scanned in the background: every RAW file under them is listed,
  its first 64 KiB hashed and its facts read by the sandboxed helper (when it was taken,
  camera and serial, lens, ISO, focal length, aperture, shutter, the camera's mode and series).
  1154 files of the reference machine's photo folder are indexed in 0.52 s with the disk's
  data in memory. Later scans read only files whose size or modification time changed; while
  Bayerz is open the places' folders are watched (inotify) and a changed place is scanned
  again. Files are never copied, moved or renamed.
- **Places in the Library's sidebar**, each with its photo count and where it is; the first
  run offers the pictures folder (`XDG_PICTURES_DIR`); **Add as a place** adds the folder
  shown; a right click removes a place (its files stay). Each folder in the list shows its
  photos counted from the index. `bayerz darkroom --place FOLDER` adds a place and opens it.
- **Disks known by their filesystem UUID** (`/proc/self/mountinfo` and `/dev/disk/by-uuid`,
  encrypted and LVM volumes through their `dm` device): a place on an external disk is found
  again wherever the disk is mounted next; unplugged, it stays listed, greyed, "Not
  connected", and its folders are listed from the index.
- **A fingerprint per photo** (size, capture time, camera serial, hash of the first bytes): a
  file gone from one path and found at another is recognised as moved (counted in the log for
  now; collections will use it).
- The index is one file of its own format, `~/.local/share/bayerz/index.bzx` (or under
  `$XDG_DATA_HOME`): a string table for the texts photos share, every count and length bounded,
  a CRC-32; written in one step; a damaged file is set aside and the index rebuilt. Its reader
  and the mountinfo parser have allocation-failure tests and fuzz targets.

### For the 0.13.0 close
- Fuzz 1M the index file and mountinfo (`library` module, new fuzz binary); a laptop round
  with an external disk plugged, unplugged and plugged elsewhere; a scan of a cold disk.

## [0.12.2] - 2026-12-18

### Changed
- **Lossless JPEG decodes about a quarter faster** (DNG from Leica, phones and converters):
  Leica M240 162.6 → 120.0 ms (rawspeed 133, rawler 213), Samsung phone DNG 220.0 → 165.3 ms
  (rawspeed 178), Canon 350D tiles 8.4 → 7.2 ms (rawspeed 3.7). The bit reader's state now
  stays in registers in the hot loop: its rare byte-by-byte refill and the long Huffman codes
  are calls that no longer take the reader's address, and the JPEG refill loads 8 bytes at a
  time when none is 0xFF. A larger difference table (12 to 14 bits) was measured and dropped:
  no gain at 12-13, slower at 14.
- ORF and RW2 unchanged (within 1 %); samples identical to 0.12.1 on every file benched.
- **The decoder chart, redone** (README `assets/chart-decode.svg` and the website's home): a
  colour per decoder with a legend, files grouped by format family (ORF, RW2, DNG) three to a
  row, each file's bars on one scale with their times, the fastest in bold and a line saying
  how Bayerz compares. Seven files now (OM-1, OM-1 High Res, GH7, GH5 II, Leica M240, DJI,
  GX20); a new file is one more cell. On the website the chart takes the section's full width
  under its text.
- README and wiki name this version again (0.12.1 had left them at 0.12.0).

### For the 0.13.0 close
- Fuzz 1M and the corpus over the new refill path (200K fuzz of `raw` clean here, 186 tests).
- Measure rawspeed and rawler again on the DJI and GX20 DNGs (the chart's are from 0.10.12).

## [0.12.1] - 2026-12-18

### Changed
- **Closing a layer's row closes its mask panel.** Before, the panel and the mask over the
  photo stayed after the layer (a colour equalizer or colour grading adjustment, for example)
  was closed. A path or shape still being drawn keeps the panel until it is finished or Esc is
  pressed; a panel opened on a layer whose row was never open stays.
- **Panasonic RW2 formats 5, 6 and 7 decode on every core**: GH5 II 91 → 16 ms (rawspeed 14,
  rawler 39), G9 High Res 218 → 41 ms, S1 106 → 19 ms. Format 4 (GH1-GH4) stays on one core.
- **Uncompressed and packed DNG decode on every core**, by rows even when the file holds one
  strip; 16-bit data is copied straight and 12-bit read two samples at a time; the
  linearization table is applied on every core: DJI FC3170 63 → 10.5 ms (rawler 9.7), Samsung
  GX20 44 → 3.8 ms (rawler 4.1, rawspeed 11.3), Leica M8 6.3 → 4.1 ms.
- Samples identical to 0.12.0 on all 38 RW2 and DNG test files.

### For the 0.13.0 close
- Corpus and fuzz over the concurrent RW2 and DNG paths; bench `--save` with the decoders.

## [0.12.0] - 2026-12-18

Phase 11 closed: every module of the darkroom (0.11.1-0.11.40), the laptop rounds
(0.11.41-0.11.42) and the first Micro Four Thirds steps (0.11.43-0.11.49), reviewed and put
through the long gates.

### Fixed
- **A DNG with a huge GainMap stopped the program** (safe builds) or was refused only by a
  later check (fast ones): its point and plane counts multiplied beyond 64 bits. The product
  now saturates and the map is refused. Found by the fuzzer.
- **A DNG opcode with a column pitch near 2^32 overflowed its column counter** (per-column
  tables and deltas): columns are now counted by index, as rows were.
- **An uncompressed ORF in several strips of odd lengths left the end of the picture
  uninitialised**: a file whose strips do not hold every sample is now refused as damaged.
- **Lens correction could stop the program on a pincushion lens** that needs a zoom above 1:
  the area it reads was clamped on the left and top but not on the right and bottom, and
  rounding could reach one pixel past the crop. Clamped on every side.
- **Chromatic aberration's first tile could start before the sensor's active area** when the
  crop began on an odd column there. Tiles stay inside it.
- **Five or more retouch spots chained into each other** (a spot's source in another's
  target, and so on) developed a part of the photo too small near its edge: the area each
  needs is now grown until it stops changing, not four times.
- **The export window could overwrite a file** made between choosing the name and writing
  it, or one it could not see (a dangling link, a folder it may not read): it now claims the
  name atomically and takes the next `_N` when the name is taken.
- **An export queued for a photo that went cold** (its RAW let go while other photos were
  shown) waited for ever: a photo with exports queued keeps its RAW, or reads it again.
- `bayerz render --export-preset` with a 16-bit preset and `-o photo.jpg` refused the
  command: JPEG takes 8 bits and the preset's depth is now ignored for it.
- Text editing in a field overflowed its counter at 255 bytes.
- On Windows a GPU recording's wait for the window's frames had no clock and no sleep: it
  neither waited nor counted. It reads the performance counter and sleeps there too, and the
  wait is bounded by time (100 ms).
- On a dispatch error the retouch spots' buffers could be freed before the GPU had finished
  with them: they now outlive the recording.
- `--png-opening` with no file read an empty list; option values in error messages are
  escaped.

### Changed
- A retouch spot's GPU work counts its ring points and path segments, so a batch with a long
  lasso stays short (the UHD 620 is reset at 640 ms). The weights are not measured yet: the
  laptop's next round.
- The website and the wiki redone: the header full width everywhere; on the home the new
  screenshot, Micro Four Thirds and the sealed room in one block, AgX shown on a real photo
  with its light measured from the RAW, and one chart of RAW decoding per format against
  rawspeed, rawler and LibRaw; the wiki's index as a book's contents, screenshots of the
  darkroom in its pages, every module with its category's colour (Effects added). The README
  shows the new screenshot.

### Checked
- Independent review of everything since 0.11.0 (three subagents: the code that reads
  untrusted bytes; the kernels, the GPU and the modules; the darkroom, the interface and the
  command line): twelve findings, all fixed above, each with a test that fails without it but
  one (the retouch buffers' order on a GPU error: no failure can be injected there).

### Measured (the close's gates; `docs/benchmarks.md`)
- Bench on a quiet machine, three runs, flagged cases benched alone on tags from worktrees:
  `kernel.develop_20mp` (CPU) 509 → ~950 ms, Phase 11's stages on by default, of which
  +275 ms is chromatic aberration since 0.11.21 (buglog); `raw.om1_metadata_10k` 11.4 →
  16.7 ms (the maker note reads more); the rest within noise or order. Saved.
- Corpus (1 182 files, 22.2 GB, `safe`): 0 failed; ORF 1 110, ORI 6, DNG 6, RW2 32 decoded.
- Fuzz (`safe`, engine and platform at 1M, the interface at 50K): the DNG GainMap overflow
  above, then clean.
- Windows (`zig build test-windows -fwine`): 948 tests pass after the frame-wait fix; one
  stall seen once, not again (buglog).
- RAW decoding per format against the decoders other editors use (median of 21): OM-1 ORF
  165 ms (rawspeed 221, rawler 308, LibRaw 416), OM-1 High Res 651 ms (897, 1 132, 1 569),
  GH7 RW2 90 ms (146, 209, 151); behind on GH5 II RW2, 91 ms (14, 39, 90: the others split
  its chunks over every core, buglog) and on the Leica M240 DNG, 162 ms (rawspeed 133).
- The laptop's round 4 (High Res on the UHD 620, retouch weights) is left for the next time
  on the laptop.

## [0.11.49] - 2026-12-17

The seventh Micro Four Thirds step: Bayerz says what the camera made a picture from, and
which bracket or burst a file belongs to. Groundwork for burst stacking, focus stacking and
culling; the Library lists Panasonic files.

### Added
- **Computational modes** (`raw.modes`), from the maker notes. OM System / Olympus:
  CameraSettings' StackedImage (Tripod and Hand-held High Res, Live ND and Live GND with their
  strength, Live Composite and Live Time with their frames, in-camera HDR1/HDR2 and focus
  stacking) and DriveMode (brackets by what they vary: exposure, white balance, flash, focus,
  ISO; sequential and SH1/SH2 bursts; Pro Capture; the frame's number). Panasonic: High
  Resolution mode, HDR (its range), multiple exposure, burst mode (bursts; exposure, focus,
  white balance and aperture brackets), the frame's number and, for exposure brackets, their
  length.
- **Panasonic maker notes**: an RW2 keeps its note in the EXIF of the camera's JPEG
  (JpgFromRaw); now found and read (`raw.panasonic`, `previews.exifOf`). Fuzzed through the
  metadata reader.
- `bayerz info`: **Mode** and **Series** rows ("Tripod High Res", "Live ND64 (6 EV)",
  "Exposure bracket, frame 6 of 7"); JSON: a `mode` object (`stack`: kind, stops, frames,
  variant; `series`: kind, varies, shot, of).
- Darkroom: the same two rows in the Info tab (Shot group), and a **mark on the photo's tab**
  ("HR", "ND64", "Bkt 6/7", "ProCap 5"), its tooltip the full line. Text, not colour.
- **Series grouping** (`modes.group`, `modes.continues`): files in shooting order join a
  series when the body, the kind and what a bracket varies are the same, the frame numbers
  follow on (a frame 1 starts a new series, a bracket ends at its last frame) and the gap is at
  most the exposure plus 2 s (burst) or 10 s (bracket). For the Library's stacks (next phase);
  not shown yet.
- **Library**: RW2 and ORI files listed (were ORF and DNG only); the open dialog's filter
  takes them too.

### Checked
- All 120 ORF/ORI/RW2 files of the test archive against exiftool: High Res (5 tripod, 1
  hand-held, 3 Panasonic), Live ND64 (3), the GH4's exposure bracket (frame 6 of 7), the rest
  plain; no disagreement.

### Decided alone (to confirm)
- The words: "Mode" and "Series" in Info; marks "HR", "ND64", "GND8", "Comp", "Live", "HDR",
  "Stack", "Multi", "Bkt n/m", "Burst n", "ProCap n"; the stack's mark wins over the series'.
- The gaps of a series (2 s and 10 s beyond the exposure).
- Not verified on real files (none in the archive): Olympus brackets, bursts and Pro Capture,
  Live GND/Composite/Time, in-camera HDR and focus stacking, Panasonic bursts and focus
  brackets. Read from the fields' public documentation; samples to shoot (roadmap).

## [0.11.48] - 2026-12-17

The sixth Micro Four Thirds step: the lens distortion every Panasonic body records is undone,
dead sites are filled, and the last two Panasonic raw formats are read.

### Added
- **Panasonic lens distortion** (IFD0 tag 0x119), worked out against Adobe's DNG converter:
  a point of the recorded picture at radius u (in units of word 12, the sensor's half-diagonal,
  from the sensor borders' centre) lies at scale·u·(1 + a·u² + b·u⁴ + c·u⁶) in the corrected
  one, with a = word 8, b = word 4, c = word 11 (over 32768), scale = 1 / (1 + word 5 / 32768),
  applied when word 7's low bits are 1. On the 14 files where the converter applies it (GH3,
  GH4, GH5, GH5S, G9 High Res included, S1, S1R) the model matches its WarpRectilinear within
  0.09 px. The loader turns it into the lens correction's own form (corrected → recorded) by
  least squares over the crop, within 0.1 px; the Lens row's Distortion switch takes it like
  an Olympus file's. Words 2, 3, 6, 9, 10, 13 are not used (their part, if any, is below what
  the converter's result shows).
- **Dead sites**: a zero sample in the active area of an RW2 is filled with the mean of its
  colour around it (LibRaw's `zero_is_bad`). Every format 4 file of the archive has some: 10
  to 86 in the visible area.
- **RW2 format 6 at 14 bits** (S1, S1R, S1H): 11 samples a 16-byte chunk, 14-bit first values
  and 10-bit steps; values above 14 bits kept (the S1R's brightest sites read up to 26 523).
  **Format 7** (S5): format 5's plain samples without the swapped blocks. Every sample identical
  to LibRaw's on the S1, S1R and S5 samples (raw.pixls.us); all 27 Panasonic files still
  identical.
- Camera database: Panasonic S1 (white measured: clipped sites read 16 353 and 16 368, 16 343
  used), S1R, S5 (Adobe DNG Converter 19.0).

### Measured
- Decode with the loader (`decode-bench`, median of 15; LibRaw `unpack` best of 15): S1
  106.7 ms (105.4), S1R 208.7 (203.8), S5 64.8 (39.7: buglog), GH4 90.9 (was 87.8: the zero
  fill), GH5 111.8 (108.4: the zero scan and the distortion fit).

### Decided alone (to confirm)
- The distortion is applied on the GH5 Mark II, GH6, GH7, G9 Mark II and S5 too, where Adobe's
  converter leaves it out: there the corrected render lines up with the camera's own JPEG
  (buglog).

### For the 0.12.0 close
- The corpus fingerprints of the format 4 files (GH1 to GH4, GF1) now differ from LibRaw's
  `raw_image` by the filled zeros: compare them with zero fill in mind. The RW2 fuzz targets
  cover formats 6/14 and 7 (`fuzz: the format 4 and 6 decoders` now also runs the 14-bit
  decoder).

## [0.11.47] - 2026-12-17

The fifth Micro Four Thirds step: the current Panasonic bodies open. Their files use a new
raw format, coded differences instead of plain samples.

### Added
- **Panasonic RW2 format 8** (GH6, GH7, G9 Mark II, High Res included), read in the sandboxed
  helper: vertical stripes (two on 25 MP, three on the 100 MP High Res), each its own bit
  stream, decoded side by side on several threads; each 2×2 quad of sites coded as Huffman
  differences from the quad before it, with the code table, the first predictions, the range
  and an optional tone curve from IFD0's tags 0x39 to 0x48. 16-bit samples, black levels as
  written (2048), white 65535. Every sample identical to LibRaw's on the 5 files of the
  archive (GH6 ×2, GH7 ×2, G9 Mark II High Res).
- Refused with a reason rather than guessed: stripes that do not tile the sensor or lie
  outside the file, a code table not whole, a code the table does not know, and shifted codes
  (tag 0x41 not zero: no file seen writes them).

### Measured
- Decode alone (`decode-bench`, median of 15; LibRaw 0.22.3 `unpack` best of 15, both
  decoding the stripes concurrently): GH6 (25 MP) 95 ms (LibRaw 149), GH7 86 (153), GH6 High
  Res (100 MP) 238 (422), G9 Mark II High Res 220 (398).

### Not yet
- Format 6 at 14 bits (no sample), Panasonic's distortion data (IFD0 0x119) and dead sites
  written as zero: the next step.

### For the 0.12.0 close
- Fuzz the new targets (`fuzz: a format 8 stripe on any bytes`, the RW2 `load` fuzz now
  seeded with a format 8 file) at 1M; the corpus run now decodes format 8.

## [0.11.46] - 2026-12-17

The fourth Micro Four Thirds step: Panasonic's RW2 files open, from the GH1 to the G9 and the
GH5 Mark II, High Res included.

### Added
- **Panasonic RW2**, read in the sandboxed helper (`raw/rw2.zig`), three of Panasonic's raw
  formats:
  - format 4 (GH1, GF1, GH2, GH3, GH4, GH5 and the bodies of their years): 14 samples coded in
    each 16 bytes, blocks of 16 KiB whose halves are swapped;
  - format 5 (G9, GH5S): plain 12-bit or 14-bit samples, G9 High Res (10 480 × 7 794) included;
  - format 6 at 12 bits (GH5 Mark II): steps scaled from two first values per 16 bytes.
  Every sample identical to LibRaw's on the 19 files of the archive (11 models).
- From Panasonic's own tags: the sensor borders (the masked columns left out), the crop of the
  aspect ratio chosen in the camera (1:1, 3:2, 16:9 shown as shot), the pattern, the black
  levels per colour (format 4 and older write them 15 low, as LibRaw reads them), the as-shot
  white balance (older bodies' red and blue balance too), and the ISO for Info.
- The camera's own JPEG inside an RW2 (JpgFromRaw) is found as its preview.
- Twelve Panasonic bodies in the camera database (Adobe matrices via `camera-entry`): DMC-GH1,
  GF1, GH2, GH3, GH4, DC-GH5, GH5S, GH5M2, G9, and for later the G9M2, GH6, GH7. Where the
  converter's white is above the sites that clip, the measured level instead: GH1 3970 (clips
  at 3982, Adobe 3986), GH5 Mark II 4070 (greens clip at 4080, Adobe 4088); the GH5S keeps its
  file's 16383 (Adobe's 8000 is far below where its counts clip).

### Measured
- Decode alone (`decode-bench`, best of 15, one thread; LibRaw 0.22.3 `unpack` alongside):
  GH5 (format 4, 20 MP) 108 ms (LibRaw 152), GH4 88 (105), G9 (format 5) 51 (63), G9 High Res
  205 (250), GH5 Mark II (format 6) 74 (93), GH5S (14-bit) 27 (23).

### Not yet
- Format 8 (GH6, GH7, G9 Mark II, the current bodies) and format 6 at 14 bits: refused with
  their format named. Panasonic's distortion data (most Lumix lenses lean on it) not made.

### For the 0.12.0 close
- Fuzz the new targets (`fuzz: the format 4 and 6 decoders on any bytes`, the RW2 `load`
  fuzz) at 1M; the corpus run now decodes RW2 (formats 6/8 counted as unsupported).

## [0.11.45] - 2026-12-17

The third Micro Four Thirds step: a DNG's own corrections, its opcode lists, are made. Drone
and phone files (DJI, Hasselblad, converted files) lose their dark, tinted corners and their
bent horizons as their makers meant.

### Added
- **DNG opcodes**, read in the sandboxed helper, each list checked whole before any of it is
  used (a malformed list is left out, the file still opens):
  - List 1, on the samples as stored: **FixBadPixelsList** and **FixBadPixelsConstant** (each
    bad site the mean of the good ones of its colour within two sites; the DJI FC220 lists
    2 169), and the per-pixel maps below.
  - List 2, on the linear values (black 0, white 1, clipped at white as the DNG SDK does):
    **GainMap** (phones' lens shading), **MapTable**, **MapPolynomial**, **DeltaPerRow/Column**,
    **ScalePerRow/Column**, in their area, planes and pitch.
  - List 3, after the demosaic, made by the Lens row: **WarpRectilinear** as the lens's
    distortion (the green plane's radial terms; tangential terms and the planes' small lateral
    differences left out), **FixVignetteRadial** as its vignetting, both from the file's
    optical centre, and **GainMap** as a new per-colour **shading map** (a 64 × 64 grid over
    the crop, the maps multiplied; the DJI FC3170 raises its corners up to 2.6×, blue more
    than red). The Vignetting switch turns the shading map off too.
  - Not made: TrimBounds (the default crop does it), WarpFisheye, WarpRectilinear2, gain maps
    of list 3 over part of the picture.
- The lens model takes an **optical centre** off the crop's centre (`SensorImage.Lens.centre`);
  r = 1 is then the farthest corner of the crop (the half-diagonal when centred, as before).
- The Lens row's line counts a shading map as vignetting recorded.

### Measured
- DJI FC3170 (48 MP), full-size `render`, RX 6650 XT: 1.29 s with the corrections, 1.28 s
  without; on the processor 3.40 s against 2.98 s (the lens resampling, new for this file).
  GPU and CPU renders identical (no pixel differs by 2 %); the lens kernel passes `spirv-val`
  and the validation layer.

### Changed
- The sandbox's reply carries the shading map (a fourth table after the black levels) and the
  optical centre; a fuzz input may now be 1152 bytes (was 1024) so a reply with a small
  payload still fits.

### For the 0.12.0 close
- Fuzz the new target (`fuzz: DNG opcode lists`) at 1M with the others; the corpus run
  decodes the DJI files with their lists.

## [0.11.44] - 2026-12-17

The second Micro Four Thirds step: High Res files develop on the GPU like any other photo,
and a photo that cannot be developed no longer closes the darkroom.

### Added
- **High Res on the GPU**: the GPU takes pictures up to 2^27 pixels (was 2^26), every High Res
  mode included (OM-1 10 368 × 7 776; Panasonic's up to 11 552 × 8 672). OM-1 Tripod HR,
  `render`, RX 6650 XT: 2.67 s instead of 6.2 s on the CPU; with denoise and local contrast
  4.3 s instead of 28.5 s; the same picture (90-97 pixels of 80 million differ, by ≤ 2/255).
  A device that dispatches fewer workgroups takes smaller pictures (`Context.max_pixels`), the
  rest on the CPU.
- A folder given to `bayerz darkroom` opens in the Library instead of failing as a photo
  ("larger than any raw file").

### Fixed
- **The darkroom quit on a High Res file** (`cannot develop (TooLarge)`): a photo larger than
  the device takes, or than its memory holds (`OutOfDeviceMemory`), is developed on the CPU and
  shown as usual (the view, Auto range, export); any other develop error now turns only that
  photo's tab into a message, never closes the window.
- The first half of the chain frees the mosaic and its planes once the demosaic is done, before
  the lens or the scaling makes the base: an HR render peaks at 4.6 GB of video memory instead
  of 6.1 GB (5.2 GB with denoise and local contrast), same bytes, same time.
- The install page of the wiki cloned v0.11.42.

### For the 0.12.0 close
- Laptop: an HR file on the UHD 620 (does the device take it, or the CPU; memory shared with
  the system).

## [0.11.43] - 2026-12-17

The first Micro Four Thirds step: every OM System and Olympus body in the test archive now
opens, not only the OM-1, its sensor data identical to LibRaw's on each file.

### Added
- **Ten more cameras**: OM System OM-3, OM-5, OM-5 Mark II; Olympus E-M1 Mark II, E-M5 Mark II,
  E-M10, E-P5; and the old E-1, E-10, E-20. Their colour matrices, default exposure and
  clipping level come from Adobe DNG Converter 19.0 (`zig build camera-entry`, which now also
  prints the DNG's white level), listed in `THIRD_PARTY.md`.
- **14-bit ORF** (the OM-3's hand-held High Res): the compressed stream's header length comes
  from the maker note (ImageProcessing 0x0653), samples up to 14 bits, black levels from the
  14-bit values the camera records (0x0606; else the 12-bit ones × 4), white 16383.
- **12-bit packed ORF** (the E-M5 II's High Res): three bytes for two samples, a pad byte every
  ten, told apart by its size (1.6 bytes a sample).
- **Uncompressed ORF in several strips** (E-1, E-10, E-20): 16-bit samples, the data in the top
  bits, shifted by the camera's valid bits.
- **Old maker notes**: sub-IFDs stored as UNDEFINED blobs (the E-1's) are followed, and the
  black levels, white balance and valid bits that the E-10 and E-20 keep in the main IFD are
  read.

### Fixed
- A model's clipping level from the camera database (the OM-1's 4080, at 12-bit scale) is no
  longer applied to a file at another scale.
- The corpus check no longer asks old bodies or manual lenses for maker-note values they never
  write (lens name, crop): it requires the black levels.

### Survey (Micro Four Thirds, 2026-12-17)
- What the test archive holds and what reads today: `info` reads every file (ORF, RW2,
  DJI/Hasselblad DNG); RW2 sensor data is not read yet; DNG opcodes (DJI's vignetting) are not
  applied; High Res is over the GPU's size limit (CPU). Next steps in that order: High Res on
  the GPU, DNG opcodes, RW2.

## [0.11.42] - 2026-12-17

From the laptop's second round: frames no longer queue behind a develop on an integrated GPU,
the mask view has its histogram from the start, and the export folder is the system's own
pictures folder.

### Fixed
- **Tab switches and pans waited about a second for a frame on an integrated GPU** (UHD 620:
  `buffer 1000 ms`, `gpu 1-1.8 s` in the click timings): the window's frame and the
  compositor's read of the last one went to the one queue behind up to four batches of a
  develop. On a device that is not a discrete card, a recording on another thread now waits
  between its batches while the window's thread makes a frame (`Context.Frame`): the batches
  already sent are finished, the next waits until the frame is handed over, at most 100 ms a
  batch so a develop always moves on. Under `--timings` a develop says how long it left the
  device to frames (`gpu: left to frames`). A discrete card is unchanged. **To be measured on
  the laptop** (round 3).
- **The mask view opened before anything was read** (`darkroom --mask`, or a tab whose first
  view is a mask) showed a blank histogram and no Highlights/Shadows: a develop showing a mask
  is never read. The first such develop now makes the picture plain once and reads it.
- **The export folder's "pictures" choice was a fixed `~/Pictures`**: it now comes from
  `XDG_PICTURES_DIR` in `user-dirs.dirs` (`~/Immagini` on an Italian desktop), `~/Pictures`
  when that names none. The menu says which folder: "In your pictures folder (~/Immagini)".
- **The bar under the photo said nothing about an export while a mask was being edited**: the
  export's line ("Exporting…", then what was written) now shows there too.
- **A mask shown over the photo (M) stayed after its layer was closed**: folding the layer's
  row or shutting its mask panel now puts the mask away. A mask shown on a layer that was never
  open (M on a closed row, `--mask`) stays until M.

### Added
- `bench --gpu-batch-us N`: the GPU cases with batches of N µs of the reference card's work, to
  measure what the batches cost (never with `--save`).

### Owed to the close (0.12.0)
- Laptop round 3 (`docs/fedora_laptop/round3.md`): frame waits, plain GPU render ≈ CPU, the
  `gpu.*` bench with larger batches.
- Fuzz `user_dirs.pictures` at 1M with the others.

## [0.11.41] - 2026-12-15

From the laptop's first round on Fedora COSMIC: a slow integrated GPU no longer gets reset in
the middle of a develop, the darkroom carries on on the CPU if a GPU is lost anyway, and names
take accented letters.

### Fixed
- **A full-size develop on an integrated GPU was reset by its driver** (Intel UHD 620, i915:
  `Resetting rcs0 for preemption time out`, `DeviceLost`): the whole chain went to the device
  in one submission, 0.5 to 3 s of work there, past the driver's 640 ms. A recording now goes
  in batches of bounded work, estimated from each kernel's measured cost per workgroup
  (`Kernel.Description.group_ns`): about 1 ms of the reference card's work (≈ 100 ms on the
  UHD 620) on an integrated or unknown GPU, 8 ms on a discrete card. A dispatch larger than a
  batch is split with `vkCmdDispatchBase`, the kernels unchanged (same workgroup ids). Batches
  are sent without waiting, at most four in flight. Same pictures to the bit; on the RX 6650
  XT +0 to +1.5 % on the GPU's part (`docs/benchmarks.md`). **Not yet confirmed on the
  laptop** (no Intel GPU here): round 2 there.
- **The darkroom closed when the GPU was lost** (`error: cannot develop (DeviceLost)`; headless:
  `darkroom: DeviceLost`): it now opens the same photos again on the CPU, saying so in the bar
  ("The GPU stopped: developing on the CPU until Bayerz is started again"). Edits are on disk;
  photos opened from the window rather than the command line are not reopened.
- **Accented letters typed nothing** in a snapshot's name (F2), a layer's label, a preset's title
  and the export's file name and folder: text fields took printable ASCII only. They now take
  any printable character (`core.text`): valid UTF-8, no controls, no invisible characters that
  reorder or hide text (bidirectional overrides and isolates, zero-width marks, BOM), no
  noncharacters. Caret, Backspace and Delete go by whole characters; limits count characters.
- **The mask view changed the histogram and the shares** (Shadows 0.00 %): the scopes, the
  shares near white and black and the tab's thumbnail were read from the yellow overlay. A
  develop showing a mask is no longer read; the last reading stays.
- **A scrolled column inside a sheet showed no bar** (the export window's Folder row hidden
  below its edge with no hint): the thumb was left out whenever any popup was open. It is now
  left out only under a popup written after the column.

### Changed
- Sidecars and `export-presets.zon` read strings of printable UTF-8 (`zon.zig`; before:
  printable ASCII). Names Bayerz checks itself (variants, instances, masks) stay `a-z 0-9 _ -`.
  A sidecar with an accented label is refused by an older Bayerz.
- Snapshot and layer labels: 1 to 32 characters (was bytes).
- `Recording.copy` and `fill` can fail (a batch sent on the way).

### Owed to the close (0.12.0)
- Laptop round 2 on Fedora COSMIC: full-size GPU develops, denoise, gpu-diff, the darkroom on
  the GPU (`docs/fedora_laptop/round2.md`).
- Fuzz the ZON reader (UTF-8 strings) at 1M.

## [0.11.40] - 2026-12-13

The export window: a photo written for the web, Instagram, full size or print, or with presets
of your own, from the darkroom; the command line reads the same presets.

### Added
- **Export window** (Ctrl+E, or "Export…" in the gear menu), a sheet over the darkroom:
  presets (Web 2048, Instagram 4:5, Full size, Print TIFF, **+ Save** your own, Delete);
  size as long edge, **width × height linked by a chain** (type one side, the other follows
  the photo; unlinked, the photo fits within both), full size or percent, never enlarged;
  JPEG with its quality, TIFF or PNG with 8 or 16 bits; the colour profile (first the one
  Settings names, then sRGB, Display P3, Adobe RGB, ProPhoto, Rec. 2020, CMYK); sharpening for
  off, screen or print; three metadata switches (shooting data, location off by default,
  Bayerz as the software); the file's name from `{name}`, `{variant}` and `{date}`, and its
  folder (beside the RAW, a folder under it, or any path); a line saying the size, format,
  profile and file name. Export runs on the developing lane with the edit as it was; the bar
  under the photo says "Exporting…", then what was written (size, weight) or why not. An
  export never writes over a file (`_2`, `_3` added).
- **`export-presets.zon`** in Bayerz's folder: the presets saved and the recipe last used,
  read as untrusted bytes (a preset refused is left out, the rest read; fuzzed, allocation
  failures checked).
- **`render --export-preset NAME`** (and `preview`, batches, the MCP `render` tool's
  `export_preset`): size, format, quality, bits, profile, sharpening and metadata from a
  built-in preset (`web`, `instagram`, `full`, `print`) or a saved one; options beside it win.
- **`darkroom --export`** opens the window on the first photo (also for `--png`).
- **`bz_export`**, a module shared by `render` and the darkroom: the recipe, the presets, the
  spaces and their profiles, the RAW's metadata as EXIF, the file written whole (moved out of
  the command line).

### Changed
- Metadata choices split: shooting data, location and software each on or off (`render`
  keeps `--no-metadata` for none and `--gps`).
- The sidebar's single keys (C, G, V, Q, M…) no longer act behind an open sheet.
- Text fields take longer lines where asked (a folder: 160 characters) and can sit quiet in a
  form, ringed only while typed in.

## [0.11.39] - 2026-12-13

Colour profiles: the camera's Adobe RGB read right by Match, a default export profile, and the
darkroom saying which spaces are at work. The darkroom keeps one screen mode, sRGB: the
author's monitor (Asus ProArt PA278QV) is an sRGB-gamut panel by its EDID, so a screen
switcher waits for a wide-gamut screen.

### Fixed
- **Match "Like the camera" read an Adobe RGB camera JPEG as sRGB.** A camera set to Adobe
  RGB marks its JPEG uncalibrated (EXIF ColorSpace 0xFFFF, InteropIndex R03) and its embedded
  preview carries no tag at all; Match decoded both with sRGB's curve and primaries, so the
  reference read duller than it was and Match under-saturated. The camera's space is now read
  from the RAW's EXIF (the JPEG beside it is made with the same setting) and the reference
  decoded with it (Adobe RGB: power 563/256, its primaries; `colour_match.Space`). A test
  measures one picture encoded both ways: alike when read right, ≥ 15 % duller when not.

### Added
- **The camera's colour space** read (`raw.Exif.color_space`), shown by `info` ("Colour space
  Adobe RGB (the camera's JPEG)"), in its JSON (`capture.color_space`) and by the darkroom.
- **Info tab, Colour**: the camera's JPEG space, Working (linear Rec. 2020), Screen (sRGB),
  Export (Settings), and a line saying the RAW itself has none.
- **Settings → Export colour profile**: sRGB (default), Display P3, Adobe RGB (1998),
  ProPhoto RGB, Rec. 2020 or CMYK; kept in `settings.zon` (**schema 4**, `.export_profile`).
  The export window (next) starts from it; `bayerz render` keeps sRGB unless `--profile` says
  otherwise, so scripts give the same files on every machine.
- **`render`: PNG in ProPhoto or Rec. 2020 is 16-bit unless `--depth` says otherwise**, and an
  8-bit file in those spaces (JPEG, or asked) gets a note: it may band smooth gradients.

## [0.11.38] - 2026-12-13

CMYK and profiles made of lookup tables: a picture for the print shop, in its own profile.

### Added
- **`render --profile cmyk`** (and `preview`, batches, the MCP `render` tool): CMYK TIFF (8 or
  16 bits, separated, ink set CMYK) and CMYK JPEG (Adobe's form: APP14 marker, transform 0,
  inverted samples, four components on luma's tables) for a **generic coated offset press**,
  Bayerz's own model (`core.press`): paper, solids and overprints at the aims ISO 12647-2 gives
  for coated paper (rounded public figures), dot gain 14 % (C, M, Y) and 17 % (K) at mid tone,
  Demichel's mix of the 16 overprints, black over a colour as reflectances multiplied above a
  surface floor. Its separation is solved by least squares (projected Levenberg-Marquardt):
  medium GCR (no black in light tones, more as a colour darkens, less as it grows colourful),
  **300 % total ink**; colours beyond it pressed toward its edge with hue and lightness kept.
  PNG refuses CMYK ("PNG holds no CMYK: write TIFF or JPEG").
- **Its profile, written by Bayerz** (`codec.icc.writePrinter`, "Bayerz Generic Coated
  (CMYK)"): ICC v4.4 output profile, Lab connection, lut16 tables A2B0/A2B1 (11⁴), B2A0 (33³),
  B2A1 (17³), A2B2/B2A2 shared with the perceptual ones, gamut tag, the paper as media white,
  MD5 ID, CC0; the perceptual tables on ICC v4's reference black. Made at each run (≈ 0.14 s,
  ReleaseFast) and then read back as any file is: the picture is what the profile says.
  ≈ 513 KB embedded in each file.
- **Profiles made of lookup tables read** (`codec.icc.readDevice`, untrusted bytes: fuzzed,
  allocation-failure tests): RGB or CMYK output profiles with lut8 (`mft1`), lut16 (`mft2`),
  lutAtoB (`mAB `) and lutBtoA (`mBA `) tables, XYZ or Lab connection (v2 legacy and v4
  encodings), curves as tables or parametric, matrices with offsets; B2A0 (else B2A1) and the
  way back of the same intent. A print shop's profile is used as `--profile FILE.icc` and
  embedded as it is. `core.lut` evaluates them (multilinear grids up to 4 inputs).
- **The device cube** (`kernels.cube`): the picture, formed by AgX in Rec. 2020 and sharpened,
  goes last through a 33³ cube built from the profile's perceptual table with **black point
  compensation** (the picture's black on v4's reference black, or on the darkest a v2 profile
  prints read back through it); trilinear, CPU and GPU (`gpu/cube`, GPU ≡ CPU ≤ 1e-5, ≈ 2.6e-6
  RMSE on a real render). RGB profiles of tables go the same way.
- Checked against lcms (ImageMagick): our profile reads in ImageMagick and exiftool (CMYK,
  output class, v4.4, perceptual); a Rec. 2020 render converted by lcms to CMYK with our
  profile and ours agree once printed (both back to sRGB: RMSE 0.04 % on a mountain hut,
  0.23 % on a dark sunset); their ink splits differ by 0.7-3 % RMSE (two interpolations,
  trilinear here, tetrahedral there). Copies of our profile rewritten by lcms as v2 (lut16)
  and v4 (lutAtoB/BtoA) read: the v2 one gives our picture to 2e-5, the v4 one what lcms itself
  makes of it.

### Changed
- `codec.Raster` has a `.cmyk` channel layout (the quantizers, CPU and GPU, take four lanes).
- `render` help, the MCP `profile` doc and the wiki name `cmyk` and the files of tables.

### For the 0.12.0 close
- Fuzz 1M the new target (`readDevice`); bench a CMYK render; the laptop round with
  `--profile cmyk` (the cube on the UHD 620).

## [0.11.37] - 2026-12-13

Metadata in exports: a written picture says what took it, as the RAW did.

### Added
- **The RAW's metadata in every render** (`render`, `preview`, batches, the MCP tools): make,
  model, body serial, owner (Artist, Copyright), lens (make, model, serial), date taken and its
  offset, exposure time, aperture, ISO, exposure bias, focal length (and 35 mm), program,
  metering, flash, white balance; **Software "Bayerz X.Y.Z"**, **Orientation 1** (the picture
  is written upright), ColorSpace sRGB or uncalibrated (other spaces), the picture's size.
  JPEG in an APP1 segment, PNG in an `eXIf` chunk, TIFF in its own directory with EXIF and GPS
  directories it points to. `codec.exif` writes them (little-endian, sorted, even offsets;
  texts at most 255 bytes, no NUL). Checked with `exiftool -validate`: JPEG and PNG "OK"
  (ComponentsConfiguration, YCbCrPositioning and FlashpixVersion written for that), TIFF
  only its old "Compression 8" note.
- **GPS left out unless `--gps`** (privacy: a shared photo tells where its author was);
  `--no-metadata` writes none of it, not even Bayerz's name. `--json` says `metadata` and
  `location`. MCP `render` takes `gps` and `no_metadata`.
- **GPS read from the RAW** (`raw.Exif.gps`: latitude/longitude as stored, altitude above or
  below sea level, UTC time and date; coordinates with a zero denominator or a wrong reference
  drop the whole) and shown by `info` ("Location 41.18962° N, 73.90039° W, 120.1 m") and its
  JSON (`location`); `info` also shows Artist and Copyright. `info --structure` names the GPS
  IFD's tags.
- The summary the helper writes is read for `render` by the same helper that decodes the
  file (`reading.decodeDescribed`; a batch asks its pool): ≈ +1 ms. A summary that cannot be
  read leaves only Bayerz's own fields. Reading it (`cli/metadata.zig`) is fuzzed and
  allocation-failure tested.
- **The sidecar names the Bayerz that wrote it** (`.written_by = "Bayerz 0.11.37"`, schema
  15; read as `Sidecar.written_by`, at most 64 characters). Older Bayerz refuse a schema 15
  file as "written by a newer Bayerz".

### Changed
- TIFF: X and Y resolution are two values instead of one shared (exiftool flagged the
  overlap); golden TIFF CRC updated. Golden renders are taken with `--no-metadata`, so a new
  version number does not change them.

### For the 0.12.0 close
- Fuzz 1M of the new targets (`metadata` summary reader, the GPS part of `raw.Exif` through
  the existing metadata targets).

## [0.11.36] - 2026-12-13

Output colour profiles: pictures written in the space chosen, with their profile.

### Added
- **`render --profile NAME|FILE`** (and `preview`, batches, the MCP `render` tool): the
  colour space the picture is written in, sRGB by default. Built in: `srgb`, `display-p3`,
  `adobe-rgb` (Adobe RGB (1998) compatible), `prophoto` (ROMM RGB), `rec2020`, from their
  public specifications. AgX's output transform ends in the chosen space (the formed picture's
  light through the space's matrix from Rec. 2020, clipped to it, then its curve), on the GPU
  and the CPU alike (GPU ≡ CPU within 2 steps at 16 bits; no measurable cost).
- **Bayerz's own ICC profiles** (`codec.icc.write`): ICC v4.4 display profiles, colorants
  adapted to D50 with Bradford (`chad` recorded), parametric curves, MD5 profile ID, fixed
  date (the same space gives the same bytes), "No copyright, use freely (CC0 1.0)". The
  colorants and curves pictures are encoded with are the profile's own rounded numbers.
  Checked with exiftool and ImageMagick (lcms): each space's TIFF converted back to sRGB
  matches the sRGB render to RMSE ≈ 1.2e-5.
- **A profile file read** (`codec.icc.read`, untrusted bytes: fuzzed, allocation-failure
  tests): RGB matrix/TRC profiles of version 2 or 4 (display, output or colour-space class),
  curves as tables, gammas or parametric (types 0-4); embedded as given, its description made
  a plain PNG-safe name. Refused with the reason: CMYK and grey, LUT-only RGB (or Lab PCS),
  input/abstract/link profiles.
- `core.profile` (spaces as colorants + curves, the built-in ones), `kernels.output` (the
  encoding as a table of 4096 samples over √light plus the matrix, read by AgX at binding 1 on
  the GPU; error 3e-6 for parametric curves, 6e-5 for table curves above 2⁻¹² of white).

### Changed
- TIFF and JPEG renders now embed the sRGB profile (≈ 556 bytes; pixels unchanged); PNG keeps
  its sRGB chunk. Golden CRCs of TIFF and JPEG updated. The result line and `--json` name the
  profile (`profile`).

### Not done (moved)
- Metadata in exports (EXIF, Software, GPS droppable) and the sidecar's writer version are now
  0.11.37; CMYK (a generic coated-paper profile) and LUT profiles 0.11.38; the export window
  0.11.39.

## [0.11.35] - 2026-12-13

Black and white: the photo's colours deciding its greys, finished as a print.

### Added
- **Black and white** module (`black_white`, Colour adjustment; masked, repeatable, off until
  added). One layer in two places: the **mix** turns the colours into grey on the scene's
  light, after the colour equalizers and before the colour gradings and AgX (a grading after
  it can tone the grey); the **finish** (contrast, fade, toning, grain) works on the formed
  picture after AgX, before sharpen, through the mask the mix read (a range on hue read after
  the mix would find only grey). GPU ≡ CPU (two kernels, `bw_mix` and `bw_finish`); ≈ +5 ms on
  the GPU at 20 MP.
- The mix: a **filter** (None = Rec. 2020 brightness, Yellow, Orange, Red, Green, Blue: R/G/B
  weights scaled to sum to one, so greys stay put), the **eight colours** (red, orange,
  yellow, green, aqua, blue, purple, magenta; ±2 EV each, read in Oklab, two neighbours
  blended by a raised cosine, greys spared below chroma 0.01, full from 0.09) and an advanced
  R/G/B **mix** on top of the filter.
- The finish: **Contrast** (±, an S-curve about the middle), **Fade** (blacks lifted, up to
  0.2), **Toning** (sepia, warm, selenium, cool; shadow and light tints, strength) and
  **Grain** (two octaves of value noise fixed to the photo's pixels, strongest in the
  midtones, size 0.5-4 px). The grain is its own kernel file (`kernels/grain.zig`), ready for a
  colour grain effect later.
- Darkroom (look **C** with filter row **F2**, picked by the author from PNGs): **Look** grid
  of this photo in each look (Classic, Dramatic, Soft matte, Vintage, Noir, High key,
  Infrared), developed small on the GPU by the developing lane (≈ 23 ms for the seven) and
  again when the rest of the edit changes; the last tile **Custom** once something moves.
  **Filter** row of flat squares in the app's hues (OkLCh 0.74/0.13, as the mask hue bar),
  name under each, ring on the chosen. Contrast, Fade, Grain. **Adjust on the photo**: press
  a colour, drag ↕: the two nearest of the eight colours move (a stop per 100 px, by how near
  each lies), one history entry per drag. **Advanced**: the eight colours as a strip of bars
  (drag, Shift fine, double click clears), toning, grain size, mix. History: "Look: Noir",
  "Colours", "Adjust on the photo".
- Mask parts of layers after an enabled black and white say that a colour range there finds
  no colour.
- Engine: `develop.Post.finish` and `Post.stage` (a post-AgX step that takes the mask a stage
  read); the shown mask of a black and white is its mix's.

### Not done
- **+ Save** (a look of one's own in the grid): the tile shows "+" with nothing changed and
  "Custom" after; saving one waits for module presets of one's own.

### To confirm live with the author
- The looks' values (guesses, to tune on their photos), the filter weights, the toning tints,
  the colours' chroma ramp, the grain's strength and size (weak at Fit by nature: it averages
  out below a screen pixel), the look grid's size, the note in later layers' Mask parts.

## [0.11.34] - 2026-12-12

Retouch: dust, a twig, a trail in the sky covered with the picture from nearby.

### Added
- **Retouch** module (`retouch`, Raw, DEVELOP row under Lens; off until a spot is added).
  Each spot is a **circle** or a closed **lasso** and a **source**, the same shape elsewhere.
  **Heal** (default) takes the source's texture and gives it the light and colour around the
  spot: the difference in stops on a ring just outside it is spread inside as a membrane
  (mean-value coordinates, each pixel on its own), so no edge shows and the grain is the
  source's. **Clone** copies the source as it is. Feather and opacity per spot. Spots run after
  the demosaic (and the purple-fringe pass), before the lens is corrected; positions are
  fractions of the camera's picture in the sensor's orientation, so dust lies at the same place
  on every photo of a shoot. GPU ≡ CPU (three dispatches per spot; ≈ +1 ms for three spots at
  20 MP); a part of the photo developed alone reads its spots' sources beyond it.
- **Source found automatically**: places around the spot (24 directions, 5 distances) scored
  by how well their own ring matches the spot's, the neighbourhood developed (at half size past
  1600 px), on the developing lane in the darkroom ("Finding a patch…"); none found: beside it,
  and the row says to drag it.
- Darkroom: **Q** (or the bar's retouch icon, or **Retouch on the photo** in the row): a click
  places a circle, a drag draws around something longer, a spot or its dashed source is
  dragged to move it, the wheel over a spot sizes it (the next circle takes that size),
  **Delete** takes the chosen one away, **Enter**/**Esc**/Done end. Every spot drawn with a
  solid outline, its source dashed and a line between them; the chosen one bolder. The row
  lists the spots (**Spot 1 · Circle · Heal**, a click chooses, × takes away) with the chosen
  one's Heal/Clone, Feather and Opacity; the strip over the photo holds the same. The look is
  the most legible of three drawn as PNGs (the author's ask: "the most accessible"): A's
  outlines with C's list. Each spot added, moved or changed is one history entry ("Spot 3").
- Edits: `Edit.Instance.spots`, `Edit.setSpot`/`setSpots`; history entry `.spot`; sidecar
  **schema 14**.
- CLI: `bayerz edit FILE retouch add SPOT | retouch remove N` (SPOT in words: `circle X Y R` or
  `path X Y [in DX DY] [out DX DY] …`, then `from DX DY`, `soft S`, `heal|clone`,
  `opacity O`; without `from` the source is found), `get` lists `retouch spot N = …` (and
  `"spots"` in JSON); MCP tools `edit_retouch_add`, `edit_retouch_remove`; `bayerz darkroom
  --tool retouch`.

### Not done
- The "Show dust" view (a high-pass view that makes specks stand out): left for a later patch
  rather than shown doing nothing.

### To confirm live with the author
- The whole flow on their dusty skies; no panning by drag while the tool is on; the effect
  shown once a drag ends; the default circle size (1 % of the longer side); the feather
  default (0.2 %); the fallback source when none is found.

## [0.11.33] - 2026-12-12

The Masks tab and the mask panel beside the sidebar.

### Added
- **Mask panel**: a layer's mask (shapes, ranges, picker, Start from, opacity, refinements)
  leaves the layer's body for a panel between the photo and the sidebar, in the shade of an
  open module's body (look picked by the author from PNGs). It pushes the photo aside; when
  that would leave the photo under 520 px (a narrow window) it lies over the photo's right
  side instead. Its head: whose mask it is ("Mask of Exposure · Sky"), the ↺ back to the
  start the layer was born with, × or **Esc** (once no shape or tool is being edited) to close
  it. The layer's body keeps its sliders and one line, **Mask · Sky · 2 layers** (*this
  layer's own*, *the whole photo*), which opens or closes the panel; the mask thumbnail in
  the layer's row does the same. A layer added with "+ Add an adjustment mask" opens with its
  panel. With one module open at a time the panel follows the layer opened, and closes on
  one without a mask.
- **Named masks changed in place**: when a layer's mask is a named mask alone (no ranges or
  refinements of its own), the panel changes the named mask itself: title its name, a line
  "Used by N layers: a change here changes them all", the opacity still the layer's; a drag
  is one history entry (`named_mask`). **Detach** gives the layer a copy of its own under the
  next free name (`sky_2`): the photo does not change (named masks are read on the input
  picture, a layer's own at its stage, so an inline copy would differ when ranges or feather
  are set: the author chose the named copy).
- **Masks tab** (Modules · Masks · History · Info; look B "accordion", picked by the author
  from PNGs): NAMED MASKS, each with its thumbnail (its own, read on the lane, when no layer
  is made of it alone), name and "N layers" / "not used"; unfolded: USED BY (a click goes to
  the layer), **Edit** (the layer opened with its panel; greyed for a mask no layer uses),
  **Rename** (typed in place; users follow), **Duplicate** (`NAME_2`, used by none), × delete
  (unused: at once; used: asks, then each layer keeps a copy of its own, the photo unchanged).
  IN ONE LAYER: the layers' own masks, greyed, a click opens the layer and its panel.
- Edits: `Edit.renameMask`, `Edit.detachMask`, `Edit.deleteMask`, `Edit.copyName`; history
  entries `.rename_mask`, `.delete_mask`, `.detach_mask` (sidecar **schema 13**).
- CLI: `bayerz edit FILE rename-mask NAME TO | delete-mask NAME | detach INSTANCE NAME` (and
  MCP tools `edit_rename_mask`, `edit_delete_mask`, `edit_detach_mask`); `bayerz darkroom
  --masks` (the Masks tab) and `--panel` (the first `--open` layer's panel open; `--shape`
  opens it too). `Esc` in the shortcut sheet.

### Changed
- The Start from dropdown shows mask names as words ("Iguana ok").
- The stack no longer holds a Mask part: the bug log's "Mask part sits low when DEVELOP is
  open" is gone with it.

### Decided alone, to confirm live with the author
- 520 px as the least room the photo keeps before the panel lies over it.
- The panel follows the layer put in focus; a click on the thumbnail or the Mask line toggles.
- Detach greyed while only one layer uses the mask; Edit greyed on an unused named mask
  (bug log); the picker on a named mask reads the layer's stage (bug log).
- Words: "Mask · Sky · 2 layers", "Own mask", "Used by this layer only."

## [0.11.32] - 2026-12-12

Fix: the darkroom froze while a path's feather was dragged on its strip.

### Fixed
- Holding the **Feather** slider on a path's strip over the photo froze the window (found by
  the author with a stylus, under gdb: the window's thread busy at 100 %). Held, the slider
  gives the pointer's own value at each frame, while the edit keeps the feather rounded: the
  two never met, so a change was asked at each frame, and each asked for one more frame; the
  window built frames one after the other without reading the mouse again, so the button let
  go never arrived. The strip now asks only when the rounded value changes, and a feather
  change asks for no frame of its own (the mask redrawn shows it). Test in
  `sidebar_test.zig` (fails on 0.11.31).

### Changed
- The window builds at most 16 frames before it reads its events again and shows what it
  drew: anything that asks for frames for ever leaves the window slow, not frozen.
- Roadmap: the Masks tab and the mask panel become 0.11.33, the rest moves by one.

## [0.11.31] - 2026-12-12

Fix: an edit could not be read again after a look or a preset on a layer with a named mask.

### Fixed
- A look or a Low/Medium/High preset applied to a layer whose mask uses a **named mask**
  saved a history entry holding the layer without that mask; on opening again the whole
  edit was refused ("its edit file cannot be read (no named mask of that name)") and the
  photo showed none of its work. Found by the author on `iguana_fedez.ORF`. The entry now
  carries the named masks its layers use, and entries already written are read against the
  edit they apply to: files saved by 0.11.30 and before open again as they were (nothing in
  them was lost, the darkroom never writes over a sidecar it cannot read).

### Changed
- The brush for drawn masks moves after 1.0 (author's choice: the path, lasso and pen,
  covers it): its greyed button leaves the mask's bar. Next: a Masks tab and the mask panel
  beside the sidebar.

## [0.11.30] - 2026-12-12

Room around the photo: shapes drawn and reached past its edges.

### Changed
- Guides (path, gradient, ellipse, graduated density, vignette, crop) and the other shapes'
  rings are drawn over the whole canvas, its margin included: a path leaving a photo that
  fills the height no longer stops at two grey bands. Side by side, they stay in the edit's
  half.
- **Zoom below Fit**: the wheel, a pinch or Ctrl+− go on past Fit down to a quarter of the
  fitting scale, the backdrop around the photo (developed at the size it takes, so it stays
  sharp). Coming from either side, the zoom stops on Fit once; Fit (Z, Ctrl+0, the bar's
  zoom) brings it back. Shrunk, the photo stays centred (no hand: nothing to pan).
- **Panning past the edges**: zoomed in, a drag moves the photo on until its edge reaches the
  viewport's centre, so a node beyond the edge can be brought to the middle. Along an axis
  the photo does not fill, it stays centred as before.

### Fixed
- Nodes and handles beyond the photo could not be seen or reached (author's test of 0.11.29).

## [0.11.29] - 2026-12-12

Drawn masks: the path, drawn freehand like a lasso or point by point like a pen.

### Added
- **+ Path** in a Mask part's SHAPES (or **P** while it is open, or the path on the bar
  under the photo) draws a closed path on the mask: full effect inside, fading out over its
  **Feather** (a slider on the strip over the photo, in percent of the photo's longer side;
  2 % to start). One tool, two ways (agreed with the author, who draws with a stylus):
  - **freehand**: the first press dragged draws a line (shown as it goes); let go, it becomes
    smooth nodes within 2.5 screen pixels of it (Ramer-Douglas-Peucker, closed; tolerance
    raised until it fits in 64 nodes), corners kept where it turns by more than 75°;
  - **pen**: a click places a corner, a press dragged places a smooth node and pulls its
    handles (opposite and as long; Alt: the one pulled alone); a press on the first node, a
    double click, **Close** or Enter closes it (three nodes at least); Backspace takes the
    last node back, Esc or **Cancel** gives it up. A line runs from the last node to the
    pointer meanwhile. Nothing enters the mask (nor the history) until it is closed.
- Once closed: drag inside it or on its line to move it all, a node to move it, the picked
  node's handles to shape its curves (the other turns with it, as long as it was; Alt: alone).
  A double click on a node makes it smooth or a corner; on the line, puts a node there with
  the curve unchanged (de Casteljau). Delete takes the picked node out (three stay), else the
  shape. Each drag, double click or feather change is one history entry; the mask shows in
  yellow while dragged. Paths follow a crop or a turn (each node and handle mapped).
- Engine: a mask part `path` (`pipe.mask.Path`: up to 256 nodes, each a point and its two
  handles as offsets; feather 0-1 of the longer side). Flattened into straight segments in the
  plan (4-32 per curve, by its handles' length; 1 when straight); a pixel is inside when the
  winding number is not 0 (any loop of a lasso that crosses itself is inside), else it fades
  by its distance to the line over the feather. One function for the CPU and the GPU
  (`kernels.mask.pathWeight`); the GPU reads every path's segments from one host buffer bound
  to `mask_part` (a fourth buffer); a box around the path skips the rest of the photo.
  GPU ≡ CPU (5e-4, three orientations, whole/part/smaller views, a named mask and stages).
  Cost at 20 MP (one masked exposure, 64-node lasso against an ellipse): +11 ms GPU, +140 ms
  CPU (the CPU reads per row only the segments that row's feather reaches; 1.1 s before).
- Sidecars: `.path = .{ .feather = F, .nodes = .{ .{ .at = .{ X, Y }, .in = ..., .out = ... }, ... } }`
  (a corner writes only `.at`); **schema 12** (0.11.28 says "written by a newer Bayerz").
- Command line: `add path X Y [in DX DY] [out DX DY] X Y ... [soft S]` in `edit … mask` and
  `get`; refused with a reason: fewer than three points, points on one line, a handle or a
  point beyond ±4, soft outside 0-1.

### Fixed
- **Ctrl+C** in the darkroom could leave it running (seen with the frozen window of 0.11.28):
  the signal handler called `exit()`, whose handlers (the GPU driver's threads joined, stdio's
  locks) may wait on what the signal interrupted. It now calls `_exit(130)`.

### Changed
- `mask_words.Parsed.deinit` (a path's nodes are owned); `Edit.freeOwned`; `kernels.mask.Drawn`
  has a `kind` (gradient, ellipse, path) instead of `ellipse: bool`; the canvas guide has a
  `.path` (`cv.PathGuide`, 64 nodes), parts `node`, `handle_in`, `handle_out`, `draw`; new
  `ui/path.zig` (fit, split, smooth/corner, nearest, inside).

### Decided alone (to confirm live with the author)
- The first press dragged is freehand; a pen path therefore starts with a click (its first
  node a corner: a double click on it makes it smooth). Fit tolerance 2.5 screen pixels,
  corners past 75°, 64 nodes in the panel (256 from the command line: such a path shows the
  "mask made elsewhere" note).
- Alt breaks a handle (as Illustrator). Some desktops take Alt+drag to move windows: to check
  on the author's.
- Feather on the strip (0-20 %, the engine takes up to 100 %), no dashed feather outline on the
  photo (buglog); nodes as small squares, the picked one filled, its handles as dots.
- While drawing, a press anywhere places a node: the photo cannot be panned by dragging
  meanwhile (the wheel still zooms).

### To cover at the minor's close
- Bench: a masked exposure with a path (GPU and CPU, 20 MP); fuzz: `mask words` (a path seed
  added) and the sidecar reader; corpus unchanged.

## [0.11.28] - 2026-12-12

Fix from the author's test of 0.11.27: clicks on the tool strips and the bar shown at once.

### Fixed
- **Done** on a strip over the photo (graduated density, vignette, a mask's shape, crop)
  seemed to need two clicks, and a layer or shape asked from the bar under the photo showed
  late. The first click had worked: the frame was drawn before the sidebar took the ask, and
  no next frame was asked for, so the window waited for another event (a click, the mouse
  moved, a develop finished). Keys asked for one, which is why G, V, E and Esc were at once.
  `Sidebar.apply` now asks for the next frame whenever it takes a tool or shape ask, so every
  button that asks one (strips, bar, sidebar) is covered. The crop's Done, which looked right
  only because the new view's develop drew a frame, now shows at once too. Test in
  `sidebar_test.zig` (Done on a tool's and a shape's strip, a bar ask in one frame; fails on
  0.11.27).

### Changed
- `Sidebar.apply` takes the `Ui`.

## [0.11.27] - 2026-12-12

Drawn masks: gradients and ellipses drawn on the photo, in the Mask part and on the bar.

### Added
- The Mask part of an adjustment has **SHAPES** (where on the photo) above **RANGE** (which
  tones): **+ Gradient** / **+ Ellipse** (or G / E while the Mask part is open) draw one, each
  row says whether it adds to the shapes above it or subtracts from them, × or Delete takes it
  out. The mask is the shapes, then the tones met with them (a gradient ∩ a lightness range:
  the bright sky darkened, the mountain left alone). 8 shapes at most per mask.
- While a Mask part is open the bar under the photo is the mask's: "Mask · NAME", the gradient
  and the ellipse, the brush and the path greyed (coming), + Add / − Subtract for the shape
  edited and the next ones drawn (the camera caption leaves room for them).
- On the photo: a gradient is a line (centre/line moves, round handle turns, Shift 15°, dashed
  edges set the fade); an ellipse is an oval (centre moves, a square handle per half axis
  stretches it, the ring beyond the outer curve turns it, the solid curve resizes, dashed
  curves set the fade). The other shapes of the mask show as rings: a press on one edits it.
  The mask shows in yellow while a shape is dragged; each drag is one history entry (a press
  without a move makes none). A strip over the photo names the shape, says how to drag it,
  and Done (or Enter/Esc) puts it away.
- Shapes lie on the whole photo: on a cropped or turned photo their guides are mapped through
  the crop (`ovalBetween`, as lines were), checked live on a 10° crop.
- `darkroom --open INSTANCE --shape N` opens shape N of that instance's mask on the photo.
- Canvas: ovals take an angle and `shaped` handles (`stretch_u/v`, `turn`), pins (`pins`,
  `pin_pressed`); `cv.Tool.enabled`, `cv.BarMode` (a label and a choice on the bar).

### Changed
- The panel now reads masks whose shapes come first (any order of add/subtract) followed by
  the named mask and the ranges; the engine was already able (0.5.10), nothing in the
  pipeline changed. Older masks read as before (bit-identical components); a mask with shapes
  after the tones (CLI-made) shows the note, reworded.
- G with a Mask part open (not on a graduated density or vignette layer, which keep their
  tool) draws a gradient on the mask instead of taking up the graduated density.

### Decided alone (to confirm live with the author)
- Keys G / E / Delete in mask mode; new shapes already placed (gradient from the middle up to
  15 % from the top, ellipse centred, radii 0.3 × 0.2 of the longer side, fade 0.5).
- The ellipse's solid curve is where the effect is half done (as the vignette's), dashed
  curves full / none; the fade never drops under 0.02 by a drag (else the edge could not be
  told from the curve), a gradient's band never under 0.002.
- Brush and path tools shown greyed with a "coming" tooltip rather than hidden.
- Graduated density and vignette layers keep G/V and their bar; their masks still take shapes
  from the Mask part's buttons.
- No feather slider for the ellipse in the strip (the dashed curves do it).

### To cover at the minor's close
- Nothing new for bench/corpus/fuzz (no kernel or parser changed).

## [0.11.26] - 2026-12-11

Crop fixes, from the author's live test of 0.11.25.

### Fixed
- The darkroom closed when the Crop row's eye showed a crop again after hiding it ("cannot
  develop (OutOfBounds)", on stderr only): the developing lane chose its views from the
  canvas's size before the frame that resizes it, so the whole photo's region was asked of the
  cropped picture. The canvas now takes the shown size before the views are chosen. Undo/redo
  or a slider changing the crop's size could do the same. Checked live on the author's edit
  with `darkroom --drag 100 --drag-sweep crop.width=100..50` (also `50..100`, `crop.x`,
  `crop.angle`): exit 1 before, clean after; before/after on a cropped photo shown.
- The crop tool's grid (thirds or golden) shows as soon as the tool is on, faint, brighter
  while a side or a corner is held.
- The pointer's shape follows a guide's parts on hover (crop sides/corners/inside, graduated
  line, vignette oval): the canvas makes frames on pointer motion while a guide is shown.
- `darkroom --drag` ends when the change leaves the photo fitted (a crop of another shape)
  instead of waiting for a sharp view.

### Left open
- Any develop error other than memory still closes the window (`App.service` returns 1)
  with a log line only: to discuss with the author (drop the view and show a notice?).
- No App-level test harness (it needs a window): the eye crash is covered by the live sweep
  above, not by a unit test.

### To cover at the minor's close
- Nothing new: 0.11.25's list stands.

## [0.11.25] - 2026-12-11

Crop and straighten: the photo cut to a rectangle and turned level, on the lens's resampling
step.

### Added
- **Crop** (module `crop`, Base, once, no masks, on): `angle` (−45° to 45°, + turns the
  picture clockwise), `aspect` (free, original, square, four_five, three_two, four_three,
  sixteen_nine: the long side over the short, the way round kept from the box) and, advanced,
  `x`, `y`, `width`, `height` (the kept rectangle's centre and sides in percent of the upright
  picture; turned, sides along the turned picture). Unturned, a crop develops the same pixels
  as the whole photo, to the bit. Turned, it is sampled in the same step that undoes the lens
  and scales to the view (`kernels/crop.zig` geometry; the lens kernel's push now carries a
  full affine map and an "outside is dark" flag), so the photo is still resampled once; a
  turned crop is always kept inside the picture with a pixel to spare. GPU ≡ CPU (pipeline
  test: two orientations, with and without a lens, whole, parts, smaller, the whole turned;
  `spirv-val` clean, no validation error).
- Cost: nothing measurable beyond the lens step (4-5 ms GPU on 20 MP); a crop makes less to
  develop (a 70 % × 70 % crop: 750 → 550 ms for a GPU `render`, ReleaseFast).
- **Crop row** in DEVELOP (Base, its own icon): the kept size in pixels, Shape menu, Flip,
  Angle slider, "Crop on the photo" (**C**) and "Straighten" (**R**) buttons, the sides in
  Advanced. The summary says the shape and the angle.
- **Crop tool** (bar under the photo, C): the photo shown whole and turned, dark outside it,
  the kept part as an upright box over it with the rest dimmed: drag a side or a corner (the
  shape kept unless Free), inside to move it; thirds or golden grid while dragging; a strip
  with Shape, Flip, Angle, the grid, "Whole photo" and Done (Enter or Esc). Each drag is one
  history entry, "Crop changed".
- **Straighten tool** (R): draw a line along the horizon (or an upright edge): let go and the
  photo turns so it is level (or plumb), the crop as large as its shape allows; then back to
  the crop tool. History "Straightened".
- Changing the angle refits the crop inside the turned picture; a crop that was the largest
  of its shape stays the largest. A new shape keeps the centre and fills what it can.
- Masks, graduated lines, the vignette's oval and the pickers stay relative to the whole
  (unturned) photo: cropping never moves them. The vignette is centred on the crop (a
  post-crop vignette). On the canvas, the guides and the picks are shown where they fall on the
  cropped photo.
- AgX's auto range reads only the kept part. Before/after and `compare` show both sides with
  the current crop. Match measures the whole photo.
- `render`: `--region` is of the cropped picture; `get`/`edit`/`modules` know `crop.*`.
- `darkroom --tool crop|straighten` takes up the tool on each photo opened (for PNG checks).
- `Document.setParams` adds a module's own instance when the edit has none.
- Wiki page `modules/crop.md`.

### Decided alone, to confirm with the author
- While the tool is on, the photo is shown whole and turned with the box upright on it
  (Lightroom's way), not the box turned over an upright photo; no turning by dragging outside
  the box (the Angle slider and R do it).
- The angle slider in steps of 0.1° (fine with Shift); R rounds to 0.01°.
- Shapes offered: Free, Original, 1:1, 4:5, 3:2, 4:3, 16:9, and Flip for the other way round.
- The vignette follows the crop; masks and graduated lines do not.
- Before/after uses the current crop for both sides; Match measures the whole photo.
- The Crop row sits in DEVELOP between White balance and Lens (Base category).

### To cover at the minor's close
- Bench a turned crop on the CPU and the laptop's GPU; the corpus with a crop set.

## [0.11.24] - 2026-12-11

Lens corrections read from the RAW: the distortion and the darker corners undone as the
camera's own JPEG undoes them.

### Added
- **Lens** (module `lens`, Raw, once, no masks, on by default, older edits too): `distortion`
  and `vignetting` switches. Runs after the demosaic, as the base's last resampling (one
  resample for the view's size and the warp together): Catmull-Rom kept within its nearest four
  at full size, a mean of n × n points when smaller. GPU kernel `lens` (one pass); GPU ≡ CPU
  (pipeline tests whole, a part, half size; off gives the picture as before; `spirv-val` clean,
  no validation error). On a 20 MP OM-1 photo (ReleaseFast): **4.4 ms on the RX 6650 XT**,
  ≈ +0.18 s on the CPU; GPU and CPU renders of `_C110007` differ by 4e-7 on average.
- **Olympus / OM System maker note**: ImageProcessing `0x150a` read as the distortion
  (k1, k2, k3, scale: a point at radius r of the corrected picture, in half-diagonals of the
  crop from its centre, lies at s·r·(1 + k1(sr)² + k2(sr)⁴ + k3(sr)⁶) in the recorded one),
  checked against the camera's JPEGs at 17 mm and 61 mm (residual under 0.5 px); `0x1510` only
  when `0x150a` is missing. `0x0801`, 16 falloff gains (8192 = 1) at r = i / 15; dropped when
  CameraSettings `0x050c` (shading compensation) says the camera undid it. Values out of range
  are dropped. `SensorImage.Lens`, carried by the decoder's protocol (gains as u16).
- The corrected picture is cut as the camera cuts it: zoomed only as far as needed so no
  empty edge shows (the camera's own scale usually already does it).
- Views and parts develop as much more of the sensor as the warp reads (`View.resolve`), so a
  zoomed part is the same as in the whole picture.
- **White balance picker** (darkroom and `edit pick-white`): the area is of the corrected
  picture, read where the lens put it.
- **Lens** row in DEVELOP (Raw category, its own icon): the two switches and a line saying
  what the file records (both, one, or nothing: then nothing changes).
- `analyze`: `distortion:` (barrel or pincushion, how far the corners move) and `falloff:`
  (how many EV the corners are raised); JSON `lens`.
- Wiki page `modules/lens.md`.

### Decided alone, to confirm with the author
- The module is `lens`, in the Raw category, its own row in DEVELOP (not in Sensor).
- The vignetting's radius axis (half-diagonal of the crop) is inferred from the curve's shape:
  a flat-field shot is owed to confirm it (buglog).
- Both corrections on by default for every edit, older ones too.

### To cover at the minor's close
- Bench the `render` with and without the lens; the laptop round (the lens on the UHD 620).
- Corpus: every ORF reads its lens or nothing, no error.

## [0.11.23] - 2026-12-11

The bar's second tool: a vignette, its oval placed and sized on the photo.

### Added
- **Vignette** (module `vignette`, Effects, repeatable, masked, off until added). The light
  outside an oval lowered (or raised) by `amount` stops (−4 to 4, −1 by default), eased (a
  smoothstep) from an inner oval to an outer one; colours kept (R, G, B times 2^(amount ·
  share)). On the scene's light after the exposures and graduated densities, before local
  contrast and the colour modules, so AgX lays out the range it opens or closes. The oval: a
  superellipse (|u|^p + |v|^p = 1) over half axes that are the frame's (an oval touching its
  four sides) at `roundness` 0, drawn towards a circle of the same area up to 100, the power
  going from 2 to 8 (a rounded rectangle) down to −100. `size` (0-100 %, 50) puts the oval
  where it is half done, from 0.2 to 1.3 of the frame's oval (0.75 at 50); `feather`
  (0-100 %, 50) the ramp around it, up to 1.6 wide (0.8 at 50). `x`, `y` its centre (% of
  the upright photo, −50 to 150), advanced. Placed on the whole photo through the masks'
  place (zoomed views and previews show it at the same spot). GPU kernel `vignette` (one
  pass); GPU ≡ CPU (pipeline test whole, a part and a third, masked, round and squared;
  `spirv-val` clean, no validation error). On a 20 MP OM-1 photo (ReleaseFast): **≈ +1-3 ms
  on the RX 6650 XT**, within the noise on the CPU.
- **V** in the bar under the photo (after G; its tooltip names V): on the layer last added, or
  a new one on the whole photo ("Layer"), opened; V again, Done, Enter or Esc put it away;
  **Shift+V** (or Shift and the button) another. G while the vignette's tool is on switches
  to the graduated density's, and back.
- **On-photo oval**: a filled handle at the centre moves it; the oval itself (solid) sets the
  size, the inner and outer ovals (dashed) the feather; each drag one history entry ("Oval
  moved"). The canvas's guide is now a line or an oval (`Guide.line`, `Guide.oval`; part
  `size`). The strip: the layer's name, Amount and Roundness, Done.
- Shortcuts sheet and wiki: V, Shift+V. Wiki page `modules/vignette.md`.

### Changed
- Tests that named `vignette` as an unknown module now name `watermark`.

### Decided alone, to confirm with the author
- Amount from −4 to +4 EV, −1 by default; size 50 % and feather 50 % (half done at 0.75 of the
  frame's oval, from 0.35 to 1.15): a gentle vignette that reaches the corners fully.
- Roundness 100 is a circle of the oval's area (it spills over the short sides); −100 a
  rounded rectangle (power 8).
- The strip shows Amount and Roundness (size and feather are set on the photo); the oval has
  no angle.
- The oval is measured on the whole photo; once crop exists it should follow the cropped frame
  (buglog).
- Its icon: a frame with filled corners around an oval.

## [0.11.22] - 2026-12-11

The bar under the photo gets its first tool: graduated density, placed and turned on the photo.

### Added
- **Graduated density** (module `graduated_density`, a new **Effects** category, teal;
  repeatable, masked, off until added). One side of a line is darkened (or lightened) by
  `density` stops (−6 to 6, −1 by default), eased across a band (a smoothstep) whose width is
  set by `hardness` (0-100 %, 50: the band is (1 − hardness) × 0.6 of the longer side, 30 %).
  The line: `x`, `y` (its centre, % of the upright photo, −50 to 150) and `angle` (degrees
  clockwise from level; at 0 the dense side is above), advanced in the sidebar. On the
  scene's light after the exposures, before local contrast and the colour modules, so AgX
  lays out the range it opens or closes; colours kept (R, G, B times 2^(density · share)).
  The band is placed on the whole photo through the masks' place (zoomed views and previews
  show it at the same spot). GPU kernel `graduated` (one pass, the masks' gradient); GPU ≡
  CPU (pipeline test whole, a part and a third, masked; `spirv-val` clean, no validation
  error). On a 20 MP OM-1 photo (ReleaseFast): **+4-5 ms on the RX 6650 XT** ("input colour
  to AgX" 55.7-56.0 → 59.7-61.6 ms); on the CPU within the run-to-run noise (≈ +30 ms).
- **Tools in the bar under the photo**: after the zoom, the graduated density button (lit
  while the tool is on; its tooltip names G). **G** turns the tool on: on the layer last
  added, or a new one on the whole photo ("Layer", opened in the stack); G again, **Done**,
  Enter or Esc put it away (the layer stays). **Shift+G** (or Shift and the button) adds
  another. Opening a graduated density in the stack also shows its guide.
- **On-photo guide**: the line (solid, a filled handle at its centre), the band's two edges
  (dashed), a round handle along the line at 30 % of the view's shorter side. Dragging the
  line or the centre moves it, the round handle turns it (**Shift**: steps of 15°), an edge
  sets the band (the hardness). Each drag is shown as it goes and recorded once let go as
  **one history entry** ("Line moved"); elsewhere a drag still pans. The canvas maps photo ↔
  screen (`pictureAt`, `viewportAt`) and takes the drags (`Guide`, `GuideDrag`) for the
  tools to come.
- **Contextual strip**: while the tool is on, a strip floats over the bottom of the photo:
  the layer's name, Density and Hardness, Done.
- Shortcuts sheet (`?`) and wiki: G, Shift+G. Wiki page `modules/graduated-density.md`.

### Decided alone, to confirm with the author
- Density from −6 to +6 EV (positive lightens), −1 by default; hardness 50 % = a band of
  30 % of the longer side.
- A new layer from the tool is called "Layer" (like "+ Add"'s Whole photo), starts on the
  whole photo; its mask narrows it as any layer's.
- The line's position and angle are advanced sliders in the sidebar (the photo is where
  they are set).
- A drag away from the guide pans (zoomed) and does nothing when fitted: no "drag to draw a
  new line" yet.
- Effects category in teal; the tool's icon a frame filled at the top.

## [0.11.21] - 2026-12-11

Chromatic aberration: the lateral one read from the photo and undone on the raw, purple
fringes greyed; both in the Sensor row.

### Added
- **Chromatic aberration** (module `chromatic_aberration`, Raw, once, on by default, no
  mask). Two parts:
  - **Lateral** (`lateral`, on by default): the lens's red and blue pictures, a little larger
    or smaller than the green, moved back over it on the raw mosaic, after the highlights and
    before the denoise and the demosaic. The shift is **read from the photo**: 140 tiles
    (128 sites, edge to edge) of the raw; in each with detail, red (then blue) is aligned to
    the green interpolated along edges by least squares on the green's gradient, the tile's
    colour allowed (red ≈ k · green moved + c, correlation ≥ 0.7, sites near clipping left
    out); one model of the frame is fitted to every tile's normal equations (translation plus
    a radial term in r, r³, r⁵ from the picture's centre, a small ridge), six rounds, tiles
    that disagree weighed down (Cauchy, 0.35 site). Fewer than 10 tiles agreeing, a shift
    under 0.1 site everywhere or over 6 sites: nothing done. The correction gives each red
    and blue site the green at the shifted place (bilinear) plus the colour's difference
    from green there (bilinear between its own sites); green sites are never touched.
    Measured on the author's new `_C1100*` series (OM-1, M.17 mm f/1.8 and 12-100 mm): the
    17 mm reads alike on every photo (red ≈ +1.9 a, blue ≈ −1.6 a; up to ~2 px at the
    edges), the cyan and red fringes of fir branches against the clouds near the right edge
    go (`_C110013`).
  - **Purple fringe** (`fringe`, Off / **Low** / High): after the demosaic and its false
    colours, a pixel is greyed (its luminance kept) by how purple it is (hue between violet
    and magenta against green, blue at 0°: Low 0-74° ± 18° fade, High −8-88°), how colourful
    (from 0.05) and the contrast around it (log luminance max − min within 3 pixels; Low from
    2 to 3.5 stops, High within 4 pixels from 1.2 to 2.5, strength 0.8 / 1). Superpixel
    previews too (half the radius). On `_C110011` (f/2.8, fir and beech branches before the
    snow) the magenta branches turn neutral.
- `bayerz analyze` prints the lens's shift ("lens: red and blue shifted by 1.88 px at most,
  read from 20 of 20 tiles"; JSON `chromatic_aberration`: tiles, kept, largest, red, blue).
- GPU kernels `chromatic` (green, then shift; into the demosaic's first two planes, copied
  back) and `fringe` (luminance into a free plane, then fix in place); the estimate runs on
  the CPU once per photo (~21 ms on 20 MP) and is kept with the pipeline. On `_C110013`
  (20 MP, ReleaseFast): **+2.3 ms (lateral), +4.5 ms (fringe Low), +8.5 ms (High) on the RX
  6650 XT; about +170 ms on the CPU at the defaults**, the estimate included. GPU ≡ CPU (kernel
  tests at an offset and at the borders, pipeline test of the fringe at every level, whole,
  a part and half size; on `_C110011`/`_C110013` crops no pixel differs by 1 %).

### Changed
- **Sensor** gains two lines between Highlights and False colours: **Chromatic aberration**
  (colour edges to the corners, a switch) and **Purple fringe** (purple rims on dark edges,
  Off / Low / High). ↺ puts them back too. The engine keeps the module apart
  (`chromatic_aberration.lateral`, `.fringe`, `.enabled` = both off).
- `get` lists `chromatic_aberration.lateral = true` and `.fringe = low`; `modules` documents
  the module. The base's margin grows by 14 sites (the shift's reach and the fringe's), and
  a kept base is keyed by both settings. Golden renders changed with the new defaults.

### Decided alone, to confirm with the author
- **Both on by default, for older edits too** (no schema change): a photo already edited is
  corrected at its next develop.
- Purple fringe **Low** by default and purple only: the teal / green rims of the other side
  of focus (seen on `_C110011`'s branches) are left, as greying them would take foliage and
  sky edges with them (buglog).
- No manual red / blue sliders, no lens profiles (the ORF's own correction data not read).
- The lateral part's switch and the fringe's segmented control: turning either on from an
  edit whose module was switched off as a whole (command line) leaves the other off.

## [0.11.20] - 2026-12-11

Demosaic: false colours taken out; the sensor's repairs in one Sensor row.

### Added
- **False colours** on the demosaic (key `demosaic.false_colour`, Off / Low / High, **Low by
  default**): the red and blue dots the demosaic leaves on detail finer than the colour mosaic
  (buglog "Colour speckles on fine detail", `_6140057` Val Tignaga: snow against rock). After
  the RCD, in the camera's linear light, the colour differences red − green and blue − green
  are replaced by their median over 3 × 3 pixels (Paeth's 19-exchange network); green, which
  holds the detail, is kept, so sharpness does not change. Low runs one pass, High three. At
  the picture's edges the edge pixel stands for the missing neighbours. Superpixel previews
  (half size or less) have none and skip it.
- GPU kernel `false_colour` (two modes a pass: differences into the demosaic's free planes,
  then medians back), GPU ≡ CPU (kernel test with dots at the borders; pipeline test at every
  level, whole, a part, a smaller view; the kept base is keyed by the level). On the 20 MP
  `_6140057.ORF`, release build: **+5 ms (Low) / +16 ms (High) on the RX 6650 XT, +90 ms /
  +240 ms on the CPU**. `spirv-val` and the validation layer clean.

### Changed
- **Sensor**: one row at the bottom of DEVELOP gathers **Hot pixels**, **Highlights** and the
  demosaic, look B of the mockups (picked by the author). Open, compact lines, each a name
  over a dim hint with its control at the right: Hot pixels (stuck bright dots, a switch),
  Highlights (clipped light: Reconstruct / Clip / Off), False colours (dots on fine detail:
  Off / Low / High), Demosaic (how colour is filled in: RCD, shown only); Advanced holds the
  hot pixels' threshold; ↺ puts all three back. The row's value reads "Reconstruct · Low".
  The engine is unchanged: three modules, three keys in the sidecar, the history and the
  command line. `--open highlights`, `--open hot_pixels`, `--open demosaic` and AgX's
  "Highlight reconstruction →" open Sensor.
- The demosaic now has a parameter: `get` lists `demosaic.false_colour = low`, `modules`
  documents it. The golden renders changed with the new default (with `false_colour=off`
  they are the bytes of 0.11.19, checked).

### Decided alone, to confirm with the author
- **Low on by default, for older edits too**: a photo already edited gets the dots taken out
  at its next develop (no schema change; an edit can set Off).
- Highlights' Off is a choice of its menu (it was the eye); the Sensor row has no eye (its
  parts switch inside; the demosaic cannot be off).
- High as three passes (judged on the `_6140057` crop only, two not tried); the cost of the median: a colour
  detail one pixel thin (a red thread) fades as a dot would, and by an edge between two
  colours with a gradient along it the colour may take a neighbour row's, one step a pass.

## [0.11.19] - 2026-12-10

Local contrast: one Look menu in place of presets and looks.

### Changed
- **Local contrast** drops its Low / Medium / High presets (the author: presets and looks
  side by side were redundant). One **Look** menu holds four strengths, **Subtle**,
  **Natural** (the defaults, what a new one starts at), **Strong** and the new **Dramatic**
  (fine 70, medium 90, coarse 75, shadows 90, highlights 50, edge threshold 2 EV: no halo on
  `bivacco_camposecco`'s roof against the sky), then Texture, Clarity, Landscape, Soft skin,
  Architecture. Moving a slider shows **Custom** in the menu and in the layer's row.

## [0.11.18] - 2026-12-10

Local contrast: texture and depth at three sizes, without halos.

### Added
- **Local contrast**, a new adjustment (Detail category; "+ Add an adjustment mask → Local
  contrast"; key `local_contrast`; masked, repeatable). Three sliders by the size of the
  detail, of the whole photo: **Fine · texture** (a few pixels), **Medium** (tens),
  **Coarse · clarity** (hundreds), −100 to +100 % (+100 twice the detail, −100 smoothed
  away); **Shadows** and **Highlights**, how much it acts there; advanced **Edge threshold**
  (0.5-4 EV, 1.5): steps of light larger than it are edges, kept as they are. Look A of the
  mockups, picked by the author.
- **Presets** Low / Medium / High (segmented, as Denoise and Sharpen; Medium the defaults)
  and a **Look** menu under them: Texture, Clarity, Landscape, Soft skin, Architecture. One
  history entry each ("Look: Clarity"); the row's value says the preset, the look, or Custom.
- How: a fast local Laplacian filter (Aubry et al. 2014, after Paris et al. 2011) on the
  brightness in stops (log2 of the Rec. 2020 luminance against a mid grey), remapped by
  t·(1 − (t/T)²)² around brightnesses a third of the threshold apart (−12 to +6 stops),
  taken apart in a binomial pyramid; each level's gain blends the three bands (centred on
  levels 2, 4 and 6 of the whole photo's pyramid, cos² crossings), shifted by the view's
  scale, so the fitted view shows the same detail as the zoom; Shadows/Highlights weigh it by
  the level's local brightness. The light is scaled by the result (at most ±4 stops): the
  colours stay. In the scene, after the exposures and before the colour equalizer and
  colour grading (their zones read the light it leaves).
- GPU kernel `local_contrast` (one pass per pyramid level and brightness round), GPU ≡ CPU
  (test on the whole, a part, a smaller view, a masked instance). On a 20 MP OM-1 photo
  (`bivacco_camposecco`, release build): **+90 ms on the RX 6650 XT, +0.8 s on the CPU**
  (the CPU leaves out the rounds no pixel is near); ~6 ms at the darkroom's fitted size.
  The grid's step (a third of the threshold) against one of a tenth: ΔE2000 mean 0.10, 95th
  percentile 0.30, against an effect of 1.10 at +100 on all three.

### Decided alone, to confirm with the author
- The sliders' labels "Fine · texture", "Medium", "Coarse · clarity" (the mockup's dim
  sub-labels as one label); sizes centred on detail of ~4, ~16, ~64 pixels of the full photo.
- ±100 % as the range (+100 doubles the detail at the band's centre; a 48-pixel ripple grows
  ×1.4 with Medium alone at +100). The values of the presets and looks, chosen on
  `bivacco_camposecco` at fitted size and 100 %: to tune with the author's photos.
- The tone weights: shadows below 2-5 stops under the grey, highlights above 0.5-2.5 stops
  over it, the midtones always 100 %.
- A zoomed view (a part) is developed alone: at its border the coarse band sees less of the
  photo, and the pyramid's grid moves with the part (crop against the whole at +100 on all
  three: ΔE2000 mean 0.35, 95th percentile 0.97). Recorded in the buglog.

## [0.11.17] - 2026-12-10

Match: a colour grading measured from the camera's JPEG or another photo.

### Added
- **Match ▾** beside Colour grading's Look menu (placement B + D, agreed with the author):
  **Like the camera** first (the camera's JPEG of the same name beside the RAW, else the
  largest JPEG inside the RAW when its longer side is 1024 pixels or more; greyed with a
  tooltip saying why when there is neither), then the other photos open that have been shown
  (their picture as edited). For each zone the tint (mean a, b per unit of lightness) and the
  colourfulness (mean distance from it) are measured in Oklab and filled into the zone's
  Hue, Strength and Saturation; brilliance, vibrance and the zone edges are kept (colour only,
  the author's choice). One history entry, "Match: the camera" / "Match: another photo"
  (`match_camera`, `match_photo`).
- After a match, "Measured from the camera" (or "from another photo") under the look, and an
  **Amount** (0-100 %, scales the zones' strengths and saturations together). New parameters
  `match` (none, camera, photo) and `amount`; older sidecars read as none and 100 %.
- **+ Add an adjustment mask → Colour grading · Like the camera**: a grading over the whole
  photo, matched at once.
- How: on the developing lane, the photo is developed at 400 pixels without the grading
  (its mask set aside: fitted for where it acts), measured, a first guess made, then developed
  three times with the guess, measured again and corrected; the closest is kept. Near-black
  and near-white pixels are left out; for the camera's JPEG (one scene, other tones) the
  zones are paired by rank. On `_A220004` (OM-1, JPEG beside it) the measured distance goes
  from 0.022 to 0.002; from its embedded preview 0.021 to 0.003. 0.13 s from the preview and
  0.30 s from a 13 MB JPEG on the RX 6650 XT, 0.49 s on the CPU (release build).
- **A baseline JPEG reader at an eighth** (`raw.jpeg_small`): each 8 × 8 block's mean from
  its DC coefficient, the rest Huffman-decoded only to be skipped; grey, YCbCr or Adobe RGB,
  sampling factors 1 to 4, restart intervals. A parser of untrusted bytes: it runs in the
  sandboxed helper (new request `small`, reply `BZRS` with the picture as a sealed payload,
  checked against its size), with allocation-failure tests, a fuzz target and a test builder
  of its own (`raw.testing.flatJpeg`); round trip with Bayerz's encoder. Checked against
  ImageMagick's box resize of a 20 MP OM-1 JPEG: PSNR 45.7 dB, 156 ms.
- `bayerz darkroom --match KEY` (a testing aid, like `--mask`): that grading matched to the
  camera in each photo opened, added over the whole photo when missing.
- A button with a chevron (`ButtonOptions.chevron`) and menu rows with a tooltip
  (`ItemOptions.tip`).

### Fixed (during the work)
- The JPEG reader's size check overflowed on a 65535-wide frame (found by its own test).

### Decided alone, to confirm with the author
- Measured on the whole photo, the grading's mask set aside; the photo developed at 400
  pixels; three correction rounds.
- Camera's zones by rank, another photo's by brightness (two scenes: absolute tones mean
  more).
- The JPEG beside the RAW first, the embedded preview second; previews under 1024 pixels not
  offered. Progressive JPEGs are refused (camera JPEGs are baseline).
- Amount scales strengths and saturations only; Match resets it to 100 %; a look replaces the
  match (and its line).
- The other photo's name is not kept in the history (names there are `a-z0-9_-`).
- What a grading cannot do (turn one blue into another), Match cannot: the sky's hue stays
  the photo's (the equalizer's job). A Match for the equalizer could follow.

### For the 0.12.0 close
- Fuzz the JPEG reader (1M) with the others; time a match on the laptop (UHD 620, CPU).

## [0.11.16] - 2026-12-10

Colour grading: three wheels for shadows, midtones and highlights.

### Added
- **Colour grading**, an adjustment of the Colour category (added with "+ Add an adjustment
  mask", repeatable, masked), in place of darktable's colour balance rgb. In Oklab: each zone
  (shadows, midtones, highlights) has a **tint** (hue + strength, added to a and b in
  proportion to the lightness, at most a chroma of 0.2 of it), a **saturation** (darktable's
  chroma and saturation as one, −100 to +100 %) and a **brilliance** (±1 stop on the light);
  **Vibrance** over the whole photo (more on dull colours, fading out towards a chroma of 0.2,
  70 % less around skin's hue). Zones read on the masks' brightness scale (0-100), two edges
  (35, 70) with linear fades of a softness (12): they always sum to one. After the colour
  equalizers, before AgX; the same pixel code on the GPU and the CPU.
- **Three wheels** (look C, picked by the author from PNGs on 2026-12-10): the chosen one
  ringed in the accent, a dot by a changed zone's name; drag the point (angle = hue, distance
  = strength), a press on the chosen wheel puts it there; **Shift** while dragging gives the
  opposite zone the complementary hue at the same strength; a double click clears a tint.
  Under them the chosen zone's Hue, Strength, Saturation, Brilliance, then Vibrance. One
  history entry per drag ("Tint").
- **Grade on the photo**: a press chooses the zone of that brightness (read as the grading
  reads the picture); dragging ↕ sets its saturation, ↔ its brilliance (200 % over 400
  logical pixels); a line under the button says both. One entry per drag.
- **The zones' ribbon** (Advanced): black to white with the two edges; while an edge is held
  its zone shows in yellow over the photo (`Document.showZone`: the instance's mask, or none,
  intersected with the zone as a brightness range). Softness beside it.
- **Looks**: Teal & orange, Warm shadows, Cool film, Bleach bypass, Vivid landscape, None (a
  look keeps the zone edges). The layer's row names the look, else the zones changed.
- `bayerz edit FILE set colour_grading:look.shadows_hue=215 colour_grading:look.shadows_strength=30`
  and the like (16 keys).
- A hue track for sliders (`.track = .hue`).

### Fixed (during the work)
- The wheels asked for frames forever while Shift was held on a still pointer (found by the
  sidebar test).

### Decided alone, to confirm with the author
- The ranges: full tint = chroma 0.2 of the lightness; brilliance ±1 stop; the default edges
  35 / 70 and softness 12; the default hues 220 / 40 / 60.
- Tint in proportion to lightness (no tint on pure black); tint added after the saturation
  (so −100 % plus a tint gives a toned black and white).
- Saturation and vibrance as one gain on chroma; skin spared at 55° ± 70°.
- The ribbon and softness under Advanced (as mockup C); the zone shown in yellow only while an
  edge is held; the zone view's mask goes through the instance's refine.
- Grade on the photo: no bubble over the photo (the line under the button says it); its
  speed. A press on another wheel only chooses it unless right on its point.
- The looks' values, set by eye on one photo.

### For the 0.12.0 close
- Bench colour grading on the laptop (UHD 620), CPU and GPU.

## [0.11.15] - 2026-12-10

The colour equalizer: hue, saturation and brightness by colour.

### Added
- **Colour equalizer**, an adjustment of the Colour category (added with "+ Add an adjustment
  mask", repeatable, masked, starting from the whole photo). Three curves over the colour
  wheel in Oklab's LCh: **Hue** turns a colour towards its neighbour (±90°), **Saturation**
  scales its chroma (−100 to +100 %), **Brightness** scales its light in stops (±2 EV, the
  colour kept). Each curve is the sum of up to six **free nodes**, each a value at a hue
  fading out over its own width (a raised cosine, 10-180°). Greys are spared by themselves
  (the effect fades in between Oklab chroma 0.008 and 0.035). Before AgX, after the
  exposures; the same table (one entry per degree) and pixel code on the GPU and the CPU
  (113 of 5.76 million samples differ, by one step).
- **The graph** (look B, picked by the author from PNGs on 2026-12-07): one box, the three
  curves overlaid and told apart by their stroke (hue dashed, saturation dotted, brightness
  solid), the edited one bright; a veil of the hues behind, a hue bar under. A click places a
  node and drags it; a drag moves a node across (its colour) and up or down (its value),
  Shift fine; the wheel over a node sets its width (5°, Shift 15°); a double click takes it
  away. A line under it names the chosen node ("Blue · 250° · width 90°  −0.35 EV"). One
  history entry per drag or wheel gesture ("Curves").
- **Adjust on the photo**: a press on a colour of the photo reads it (as the equalizer reads
  the picture), marks it on the graph and takes the node at that colour (a free one placed
  there); dragging up or down changes the chosen curve there. Esc or the button stops it;
  a grey pressed says so.
- **Looks** in a menu: Deeper sky, Natural foliage, Skin, Autumn, Muted (film), and None. One
  history entry ("Look: Deeper sky"); the layer's row names the look, else the nodes used.
- `bayerz edit FILE set colour_equalizer:sky.brightness_5=-0.35` and the like: every node is
  three keys (`saturation_5`, `saturation_5_at`, `saturation_5_width`); the six nodes of a
  curve wait at red, yellow, green, cyan, blue and magenta with a value of 0.
- `Document.setParams`: an instance's parameters changed together, shown while a drag lasts,
  recorded as one entry.

### Changed
- `THIRD_PARTY.md` lists Oklab (used by the masks since 0.11.2, now by the equalizer too).

### Decided alone, to confirm with the author
- Six nodes per curve (fixed slots in the parameters, so sidecars, history, copy/paste and
  the command line work unchanged; a list type waits for Retouch).
- Ranges ±90° / ±100 % / ±2 EV; the grey threshold; widths 10-180°, 60° for a new node.
- Brightness as stops on the light (not on Oklab's L).
- No bubble over the photo while adjusting on it (the line under the graph says the same);
  no hover marker before the press; no yellow mask view while a node is held.
- The looks' values, set by eye on two photos.

### For the 0.12.0 close
- Bench the equalizer on the laptop (UHD 620), CPU and GPU.

## [0.11.14] - 2026-12-10

Layers get names, groups, real mask thumbnails, and the wheel on a knob.

### Added
- **Rename a layer**: F2 or "Rename" in a row's right-click menu edits its name in place
  (Enter keeps it, Escape leaves it); typing its own name back takes the label away. The label
  is shown in place of the name; the layer's key, its history and the command line keep the
  name. One history entry ("Renamed: …"). `edit set module:instance.label=WORDS` (1 to 32
  printable characters but quotes and backslashes); `get` prints it before the values, `--json`
  as `"label"`. Sidecar schema 11; older sidecars are read as before.
- **Groups**: Ctrl+G, or "Group the Exposure layers" in the menu, gathers every adjustment of
  that kind under one row ("Exposure ×3"), closed; a click opens it, its eye hides or shows
  them all as one history entry (`module:*.enabled=false` on the command line too); "Ungroup"
  (or Ctrl+G again) lets them go. A group is kept with the variant, not in the history; it
  opens by itself when one of its layers is put in focus or added.
- **Mask thumbnails**: each adjustment's row shows its real mask (44 × 30, upright), read off
  the window's thread on the photo made small (without denoise) and kept until that mask or
  what it reads changes; the soft disc stands in while it is read. 3 masks in ~120 ms on the
  OM-1 (GPU machine, picture made small included; later reads reuse it). Each mask is read four
  times finer and averaged down, on a square-root scale, so a thin ridge still shows.
- **The wheel on a knob**: a slider answers the wheel or the trackpad only when the gesture
  begins over its knob (a little wider than the knob), which lights while it is caught; a
  scroll begun on the sidebar keeps scrolling the sidebar until it pauses (300 ms), even when
  a knob passes under the pointer. Fine steps by default, Shift coarse; one gesture is one
  history entry.

### Changed
- A focused slider no longer takes the wheel by itself.
- The shortcuts sheet lists Ctrl+G and F2 in place of the tabs' Alt+1…3 (left from 0.11.13);
  the darkroom's help no longer names `--task`.

### Decided alone, to confirm with the author
- Labels ASCII-only, 32 characters, only on named layers; history entries show the key.
- Groups by module kind only (no free groups), closed when the photo opens.
- Wheel steps (fine 0.5, coarse 2.5 of a 1 % step), the 300 ms pause, the knob's reach (6 px).
- Thumbnails without denoise, on a square-root scale.

### For the 0.12.0 close
- Thumbnails' time on the laptop (UHD 620); the wheel on a real trackpad there.

## [0.11.13] - 2026-12-10

The sidebar becomes one layer stack.

### Changed
- **One layer stack in place of the tabs** (Masks, Base, Detail). **DEVELOP**, anchored at
  the bottom, holds what every photo needs, on the whole photo and never masked: AgX on top,
  then Exposure, Capture sharpening, White balance, Raw denoise, Highlights and Hot pixels,
  the order they apply reversed (the last applied on top). **ADJUSTMENTS** above it scroll in
  their own room: everything added with **"+ Add an adjustment mask"**, pinned at the very
  bottom. DEVELOP folds with a click on its caption; while one of its modules is open it takes
  the room it needs, the adjustments keeping three rows.
- **Rows of one line**: a stripe and an icon in the colour of the module's category (Raw,
  Base, Detail), the name (an adjustment's name, then its module, dim), what it is set to at
  the right (+0.37 EV, As shot, Auto, Medium…), the mask's thumbnail (white: the whole photo)
  and an **eye** in place of the switch (closed: the row dims, its value says Off). Modules
  that cannot be switched off show a faint eye.
- **The open module stands out**: its row lit, a bar in its category's colour down the row and
  its controls, its ↺ (and × for an adjustment) in the row; every other row steps back. The
  ADJUSTMENTS and DEVELOP captions sit on a band a step darker than the panel.
- **"Show"** at the top lists every category or one; a tag button beside it writes each
  module's category after its name.
- **Every adjustment has a mask, starting white**: "+ Add an adjustment mask" offers
  Exposure, White balance and Sharpen, then where its mask starts, **Whole photo** first
  (named "layer"), then Shadows, Mid-tones, Highlights, Sky. A click on a row's thumbnail
  opens its Mask part.
- **Denoise is now Raw denoise**, in DEVELOP: its presets gain **Off** (the default; off
  costs nothing), and it is no longer offered as a masked adjustment. A masked denoise from an
  older edit still works: listed among the adjustments with a note, × takes it out.
- Opening or closing a section asks for the next frame, so a list measuring it follows at once.

### Removed
- The tabs by task, their dots, Alt+1…5 and the darkroom's `--task`.

### For the 0.12.0 close
- The stack on the laptop (UHD 620): rows, scrolling, DEVELOP's room while AgX is open.
- Checked: the denoised mosaic is already kept between edits (the developed base is keyed on
  hot pixels, highlights and denoise alone when no masked denoise exists): other sliders
  never pay for it.

## [0.11.12] - 2026-12-07

A denoise's mask reads the photo as you brightened it.

### Fixed
- **A masked Denoise's mask reads the photo with its own exposure** (the Exposure module's,
  not only the camera's), as well as its white balance: on an underexposed shot brightened
  with Exposure, the "Highlights" start now finds the highlights. Before, it read the photo at
  the camera's exposure, found nothing that light, and the denoise did nothing, its switch
  seemingly broken. The yellow view and "Pick from the photo" read it the same way. Masked
  exposures and AgX still do not move it: they come later in the chain.

### Added
- **A note when a mask selects nothing**: a masked Denoise whose mask takes nothing of the
  photo says so in its Mask part ("This mask selects nothing in the photo, so this denoise
  changes nothing"). The share is read on a small picture after each change of the edit,
  away from the window (about 95 ms on a desktop processor).

### For the 0.12.0 close
- Time the share reading on the laptop.

## [0.11.11] - 2026-12-07

A Masks tab and presets for Denoise and Sharpen.

### Added
- **Masks tab**, in place of Active: every masked adjustment of the photo in one place, under
  the name of the tab its module belongs to (BASE, DETAIL…), much like a list of layers. A
  click on one opens it at its Mask part, ready for M. Empty, it says so; "+ Add a masked
  adjustment" there offers every module that takes a mask.
- **A dot on the tabs** holding something changed from the defaults (a module set otherwise,
  switched on or off, a masked adjustment); the tab's tooltip says so too.
- **Presets on Denoise and Sharpen**: Low, Medium and High side by side at the top of the
  module. Medium is the defaults; one click sets every value (and switches the module on),
  as one entry of the history ("Denoise · Preset: High"), undone by one Ctrl+Z. A masked
  adjustment keeps its mask. Once a slider moves, none of the three is lit. Denoise's levels
  scale the noise read from the photo, so they follow the ISO and the sensor. Values picked
  by eye on 100 % crops of OM-1 files (ISO 800 to 12800 for Denoise): Denoise Low = Luminance
  60, Strength 75, Detail 45; High = Luminance 90, Strength 140, Detail 20. Sharpen Low =
  Amount 60, Radius 0.8; High = Amount 180, Radius 1.2, Edges 20.

### Changed
- The Active tab is gone: a module's own instances live only in their tab (Base, Detail), the
  dot tells where something changed. `bayerz darkroom --task masks` replaces `--task active`.

### For the 0.12.0 close
- Nothing new to bench: the presets only set values.

## [0.11.10] - 2026-12-07

Denoise with a mask: more denoising where the photo needs it, still on the raw.

### Added
- **Denoise with a mask**: "+ Add a masked adjustment" offers Denoise (Detail and Active
  tabs), with the usual starts (Sky, Shadows…), at most three. Each one denoises the raw
  mosaic as it came from the camera with its own Luminance, Colour, Strength… and takes that
  result where its mask says, in place of the module's own denoise there (or of none when the
  module is off): a smooth sky over a crisp landscape, or quiet shadows. Its mask reads a
  quick half-size picture of the raw before any denoise, balanced as the photo is; the mosaics
  are mixed before the demosaic, so the result never sees the demosaic's mazes. Its Mask part
  says that each one is one more denoise when the photo is developed in full. Shown in yellow
  (M), picked from the photo, saved as a named mask, like every other mask; the raw dots in
  its header.
- `bayerz edit FILE mask denoise:NAME ...` and `set denoise:NAME.FIELD`: the same from the
  command line; `bayerz modules` lists Denoise as repeatable and masked.

### Fixed
- `bayerz edit FILE on denoise` (and `on sharpen`) refused a module's own instance the edit
  did not have yet; it switches it on, as the wiki says. A named instance must still exist.

### For the 0.12.0 close
- Bench a render with one and three masked denoises (GPU and CPU), and on the laptop.
  Measured here (RX 6650 XT, 20 MP OM-1): +250 ms per masked denoise on the GPU (1.07 s
  against 0.82 s with the main denoise alone); 10.6 s on the CPU with two.

## [0.11.9] - 2026-12-07

Masks only in sub-modules: one rule for every module.

### Changed
- **A module's own instance never takes a mask**: masks live only in the instances added with
  "+ Add a masked adjustment", indented under their module. Sharpen's own and Capture
  sharpening have no Mask part any more; to sharpen part of a photo, leave Sharpen off and add
  a masked one. An edit made earlier with a mask on one of them keeps working: its Mask part
  says so, and its × takes the mask off. The engine still reads and replays such masks.
- **The mask icon** shows only on sub-modules (filled, in the accent); a click opens the Mask
  part. The outline icon is gone.
- The raw dots' tooltip says more plainly what working on the raw means.

### Added
- **↺ in the Mask part's header**: the mask back to the start the instance was born with
  (Shadows, Mid-tones, Highlights, Sky, Empty, read from its name); faint while it is there.

### Fixed
- Sharpen's own row vanished when a masked Sharpen was added while Sharpen had never been on;
  a module's own row is now always listed, above its sub-modules. A module's own instance
  added after named ones goes before them in the edit (and runs first).

### For the 0.12.0 close
- Nothing new to bench.

## [0.11.8] - 2026-12-06

The sidebar by task: the modules in tabs, every header alike.

### Added
- **Tabs by task** under Modules: **Active** (every module switched on or off against its
  default, changed, named or masked, in run order; a line says when nothing is), **Base**
  (Highlights, White balance, Exposure, AgX) and **Detail** (Hot pixels, Denoise, Capture
  sharpening, Sharpen). Tabs with no module are not shown (Colour and Effects, for now). The
  sidebar opens on Base; Alt+1…3 choose a tab. Text tabs, the chosen one underlined in the
  accent (picked by the author from PNGs of three looks in the three themes).
- **One header for all**: [+] name … mask icon · ↺ · switch, each in its place down the list.
  The switch is always there: **locked** on and dimmed, with a tooltip, where a module cannot
  go off (AgX, the photo's own white balance and exposure). The **mask icon** is an outline
  where the module takes a mask, filled in the accent where it has one, absent where it takes
  none; a click opens the module at its Mask part.
- **Raw badge**: three small red, green and blue dots after the name of the modules that work
  on the raw (Hot pixels, Highlights, Denoise), with a tooltip.
- **+ Add a masked adjustment**, one per tab: the module, then the start (straight to the
  starts where the tab has one such module). Masked instances are indented under their module.
- The Mask part starts with **Show over the photo** (as M does).
- `bayerz darkroom --task active|base|detail` opens photos on that tab.

### Changed
- **Highlights has a switch** (on until switched off, as hot pixels). Off, nothing is done to
  the clipped light: it keeps the colour the white balance gives it. `bayerz edit FILE off
  highlights`; the `edit` and MCP help say so; AgX's row reads "off".
- The section headings (Raw, Tone) and the arrows between them are gone from the sidebar; the
  note on the order sits under the list.
- The header's mask icon no longer shows the mask over the photo: it opens the Mask part.

### For the 0.12.0 close
- Nothing new to bench; the laptop round may try the tabs and the locked switches.

## [0.11.7] - 2026-12-06

Sharpening in three stages: capture sharpening reads its radius from the photo, a new Sharpen
module gives the bite after AgX, and an export can be sharpened for its final size.

### Added
- **Capture sharpening: Auto radius** (on by default). The blur of the capture is read from
  the photo's sharpest points of light on the raw green sites (the median of the sharpest 2 %,
  0.4-1.0 px; 7 ms for 20 MP). Where the photo has too few such points (fewer than 100), the
  Radius slider is used. Setting Radius by hand turns Auto off. OM-1 photos in focus read
  0.64-0.9 px, against the fixed 0.7.
- Capture sharpening: **Iterations** (advanced, 1-20, 10 as before): more steps give back more
  of a strong blur, and sharpen noise more.
- **Sharpen** module (Detail section, off by default, repeatable, masked): an unsharp mask on
  the formed picture's luminance after AgX, so edges gain no colour fringes. Amount, Radius,
  Threshold, "Edges only" (spares flat areas such as sky and skin), Light halos and Dark halos
  (how much of each rim beside an edge is kept; light halos at 50 % by default). Advanced:
  Fine, Medium and Coarse, the detail at the radius, twice it and four times it. Its masks are
  read before AgX, like exposure's. CPU and GPU give the same picture.
- **Output sharpening**: `bayerz render --sharpen-for screen|print[:low|standard|high]`
  sharpens the result after the resize, at its own size (screen: radius 0.5 px; print: 1 px,
  stronger). The darkroom's export will offer it later.
- `bayerz analyze` reports the capture blur radius and the number of points read
  (`capture_blur` in JSON).
- "+ Sharpen with a mask" in the sidebar.

### Changed
- Sidecars are schema 10. In an edit of an older schema, capture sharpening keeps the radius
  it had (Auto off), and the history still replays to the same edit.

### For the 0.12.0 close
- Bench `kernel.capture_blur_20mp_mt` and `kernel.unsharp_20mp_mt` (new); the corpus should
  read every photo's capture blur without a failure; the laptop round may time a render with
  Sharpen on and `--sharpen-for`.

## [0.11.6] - 2026-12-06

The sidebar's modules open one at a time, the open one in focus (the author's idea,
darktable's "expand a single module" made better; the look picked from PNGs of three in the
three themes: an accent bar down the side).

### Added
- **One module open at a time** (on by default): opening a module closes the one open; the
  open one is in focus, an accent bar down the left of its header and drawer, while the other
  modules' names step back to a quieter grey and regular weight (the open one keeps its [−]
  and its drawer: never colour alone). Opened, it moves to the top of the list when the list
  can scroll that far. **Shift+click** opens a second one beside it, both in focus (comparing
  two masked exposures); closing the first hands the focus to the second. An exposure or
  white balance added with a mask opens in focus.
- Settings: **Modules open**, one at a time or any number (as before); `settings.zon`
  schema 3, `.modules_open = .one | .many` (older files read with one at a time).
- `bayerz darkroom --open INSTANCE[,INSTANCE]`: a module opened in focus, a second beside it.

### For the 0.12.0 close
- Nothing measured changes (the sidebar's drawing only); the laptop round may try the focus
  by hand.

## [0.11.5] - 2026-12-06

Fixes after the author's live use of 0.11.4, and the laptop's round 7.

### Fixed
- **AgX's "Auto range" froze the window for up to 1.6 s** (with denoise on): it developed the
  photo on the CPU in the window's own turn. It now runs beside the views, its scene made on
  the GPU and counted on every core: about 180 ms for 20 MP, the window answering meanwhile,
  "Reading the photo…" under the button until it lands. The same white and black as before.
- "Auto range" with the mask view on read the picture shown (up to the masked instance, with
  the yellow over it); it reads the whole edit.
- The mask view on capture sharpening striped on the GPU when zoomed out.

### Measured (laptop round 7, i3-8145U + UHD 620)
- The window: "tutto fluido, si lavora molto bene"; a very slight delay on "Pick from the
  photo". Mask view without stripes; GPU ≡ CPU (17 samples off by 1).
- **Denoise is slow there**: a 20 MP export 20.8 s on the GPU (47.8 s on the CPU), against
  0.23 s on the RX 6650 XT. Open (buglog): time each pass there, and denoise in the window.
- `render` 5.1 s on the GPU, 3.3 s on the CPU (both slower than round 6: the hot pixels and
  capture sharpening now on by default, a `powersave` governor). Open.

### For the 0.12.0 close
- Bench a denoise case (none yet); the laptop's denoise passes and its full-size second half;
  the laptop's bench rerun with the `performance` governor.

## [0.11.4] - 2026-12-05

Denoise reworked and Hot pixels added, after the author's live test of 0.11.3 (2026-12-05):
cleaner but "pasty", edges in steps (worse with capture sharpening), darktable's raw denoise
looked better; colour noise removal right; red and blue dots at high ISO.

### Added
- **Hot pixels** (`hot_pixels`, Raw section, first, on until switched off, no mask; advanced
  Threshold 0.5-4, 2): on the balanced mosaic right after the white balance
  (`kernels.hot_pixels`, CPU and GPU, the same to 1e-6). A site is hot when it stands above
  all 8 nearest sites of its colour by more than threshold × max(their range, a quarter of
  their light, 0.002), and its 4 nearest sites (other colours) do not rise above that ring by
  a tenth of its peak (a point the lens drew lights them; a hot site stands alone): it takes
  the mean of those 8 but the brightest. OM-1 ISO series, sites fixed in the whole photo: 24
  at ISO 200, 557 at 1600, 6 796 at 12 800, 7 794 at 25 600; stars and edges in the tests
  untouched. About 3 ms for 20 MP on the GPU.
- Denoise: **Luminance** (80 %) and **Colour** (100 %), the shares of the brightness and
  colour noise taken out; advanced **Detail** (30 %: the luminance noise the Wiener step
  assumes, × (1 − 0.6·detail)²) and **Coarse noise** (100 %: the half level's change).
- `denoise-eval --set FIELD=VALUE` (any denoise setting), `--hot THRESHOLD` (hot sites per
  photo).

### Changed
- **Denoise on 2 × 2 cells**: each cell (red, two greens, blue, aligned with the sensor)
  becomes one luminance and three colour differences (orthonormal, so the noise keeps its
  size); the pilot and the Wiener step weigh the four channels of a cell alike (3 × 3-cell
  patches, 11 × 11 cells searched, distances scaled by the centre cell's noise per channel).
  Before, each colour's sites had weights of their own, so the three colours' edges moved
  apart and the demosaic made steps of them. Half level on 2 × 2 cells (4 × 4-site blocks of
  the sensor, so a part is still the whole's); the result is added to the mosaic as each
  kind's share of its cell's change. Cells side by side in memory: 234 ms for the OM-1's 20 MP
  on the RX 6650 XT (295 before), 56 ms for a view at `--size 1600` (66).
- Grain kept replaced by Luminance: a sidecar or a history entry with `denoise.grain = G`
  reads as `denoise.luminance = 100 − G` (the same picture).
- A view is developed with 82 sites of margin (16 + hot pixels' 2 + denoise's 64).

### Measured (OM-1 ISO series, the same 1024 × 1024 part as 0.11.3, the defaults)
| ISO | real pair, dB | noise added to ISO 200, dB |
|---|---|---|
| 1600 | (frame moved) | 26.3 → 33.1 |
| 3200 | 23.3 → 30.4 | 23.5 → 31.9 |
| 6400 | 20.1 → 28.1 | 20.7 → 30.7 |
| 12 800 | 16.8 → 23.8 | 17.5 → 28.8 |
| 25 600 | 14.5 → 19.6 | 15.0 → 27.1 |

Up to 1 dB under 0.11.3 by design: a fifth of the luminance noise is left as grain, which
PSNR counts as error and the eye reads as texture; judged by eye on 100 % crops against
0.11.3 and darktable's raw denoise.

### For the close
- Bench: the denoise case (GPU 234 ms for 20 MP) and hot pixels (3 ms).
- Laptop round: denoise on the UHD 620 (4 cell planes, now as large as the mosaic plus a
  border, + 5 quarter planes).
- Corpus: hot pixels and denoise on every Bayer file (finite, in range).

## [0.11.3] - 2026-12-05

Denoise (author's plan, 2026-12-05: deterministic, as close to AI denoisers as classical
methods go; on the raw, before the demosaic; the noise read from the photo; one Strength).

### Added
- **Denoise** (`denoise`, Raw section of the sidebar, off until switched on, no mask):
  Strength (0-200 %, 100 = the noise the photo has) and, advanced, Grain kept (0-100 %,
  15). On the balanced mosaic after the highlights, before the demosaic
  (`kernels.denoise`, CPU and GPU, the same to 1e-4):
  - the noise model `a·x + b` read from the photo's flattest 32 × 32 blocks (a low quantile
    of their variance per band of light, fitted against the line found so far, bias
    calibrated on synthetic noise: within 5 %); on the OM-1 it follows the ISO (a × 1.9, 7.3,
    28, 57, 114 for ISO × 2 … × 128), 54 ms a photo, kept per image;
  - a non-local pilot (3 × 3-site patches, sites 2 × 2 cells apart so the pattern lines up,
    11 × 11 cells searched, distances in units of the noise expected), then a Wiener step
    weighed on the pilot whose signal variance is read on the pilot (NL-Bayes's second step:
    a noisy site's own noise never passes for detail; this removed the coloured speckles at
    high ISO, +0.9 dB real, +1.7 dB synthetic at ISO 12 800);
  - the same at half the size (blocks aligned to the sensor, so a part is the whole's), its
    change of the low frequencies added (no blotches: +1 dB at 12 800); a share of the
    removed noise's luminance put back (grain).
  - Shown at half size or less, only the half level runs (`Depth.preview`): 66 ms on the
    whole OM-1 photo against 295 ms for the full chain (RX 6650 XT).
- `zig build denoise-eval -- REFERENCE FILE...`: an ISO series scored against its lowest
  ISO (PSNR after the demosaic, luma and chroma), real or with each file's noise added to the
  reference (`--synthetic`), `--out` for crops.

### Changed
- The base (the kept first half of the chain) is keyed by what makes it
  (`develop.Making`: the highlights' method and the denoise), on the CPU, the GPU and the
  CLI's session. A view is developed with 80 sites of margin (16 + denoise's reach), so a
  part denoised is the whole's.

### Measured (OM-1 ISO series, a still part of the frame, 1024 × 1024)
| ISO | real pair, dB | noise added to ISO 200, dB |
|---|---|---|
| 1600 | (frame moved) | 26.3 → 33.8 |
| 3200 | 23.3 → 30.7 | 23.5 → 32.6 |
| 6400 | 20.1 → 28.3 | 20.7 → 31.4 |
| 12 800 | 16.8 → 23.9 | 17.5 → 29.8 |
| 25 600 | 14.5 → 19.7 | 15.0 → 28.1 |

### For the close
- Bench: no existing case changes; add a denoise case (CPU ~0.75 s per megapixel, GPU 295 ms
  for 20 MP). Laptop round: denoise on the UHD 620 (memory: 3 planes + 5 quarter planes).
- Corpus: denoise on every Bayer file (finite, in range).

## [0.11.2] - 2026-12-05

Parametric masks in the darkroom, exposure first (author, 2026-12-05: masks before the other
modules, to judge each of them with masks; the author's way of grading is several exposures,
a mask each).

### Added
- **+ Exposure with a mask** (and + White balance with a mask, for mixed light) under the
  module's instances: a menu of starts, Shadows, Mid-tones, Highlights, Sky (light blue with
  some colour: not the snow) or Empty; the instance is added with its mask as one entry,
  named after the start (`exposure:shadows`, `shadows-2`…). An × in the header of an added
  instance takes it out (one entry).
- **A Mask section** in the panel of every masked instance (capture sharpening's folded):
  three range bars, Lightness, Hue (a wrapping hue circle) and Chroma, each painted with its
  scale and veiled where the range leaves it out (the author's pick, A, of three looks drawn
  in PNGs); four handles each (inner filled: full effect; outer hollow: faded out), the
  middle drags the range, Shift finely, double click the whole scale, Invert per bar; then
  Opacity and Refine (follow edges, blur, contrast). A drag is one history entry, shown as it
  moves. A mask the panel cannot show (shapes, subtractions) says so and is left alone.
- **Pick from the photo**: a click or a dragged area sets the three ranges from what is there
  (most of its lightness, chroma and, when most of it is coloured, its hue arc; feathered by
  10, 15° and 8 beyond), read as that instance's mask reads the picture: developed up to it,
  in the scene's light (`kernels.develop.sceneView`, `plan.makeBefore`, `mask.sampled`).
- **The mask over the photo**: the picture a dim grey, the mask in yellow, while a range is
  dragged, while the header's mask icon is on, or with **M** (the mask last touched). The
  developed picture stops at that instance (`plan.makeShowing`, `Options.show_mask`); the
  masked-matrix kernel takes an offset (CPU and GPU, `MatrixPush.offset`); no clipping marks
  meanwhile. `zig build darkroom -- FILE --mask KEY` shows one in a PNG.
- **Named masks** from the panel: "Save as a named mask" keeps the ranges under a name (one
  entry) and the instance starts from it; another instance picks it in "Start from" and
  narrows it with ranges of its own.

### For the close
- Bench: none of the existing cases changes (the matrix kernel's offset adds one add); the
  mask view costs two passes of it.
- Laptop round: the mask view and the picker on the UHD 620.

## [0.11.1] - 2026-12-05

Modules on by default (author, 2026-12-05: an "off" switch on a module the engine applies
anyway confuses).

### Changed
- **The photo's own white balance and exposure are always there**: their first instance has
  no switch and no mask, like AgX's, only ↺. Further instances keep their switch and take
  masks (mixed light, local exposure). A module now says how it is present
  (`pipe.Presence`: always, main, on, off) instead of `always_on`; `bayerz modules` says
  "first always", `--json` gives `presence`.
- **The exposure starts from the camera's own** (the file's BaselineExposure, or the camera
  table's: +0.37 EV on the OM-1) instead of a hidden correction under a 0: the slider shows
  +0.37 on an unedited OM-1 photo, and ↺ (`edit reset exposure`) goes back there. The value
  is the picture's exposure: `exposure.ev=1` is +1 EV whatever the camera (`--ev` too).
  Further exposures add their stops to it.
- **Capture sharpening is on by default**, keeping its switch to compare: the edit lacking it,
  it runs at its defaults (100 %, 0.7 px). It costs about 37 ms a develop on the graphics
  card, 217 ms on the CPU (20 MP).
- `bayerz get` shows what runs without the edit naming it: the white balance, capture
  sharpening and the exposure (the camera's, read from the RAW: 250 ms, buglog). A white
  balance following a preset leaves out its temperature and tint, so the lines set back
  give the same picture.
- `edit reset` of the photo's own white balance or exposure takes the instance out of the
  edit ("reset exposure to the camera's"); `edit off exposure` is refused ("always on").
- Sidecar schema 9. An older sidecar reads as it is: its first exposure, a change from the
  camera's before, is now the whole exposure (the author's trials: about 0.37 EV darker), its
  white balance or exposure switched off is on (history entries that switched them off read
  as switching them on), and its capture sharpening runs unless it was switched off.
- Goldens: the fixed DNG's renders change by the sharpening alone (with it off, the same
  bytes as 0.11.0).

### For the close
- Bench: every develop now sharpens (`render.*`, the darkroom's develops); compare with the
  0.11.0 baseline.

## [0.11.0] - 2026-12-05

Phase 10 closed: the darkroom that 0.10.1-0.10.18 built, reviewed and put through the long
gates.

### Fixed
- **A sidecar that could no longer be read while its photo was open was written over** at
  the next change (one grown past 16 MB, or no longer readable): the photo now locks, as it
  does for a sidecar it cannot read on opening, and the file is left as it is.
- **A screen larger than the developer holds ended the program** (above about 10.7 million
  pixels for the photo: a 5K or 8K monitor maximised). Such a view is now developed at the
  most the developer holds and drawn scaled up.
- **Closing the window could wait 20 s or more for a session bus that never answers**: the
  file dialog's thread shows its socket to the window before connecting, so closing shuts it
  at once; connecting waits at most 10 s.
- **The file dialog took an answer from anyone on the session bus**: only the portal that
  answered the request may now say which photos were chosen.
- **A settings file too large or unreadable was replaced** by the window's settings at the
  next change; only one read and found not to be settings is replaced now (a newer Bayerz's
  larger file stays).
- **"Before" held in two-photos mode** drew the before at half size in one half: it now shows
  in both.
- The Library listed nothing in folders whose file system says no entry's kind (some network
  and FUSE ones): such entries are opened to see, as links are.
- A `%` escape with a sign (`%+1`) was taken as a byte in a bus address and a file URI.
- `bayerz edit` freed a text twice when writing its error message failed.
- The darkroom's photo kept a little memory when it ran out while writing the caption.
- `bayerz help darkroom` broke its lines in odd places and left out options the window takes
  (`--assess`, `--frame`, `--margin`, `--backdrop`, `--compare`, `--scope`, `--png-plain`);
  `help mcp` named the tools of 0.10.4. Both now come from what the program takes, and a test
  keeps them so.

### Changed
- AgX's parametric curve works out one sigmoid a channel, the toe's or the shoulder's, not
  both: the same values bit for bit, 13 % faster on the CPU.
- A RAW Bayerz does not read says which ones it does: "a Fujifilm RAF (only ORF and DNG are
  read so far)", "format not read yet (ORF and DNG are)".
- The README points to the wiki.

### Checked
- Independent review of everything since 0.10.0 (two subagents: one on the code that reads
  untrusted bytes, the D-Bus client, the facts, the settings and the sidecar; one on the
  darkroom, the interface, AgX and the GPU): ten fixed above, eight with a test (the double
  free needs a failing terminal, the caption's leak memory running out mid-open). Left in
  the buglog: the GPU's locks spin while another thread uploads (a futex wait to come), the
  sidebar keeps one action a frame, a closed photo not freed when memory runs out
  mid-retire. Not defects: the settings' fields are already capped at 64 by the reader;
  minor notes on the Windows dialog's filter globs and a sidecar's largest size (refused on
  writing, never corrupted).
- A user test by a subagent, as a photographer, on five RAWs from three makers: every
  command and the darkroom's PNGs. What it found is fixed above (the help, the format
  messages) or left for the author below; its "before darker than after" on an unedited
  photo was the sky's own gradient at the split line (side by side, the two are the same).

### Measured (the close's gates; `docs/benchmarks.md`)
- Bench on a quiet machine, three runs, v0.10.0 benched alongside from a worktree:
  `kernel.agx_look_20mp` 2.97 s (was 1.57 s with the polynomial; the parametric curve since
  0.10.14, now 3.40 → 2.97 s), `ui.frame_widgets` 0.381 ms (0.359 ms at v0.10.0 today: the
  thinner sliders, drawers and [+]/[−] chosen since), both saved; `ui.scopes_count_1mp`
  3.28 ms new. `kernel.mask_shapes_20mp_mt` (+8 to +13 %, v0.10.0 the same: the machine) and
  `codec.tiff_rgb16_20mp` (+6 % in one run; untouched) keep their baseline;
  `render.ui_cpu_1280x800` read +6.7 % twice, then −0.0 %.
- Corpus (1 076 files, `safe`): 0 failures; 4 219 s.
- Fuzz (`safe`, each campaign alongside the others): the eleven engine modules' targets (the
  helper's facts too) 29 M runs in 72 min, the platform's 10 M in 26 min, `bz_ui`'s 50K in
  47 min; no crash, no leak.
- Windows (`zig build test-windows -fwine`): 785 of 793 pass, 8 skipped (Linux only); 68 s.
- The laptop's round (the darkroom on the UHD 620, `--tour` warm and cold, a zoom while a
  sharp view develops, `--drag`) is left for the next time on the laptop (author).

### Open for the author (from the user test)
- Clipping marks in a flat blue can hide a blue photo's detail; the stripes are busy.
- Auto range on a bright snow scene narrowed the range to 2.98 / −3.96 EV and crushed a
  little; it writes two history rows (white, black), not one "Auto range".
- Naming a snapshot from the command line takes two steps (`pin`, then `rename`).
- In the light theme the scope's icons are faint; in History the module and value greys make
  the current row hard to tell.
- The Library is a plain list (no thumbnails, nothing marks an edited photo): the browser is
  Phase 13.

## [0.10.18] - 2026-12-05

What the photo is, in the darkroom.

### Added
- **A caption under the photo.** The bar under the photo names, in its middle, the camera's
  model, the lens, the focal length, the aperture, the shutter and the ISO (the author's pick
  of three PNG variants: centred, in the text's colour).
- **An Info tab** in the sidebar, after Modules and History: what the file says, a row each,
  in three groups: Camera (camera, serial number, lens, its serial number, firmware), Shot
  (taken, with the time zone; shutter, aperture, ISO, exposure compensation, focal length and
  its 35 mm equivalent, program, metering, flash, white balance), File (name, folder, size in
  pixels). A row the file says nothing of is left out; a folder wraps after its slashes
  (`widgets.pathParagraph`).
- **`darkroom --info`** opens the sidebar on the Info tab (for `--png`).
- `bz_describe.Facts`: the summary's JSON, as `bayerz info --json` writes it, read back into
  short texts, each field leniently (missing or misshapen: left out; texts cut at 256 bytes
  and cleaned again). Fuzz target and allocation-failure tests.

### Changed
- The facts are read by the sandboxed decoder, as for `bayerz info`, when a photo is opened
  (about 3 ms; the open measures the same, 240 ms), and kept while the photo is cold.

### Fixed
- `bz_describe.Text` wrote a text's own U+FFFD as three.

### For the 0.11.0 close
- Fuzz with the new `fuzz: facts` target.

## [0.10.17] - 2026-12-04

Scopes atop the darkroom's sidebar.

### Added
- **Four scopes.** The histogram, a **waveform** (the photo's luma from left to right, lines
  at 0, 25, 50, 75 and 100 %), an **RGB parade** (red, green and blue side by side) and a
  **vectorscope** (the colours round a circle, squares at the primaries and secondaries at
  75 %, a skin-tone line). Four icons in the scope's top right corner pick one, the chosen
  in the accent, each with a tooltip (the author's pick of three PNG variants; the
  vectorscope at the standard scale, the author's choice too).
- **The scope is kept** in `settings.zon` (schema 2, field `.scope`; schema 1 files read as
  they are, an older Bayerz reads a schema 2 file and never writes over it).
- **`darkroom --scope histogram|waveform|parade|vectorscope`** chooses the scope `--png`
  shows.
- Bench case `ui.scopes_count_1mp`: 3.3 ms.

### Changed
- The scopes are counted from each preview on the developing lane: the histogram every
  pixel, the others one pixel in four (11.3 → 3.3 ms per megapixel; a held slider measures
  as before). The scope's box is 120 px high (the histogram was 96).
- The renderer draws images that last one frame (`Renderer.imageOnce`), and the interface's
  packet carries them (`Draw.image`).

## [0.10.16] - 2026-12-04

Before and after, three ways.

### Added
- **Before and after modes.** `Y`, or the bar's button, goes through a split down the photo
  (before on the left), a split across it (before above, the line dragged up and down), two
  photos, and off; `Shift+Y` goes the other way. The button's icon and tooltip show the way
  shown. `\` still shows the picture before the edit whole, held or toggled.
- **Two photos.** Before and after as two whole pictures with 8 px of the backdrop between,
  at the same zoom: the wheel, a pinch, a drag or a double click on either moves both. A
  landscape photo is shown with before above, a portrait one with before on the left; each
  word sits on its photo's corner (the author's pick of two PNG variants). Each half is
  developed at its own size, so the views are as sharp as one photo's.
- **`darkroom --compare vertical|horizontal|side_by_side`** chooses the way `--png` shows
  before and after.

### Changed
- **The darkroom's module list starts with a note**, centred: Bayerz works on the scene's
  light until AgX forms the picture for the screen. The arrow between sections is grey and
  centred, alone, with air above and below; an open Advanced sits in a drawer a step darker
  (the author's picks from PNGs, made after 0.10.15).

## [0.10.15] - 2026-12-04

The sidebar reads top to bottom as the photo goes through it.

### Added
- **Sections linked.** A line with an arrow ↓ leads from each section of the darkroom's
  sidebar to the next (RAW ↓ TONE), the way the photo goes (the author's pick of three PNG
  variants).
- **What a section holds.** Under an open section's band, one line: "The sensor's light,
  before it is a picture.", "The light formed into a picture for the screen."
- **What a module does.** An open module starts with one short sentence ("Brightens or darkens
  the light, in stops."), wrapped to the sidebar's width.
- **`darkroom --drag MS`** zooms the first photo to 100 % and moves its exposure as a slider
  held (`--drag-sweep KEY=FROM..TO` another value), a step every MS, then lets go and ends;
  with `--timings` it logs how soon each step was shown. Here (RX 6650 XT, 20 MP ORF, 30 ms
  steps): 2.7 ms median on the GPU, 45 ms on the CPU.

### Measured
- A held slider still develops the view you look at first and then the preview. Developing
  only the preview while a slider is held, as planned, measured slower here (5.3 ms GPU,
  98 ms CPU: the preview reads the whole sensor and the histogram, the view at 100 % only a
  crop), so it was not made; the lag felt at times is still to be found.

## [0.10.14] - 2026-12-04

AgX becomes the heart of the tone: its range, its curve and a look, each yours to set.

### Added
- **AgX's range.** `agx.white` and `agx.black` say which light of the scene is shown as white
  and which as black, in stops from a mid grey (6.5 and −10 by default, AgX's own);
  `agx.range_scaling` (advanced) widens or narrows both together. A narrower range moves the
  ends, not the mid tones: the pivot keeps the brightness AgX gives it.
- **AgX's curve.** `agx.contrast` (the slope at the pivot, half to twice AgX's own),
  `agx.pivot` (the tone it turns around), `agx.toe` and `agx.shoulder` (how the shadows and
  highlights roll into black and white); advanced: `agx.pivot_output`, `agx.toe_start`,
  `agx.shoulder_start`, `agx.target_black` (a faded look), `agx.target_white`. At their
  defaults AgX's own curve is used, bit for bit: unedited pictures do not change.
- **AgX's look.** `agx.saturation`, `agx.brightness` (black and white kept) and
  `agx.preserve_hue` (how much of the scene's hue is given back where the curve shifts it:
  skies drifting to cyan, fire to yellow).
- **Auto range.** `bayerz edit FILE auto-range` (MCP `edit_auto_range`, the "Auto range"
  button in the darkroom) develops the picture at half size with its edit so far and sets
  white and black so that its brightest light, but for 0.05 % of the pixels, lands near
  white and its darkest, but for 0.1 %, near black, on the curve as the edit has it (contrast,
  toe and shoulder included): the shadows are not crushed. About 0.45 s for a 20 MP ORF,
  reading the file included. `--json` gives the range found.
- **Parameters in groups.** A module's parameters may belong to a group (AgX: Input range, Curve,
  Look): `modules --schema` and its JSON show it; the darkroom's sidebar gives each group a
  caption and its own Advanced.
- **Highlight reconstruction from AgX.** AgX's panel shows the method highlights use, and a
  click on it opens the RAW section at Highlights.

### Changed
- The sidecar's schema is now 8 (AgX's new parameters). Older sidecars are read as before.
- An edit made before 0.10.14 with AgX's contrast or pivot moved now takes the new curve:
  its pixels change slightly.
- Highlights is a module like the others again (one format everywhere); [+] and [−] are
  drawn in the accent colour, semibold.

### Fixed
- AgX's GPU kernel with a look now passes `spirv-val` (the push constants were handed to a
  function as a pointer the SPIR-V rules refuse; RADV ran it all the same).

## [0.10.13] - 2026-12-04

A sidebar that reads at a glance.

### Changed
- **Sections are bands you can fold.** Each section of the darkroom's sidebar starts with a
  band across it, a step lighter than the panel: its name in capitals, how many of its
  modules are on (`2/4`) and [−] or [+]. A click on it, or `Enter`, `Space`, `←` `→` while it
  has the focus, folds or opens the whole section.
- **[+] and [−] instead of arrows** wherever something folds: modules, Advanced, sections,
  as on the website's wiki.
- **The Base section is now RAW**: it holds the stages that work on the sensor's data
  (highlights, demosaic, white balance, capture sharpening, exposure).
- **Highlights takes one line**: its name, the method side by side (Reconstruct, Clip) and
  ↺; nothing to fold.

## [0.10.12] - 2026-12-04

The darkroom remembers its settings.

### Added
- **Settings are kept between runs.** The theme (chosen in Settings, with the button or
  Ctrl+Shift+L), the clipping marks, what lies behind the photo, the space round it, the
  assessment frame's width and the sidebar's width are written to `settings.zon` in Bayerz's
  folder (`$XDG_CONFIG_HOME/bayerz`, else `~/.config/bayerz`) as soon as one changes, and read
  when the darkroom opens. The file is plain text and may be edited by hand: a value it cannot
  use leaves that setting at its default and keeps the rest; a file it cannot read at all
  gives the defaults; either is said once, with the line, and the window opens all the same.
  A file written by a newer Bayerz is read for what this one knows and never written over.
  An option on the command line (`--theme`, `--stripes`, …) counts for that run only; the
  PNGs `--png*` draw the defaults.

### Fixed
- The darkroom no longer crashes when it closes while a photo is being read or developed (a
  thread woke the window after it was gone).

## [0.10.11] - 2026-12-04

The photo on a neutral grey, with air round it, and a colour assessment view.

### Added
- **Colour assessment.** In the darkroom, A or the new button at the right of the bar under
  the photo (a frame round a picture) shows the photo in a white frame on an 18 % grey, the
  same in every theme, as ISO 12646 asks for judging colour. The frame hugs the photo (fitted,
  or the part in view when zoomed), its width a share of the canvas's shorter side: 10 % at
  first, 3 % or 6 % in Settings. It stays on from photo to photo until switched off. The key
  is in the shortcuts sheet (`?`).
- **Settings** gain three choices: what lies behind the photo (medium grey 18 % at first, the
  theme's grey, black or white), the space around the photo (12, 24 at first, or 40 px) and
  the assessment frame's width. They last while the window is open; saving them comes next.
- `bayerz darkroom` takes `--assess`, `--frame PCT`, `--margin PX`, `--backdrop
  grey|theme|black|white` and `--png-plain OUT` (fitted, nothing else shown); `ui-demo
  --png-settings FILE` draws the Settings sheet.

### Changed
- **The photo no longer touches the bars.** It sits 24 px from every edge of its area, fitted
  or zoomed; panning stops at that edge, and the split line, the picker and the "Before" /
  "After" labels keep to the photo's area.
- **Behind the photo is a neutral 18 % grey in every theme** (it was the theme's grey): a
  dark surround makes a photo look lighter and harder than it is, a light one the opposite,
  so the theme no longer changes how a photo is judged. The Library keeps the theme.

## [0.10.10] - 2026-12-04

The font's licence ships with the program.

### Added
- **About → Licences.** The About sheet has a Licences button: a sheet saying that Bayerz is
  under the GNU AGPL, version 3 or later (its text in the file `LICENSE`), followed by the
  whole SIL Open Font License 1.1 of IBM Plex Sans, the interface's font, scrolled with the
  wheel or its bar. `ui-demo --png-licences FILE` draws it.

### Changed
- `LICENSE` now ends with the Open Font License of IBM Plex Sans, which `bayerz` embeds, after
  the AGPL and a line saying what it covers. The release archive keeps its three files, so
  older `bayerz update` installs it as before; a test keeps the text word for word equal to
  the one beside the font files.

## [0.10.9] - 2026-12-04

Copy and paste an edit.

### Added
- **One photo's edit on another.** In the darkroom, Ctrl+Shift+C copies the edit of the photo
  shown (a change still being made included), and Ctrl+Shift+V pastes it on the photo shown:
  its edit becomes the one copied, all of it, as a single change of its history ("Pasted from
  NAME"), so Ctrl+Z takes it back in one go. The History tab has the same two as buttons, with
  their keys in the tooltips, and a line saying whose edit is copied (or that nothing is yet);
  pasting the edit a photo already has records nothing and says so. The copy is kept while
  the window is open, for any number of photos. The keys are in the shortcuts sheet (`?`).
- `bayerz edit FILE paste OTHER` gives FILE the edit of OTHER (its current variant; the
  photo unedited when OTHER has no sidecar), one entry of the history; and the MCP tool
  `edit_paste`. With the same edit already, nothing is saved (`nothing changed`; JSON
  `"unchanged": true`).

### Changed
- Sidecars are now **schema 7**: a history entry `.paste = .{ .from = NAME, .edit = ... }`
  (the photo's file name, kept in printable ASCII). Older sidecars read as before; a sidecar
  with a paste is refused by older Bayerz as written by a newer one, as for every schema
  change. Pastes count with replaces and presets towards the 16 whole edits a history keeps.

### Fixed
- `--timings` logged a tab switch's time (`shown from warm|cold`) only for switches made by
  `--tour`: a tab clicked takes its view within the frame, before the clock was started.

## [0.10.8] - 2026-12-04

Memory tiers: many photos open, few RAWs in memory.

### Added
- **Only the photos you are using keep their RAW in memory.** The photo shown is *active*:
  its RAW, and on the graphics card its samples and views. The last three seen are *warm*:
  their RAW stays, so going back to one is only a develop (26-37 ms measured on the RX 6650
  XT, OM-1 files). The others are *cold*: their path, their edit (already in the sidecar, so
  nothing is lost) and a thumbnail of their last preview, at most 512 pixels on its long side
  (under 1 MB). Showing a cold photo puts its thumbnail on screen at once, with the busy mark
  in its tab, while the RAW is read again; then its view develops (about 290 ms in all on the
  reference machine: 245 ms reading, 45 ms the preview). The least recently seen go first,
  within a budget for all the RAWs together, the active one included: 1 GiB, or `--memory
  MIB`. The graphics card keeps the copies of one photo only, let go when it goes cold or its
  tab closes.
- `--png-cold OUT` draws the first file's tab from its thumbnail after every photo was shown
  and let go, then reads it again and logs the time (`cold → shown`).
- `--tour MS` shows each photo's tab in turn, twice, `MS` apart, then ends: with `--timings`,
  each switch's time from warm or cold (and a way to try the tiers without a hand on the
  mouse).

For the 0.11.0 close: `--tour` on the laptop, warm and cold (`--memory 50`).

## [0.10.7] - 2026-12-04

Many photos open: the window answers while photos are read and views developed.

### Added
- **Photos open in the background.** Each photo named, chosen in the file dialog or double
  clicked in the Library gets its tab at once, with its name and a calm busy mark: a small
  ring of dots, one lit, moving on twice a second (a shape, not a colour alone, and far from
  flashing). Resting the pointer on the tab says "Opening NAME…", and so does the tab itself
  if you look at it. The photos are read one after another on a thread of their own (the tab
  you are looking at first), while the window keeps answering. Closing a tab still opening
  drops its photo when it arrives; a photo that cannot be read turns its tab into the reason,
  with a button to open another.
- `--png-opening OUT` draws the last file's tab while it is being read.

For the 0.11.0 close: the bench's `gpu.*` and `render.*` with a command pool per recording
(a first run on a busy machine read +2 %), the darkroom on the laptop (a zoom while a sharp
view develops), test-windows (the GPU locks under winevulkan).

### Changed
- **Views develop off the window's thread.** The sharp view after a zoom, the preview after a
  change, the "before": each develops on a thread of its own, one at a time, into a fifth
  slot of the screen's memory that nothing on screen reads, so the window keeps drawing and
  taking keys meanwhile. A sharp view the view has already left (you zoomed again) is dropped
  when it arrives; a preview always lands, so a dragged slider still shows its way. On the
  laptop's integrated GPU a sharp view takes up to a second: the next zoom no longer waits for
  it.
- The graphics card can be used from two threads at once: each recording has its own command
  pool, and the queue, the device memory and the transfer buffers are taken in turn (tested
  with three threads under the validation layer, which aborts if one is missing).
- The README follows the author's own outline and tone: what Bayerz is built on (safety, its
  own engine, Zig, the graphics card first, a scene-referred pipeline, agents), with a new
  darkroom screenshot.

### Fixed
- A tooltip waited for its own wake-up: a frame drawn for something else in between (the busy
  mark, a caret) took it, and the tooltip never came. It asks again on every frame now.
- Switching tabs showed stripes of another photo for a moment (the photo's old views lay in
  memory another photo had used since): they go at once, and the picture's frame stands in a
  still grey until its view is developed.
- Ctrl+O (and "Open photos…") crashed the darkroom on a machine whose graphics driver uses a
  lot of thread-local storage: the file dialog's thread now gets a full stack.

## [0.10.6] - 2026-12-03

Opening photos: the darkroom in the installed program, the desktop's own file dialog, and a
first Library.

### Added
- **`bayerz darkroom [FILE...]`**: the darkroom is now part of `bayerz` (it was `zig build
  darkroom`, from source only). Each file opens in its own tab; with none, the Library opens.
  `bayerz help darkroom` lists its options (`--cpu`, `--theme`, `--timings`, the PNG modes).
- **Ctrl+O**, the gear menu's "Open photos…" and a button in the Library and in an empty tab
  show **your desktop's own file dialog**, the one your other programs use (bookmarks, recent
  places, network folders), through the desktop's portal (`xdg-desktop-portal`). It opens in
  the photo's folder, shows RAW photos first, and takes several at once. Bayerz speaks to the
  portal with its own small D-Bus client (no libdbus): what the bus sends is checked like any
  untrusted file, fuzzed, and tested against the real session bus and portal.
- **Photos in tabs**: every photo opened gets its tab, with its own zoom, sidebar and history;
  opening a photo already open shows its tab; Ctrl+T's empty tab offers to open one; closing a
  tab lets its photo go.
- **A first Library**: the folder's RAW photos (ORF, DNG) and folders, by name. A double click
  (or Enter) opens a photo in a tab or goes into a folder; "Up" goes back out. On a desktop
  with no file dialog to offer, "Open photos…" brings you here and says so. A photo that
  cannot be read says why, here and in an empty tab.
- For the Windows port: the open dialog through `IFileOpenDialog` (COM declared by hand),
  made and set up under Wine in the Windows tests; not yet shown by a darkroom on Windows.
- **Snapshots can be named**: a double click on one (or Rename in its right click menu) types
  its name in place, up to 32 characters; Enter keeps it, Esc leaves it as it was, an empty
  name takes it away. The name shows in the list, in "Before" and on the photo's tag.
  `bayerz snapshot FILE rename N [NAME]` does the same (the MCP tool `snapshots` too). For now
  the name is plain ASCII (no accented letters) and the sidecar keeps format 6 (`.name`).

### Changed
- `zig build darkroom -- [FILE...]` runs the same program as `bayerz darkroom` (several files,
  or none); develops are logged only with `--timings`.

## [0.10.5] - 2026-12-03

History, snapshots and variants in the darkroom: before/after, snapshots and variants are one
idea, a point of the edit to compare against.

### Added
- **The History tab** of the sidebar lists the changes in words, the latest on top ("Exposure
  +0.70 EV", "White balance · Light Daylight", "Exposure · Back to the defaults"), down to the
  photo unedited. A click on a change goes back to it (or forward again): the changes after it
  stay, dimmed, until a new change is made. **Ctrl+Z** undoes, **Ctrl+Shift+Z** or **Ctrl+Y**
  redoes, whether the sidebar is shown or not; both are in the keyboard shortcuts sheet.
- **Snapshots**: the pin beside a change (shown under the pointer) pins that point, the pin of
  the heading pins the edit as it is now. A snapshot keeps the edit as it was there, whatever
  the history becomes. Pinned, it becomes what **"before"** shows (\ and the split line), and
  the photo says so ("Before · Snapshot 1"); a click on it goes back to the photo unedited,
  another makes it "before" again. Its + makes a **variant** of it (the history up to it), its
  × lets it go.
- **Variants** listed on top of the tab: a click makes one current, + makes a copy of the
  current one, a double click (or the right click's Rename) names one, × deletes one. A new
  variant's name is typed at once (a-z, 0-9, _ and -; capitals become small, a space a -;
  Enter keeps it, Esc leaves the name given).
- **"Before"** chosen in the tab: the photo unedited, a snapshot, or another variant; the
  photo's tag names it.
- A right click on a variant, a snapshot or a change offers the same actions in words.
- **`bayerz snapshot FILE [list | pin [STEP] | unpin N | variant N NAME] [--variant V]`** and
  the MCP tool `snapshots`: the same from the command line. **`bayerz variant FILE rename NAME
  NEW`** (the MCP tool `variants` too). Sidecars are now of format 6 (`.snapshots`); an older
  Bayerz says a sidecar with snapshots was written by a newer one.

### Changed
- Pinning a snapshot, or another change to the history alone, no longer develops the photo
  again; a drag let go neither (its last view is already the edit's).

## [0.10.4] - 2026-12-03

Reset, a theme button and the wheel: three more points of the author's first test as a
photographer.

### Added
- **↺ in each module's header** puts its values back to the defaults, in one step of the
  history; the module stays on or off as it was, and keeps its mask. It is faint, and does
  nothing, while the values are the defaults already. A double click on a slider still puts
  that value alone back, also one step.
- **`bayerz edit FILE reset INSTANCE...`** (and the MCP tool `edit_reset`): the same from the
  command line, one history entry per instance. Sidecars are now of format 5; an older Bayerz
  says a sidecar with a reset in its history was written by a newer one.
- **A theme button beside the gear**: a sun, a half disc or a moon for the light, medium or
  dark grey shown; a click goes to the next. Its tooltip names the theme and the key. The gear
  has a tooltip too.

### Changed
- **Ctrl+Shift+L goes round the three themes** (light, medium, dark grey), as the button does,
  instead of swapping the last two.
- **The wheel scrolls the sidebar**, even over a slider. It moves a slider only when that
  slider has the focus (after a click on it, or reached with the arrows) or with Ctrl held:
  up or right is more, a hundredth of the range per notch, a tenth of that with Shift. A
  touchpad's small moves add up smoothly. A turn of the wheel, or an arrow key held, is one
  step of the history once it stops (half a second), as a drag is.

## [0.10.3] - 2026-12-03

White balance sliders that follow the preset, and the modules listed in the order the picture
goes through them: two points of the author's first test as a photographer.

### Changed
- **The modules in the order the picture goes through them**, said once at the top of the
  list ("Applied in this order, top to bottom"). White balance now comes before capture
  sharpening, as the engine always applied the picture's balance; a white balance with a mask
  (another light on a part) now also runs before the sharpening, so one order holds
  everywhere: the sidebar, `bayerz modules`, the sidecar. Sidecars written in the older order
  still read, as they were (instances are put in pipeline order when read; the order among
  the instances of one module is kept).
- **An open module is a drawer** (chosen by the author between two drawn trials): its body
  spans the sidebar from edge to edge, sunk under its header by a short shade and closed by a
  line, with no divider after it. The shade is softer on the light theme. The sidebar's resize
  handle now lies over the panel's edge, and a scrolled list's bar is a thin thumb over its
  content, so neither takes any of its width.
- **Thin sliders** (chosen by the author from drawn trials): the name and the value on one
  line over a 4 px track with a round knob, in place of a full grey box. Temperature (blue to
  amber), tint (green to magenta), saturation (grey to colour) and exposure (dark to light)
  draw their track as what they do; a module declares it with `.track` in its parameter's
  `meta`. The others fill in the accent from their default to the value, so an untouched
  slider stays grey and a moved one shows how far. A tick marks zero or the default.
- **A new logo** (chosen by the author from drawn variants): the square's corners less
  rounded, like the interface's, and a heavier outline; the B and the z, and the written name,
  now in IBM Plex Sans, the interface's font. The same drawing in the title bar, in About and
  in the README.
- **The README rewritten** in plain words: what Bayerz does today and what it does not yet,
  how it is built, its speed, the command line.

### Fixed
- **White balance sliders that jumped.** Choosing a preset (As shot, Daylight…) left
  temperature and tint showing old numbers, so touching one made the picture jump. While a
  preset is chosen they now show its light in this photo (the camera's own preset when the
  file has it, the auto light found in the picture, the shot's own); moving one makes the
  balance custom from exactly there: the other is first set to the preset's value (two
  history entries).
- The darkroom could crash on a change made in the sidebar (a switch, a choice, a slider):
  the list of modules was read while the change replaced it. The sidebar now only reads the
  edit, and its changes are made once it is drawn.

## [0.10.2] - 2026-12-03

The module sidebar: the photo edited in the darkroom, every change saved in its sidecar.

### Added
- **Accessibility in the darkroom's bar** (agreed with the author). The clipping switches are
  a **sun** (highlights) and a **moon** (shadows), drawn as shapes like the gear. Every switch
  in the bar, and the zoom, says what it does and its key in a **tooltip**
  ("Clipped highlights · J"). The tooltip appears once the pointer rests for half a second,
  or at once when the switch has the keyboard's focus. The switches can now be reached with
  the arrows and flipped with Enter or Space.
- **Clipping marks as stripes** (Settings → Clipping marks → Stripes): marked pixels carry
  diagonal stripes, rising for highlights and falling for shadows. The two then read apart
  without relying on their colours. The GPU draws the same pixels as the CPU, bit for bit.
  `zig build darkroom -- FILE --stripes` too.
- **The module sidebar.** One sidebar beside the photo: the histogram of what the screen
  shows on top, then two tabs, **Modules** and **History** (the history comes with 0.10.3).
  The modules are listed by section in the order the pipeline runs them, each made from what
  it declares: its switch in the header (none for a module that is always on, such as the
  highlights and AgX), a slider for a number, a switch for a yes or no, two or three choices
  side by side, a dropdown for more. Parameters marked advanced are folded under their own
  header. Each instance of a repeatable module is listed on its own; one the edit lacks
  shows its defaults, switched off, and the first change adds it. Switching a module off and
  on again shows what it alone does.
- **Every change goes to the sidecar at once**, as with `bayerz edit`: one entry of the
  history per change, the file replaced whole or not at all. A slider being dragged is
  developed as it moves and recorded once when let go. Before each change the sidecar is read
  again, so a change made meanwhile from the command line is kept. A sidecar that cannot be
  read is never written over: the photo is shown unedited and the sidebar says why.
- **The white balance picker**: "Pick a neutral area", then a click (a point) or a dragged
  rectangle on the photo is taken as grey and sets the temperature and tint, as
  `bayerz edit FILE pick-white` does (the same code). Esc gives up.

### Changed
- A switch that is on now sits on the accent with a dark icon (a light one on the light
  theme), so it reads as on by its brightness and not by its hue alone. A test now holds
  every icon state of every theme to a contrast of at least 3:1 against what is behind it.
  Before, a lit icon under the pointer fell to 2.3:1 on the medium theme.
- The darkroom's clipping marks split in two (the author's wish): `J` shows the clipped
  highlights, `Shift+J` the clipped shadows, each with its own switch in the bar under the
  photo and its own share beside it.

## [0.10.1] - 2026-12-03

The first photo on screen: the darkroom's canvas, tried from source with
`zig build darkroom -- FILE` (the `bayerz darkroom` command comes with 0.10.4).

### Added
- **The image canvas.** The RAW is read by the sandboxed decoder, its sidecar's edit applied,
  and the photo developed on the GPU at the size it takes on screen; the last kernel writes the
  screen's pixels straight into the buffer the interface is drawn from, so nothing comes back
  to the processor. Fit (never enlarged), 100 % (one pixel of the photo per pixel of the
  screen), zoom by the wheel at the pointer, a pinch, `Ctrl+=`/`Ctrl+-` (steps from 1/16 to
  1600 %), `Z` or a double click between fit and 100 %, `Ctrl+0` fit; drag (or two fingers) to
  pan. The whole picture is developed at the fitting size first (the preview); zoomed in, the
  visible part is then developed sharp, once the view stops moving, and the preview fills in
  while you pan. Measured on the RX 6650 XT, 20 MP OM-1: the first view 92 ms, a view at 100 %
  after it 20 ms, the same view with another edit 1 ms.
- **Clipping on the photo** (`J`, or the bar's first switch): pixels with a channel near white
  shown red, near black blue, with the same thresholds `bayerz analyze` counts; the bar shows
  the shares (`Highlights 0.00 %`, `Shadows 50.53 %` where `analyze` says 0.00 % and 50.5 %).
  The marks travel with the pixels, so switching them costs no develop.
- **Before and after**: `\` shows the picture before the edit (as it comes, unedited) and back;
  held, it is a peek that ends on release. `Y` splits the photo, before on the left of a line
  you drag; each side labelled.
- A small bar under the photo: the zoom (a click fits or shows 100 %), then the clipping shares
  and the three switches. The shortcuts sheet (`?`) lists the photo's keys.
- `render --timings` (and `preview --timings`), for one file: the time of each phase on
  stderr, the edit, reading and decoding in the helper, setting up the GPU (loader and device,
  pipelines), each part of the chain (on the GPU: buffers and the highlight survey, upload,
  normalize to demosaic, scale, input colour to AgX, quantize, download; on the CPU: develop,
  quantize), encoding and writing, freeing. The result line, JSON or not, stays on stdout.
  On the AMD machine a 20 MP OM-1 to JPEG: GPU 460 ms (decode 220, download 55), CPU 780 ms.

### Changed
- The GPU keeps the last photo's raw samples and its highlight survey between develops, and
  up to two views of it (the darkroom's preview and sharp view): a second view no longer
  uploads 40 MB nor surveys the whole picture on the CPU again (73 ms → 20 ms).
- The near-white and near-black thresholds of `analyze` now live in one place, shared with the
  darkroom.

### For the 0.11.0 close
- Bench: no new case yet (the canvas's develops are timed by `darkroom --timings`); the
  laptop round times the darkroom's first view and a view at 100 % on the UHD 620.

## [0.10.0] - 2026-11-30

Phases 8 and 9 closed together (the platform and the interface's toolkit; 0.9.0 was never
tagged): what 0.8.1-0.9.6 built, reviewed and put through the long gates deferred since 0.8.0.
Nothing changes for the command line.

### Fixed
- The clipboard: offering text while the compositor went away freed our copy twice (on
  close). Ownership now changes only after every request is queued; a test closes the
  compositor's end and offers again.
- A compositor's `delete_id` for an object still alive freed its id, and the next object made
  took it while the old one was in use (a crash in a `safe` build, requests to the wrong
  object in a fast one). Only destroyed objects are freed now; a `wl_callback` counts as
  destroyed once its `done` arrives (the protocol's destructor event). Refused otherwise.
- A keymap key of 256 or more bare symbol lists overflowed a counter (a crash in a `safe`
  build).
- A keymap of thousands of aliases of one name to unknown keys made every lookup scan all of
  them, each against every name: about 10^12 comparisons from a 1 MiB keymap, the window
  frozen. Names and aliases are now looked up by hash (the first definition of each kept).
- A font's composite glyphs made of empty components, eight levels deep, never finished
  (1000^8 visits: empty components cost no point, so the point limit never stopped it). At
  most 16 384 components are read for one glyph.
- `wayland.Connection.connect` closed the socket twice when memory ran out.
- A pointer or keyboard given up by a seat older than version 3 (which cannot release it) could
  still send events, and an `axis` on it crashed: only the current one is heard (a keymap's
  descriptor from the old keyboard closed).
- Escape with the theme's list open in the settings closed the whole sheet: a sheet now takes
  Escape after its rows (an open list, a number being typed).
- A drag's last motion was lost when its release came in the same frame (the slider, the
  splitter, the scroll bar stopped short): such a release waits for a frame of its own.
- A slider dragged past its end and back moved at once, off the pointer: it now counts from
  where it was pressed, as the splitter does (Shift pressed or let go mid-drag starts again
  from where it is).
- A tab made active while the bars were hidden stayed out of view when they came back.
- Rectangles of huge sizes or radii reached the drawing kernel as infinities (a NaN, which the
  CPU and a device may round apart): clamped a million pixels off the frame.
- `Ui.open` could leave an element half recorded when an allocation failed.
- The dma-buf feedback's fuzz harness overflowed on an argument of 255 bytes (the target's own
  bug, `@min` narrowing to `u8`; found by the fuzz run).

### Added
- `zig build test-module -Dmodule=A,B`: some modules' tests alone; with `--fuzz=N`, only
  their targets.

### Checked
- Independent review of everything since 0.8.0 in `src/platform`, `src/font`, `src/render`,
  `src/ui`, `src/present`, the GPU's dma-buf and the interface's kernels (two subagents: one on
  the code that reads untrusted bytes, one on the rest): fifteen findings, thirteen fixed above
  with a test each. Left as they are: the title bar cannot move the window while a sheet is
  open (intended: a test says so), and a renderer whose frame failed half-way must not be
  begun again (no caller goes on after such an error).

### Measured (the close's gates; `docs/benchmarks.md`)
- Bench on a quiet machine: `kernel.mask_shapes_20mp_mt` (+7 to +13 %) and
  `analysis.tones_rgb16_20mp` (+5 to +11 %) flagged in several runs; v0.8.0 benched alongside
  from a worktree reads the same (+6.8 %, +6.4 %) with the same code: the machine, as at 0.8.0.
  `raw.bits_msb_12bit_20mp` +89 % once, then −0.1 %. New cases saved in the baseline (the
  others kept): `font.raster_ascii_13px` 0.172 ms, `font.layout_1k_chars` 0.201 ms,
  `render.ui_cpu_1280x800` 1.96 ms, `ui.frame_600_elements` 0.271 ms, `ui.frame_widgets`
  0.359 ms, `ui.frame_shell` 0.042 ms.
- Corpus (1 063 files, `safe`): 0 failures; 3 865 s (the machine in use).
- Fuzz: every target at 1M or more but the interface's, no crash and no leak. The platform's
  (Wayland, xkb, text, clipboard, dma-buf) after the harness fix: 6.0 M runs, 24 min; raw,
  describe, isolate, codec, dist, edit, modules, cli and font: 27 M runs, 73 min. The
  interface's two targets (`bz_ui`) run about 100 times a second (whole frames each): 3 h of a
  1M run and 1 h 47 min of a 200K run, both stopped by hand, clean (buglog).
- `test-windows -fwine`: 697 of 705 pass, 8 skipped (the same Linux-only ones); 66 s.
- The laptop's round 6 (window, presenter, renderer, interface) and the Win32 shell on a real
  Windows 11 are left for the author (`test_gentoo_intel_i3/INSTRUCTIONS.md` step 10; the VM
  does not exist yet).

## [0.9.6] - 2026-11-30

Three themes, the keyboard first, and a sidebar sized by hand. Light, medium and dark grey,
neutral so the interface never tints the judgement of colour: chosen in the settings, and
Ctrl+Shift+L swaps the last two on the spot. Tab hides every bar and panel, leaving the photo
alone; Ctrl+B hides the sidebar; its edge is dragged between 240 and 560 px (a double click:
320). Modules in the sidebar are set apart by a thin line, and an open one's sliders sit on a
surface a step darker. Nothing is shown in the program yet, and nothing changes for the
command line.

### Added
- `ui.Theme.light`, `.medium`, `.dark` (`Theme.Kind`, `Theme.of`): neutral greys, the accent
  only on controls (the site's `#a8620a` on the light one), new tokens `module_body` (an open
  module, a step darker than the panel), `selection` (a lighter grey) and `star` (a muted
  yellow for ratings); a test holds every grey neutral and the words readable (WCAG 4.5:1,
  dimmed 3:1).
- `widgets.splitter`: a 6 px handle on a panel's edge, `↔` cursor, its line lighter under the
  pointer and while dragged; the width follows the pointer from where it was pressed, never
  past its limits; a double click puts it back.
- `widgets.module`: a sidebar's module, a divider above (but the first) with 8 px of air each
  side, the header in the sidebar's colour, the open body on `module_body` across the width.
- Settings sheet: the theme from the three greys. The shortcuts sheet in two columns: the
  window and its tabs; the view and the controls.
- `Shell`: `theme`/`theme_other`/`setTheme`, `hidden` (Tab), `sidebar` (Ctrl+B),
  `sidebar_width`, `showsSidebar`, `top`. `ui-demo --theme light|medium|dark`.

### Changed
- Keyboard (decided with the author): Tab hides or shows every bar and panel; it moves the
  focus only while a number is typed, going on typing in the next slider (Shift+Tab back).
  ↑ ↓ move between the controls, ← → change a slider, a dropdown, tabs, a section; Esc leaves
  a control. Elements say `editable` and `typing`; `Ui.typing()`; `Interaction.tabbed`.
- The shell's keys wait while a number is typed (Ctrl+W, Ctrl+Q and `?` reached the shell
  before the slider took them).
- `shell.bar` sets `ui.theme` from the shell's theme. `ui.frame_shell` 0.042 ms,
  `ui.frame_widgets` 0.36 ms, as before.

## [0.9.5] - 2026-11-30

Tabs, like a code editor's: the top of the window is two low bars. The title bar holds the
logo (a click slides out the name, version and engine, GPU or CPU, beside it; another click
hides them), the folder in the middle, a smaller gear with the program's menu and the
window's buttons. The tab bar under it: back and forward through the tabs seen, the Library
always first (its icon alone, its name too when it is the tab shown), then one tab per photo
or an empty one waiting for a file. Many photos can be open at once. Nothing is shown in the
program yet, and nothing changes for the command line.

### Added
- `bz_ui.tabs.Tabs`: the tabs as data, named by keys that stay while the order changes; a new
  tab goes after the one shown; closing the tab shown shows the last one seen still open, else
  a neighbour; back/forward history (64 entries); Ctrl+Tab's cycle; the tab at a position.
- Tab bar: `<` `>` (dimmed when there is nowhere to go), the Library, the photos' tabs (as
  wide as the name within 96-220 px, × on the tab shown or under the pointer, middle click
  closes), sideways scrolling under the wheel with faded edges, the tab shown kept in view, a
  double click on the empty end asks for a new tab.
- Keys: Ctrl+T, Ctrl+W, Ctrl+Tab / Ctrl+Shift+Tab, Ctrl+1…8 and Ctrl+9 (the last), Alt+← and
  Alt+→; all listed in the shortcuts sheet.
- `bz_ui.icons.gear`: the gear drawn on a 14-pixel grid by the font rasterizer, its upright
  teeth on whole pixels.
- About says which graphics card develops (or the CPU).
- `ui-demo`: the Library lists sample names that open tabs; an empty tab offers "Open file…"
  (the Library, for now) and recent files; `--png-empty`.

### Changed
- `bz_ui.shell`: `Shell.init(gpa)`/`deinit`, `tabs`, `backend`, `device` in place of `mode` and
  `photo_open`; `Command` is a union (`new_tab`, `closed`); the title bar 32 px, the tab bar
  30 px; `chrome` covers the title bar only (the tab bar never moves the window); sheets open
  under both bars. Measured `ui.frame_shell` (five tabs) 0.041 ms.
- The bar's logo is a drawing of its own for small sizes (22 px): the square two whole pixels
  wide, sharp, the B and the z redrawn on that grid so they stay readable.
- Softer shadows: menus, lists and sheets fade over six faint layers instead of three dense
  ones; the window's own shadow is lighter (15 % at the edge, 8 % when inactive).

## [0.9.4] - 2026-11-29

The window's shell: one bar at the top, drawn by Bayerz itself instead of the system's title
bar. On it the logo (a click shows About), the Library and Darkroom tabs, the folder or the
photo's name in the middle, a gear with the program's menu (settings, keyboard shortcuts,
documentation, updates, About, quit) and the window's buttons. Drag the empty bar to move the
window, double click it to maximise, right click for the system's window menu; on Windows 11
the maximise button shows the snap layouts. Around the window a soft shadow and rounded
corners. Settings, shortcuts and About open as sheets over the workspace. Nothing is shown in
the program yet, and nothing changes for the command line.

### Added
- `Platform.Chrome`, `setChrome`, `windowAction` (minimise, maximise/restore), `windowState`
  and the `window_state` event: the UI says where its bar is, the platform moves, maximises
  and opens the window menu from it the system's way.
- Wayland: a soft shadow in the resize margin and the content's corners rounded (4 px) over
  it, on the CPU and, for frames lent as dma-buf, on the GPU (`bz_kernels.window`, the same
  bits on both); none when maximised, tiled or fullscreen.
- Win32: the client is the whole window; `WM_NCHITTEST` from the UI's bar (`HTCAPTION`,
  `HTMAXBUTTON` for the snap layouts, the edges to resize); DWM's shadow and small rounded
  corners; the maximise button's pointer events handed to the UI.
- `bz_ui.shell`: the bar, the gear's menu, the window buttons (close turns red under the
  pointer), Ctrl+Q, Ctrl+, and `?`; `widgets.sheet` (Escape, × or a press outside close it);
  tabs can be dimmed (the Darkroom without a photo).
- `bz_ui.logo`: the Bayerz mark as an outline drawn by the font rasterizer, sharp at every
  size (`Font.Shape`, `Cache.getShape`, `Renderer.shape`, `Painter.shape`).
- `ui-demo`: the shell, an empty Darkroom until the sample photo is opened from the Library,
  `--png-library` and `--png-about`. `window-demo` and `present-demo`: the top 32 pixels move
  the window, `--system-bar`.
- Bench case `ui.frame_shell`; the shell in the widgets' fuzz target.

### Changed
- The platform no longer draws a title bar of its own (`own_decorations` is gone).

### Fixed
- Typed text handed to a focused widget was read through a copy that no longer existed.

## [0.9.3] - 2026-11-29

The interface's controls: buttons, switches, sliders, dropdowns, tabs, sections that open and
close, a histogram, scrolled lists and menus, all usable with the mouse and the keyboard. Lists
and menus float over the rest of the window, and a press outside closes them without reaching
what is under it. The interface will have no menu bar: every action lives in a sidebar, a
right-click menu or a key. Nothing is shown in the program yet, and nothing changes for the
command line.

### Added
- Floating elements (`Element.float`): out of their parent's flow, pinned to the parent, the
  window, a box or a point; turned to the other side when that side has more room, kept inside
  the window; drawn after the rest and out of its clips, hit first.
- Elements that make frames as the pointer moves over them (`Element.track`), for readouts
  that follow it.
- `bz_ui.widgets`: `button` (normal, primary on the accent, ghost), `toggle`, `slider`
  (dragged, a tenth as fast with Shift; double click → default; right click or Enter → type
  the number, a comma for the point too, Escape keeps the old one; arrows step it; a range
  around zero filled from zero and signed), `dropdown` (the arrows change it while closed),
  `tabs` (the chosen one joins what is below and carries the accent along its top), `section`
  (with an optional switch: a module on or off), `histogram` (channels on a logarithmic
  scale, the pointer's place across it), `scroll` (wheel and a bar; `rows` for long lists
  that write only what is in view), `menu`/`contextMenu` (shortcuts shown, disabled rows
  skipped by the arrows, check marks, separators).
- `Theme`: the widgets' greys, the accent `#f7a41d`, radii 4 and 3 px.
- `ui-demo` now shows them: Library and Darkroom tabs, a canvas with a right-click menu, a
  sidebar with a histogram, modules in sections, a white balance dropdown and buttons.
- Bench case `ui.frame_widgets`; a fuzz target with every widget and allocation-failure tests.

### Changed
- The words for a `File`, `Edit`, `Help` menu are gone: there will be no menu bar.

### Measured
- A sidebar of 12 open sections, each with its switch, 6 sliders, a dropdown and a toggle, in
  a scrolled view: 0.36 ms a frame (optimised build). The core's own frame is unchanged
  (0.27 ms).

### For the 0.10.0 close
- `ui.frame_widgets` in the bench baseline; fuzz with the widgets target; `ui-demo` on the
  laptop.

## [0.9.2] - 2026-11-29

The interface's core: each frame the interface is described again in rows and columns, and
the core lays it out, answers what the pointer and the keyboard did, keeps each control's own
state, and leaves the list of shapes and text for the renderer. Frames are made only when
something happens, and a frame that looks the same as the last is not shown again. Every word
the interface shows comes from one table by name, so a translation later changes no code.
Nothing is shown in the program yet, and nothing changes for the command line.

### Added
- `bz_ui.Ui` (`src/ui`): `begin(now)`, elements opened and closed (`open`, `close`, `leaf`,
  `text`, `textIn`), `end()` → whether the frame changed, whether another is wanted, the
  pointer's shape. Elements are named by where they are written (`ui.id(@src())`,
  `ui.idIndex(@src(), i)` in loops), within the element that holds them; a name used twice in a
  frame is told apart and counted.
- Layout: sizes fixed, fitting the content (with bounds), or growing by weight into the space
  left (with bounds; growing elements also shrink to their minimum when the content does not
  fit); rows and columns, padding, gaps, alignment, clipping, scrolled content. Edges land on
  whole physical pixels at any scale.
- Input from the frame before's boxes: hover (not while another element is held), press, hold,
  drag, release, clicks and double clicks, scrolling to the scrollable element under the
  pointer. One press, release, key or text a frame: two clicks in one batch of events are two
  frames.
- Keyboard focus: a click gives it to a focusable element, Tab and Shift+Tab move it (shown
  then), keys and typed text go to the focused element; what no one uses is left for shortcuts.
- Redraw on events only: `needsFrame`, `timeout` for the platform's wait, `requestFrame`,
  `wakeAt`; pointer motion that changes nothing makes no frame; a frame whose layout moves
  what is under the pointer is followed by another.
- Per-element state of any plain type, kept while frames ask for it; a per-frame arena.
- `strings`: every word by a stable name (`Str`), English only for now; templates with
  numbered places for formatted text. Labels take a name, a formatted template, or data
  (numbers, file names), never a literal word.
- `draw.replay`: the frame's list into `bz_render.Renderer`. Elements can draw their own
  content once their box is known (`paint`).
- `zig build ui-demo [-- --cpu --png FILE]`: boxes to click, Tab between, a bar to drag, a list
  to scroll, a sidebar of fixed width, in a window.
- Bench case `ui.frame_600_elements`. A fuzz target (scenes and events from bytes, every frame
  checked) and allocation-failure tests.

### Measured
- A frame of a 601-element sidebar (204 lines of text measured, every row asked for its input
  and state), laid out, painted into its list and hashed: 0.27 ms (optimised build).

### Not yet
- Floating layers (the dropdowns of 0.9.3 need them), text wrapping and ellipsis, hover that
  follows the pointer without a press, drag and drop, input methods.
- Tab moves the focus here, while the darkroom's Tab is to hide the panels (0.9.5): to decide.

### For the 0.10.0 close
- `ui.frame_600_elements` in the bench baseline; fuzz with the new target; `ui-demo` on the
  laptop.

## [0.9.1] - 2026-11-29

The interface's drawing: rectangles with round corners, outlines, lines, text and pictures,
each clipped to its area, drawn into a frame on the graphics card or on the processor, with
the same arithmetic in both, so the two give the same picture. Text blends on the screen's
own values, so letters weigh the same on light and dark greys (chosen by the author with
`font-demo`), and is not hinted. Nothing is shown in the program yet, and nothing changes for
the command line.

### Added
- `bz_render.Renderer` (`src/render`): `begin(target, background)`, then `rect` (edges
  anywhere; round corners; an outline of any width inside the rectangle), `line` (any width,
  round ends; thinner than a pixel, fainter), `text` (a line of a font at a size, from the glyph
  atlas, glyphs on quarter pixels across and whole pixels down; returns where the pen ends),
  `image` (a picture or a part of it, at its size or larger, nearest pixel, with an opacity),
  `pushClip`/`popClip` (nested boxes), then `end`. Physical pixels; colours `0xAARRGGBB`,
  straight alpha. Shapes that cannot show (outside their clip, empty, transparent, not finite
  numbers) are dropped. Targets: pixels on the CPU, or a GPU buffer whose work goes into the
  caller's recording (the presenter's). A frame like the one before allocates nothing.
- `bz_kernels.ui` and its GPU entry point: the frame cut into tiles of 8 × 8 pixels, the
  commands touching each tile listed on the CPU (an opaque rectangle over a whole tile drops
  what lies under it from that tile's list), one workgroup a tile; coverage exact by area for
  square corners, from the distance to the edge for round ones and lines; blending in whole
  numbers on the sRGB-encoded values.
- A frame whose glyphs do not fit the atlas is drawn in parts: what uses the atlas is drawn,
  the atlas starts again, the frame goes on; the result is the same frame.
- `zig build render-demo [-- --cpu --frames N --png FILE --light]`: a mock of the darkroom
  (top bar, picture, sidebar of sliders, histogram, buttons) drawn in a window, timed.
- Bench case `render.ui_cpu_1280x800`.

### Changed
- `font.Cache.pixels` is word-aligned and padded to whole words (`Cache.words`), so both
  renderers read the atlas four bytes at a time.

### Measured
- On the RX 6650 XT, the device draws the test scenes bit for bit as the CPU does (the tests
  allow a step where an edge's coverage rounds the other way). The mock darkroom at
  1264 × 1357: 0.26 ms of CPU to sort it and 0.7-0.8 ms on the device a frame; on the CPU alone
  2.9 ms (16 threads). `docs/benchmarks.md`.

### Not yet
- Pictures are kept in host memory: the darkroom's photo will come straight from the
  pipeline's device buffers (0.10.1). Smooth scaling of pictures is the pipeline's (`scale`).
- The whole frame is drawn each time: no damage rectangles yet.

### For the 0.10.0 close
- `render.ui_cpu_1280x800` in the bench baseline; `render-demo` on the laptop (UHD 620), both
  paths; test-windows with `bz_render` (CPU path).

## [0.8.8] - 2026-11-29

The window's contract proven on a second system: the smallest Windows window (one window, its
mouse and keyboard, a picture shown) built from Windows' own calls and run under Wine, where it
passes the same conformance checks as the Linux window. Nothing changes for the command line,
and there is no Windows build to download yet.

### Added
- `bz_platform.win32.Window` (`src/platform/win32`), the `Platform` on Windows, user32 and gdi32
  declared by hand (no toolkit, no libc): one top-level window, per-monitor DPI aware (v2), the
  scale DPI / 96 in 120ths (96 → 1, 144 → 1.5), sizes physical; frames copied and shown by GDI
  (`StretchDIBits` from a 32-bit top-down DIB, the frame's own byte order), repainted from the
  copy on `WM_PAINT`, `frame_ready` right after; `wait` on `MsgWaitForMultipleObjectsEx` with an
  event `wake` sets from any thread, the timeout rounded up to whole milliseconds; the clock is
  `QueryPerformanceCounter`. A window destroyed by someone else disconnects the platform; close
  is asked, not done.
- Input: pointer enter (on the first move, leave tracked), motion, buttons (left, right,
  middle, back, forward; captured while held, so positions outside stay meaningful), the wheel
  (notches as `steps`, 15 logical pixels each, horizontal too); keys named by the layout (letters
  and digits by virtual key, punctuation by what the layout prints on it, left and right
  modifiers told apart), press, repeat and release, the scan code kept; typed text from
  `WM_CHAR` (surrogate pairs joined, a lone half becomes U+FFFD, control characters dropped);
  focus; resize; a DPI change resizes the window to Windows' suggestion and sends `scale`.
  Alt+F4 and Alt+Space keep their Windows meaning; every other Alt key is the interface's.
  Cursors: the system's (`IDC_*`), the hand for grab, the four arrows for grabbing.
- Clipboard as `CF_UNICODETEXT`: lines out as CRLF, in as LF, up to the first NUL, 1 MiB at
  most, sanitised like every text from outside.
- `win32.input`: the translation from what Windows sends (keys, UTF-16, DPI, wheel, timeouts,
  cursors) without a Windows call, so it builds and is tested on Linux too; its clipboard
  decoder has allocation-failure tests and a fuzz target.
- `zig build window-demo-windows -fwine`: the window demo as a Win32 window under Wine
  (`window-demo` builds for both systems now).
- Tests under Wine (`test-windows`): a hidden window passes `conformance.check` (clipboard
  round trip included), and is spoken to as Windows would, messages sent straight to its window
  procedure: keys, repeats, text with surrogate pairs, pointer, capture, wheel, merged motions, a
  resize, a DPI change, close, a destroyed window, a wake from another thread, titles.

### Fixed
- A pointer leave that Windows reports twice (the system's own and a later one) makes one
  `pointer_leave`, not two (found by the tests under Wine before release).

### Not yet
- While the user drags the window's border, Windows runs its own loop: `wait` returns when the
  drag ends, so the picture is not redrawn live (the last frame stays, the rest is erased).
- Frames are not paced to the display: `frame_ready` follows the copy at once.
- No pinch (Windows' touchpads need DirectManipulation), no input-method composition, no
  high-resolution scroll source told apart from a wheel; AltGr arrives as Ctrl+Alt (the text it
  types arrives as text all the same).
- Tried under Wine only: a real Windows 11 run comes with the virtual machine.

### For the 0.9.0 close
- Fuzz the clipboard decoder (1M); test-windows now opens hidden windows (it needs a display:
  without one the window tests are skipped).

## [0.8.7] - 2026-11-29

Text for the interface: the program reads TrueType fonts, lays a line out with the font's
kerning and draws its letters smooth-edged, each kept once drawn. The interface's font, IBM
Plex Sans Regular and SemiBold, comes with the source. Nothing is shown in the program yet: the
window gets its first words with the toolkit. Nothing changes for the command line.

### Added
- `bz_font` (`src/font`), safety checks kept in every build: `Font` reads a TrueType font
  (quadratic `glyf` outlines) from untrusted bytes without copying or allocating: the table
  directory, `head`, `maxp`, `hhea`, `hmtx`, `loca`, `glyf`, the character map (formats 4 and
  12, Unicode subtables) and kerning from GPOS pair adjustment (the `kern` feature's lookups,
  formats 1 and 2, extension subtables too; the first glyph's advance). Glyphs are read on
  demand: simple ones and composites (offsets, scales, 2×2 transforms, point matching), at
  most 8 deep, 65 536 points and 16 384 contours. Every malformed table or glyph is its own
  error; a broken GPOS leaves the font without kerning, not unusable. CFF fonts, collections
  and hinting are not read.
- `raster`: outlines to 8-bit coverage, exact area per pixel (non-zero winding), curves cut
  into lines within a fortieth of a pixel, quarter-pixel horizontal placement; bitmaps up to
  4096 a side and 4 Mpx. `layout`: one line of UTF-8 (each bad byte one U+FFFD) to glyphs with
  advances and kerning, and its width. `Cache`: glyphs drawn once into one 8-bit atlas, packed
  in shelves, keyed by font, glyph, size and quarter pixel; a full atlas is reported
  (`AtlasFull`) so the caller can draw, empty it and go on, and the changed area is kept for
  the upload. A glyph that cannot be drawn is kept empty and counted, never an error.
- IBM Plex Sans Regular and SemiBold 3.006 (IBM's release `@ibm/plex-sans@1.3.6`), unchanged,
  with their licence (SIL Open Font License 1.1): `src/font/plex/`, recorded in
  `THIRD_PARTY.md`.
- `zig build font-demo` (a Wayland window; `-- --png FILE` writes the sheet instead): the
  interface's sizes on dark and light grey, blended in linear light and on encoded values side
  by side, kerned and not.
- Bench: `font.raster_ascii_13px` (95 glyphs read and drawn: 0.17 ms) and
  `font.layout_1k_chars` (0.20 ms); `zig build bench -- --only PREFIX` runs only the cases
  named so (never with `--save`).
- Tests: a builder of small TrueType fonts (`src/font/testing.zig`) for every table and glyph
  form, each malformed one, allocation failures and a fuzz target over everything the
  interface does with a font; coverage checked against exact areas, half pixels, holes and
  overlaps, subpixel offsets. The embedded fonts are checked against fontTools 4.59
  (`src/font/tests/plex_reference.zon`): glyph ids, advances, control-point bounds and the
  ink of 139 characters at 64 px (within 1 % of the outline's area, never more), and the
  kerning of 961 pairs; every one of their 1 076 glyphs reads and draws.

### Not yet
- Hinting: at 11-13 px the stems are softer than FreeType's grid-fitted ones (same shapes,
  same spacing). Whether text is blended in linear light or on encoded values, and any
  light vertical snapping, is decided with the renderer (0.9.1).
- No shaping: no ligatures, no combining marks placed, no right-to-left text; one line at a time.
- The licence travels with the font files in the source; a release carries it once `bayerz`
  embeds the font (with the toolkit).

### For the 0.9.0 close
- Fuzz the font target (1M); test-windows now builds and runs `bz_font`.

## [0.8.6] - 2026-11-28

Frames made on the graphics card reach the window. When the compositor takes buffers from the
same card, they are shown as the card wrote them, with no copy (dma-buf); otherwise they are
copied through shared memory, which works everywhere. Measured on the reference machine: a
frame costs the program 0.62 ms through dma-buf, 3.1 ms through the copy. Nothing changes for
the command line.

### Added
- `bz_present` (`src/present`): `Presenter` gives the buffer a frame is written into
  (`target`: where the window's content lies in it) and shows it (`show`: runs the recording,
  then hands the frame over). Two paths: `shm_copy`, a buffer of the content in cached host
  memory given to `Platform.present` (any platform, any device, the `Headless` one included),
  and `dmabuf` on Wayland: three buffers of the whole surface in device memory, lent to the
  compositor and written in turn, each only after its release and the end of the
  compositor's reads (the dma-buf's fences, `DMA_BUF_IOCTL_EXPORT_SYNC_FILE`). The margin and
  our title bar are drawn on the CPU and copied in by the device only when they change. dma-buf
  is taken when the compositor names this GPU (either DRM node) for linear ARGB8888; any
  refusal falls back to the copy for good and says why (`why_not`).
- `bz_gpu`: `DmaBuf`, a buffer in device memory of its own exported as a dma-buf
  (`VK_KHR_external_memory_fd`, `VK_EXT_external_memory_dma_buf`, turned on when present);
  `Context.dma_buf` and `Context.drm_nodes` (`VK_EXT_physical_device_drm`). Bindings
  regenerated with the commands and structures this needs.
- Wayland: `zwp_linux_dmabuf_v1` from version 4 (bound up to 5) and its default feedback: the
  format table (read, not mapped; at most 65 536 entries), the tranches' devices and formats;
  anything wrong in them leaves dma-buf off and the window working. `Window.importDmabuf`
  (one round trip, `create` rather than `create_immed`, so a refusal is an answer and not the
  end of the connection), `presentDmabuf`, `dmabufBusy`, `destroyDmabuf`; `Window.layout` and
  `Layout.drawTop` give the surface's layout and our title bar to whoever draws the buffer.
- A test pattern kernel (`kernels.pattern`, integer only: the device and the CPU agree to the
  bit) and `zig build present-demo -- [--mode auto|dmabuf|shm] [--frames N] [--size WxH]
  [--own-decorations]`, which shows it moving and prints what a frame cost.
- Tests: the fake compositor speaks linux-dmabuf (feedback, buffers created or refused, shown
  pixels read from the lent memory); the feedback parser has unit tests and a fuzz target;
  the hostile-events fuzz target covers the feedback and the buffer answers; GPU tests for the
  export and the pattern; live tests (`BAYERZ_LIVE_WINDOW=1`) on the real compositor through
  both paths, clean under the validation layer.

### Not yet
- Explicit synchronisation (`linux-drm-syncobj-v1`): the device's work ends before the commit,
  so nothing is lost but the overlap of the next frame with the compositor's. Per-surface
  feedback (scan-out tranches), modifiers other than linear, and several GPUs (a frame from
  another GPU than the compositor's goes through the copy) are left for later.

### For the 0.9.0 close
- The laptop (UHD 620): `present-demo` through both paths; fuzz the feedback and the new
  events (1M); test-windows (the presenter's copy path is portable, dma-buf Linux only).

## [0.8.5] - 2026-11-28

The window is sharp on high-density screens: on a screen at scale 2 it draws twice the pixels
each way, its title bar and margin included, at the same size on screen. Nothing changes for
the command line.

### Added
- Outputs (`wl_output`, up to 16, bound as they come and released when unplugged): each one's
  integer scale, applied on its `done`. The window takes the largest scale of the outputs it
  is on (`wl_surface.enter`/`leave`), so it stays sharp on each; off every one it keeps the
  scale it had. A compositor with `wl_surface` 6 decides alone through
  `preferred_buffer_scale`. Scales from 1 to 8 (past 8 is 8, zero or less ignored).
- A new scale is a `scale` event with the new geometry: the same logical size, the physical
  size multiplied; frames of the old size are refused as after a resize. The buffer's scale
  (`set_buffer_scale`) is sent with the first frame at a new scale, only then. A content that
  would pass 16 384 physical pixels a side is clamped to fit.
- Our title bar, its edge, glyphs and the resize margin drawn in physical pixels at the scale;
  the pointer, the bar's regions, the window geometry and the window menu stay in logical
  pixels, as the compositor speaks.
- `window-demo` redraws on a scale change and logs it.

### Not yet
- Fractional scales (`wp_fractional_scale_v1`, `wp_viewporter`): later, with the darkroom. An
  output's transform (rotated screens) is not read: buffers are always upright.

### For the 0.9.0 close
- Try the window on a screen at scale 2 (the laptop's screen or a scaled output), both
  decoration modes; fuzz the new output and surface events (1M).

## [0.8.4] - 2026-11-28

The window takes input: mouse, touchpad, keyboard with the system's layout, the clipboard.
Our own title bar comes alive: drag it to move the window, its buttons work, the band around
it resizes. Nothing changes for the command line.

### Added
- Seat (`wl_seat`, the first one): pointer and keyboard made and dropped as the compositor's
  capabilities say. Pointer: enter, motion, buttons (left, right, middle, back, forward),
  leave, in the content's own coordinates; a press on the content keeps the pointer the UI's
  until the last button is released, wherever it goes. Scroll gathered per frame: wheel
  notches (high-resolution `value120`, or the older discrete steps), fingers on a touchpad
  with the stop that ends a gesture, other continuous sources. Pinch (`zwp_pointer_gestures_v1`)
  as `zoom` events, each relative to the previous one.
- Keyboard: the compositor's XKB keymap read (by `pread`, never mapped: a file shrunk under a
  mapping would kill the program), keys named by the layout (on an Italian keyboard the key
  that types `ò` is named by `ò`, which the list of keys lacks: `.unknown`), text from the
  keysym of the level the modifiers choose (AltGr reaches `@ # € [ ]` on the Italian layout;
  Caps Lock where the key's type leaves it to the lock), no text with Ctrl, Alt or Super held.
  Key repeat made here at the compositor's rate and delay (wl_keyboard 4), the wait waking for
  it; modifiers never repeat; repeat stops on release or when the window loses the keyboard.
  A keymap that cannot be read (or short of memory) leaves keys named by their place on a US
  keyboard, typing nothing, the reason in `keyboard.keymap_error`.
- `bz_platform.xkb`: the XKB text keymap parser, untrusted bytes: key codes and aliases, key
  types and their level maps, symbols per group (by name, `Uxxxx` or number), explicit or
  automatic types (XKB's rules), `modifier_map`, interprets with `virtualModifier` (how
  LevelThree becomes Mod5), virtual modifiers with a bit of their own (`Hyper=0x4000`, as
  newer writers say), `repeat`; actions, indicators, geometry skipped with brackets checked to
  pair. Bounded: 1 MiB, codes to 1023, 4 groups, 8 levels, 64 types of 64 entries, 24 virtual
  modifiers, 4 096 key names, 1 024 interprets, brackets 32 deep. Checked against the keymap
  the development desktop sends (Italian, 37 KB, keysyms as numbers): parsed in 7.6 ms (debug).
- `bz_platform.keysym`: names (Latin-1, function, keypad, modifier and dead keys, `Uxxxx`),
  the character each types, the `Key` each names, and a US table by Linux input code.
- Our title bar works: a press moves the window (`xdg_toplevel.move`), a double click
  maximises or restores, a right click opens the compositor's window menu, the three buttons
  act on release over them (close is handed to the UI). An 8-pixel transparent margin around
  it resizes from each side and corner (`resize`), left out of the window's geometry
  (`set_window_geometry`), none when maximised, fullscreen or tiled.
- Cursors through `wp_cursor_shape_manager_v1`: the UI's over the content, resize arrows over
  the margin, the default over the bar; `hidden` hides it (`set_cursor` with no surface).
- Clipboard through `wl_data_device`: `setClipboard` offers our text as UTF-8 (three MIME
  names) against the latest input event's serial (`NoClipboard` before any), writes it to the
  programs that ask without blocking (four at once, SIGPIPE held back and taken); our own is
  read back without a pipe; another program's is read through a pipe (UTF-8 preferred, 2 s at
  most, 1 MiB, sanitised). At most four offers kept; drags are not accepted.
- `window-demo` logs every input event, shows a crosshair on the right half, copies the text
  typed with Ctrl+C and logs the clipboard with Ctrl+V; Escape closes it.

### Changed
- An object of the compositor's that we destroy (a clipboard offer) stays a zombie until the
  compositor reuses its id: an event still on its way to it is dropped, where before it ended
  the connection.
- Events per message: two at most now (a key and its text), the queue read only while both
  fit.

### Not yet
- Dead keys and compose; text from legacy keysyms beyond Latin-1 (Cyrillic, Greek by their
  old codes); IME. Without cursor-shape-v1 the compositor's cursor is left as it is. Touch
  screens, a second seat, drag and drop. The title bar's buttons do not light up on hover.

### For the 0.9.0 close
- Fuzz the keymap parser and the window's new events (1M); try the demo on the laptop's
  touchpad and keyboard, with our title bar (`--own-decorations`).

## [0.8.3] - 2026-11-28

Bayerz opens a window on Wayland: an xdg-shell toplevel shown from shared memory, paced by
the compositor, decorated by it when it offers to and by a title bar of our own otherwise.
No input yet (0.8.4). Nothing changes for the command line.

### Added
- `bz_platform.wayland.Window`, the `Platform` on Wayland: opens over the compositor's socket
  (`wl_compositor` 4 or later, `wl_shm`, `xdg_wm_base`), waits for the first configure, then
  keeps the contract: `wait` with a timeout over the socket and an eventfd (`wake` from any
  thread), a monotonic clock, frames copied into memfd buffers (ARGB8888, up to four alive,
  one reused once the compositor releases it, those of an old size dropped), each shown
  with a frame callback that becomes `frame_ready`; a new size from the compositor is a
  `resize` (acked, the next frame of that size); `close` handed to the UI; pings answered.
  Titles go out whole or cut at a character (1 024 bytes at most).
- Decorations: `zxdg_decoration_manager_v1` asked for the compositor's; when it is absent or
  the compositor wants the client's, a 32-pixel title bar in dark greys with minimise,
  maximise and close drawn at the right (no title text until the font; no interaction until
  input). Fullscreen drops it; the minimum size accounts for it. `own_decorations` asks for
  ours anyway.
- Interfaces: `wl_compositor`, `wl_surface`, `wl_region`, `wl_output`, `xdg_wm_base`,
  `xdg_surface`, `xdg_toplevel`, `zxdg_decoration_manager_v1`, `zxdg_toplevel_decoration_v1`;
  `wl_seat`, `xdg_positioner` and `xdg_popup` are named only, so the requests after theirs
  keep their opcodes.
- What the compositor says is checked: a negative size, a states array that is not whole
  words, a decoration mode the protocol lacks each end the window with its own error, kept in
  `last_error`; `wait` then reports `Disconnected`.
- `Platform.ClipboardError.NoClipboard`: the Wayland window has none until the seat comes;
  `conformance.check` skips the clipboard round trip for it and says so in its report.
- `zig build window-demo` (`-- --own-decorations`, `--seconds N`): a test pattern in a window,
  redrawn at every size.
- Tests: a fake compositor in a thread decodes every request and keeps the buffers'
  memory, so a test reads the pixels the window showed (the title bar, the frame below it);
  frame pacing, buffer reuse, resize, fullscreen, ping, close, wake, titles, missing
  interfaces, a compositor that never answers, forbidden configures, nothing left open after
  close; a fuzz target over any bytes after the window opened; allocation failures while
  opening. `BAYERZ_LIVE_WINDOW=1` runs the conformance check on a real window (passes on the
  development desktop, both decoration modes tried by hand).

### For the 0.9.0 close
- Fuzz the new window target with the Wayland one; run the live window test and the demo
  with our own title bar on the laptop.

## [0.8.2] - 2026-11-28

Bayerz speaks Wayland itself, without libwayland: the wire protocol over the compositor's
socket. No window yet (0.8.3). Nothing changes for the command line.

### Added
- `bz_platform.wayland`: the wire format (every argument type: int, uint, fixed, string,
  array, object, new id, a bind's untyped new id, file descriptor), the interfaces written by
  hand as Zig types (`wl_display`, `wl_registry`, `wl_callback`, `wl_shm`, `wl_shm_pool`,
  `wl_buffer` for now) and a connection: requests buffered and flushed, events read without
  blocking and handed out typed, file descriptors passed both ways (sent as copies, the
  caller keeps theirs; received ones belong to their event).
- What the compositor sends is untrusted: a size no message has, an unknown object or
  opcode, a string without its NUL or with one inside, a length past the message, missing or
  extra bytes, a required object of 0, an object of the wrong interface, a new id out of
  order, a descriptor that never came or descriptors no message claims: each ends the
  connection with its own error, every descriptor received closed. Events still in flight to
  a destroyed object are read and dropped (their descriptors closed) until the compositor
  frees its id. The compositor's own error is kept, made printable.
- Tests over a socket pair with a fake compositor (exact bytes out, typed events in, a
  message split byte by byte, descriptors in order); a fuzz target over the whole reading
  path, with descriptors, that fails on any descriptor leaked; allocation-failure tests. Two
  tests talk to the real compositor when there is one: the registry, the two pixel formats
  every compositor has, a shared-memory pool over a memfd and a buffer in it, all destroyed;
  then a buffer larger than its pool, refused by the compositor with an error naming the pool.

### For the 0.9.0 close
- The fuzz run covers the new Wayland target (30K clean at 0.8.2); `test-windows` still
  builds `bz_platform` (the Wayland code is Linux-only).

## [0.8.1] - 2026-11-28

First step of the window (Phase 8): the contract between a platform and the UI, before any
window exists. Nothing changes for the command line.

### Added
- `bz_platform` (`src/platform`): the interface every platform will keep (Wayland now,
  Windows and macOS later). Events for the pointer, scroll (wheel notches and touchpad
  fingers apart), pinch zoom, keys (named by the keyboard layout, with repeats), typed text,
  focus, resize, scale, frame pacing and close; logical and physical pixels with the scale in
  120ths, so fractional scales convert exactly on every OS; frames, cursor shapes, title,
  clipboard; a wait with a timeout that another thread can end.
- Text from outside (an input method, another program's clipboard) is sanitised: bad bytes
  become U+FFFD, control characters are dropped; text sent out must be valid UTF-8. A fuzz
  target and allocation-failure tests cover it.
- A headless platform for tests: scripted events on a virtual clock, the frames a UI presents
  kept and written as PNG. A conformance check of the rules that need no user (polling,
  waking, timeouts, frame sizes and pacing, clipboard round trip) passes on it and will run on
  each real platform.

### For the 0.9.0 close
- The fuzz run covers the new text target; `test-windows` builds and runs `bz_platform`.

## [0.8.0] - 2026-11-28

Phase 7 (essential modules) closed: highlights, default exposure, white balance, AgX look and
capture sharpening, reviewed and measured with the long gates deferred since 0.7.0.

### Fixed
- A camera preset in the maker note that no picture can be balanced for (a broken note: red
  4 096 times green, or near nothing) failed the whole develop; that preset's standard light
  is used instead.
- `tools/corpus.zig` had not compiled since 0.7.4 and no gate noticed: fixed, and
  `zig build test` now builds the corpus tool and the benchmarks (without running them).

### Checked
- Independent review of 0.7.1-0.7.5 (a subagent): no memory-safety, crash or untrusted-input
  defect; four smaller findings, all fixed with a test. The tiled CPU sharpening is now tested
  with many tiles (420×300, 193×40, 40×193, 385×386; radius 0.3, 0.7, 1.5; masked) against
  whole planes: the same bits. A part developed alone is checked to the bit beyond the
  sharpening's real reach (2·10·r + 1 px), its border allowed to differ, as with feathered
  masks.
- The corpus now also develops every file a second time with an edit: auto white, sharpening
  at its strongest, a masked tungsten stage, +0.5 EV and a look; every value must be finite
  and in range.

### Measured (the close's gates; `docs/benchmarks.md`)
- Whole bench on a quiet machine, three runs and a saved one, v0.7.0 benched alongside from a
  worktree. No regression but `raw.om1_metadata_10k` +16 % (9.8 → 11.4 ms, every run; v0.7.0
  9.8 ms today, v0.7.2 10.1, v0.7.3 11.4): 0.7.3's five camera presets read from the
  maker note, 0.14 µs a file, kept. `kernel.mask_shapes_20mp_mt`, flagged at 0.7.1, read
  −0.2 to +6.7 % over four runs, v0.7.0 alongside the same: the machine. New cases: `highlights_survey` 6.7 ms, `highlights_apply`
  17.0 ms, `white_auto` 3.9 ms, `sharpen` 199.6 ms (16 threads), `agx_look` 1 565 ms (one
  thread). Baseline saved.
- Corpus (1 063 files, `safe`): 0 failures, every ORF/ORI and DNG loaded, developed and
  developed again with the edit; 3 844 s (two develops per file now).
- Fuzz 1M: every target (9 test binaries), no crash, no leak; 72 min.
- `test-windows -fwine`: 509 of 517 tests pass, 8 skipped (seven install tests
  that need Linux links and modes, one download over the network); the GPU tests ran on the
  real card through winevulkan.
- The laptop (Intel UHD 620), round 5, is prepared for the author
  (`test_gentoo_intel_i3/INSTRUCTIONS.md`): Phase 7's modules on CPU and GPU, and where the
  GPU's start-up time goes.

## [0.7.5] - 2026-11-28

Capture sharpening: the softness the lens and the sensor give every picture, undone.

### Added
- Module `capture_sharpening` (base, once, masks, off until asked for): `amount` (0-200 %,
  default 100), `radius` (0.3-1.5 px, the capture blur's size, default 0.7) and `threshold`
  (0-10, advanced, default 1). `bayerz edit FILE on capture_sharpening` turns it on at its
  defaults; `--set capture_sharpening.amount=150` for one render.
- A Richardson-Lucy deconvolution of the luminance (10 steps) with a Gaussian of `radius`;
  each pixel's colour is scaled by how much its luminance changed, so hues stay. Two guards:
  where the local contrast (Sobel of L*, per pixel) is below `threshold` nothing changes, so
  flat areas keep their noise as it was (on an OM-1 sky: the local noise stays 299 at
  threshold 1, 383 at 0); and the result never leaves the range of its 3 × 3 neighbours, so
  no halos. On a rock face it gives back 96 % of what threshold 0 does.
- The first stage after input colour, before white balance stages and exposures; a mask and
  the threshold read the picture before the edit's exposure, and a deconvolution scales with
  the light, so the result does not depend on the exposure. In a smaller view the radius
  shrinks with it, and under 0.25 px nothing is done.
- CPU and GPU. The CPU works in tiles of 192 px with a margin as wide as the passes reach
  (the same bits as whole planes) and blurs eight pixels at a time: +217 ms on a 20 MP render
  (+770 ms at first). The GPU: +37 ms. Bench case `kernel.sharpen_20mp_mt`.

### Changed
- `get` lists a module that runs once only when it is always on or the edit has it: capture
  sharpening shows once it is turned on.

### Known
- Like a feathered mask, a part developed alone (`--region`) sees no neighbours beyond its
  edge: its outer dozen pixels may differ slightly from the whole picture's.

### Close (0.8.0) must cover
- Bench the new case; corpus with sharpening on; fuzz, laptop, test-windows as before.

## [0.7.4] - 2026-11-28

AgX look: contrast and saturation on top of AgX's flat starting picture.

### Added
- Module `agx` takes `contrast` (−100 to 100: +100 twice AgX's own slope at the pivot, −100
  half of it), `saturation` (−100 to 100 %: −100 black and white, +100 twice the colour) and
  `pivot` (−3 to 3 EV from a mid grey, advanced: the tone contrast turns around). All 0 by
  default: AgX's own look, skipped, so unedited pictures are the same bytes (goldens
  unchanged).
- The look sits between AgX's sigmoid and its outset, on the formed values. Contrast is an
  S-curve per channel through the pivot's formed grey, x ↦ x / (a + (1 − a)·x) on each side:
  black, white and the pivot stay where they are, slope a at the pivot and 1/a at the ends (no
  steep toe or shoulder). Saturation around Rec.2020 luma. CPU and GPU (push constants carry
  the look); within 1e-4 of an f64 reference over 200 000 random looks and colours.
- Bench case `kernel.agx_look_20mp`.

### Changed
- Module `agx` moves to section `tone`. `get` lists its three values like any module's.
- Masks' perceptual scale stays AgX's own rendering: a look does not move a mask's ranges.

### Close (0.8.0) must cover
- Bench the new case and the render with a look; corpus, fuzz, laptop, test-windows as before.

## [0.7.3] - 2026-11-27

White balance: one control for the light of the scene.

### Added
- Module `white_balance` (base, repeatable, masks). `preset`: `as_shot` (the default),
  `auto`, `daylight`, `cloudy`, `shade`, `tungsten`, `fluorescent`, `flash`, `custom`;
  `temperature` (2000-12000 K) and `tint` (−150 to 150, above 0 a greener light), each
  setting the preset to `custom`; `adaptation` (CAT16 degree, 0-100 %, marked advanced).
- Presets come from the file first: an OM-1 ORF carries the camera's own (maker note
  WB_RBLevels at 5300, 6000, 7500, 3000 and 4000 K; the decoder now reads them, so the OM-1's
  daylight is its as-shot picture to the bit). Otherwise standard lights: CIE daylight at
  5500, 6500, 7500 and 6000 K (flash), illuminant A, fluorescent F2.
- Temperature and tint on the black-body locus (Krystek's approximation in CIE 1960 uv,
  tint at right angles to it): whites read back to 1e-6 from 2000 to 12000 K.
- Auto: from the raw cells, the black body with the most near-grey cells (likelier near
  daylight), then refined on the near-neutral cells in narrowing windows, kept within a tint
  of 10 of the locus; leaves the shot as it was when nothing in the picture is near grey.
  Against the OM-1's own auto white balance on the 148 files of the archive shot with it:
  2.7° mean, 1.7° median (angle between the multipliers). Read from the RAW, never from the
  view: a part or a smaller picture gets the same balance.
- `bayerz edit FILE pick-white [INSTANCE] X Y [W H]`: an area (or a point) of the upright
  picture taken as neutral, read from the RAW; sets temperature and tint. MCP tool
  `edit_pick_white`.
- A second instance with a mask balances a part lit by another light (a lamp in a daylight
  room): it rebalances its part from the picture's balance, a matrix through the mask
  (GPU kernel `matrix_mask`), before every exposure.
- `bayerz modules --schema` and its JSON mark advanced parameters.
- Bench case `kernel.white_auto_20mp`. Auto reads at most 65 536 cells once: 6.5 ms on the
  OM-1 file (one thread, `fast`), only when `auto` is chosen.

### Changed
- The light chosen is folded into the input colour matrix with CAT16; the raw multipliers of
  the shot stay on the mosaic (demosaic and highlight reconstruction need them) and the
  matrix takes them out, so no light is corrected twice. A white balance without a mask
  costs nothing.
- Default renders do not change (as shot): goldens unchanged, CPU and GPU as before.

### Checked
- GPU against CPU for presets, auto, partial adaptation and masked instances, in views and
  orientations (within 5e-4), under the validation layer; `spirv-val` clean.
- The long gates stay with 0.8.0 (bench, corpus, fuzz 1M, laptop, Windows); the bench gains
  the auto case and should time a masked white balance.

## [0.7.2] - 2026-11-27

The default exposure.

### Added
- Camera database: the default exposure per model (`baseline_exposure`, Adobe's
  BaselineExposure; `camera-entry` prints it). OM-1: +0.37 EV.

### Changed
- Pictures start at their default exposure: a DNG's own BaselineExposure (already read, unused
  until now), otherwise the camera database's. It adds to the edit's exposure, folded
  into the input colour matrix (no cost); named masks read the picture with it, as it is
  shown unedited. OM-1 pictures come out 0.37 stops brighter: `--ev -0.37` gives 0.7.1's
  picture.
- On the reference OM-1 file against the camera's JPEG: ΔE 2000 mean 3.95 → 3.63, 95th
  percentile 17.13 → 13.48, L* −3.47 → −1.41. CPU and GPU agree to the bit.
- The golden renders do not change: their DNG states no default exposure.

### Checked
- No kernel changed. The long gates stay with 0.8.0 (bench, corpus, fuzz 1M, laptop,
  Windows), as recorded at 0.7.1.

## [0.7.1] - 2026-11-27

Highlight reconstruction: the first module of Phase 7.

### Added
- Module `highlights` (always on, before the demosaic, on the raw mosaic): a clipped site
  takes the mean of its neighbours of the other two colours, corrected by each colour's
  chroma, measured once on the unclipped cells within 4 cells of clipping over the whole
  picture. The pink centres of blown skies and lights become white or keep their likely
  colour; a part developed alone (`--region`) is the same to the bit as that part of the
  whole picture. `highlights.method = clip` gives a neutral white with no detail instead.
  CPU and GPU, agreeing within 1e-5.
- Camera database: a measured clipping level per model (`white`). OM-1: 4080.

### Changed
- `bayerz get` and `bayerz modules` list `highlights` (`highlights.method = reconstruct` with
  no sidecar; `get`'s output used to be empty then).
- Cost per 20 MP render on the reference machine: +11.5 ms on the GPU (462.7 → 474.2 ms),
  +19.9 ms on the CPU (811.4 → 831.3 ms).

### Fixed
- OM-1 sites from 4000 to 4079 counted as clipped. The "shoulder from 4000" noted at 0.1.6
  is not real: on 40 files the counts per level are flat up to 4085 and clipped sites spread
  over 4086-4095 (their sum made the 4000-4095 bucket look denser).

### Checked
- `spirv-val` clean on every kernel; the GPU tests pass under the validation layer with no
  message. The long gates stay with 0.8.0 (bench, corpus, fuzz 1M, laptop, Windows), which
  must now cover the new kernel too.

## [0.7.0] - 2026-11-27

Phase 6 (distribution) closed: fixes from its independent review. The long gates (bench,
corpus, fuzz, laptop, Windows) are deferred to 0.8.0 by the author's choice.

### Changed
- `install.sh` stops when it cannot check the signature (minisign missing, or a script with
  no key): `--no-signature` goes on with the SHA-256 alone, after saying what that does not
  prove, and needs curl. It refuses a release older than the installed one unless asked for
  with `--version`.
- `bayerz update` says when the latest signed release is older than the running one, instead
  of "up to date"; `--check --json` has `older`, and `installable` now means the install is
  one it can change.

### Fixed
- An update whose clean-up of old versions failed after the switch removed the version just
  made current, leaving `current` pointing at nothing: clearing old versions is now best
  effort (a warning), and the version `current` points to is never removed.
- After a rollback, an update to the version rolled back from that failed its check left
  `previous` pointing at nothing, in `bayerz update` and in `install.sh`: the kept folder is
  set aside and comes back.
- Two updates (or an update and a rollback) at once could remove each other's folders: one
  holds `ROOT/.lock`, the other stops.
- Downloads had no timeout: a server that stopped answering held `bayerz update` forever. It
  gives up after 30 s without a byte.
- `install.sh`: a link left by a stopped run could make `current` point at the old version;
  wget downloads are bounded in size.
- A version link longer than its buffer was read cut short, as another name.
- `release.unpack` sized its buffers from the archive's header, before any byte arrived.
- `bayerz-sign`: the secret key and scrypt's work memory are wiped; the password is read key
  by key, so Ctrl-C (or Ctrl-D) at the prompt stops at once with the echo back on (it used to
  wait for Enter); backspace and Ctrl-U still edit it. Tried in a pseudo-terminal.
- Messages: a malformed but signed `SHA256SUMS`, and two archives for one platform, are named
  as such.

### Checked
- Tests for each finding: an undeletable stale folder, a failed update after a rollback, a
  lock held, a server that accepts and never answers, an older release, a link too long, a
  header claiming 200 MiB, scrypt's frees all zeroed; `install.sh` without minisign, with
  `--no-signature`, with a stale `.current.new`, on an older release, and on a broken copy of
  the previous version. The stale-link and header tests fail on the previous code.

## [0.6.7] - 2026-11-27

The first update: published to try `bayerz update` from 0.6.6.

### Changed
- `bayerz help`: the commands and options wrap at 80 columns, a long summary going on under
  its own column (`edit`, `compare` and `mcp` ran past it).

### Fixed
- The help's wrap kept no spaces within a line, so it could not lay out columns: they are
  kept now, trailing ones dropped.

### Checked
- Tests: the overview fits 80 columns and continues under the summary column; spaces within a
  line survive the wrap.

## [0.6.6] - 2026-11-27

The release key, and the first release published on GitHub.

### Added
- The release public key (ID `238D0F9875368EC6`) in `src/dist/bayerz.pub`, built into
  `bayerz` for `bayerz update`, in `install.sh`'s `PUBKEY` and in `docs/release.md`.
- The repository is public; the idea, architecture and roadmap notes are no longer part of
  it.

### Checked
- Tests: `install.sh` carries the key the program is built with; the installer's tests swap
  in the test key whatever key the script holds.

## [0.6.5] - 2026-11-27

Fixes from the author's hand test of 0.6.4.

### Changed
- `bayerz help COMMAND` wraps its text at 80 columns and splits the long helps into sections
  (`edit`: changes, mask parts, channels, mask settings; `render`: output, edit, many files;
  also `compare`, `preset`, `analyze`; the device options of the commands that develop), one
  item per entry with its explanation indented under it. `--json` and the MCP tools carry the
  same text, line breaks included.

### Fixed
- `install.sh --from`: an archive that does not match its SHA-256 no longer says "Try again
  later." (nothing was downloaded): it says to download the release files again.

### Checked
- Tests: every command's help fits 80 columns; the wrap keeps line breaks and indents and
  counts characters, not bytes (ΔE); `install.sh --from` on a damaged archive gives the new
  advice and never the old one.

## [0.6.4] - 2026-11-27

Build from source, the last step of the distribution phase.

### Added
- The build stops at once on any Zig but the one `build.zig.zon` names (`minimum_zig_version`,
  read but not enforced by Zig itself), older or newer, dev builds included, with one line
  saying which version to get. Checked with Zig 0.17.0 installed side by side.
- README, "Build from source": `git clone --branch vX.Y.Z`, `zig build -Doptimize=fast`, what
  it needs (that Zig only; the Vulkan driver to use the graphics card), the two programs kept
  side by side, a build left alone by `bayerz update`.
- Test (`zig build test`): the README's clone tag, version badge and Zig version follow
  `build.zig.zon`, so a release cannot ship stale build steps.

### Fixed
- `zig build release` writes to `zig-out/release/X.Y.Z/`: the shared `zig-out/release/` kept
  older versions' archives, which the documented upload would have published too.

### Checked
- By hand: a fresh clone built with an empty Zig cache, as the README says (176 s on
  the Ryzen 7 5700G); the built `bayerz` renders on the GPU and `update` leaves it alone (exit 4).
- `install.sh --from` on local 0.6.3 and 0.6.4 release folders, in a scratch home: install,
  install over (0.6.3 kept as `previous`), `bayerz update --rollback` both ways.

### For the 0.7.0 close
- The README's clone command run against GitHub once the repository is public.

## [0.6.3] - 2026-11-27

The installer. Online with the first published release, like `bayerz update`.

### Added
- `install.sh` (POSIX `sh`, at the repository's root, meant to be read first): installs for
  the user, never as root, into `~/.local/share/bayerz` (`$XDG_DATA_HOME/bayerz` when set) in
  the layout `bayerz update` changes, and links `~/.local/bin/bayerz`. Picks the v3 archive
  when the processor has AVX2, else v2; downloads over HTTPS only (curl or wget); checks the
  signature with `minisign` when installed (exit 3 when it does not hold), otherwise says what
  the SHA-256 alone does and does not prove; checks the SHA-256 and that the archive holds
  exactly its three files; runs the new `bayerz version` before switching; keeps the version it
  replaces as `previous`; never overwrites a `bayerz` on the PATH that is not its own; tells how
  to put `~/.local/bin` on the PATH (sh, bash, zsh, fish). `--version X.Y.Z`, `--from DIR`.
  Colours only on a terminal, `NO_COLOR` honoured.
- Tests (`zig build test`): the script under dash, in a scratch home, on releases signed with a
  test key and checked by a stand-in `minisign` built on bz_dist: installs, installs over,
  re-runs; refuses a forged signature, a damaged archive, an extra file, a program that does
  not run, a foreign `~/.local/bin/bayerz`; the key in the script must be the program's.
  Checked by hand on the real 0.6.2 release archives: the installed `bayerz` reads an ORF
  through its helper.

### For the 0.7.0 close
- The first real install from GitHub, with minisign, on this machine and the laptop.

## [0.6.2] - 2026-11-27

`bayerz update`: signed updates, both programs switched in one step, the previous version
kept. Usable once the first release is published (the repository public, the release key in
`src/dist/bayerz.pub`).

### Added
- `bayerz update [--check | --rollback]`: downloads `SHA256SUMS` and its signature over HTTPS
  (std's TLS and the system's root certificates; redirects followed by hand, each to HTTPS;
  every download bounded), checks the signature against the built-in key before reading the
  list, takes the archive for its own platform only when newer than itself, checks its
  SHA-256, unpacks exactly the three files, runs the new `bayerz version` before switching,
  then points `previous` and `current` with one rename each. `--check` only looks;
  `--rollback` swaps the two. Never runs on its own; not an MCP tool. Exit code 4 for a copy
  it must not touch, 3 for a signature or checksum that does not hold, 1 for the network.
- The install layout it works on (made by `install.sh` in 0.6.3): `ROOT/versions/X.Y.Z/`,
  `ROOT/current`, `ROOT/previous` (`docs/release.md`). Any other copy (a package manager's,
  by hand, a build) is left alone: judged by the program's real path and the `current` link.
- `bz_dist`: release versions, the signed latest archive per platform, the archive
  unpacker (allocation-failure test, fuzz target), the install layout (stage, activate,
  prune, rollback; files and folders synced), downloads behind an interface (HTTPS, or a
  table in tests). `SHA256SUMS` lines can be walked.
- Build: `src/dist/bayerz.pub`, when present, is built into the program (a malformed key
  stops the build); without it `update` says it cannot check anything.

### For the 0.7.0 close
- Fuzz 1M includes the release-archive target. `test-windows -fwine` already passes at 0.6.2
  (452 of 455, the 3 install tests skipped: they need symbolic links).
- The first real update, end to end, once a release is published.

## [0.6.1] - 2026-11-27

Release builds: reproducible, checksummed and signed in minisign's format. Not published yet:
they go online with `bayerz update` and the installer.

### Added
- `zig build release -Drelease-time=SECONDS`: `bayerz-X.Y.Z-linux-x86_64-v3.tar.gz` (AVX2,
  as fast as a native build), `-v2` (no AVX2: the CPU render of a 20 MP OM-1 file takes 1.59 s
  against 0.83 s; on the GPU 0.51 s against 0.47 s; same bytes) and `SHA256SUMS`, in
  `zig-out/release/`. ReleaseFast, stripped, glibc 2.28 or later, fixed file time, owner and
  modes: two builds from different folders with empty caches gave the same `SHA256SUMS`.
- `bz_dist`: minisign public keys, signatures (prehashed Ed25519 only, both signatures
  checked, comments ≤ 1 024 bytes) and encrypted secret keys (scrypt at minisign's cost, files
  asking more refused); `SHA256SUMS` lookup (≤ 256 lines, duplicates refused). Tested on keys
  and signatures made by minisign 0.12; fuzz target.
- `zig build sign -- keygen | sign | verify` (`tools/sign.zig`): password read from the
  terminal with echo off, keys never overwritten, a signature verified before it is written.
  minisign verifies its signatures and signs with its keys.
- `docs/release.md`: what is published, how to check it, the key's keeping, the procedure.
- `zig build test-windows -fwine`: the engine's tests built for Windows and run under Wine
  (434 tests, the 42 GPU ones on the real GPU through winevulkan). A gate of every minor
  version from 0.7.0; the sandbox, the CLI and the executables come with the Windows port.

### Changed
- The Vulkan loader opens through a small library wrapper: `std.DynLib` on Linux, the Win32
  loader on Windows (Zig 0.17.1's `std.DynLib` has none), searching only System32 for
  `vulkan-1.dll` so a planted DLL of that name is never picked.

### For the 0.7.0 close
- The laptop rebuilds the release from the same commit: its `SHA256SUMS` must be identical.
- Fuzz 1M now includes the `bz_dist` target.

## [0.6.0] - 2026-11-26

Phase 5 closed: edits as data. Modules with typed parameters, edits kept in sidecars with
history, undo and variants, masks drawn and parametric on the CPU and the GPU, analysis and
comparison, batch export, presets, an MCP server; all of it from the command line.

### Fixed (independent review of Phase 5, each with a test; details in `docs/buglog.md`)
- A hostile sidecar or preset could hang the reader (fields checked pairwise for duplicates):
  the ZON reader now takes 64 fields per object and 2 M values per document; a module may not
  declare more than 64 parameters (compile-time check).
- A batch whose output failed (a closed pipe, a full disk) returned before its stages, freeing
  memory they still used: it now stops, drains, waits, then reports the error.
- `preset` history entries now fold with `replace` ones (16 kept), so a sidecar stays writable.
- MCP: `preview` and `compare` are no longer marked read-only (they can write a file); a
  positional argument starting with `-` is refused.
- `edit set` no longer leaks when the edit refuses a change; the batch's JSON message keeps the
  start of a file name; shapes need a size of 0.0001 of the picture at least (no NaN weights).

### Measured (the close's gates; `docs/benchmarks.md`)
- Whole bench on a quiet machine, twice, with `v0.5.0` benched alongside: no regression is
  Phase 5's; `gpu.render_20mp` −51 % (the kept base); new cases `kernel.mask_*` (with
  `mask_shapes`, added now), `analysis.*`. Baseline saved again.
- Batch of 100 real OM-1 files to JPEG: 15.0 s on the GPU (0.15 s per photo), 58.7 s on the CPU.
- Fuzz 1M, corpus (1 063 files), golden, memcheck, tests in debug and safe.
- The laptop (Intel UHD 620), round 4: builds, every test passes (42 GPU tests run, none
  skipped), CPU and GPU pictures agree as on AMD, masks and shapes included; `render` is slower
  there on the GPU than on the CPU without masks (3.2 s against 2.2 s) and twice as fast with them
  (bug log, open); its bench did not build at that commit (the case fixed here) and is to be run
  again.

## [0.5.11] - 2026-11-26

Presets, and switching an adjustment off without losing it.

### Added
- **On and off**: every instance has a switch, the pseudo-parameter `enabled`. `bayerz edit FILE
  off INSTANCE...` / `on INSTANCE...` (the same as `set INSTANCE.enabled=false|true`, recorded so
  in the history, undone like any change; only instances the edit has). Off, an instance keeps its
  values and does nothing: `modules.plan` leaves it out, `Edit.hash` ignores its values. Modules
  declare `always_on` (checked at compile time, with `enabled` reserved as a parameter name): the
  demosaic and AgX cannot be switched off. `get` prints `INSTANCE.enabled = false` for an
  instance off (and `get FILE INSTANCE.enabled`), JSON has `enabled` on every instance;
  `modules` shows "always on" / "switchable" (JSON `always_on`).
- **Presets**: `bayerz preset save NAME FILE [--modules M,...] [--variant V] [--force]`, `apply
  PRESET FILE... [--variant V]`, `list`, `show PRESET`, `delete NAME`. A preset keeps the
  instances of the modules chosen (all by default), with their masks and switches, and the named
  masks they use (`Edit.extract`); it lives in `$XDG_CONFIG_HOME/bayerz/presets/NAME.bzp` (else
  `~/.config/bayerz/presets`). Applying merges it (`Edit.merge`: its instances and named masks
  replace those of the same name, others are added, the rest of the edit stays) as one history
  entry, `.preset = .{ .name, .edit }`, which keeps what the preset held then. A preset file can
  be given by its path (shared presets), read as untrusted input: `bz_edit.Preset` (1 MiB at most,
  every field known and checked, fuzz target). Applying to several pictures saves each one; a
  failure does not stop the others (exit code: the first failure's).
- `cli.Setup.config_dir` / `Context.config_dir` (from `XDG_CONFIG_HOME` or `HOME` in `main`;
  null in tests and without a home), passed on by the MCP server.
- MCP tools `edit_off`, `edit_on`, `preset_list`, `preset_show`, `preset_save`, `preset_apply`
  (twenty tools).
- Tests: the switch in the edit (plan, hash, normalize, base refused, clone, check), switches and
  presets in a sidecar's history (written, read back to the same bytes, replayed, one undo
  step), preset files (extract, merge, round trip, refusals, out of memory, fuzz), `edit off/on`
  with `get`, the `preset` command end to end and its refusals.

### Changed
- Sidecar schema 4 (`.enabled = false`, `.preset` entries): an older Bayerz says the sidecar is
  newer instead of tripping on an unknown field. Schemas 1 to 3 read as before.
- `edit`'s actions: set, remove, off, on, mask, named-mask, undo, redo.

### Not done (noted)
- Quick gates only (fuzz, corpus, bench and the laptop at 0.6.0, with the new `Preset` fuzz
  target). The GUI's switch and preset panel come with the module panels (0.10.3).

## [0.5.10] - 2026-11-26

Drawn masks: a gradient or an ellipse says where an adjustment acts, alone or with the ranges.

### Added
- Shapes in masks, on the CPU and the GPU: **gradient** (no effect at its first point, full at its
  second and beyond, eased between) and **ellipse** (full inside, fading out over `soft` × its
  radii, turned by `angle` degrees clockwise). Positions are fractions of the upright picture
  (0 0 top left, 1 1 bottom right), sizes fractions of its longer side, so a circle stays round
  and a shape stays on its spot of the photo whatever the camera's orientation, in a part
  (`--region`) and at any size (`preview`). They combine with ranges and named masks by the same
  add / intersect / subtract, and the refinements apply to them too.
- `kernels.mask.Shape`, `Place` (where a view's pixels lie in the upright picture: part, size and
  orientation as one affine map, `develop.Resolved.place`), `drawn` (a shape as two affine
  functions of the pixel position, made once on the host) and `shapeWeight` (per pixel, shared by
  the CPU and the GPU entry point `mask_part`, whose push constants gained the picture's width and
  the shape's coefficients; `partWeight` reads them field by field).
- Words: `gradient X1 Y1 X2 Y2` and `ellipse X Y RX RY [angle A] [soft S]` in `bayerz edit FILE
  mask` / `named-mask`, printed back the same by `get`; checked as the sidecar checks them. `edit`'s
  help and the MCP `edit_mask` description give examples.
- Tests: gradient and ellipse weights (ends, middle, roundness on a wide picture, angle, hard and
  soft edges), shapes combined with ranges, the place of every orientation and view against
  `Orientation.map`, a part developed alone equal to that part of the whole with shapes (1e-5), the
  device against the CPU with shapes in three orientations and three views, a rendered gradient
  acting on the upright top half only (normal and turned files), words both ways and their
  refusals; the fuzz target reads shapes.

### Changed
- `develop.finishInPlace` takes the view's `Place` instead of its scale; `kernels.mask.evaluate`
  too. `modules.plan` no longer refuses shapes (`MasksUnsupported`, `plan.drawn` and
  `sidecars.refuseDrawn` removed).

### Not done (noted)
- Fuzz and corpus run at the block's close (0.6.0) from now on, with the bench and the laptop:
  this patch ran the quick gates (fmt-check, test debug and safe, golden, memcheck), `spirv-val`
  on `mask_part` and the GPU tests under the validation layer (clean). The cost of a shape on the
  GPU is not measured yet (bench at 0.6.0).

## [0.5.9] - 2026-11-26

Parametric masks: an instance acts where its mask says, on the CPU and on the GPU.

### Added
- `kernels.mask` (`src/kernels/mask.zig`): masks on pixels. Ranges (trapezoids, `invert`) on
  luminance, R, G, B on a perceptual 0-100 scale, how light the value looks in the finished
  picture (CIE L\* of AgX's rendering of a grey of that light: 0 black, an 18 % grey about 53, a
  stop over 66, three under 16, white about 100), on Oklab hue (degrees, past 360 for the reds;
  a colour under chroma 6 is in a hue range only in part, a grey not at all) and chroma (×250, 0-100). Parts combine by add (union),
  intersect (×), subtract; named masks are planes made once. Refinements in this order: feather
  (a guided filter on the perceptual luminance, radius in full-size pixels), blur (three boxes, σ),
  contrast (-1..1, keeps 0, ½ and 1); opacity. Box filters by running sums restarted every block
  (rounding never builds up). CPU driver `evaluate`, `applyExposure`.
- The chain runs masked instances: `develop.Options` gains `named` (masks evaluated once after
  input colour, read as before any exposure, so a named mask is the same zone whatever the
  exposures) and `stages` (from the first masked exposure on, each instance in order, so each mask
  reads its instance's input; the unmasked ones before it stay folded into the input matrix, as
  before). `finish` takes the view (`Resolved.scale`: radii shrink with smaller views).
- GPU entry points `mask_part` (one dispatch per part), `mask_refine` (guide inputs, coefficients,
  apply, spread, gather, curve), `box` (a running sum per row or column), `exposure_mask`; the
  pipeline binds named masks, a scratch mask and two work planes only when the edit needs them.
- `modules.plan.make` (replaces `plan.options`): a `Plan` owning the kernels' form of the edit.
  Gradients and ellipses are refused for now ("drawn masks … not supported yet": 0.5.10).
- Mask refinement in the edit and the sidecar: `Instance.refine`, `NamedMask.refine`, history
  ops `mask`/`named_mask` with `.refine` (written only when set: older sidecars read the same).
- `bayerz edit FILE mask INSTANCE [PART...] [feather R] [blur R] [contrast C] [opacity O]` and
  `edit FILE named-mask NAME ...`: masks in words (`src/cli/mask_words.zig`: `add luminance 45 55
  100 100 intersect hue 340 350 370 380 invert subtract mask sky`), one history entry each,
  undone like any other; a mask quoted as one argument works too. `bayerz get` prints them back
  in the same words (`named-mask NAME = ...` first, `mask INSTANCE = ...` before an instance's
  values; JSON `named_masks` and each instance's `mask`). MCP tools `edit_mask` and
  `edit_named_mask` (fourteen tools). `edit FILE remove named-mask:NAME` (refused while an
  instance uses it). `edit`'s help lists where the hues fall (red ≈ 30°, yellow 110, green 140,
  cyan 195, blue 265, magenta 330).
- Bench cases `kernel.mask_ranges_20mp_mt`, `kernel.mask_feather12_20mp_mt`,
  `kernel.mask_blur4_20mp_mt` (measured with the block at 0.6.0). One-off timings in
  `docs/benchmarks.md`: on the GPU a mask of ranges costs ~7 ms on 20 MP, a feather ~63 ms, a blur
  ~108 ms.
- Tests: the scale, channels against Oklab in f64, angles, trapezoids (hue wrap, hard edges,
  greys), combining, contrast, box against brute force, feather following the picture's edge,
  blur, exposure through a mask, out of memory; the plan (folding, stages, named masks once,
  shapes refused); words both ways and every refusal, a fuzz target; edit/get round trips and
  out of memory; the device against the CPU with every channel, named masks and refinement at
  full size, on a part and at a third (measured 1.5e-4 at most in sRGB-encoded values, an 8-bit
  step being 3.9e-3), under the validation layer; `spirv-val` clean.

### Changed
- `get` prints an instance's mask and opacity as a `mask` line instead of a `#` comment.
- `edit` says when `mask` created a new instance (JSON `added`); an empty mask prints as
  "(the whole picture)"; a malformed mask is refused with its reason (`pipe.mask.problem`);
  sidecars with gradients or ellipses are refused naming the instance.

### Fixed
- `compare` gave ΔE ~20 for any change since 0.5.5: the Lab converter's linear table left one
  entry in four encoded (buglog). This was also the "GPU compare differs with blur" the tester
  saw.
- Found by a tester subagent using the commands like a photographer: the luminance scale (the
  first one, straight in stops, put real photos between 30 and 66), grey pixels speckled by
  hue ranges (chroma threshold 3 → 6), `nan` refused with a clear message.

### Not done (noted)
- A mask refined over more than 16 pixels may differ a hair at the border of a `--region`
  (buglog).
- On the CPU several feathered instances cost time (5 instances: 3.3 s), mostly fresh planes.
- MCP: `preview` reports a passing file that is already deleted; `edit_set` takes `changes`
  while `render`/`preview` take `set`.
- A big lift on a narrow range can invert tones; contrast −1 lowers a partial selection (both by
  definition; maybe a hint in the help).
- For the 0.6.0 close: bench cases `kernel.mask_*`, the laptop (GPU kernels added).

## [0.5.8] - 2026-11-26

An MCP server: AI agents use Bayerz through the same commands as people.

### Added
- `bayerz mcp`: Model Context Protocol over stdio, JSON-RPC 2.0, one message per line
  (`src/cli/mcp.zig`). `initialize` (protocol versions 2024-11-05 to 2025-11-25, the newest when
  the client's is unknown; server instructions for agents), `ping`, `tools/list`, `tools/call`;
  notifications get no answer, batches and non-objects are refused (-32600), unknown methods
  -32601, bad params -32602.
- Twelve tools, each a CLI command: `info`, `modules`, `get`, `edit_set`, `edit_remove`,
  `edit_undo`, `edit_redo`, `variants`, `analyze`, `compare`, `render`, `preview`. A tool's
  description is its command's summary and help; its input schema is declared once next to it
  (`additionalProperties: false`; the `changes`/`set` object's description lists every module
  parameter and range, generated from the modules); its arguments become the command's
  (checked first: unknown, missing and mistyped arguments are a tool error that names them); the
  command's `--json` document is the result (`structuredContent`), and a failing command is a
  tool result with `isError` and its message. `preview` returns the JPEG inline (a passing file
  in `TMPDIR`, removed after) as well as the document. Annotations: read-only tools say so.
- `cli.Setup.in` (standard input) and `temp_dir` (`TMPDIR`, else `/tmp`).
- Tests: the protocol's answers and errors, `tools/list` against the command table, the
  argument-to-command-line mapping of every kind, real calls on a DNG (edit, read back, preview
  decoded as JPEG, the passing file gone, a failure's message), the stdio loop (a last line
  without newline, a line over 4 MiB), a fuzz target (any bytes: nothing or one line of JSON),
  out of memory at every allocation of three requests (always one JSON answer, no leak).

### Fixed
- (Before release) the server took a command's in-memory output running out of memory for its
  own stdout failing; it is now an "out of memory" answer.

## [0.5.7] - 2026-11-26

Batch export: many RAW files at once, the machine kept busy and within its memory.

### Added
- `bayerz render FILE... -o DIR` (several files, or `-o` a directory or ending in `/`):
  `DIR/NAME.jpg` (or `.png`, `.tif` with `--format`) for each, each with its own sidecar, or
  `--edit`'s, or none; `--set`, `--ev`, `--variant`, `--size`, `--quality`, `--depth` apply to
  every file (`--region` is for one). `src/cli/batch.zig`: decoders on one shared pool of
  helpers → bounded queue → one developer (one GPU context and pipeline for every file) →
  bounded queue → encoder → results printed as files end. `--jobs N` (decoders) and
  `--memory-limit SIZE`; the plan is the first line (JSON: `batch.plan`). A file that fails
  does not stop the others (its reason names it); exit 1 when any failed or was not done.
- Ctrl-C: `cli.Interrupt`, armed by a batch, set by a SIGINT handler in `main`: new files stop,
  the finished ones are kept (written whole or not at all), the rest listed; a second Ctrl-C, or
  Ctrl-C in any other command, ends at once (exit 130).
- `reading.decodeWith` / `batchPool` (one pool for many files), `developing.Session.of` /
  `retarget`, `render.applyChanges` / `writePicture` / `Format.extension`.
- Tests: three files with one sidecar (the others equal to `render` of one file, byte for byte),
  a damaged file among good ones, clashing names refused before anything is written, options of
  one mode refused in the other, an interrupt before the first file; `Plan.make`, `parseSize`,
  `/proc/meminfo`.

### Measured (busy machine; the real benchmark comes with 0.6.0)
- 12 OM-1 files, 20 MP to JPEG: 2.2 s on the GPU (0.18 s a file, against 0.46 s for one
  `render`); at 2000 px, 1.2 s. On the CPU, 0.7 s a file.

### Due at 0.6.0
- The laptop (new GPU kernels of 0.5.6, batch on shared memory) and the whole bench, with the
  batch benchmark on 100 OM-1 files and the `analysis.*` cases.

## [0.5.6] - 2026-11-26

Parts of the picture, small pictures, and the first half of the chain kept between develops.

### Added
- `kernels.scale`: a part of a picture at a smaller size, each pixel the mean of the area it
  covers (box filter, exact at any ratio; area borders in whole numbers), CPU driver and GPU
  entry point sharing `scale.pixel`. `kernels.demosaic.superpixelAt` shared by the CPU's
  `superpixel` and a new GPU entry point (one pixel per 2 × 2 cell).
- `kernels.develop.View` (a part of the camera's picture and a size, in the sensor's orientation)
  and `Resolved`; `developView`; the chain split into `base` (normalise, white balance, demosaic
  or superpixels at half size or less, the part cut and scaled: what no edit changes yet) and
  `finish`/`finishInPlace` (input colour with the exposure, AgX). A part is developed with a
  margin of 16 real neighbours (within the camera's picture), so it is the same pixels as in the
  whole picture, to the bit (tested for every orientation). `develop.identity`: what tells one
  image from another for a cache.
- `bz_gpu.Pipeline`: `developView`, `renderView`; the last base stays in device memory and is
  reused when the same view of the same image is developed again (`forget` frees it); the
  first half's planes are freed before the second half runs.
- `render --region X,Y,W,H` (in the upright picture) and `--size N` (longest side; never
  enlarges). `bayerz preview`: `render` at 1568 px on the longest side and JPEG quality 85 by
  default, every other option the same. The CLI session keeps the CPU's base when a command
  develops twice (`compare`).
- GPU tests: superpixels equal to the CPU's bit for bit; `scale` within 2e-6 at whole, odd and
  identity ratios on a part; views and the kept base against the CPU (all clean under the
  validation layer). `test_gentoo_intel_i3/INSTRUCTIONS.md` step 7 for the laptop.

### Changed
- `render`'s messages name the command that runs (`render` or `preview`).

### Fixed
- (Before release) the GPU's `scale` let a neighbour into the mean: the device's division is not
  exact (buglog, GPU surprises).

## [0.5.5] - 2026-11-26

Analysis from the command line: what the sensor clipped, the tones of the developed picture,
and how an edit changes it.

### Added
- `bz_analysis` (`src/analysis/`): `sensor.clipping` (the crop's photosites at or over the white
  level, per colour), `tones.measure` (on a developed RGB raster: 256-bin histograms of R, G, B
  and L*; pixels with a channel near white, ≥ 98 % of the scale, or near black, ≤ 2 %, and with
  all three; L* mean, median, 1st and 99th percentiles), `difference.compare` (ΔE 2000 of every
  pixel: mean, median, 95th percentile, largest; mean L* change; pixels over a threshold, their
  share and bounding rectangle; rectangles to ignore; optional difference picture: dim grey
  where the two agree, yellow to red where they differ, shaded by lightness). Parallel over
  bands, partial results merged; ΔE through `core.color.deltaE2000` (f64) from a 16-bit sRGB
  decoding table.
- `bayerz analyze FILE [--variant NAME] [--set KEY=VALUE]... [--no-sidecar] [--backend]
  [--device]`: the sensor's clipping and the picture's tones as developed with its edit; the
  share of pixels per tenth of L* (bars on a terminal); `--json` with the histograms.
- `bayerz compare FILE [A [B]] [--set KEY=VALUE]... [--threshold DE] [--ignore X,Y,W,H]...
  [-o DIFF.png]`: the original against the current variant (or against A), or A against B;
  `--set` changes the second side for this run. Reports match, ΔE, the pixels that differ and
  where, lightness change, highlights and shadows before and after. Developed once each from
  one decode (on the GPU when it can).
- Bench cases `analysis.tones_rgb16_20mp`, `analysis.compare_rgb16_20mp` (measured with the
  whole bench at 0.6.0: from now on benchmarks run at the end of each block, not per patch).

### Changed
- `src/cli/developing.zig`: decode once, develop many times, GPU with CPU fallback, failures
  reported alike; `render` uses it (its output is unchanged). The test DNG builder moved to
  `src/cli/testing.zig`.

### Decided
- Comparing with images made elsewhere (PNG/TIFF/JPEG readers) and the odiff benchmark moved
  after 1.0, until needed: `compare` works on the RAW file itself, the original against its edit.

## [0.5.4] - 2026-11-26

Editing from the command line: set, remove, undo, redo, and read every value back.

### Added
- `bayerz edit FILE [--variant NAME] set KEY=VALUE...`: each change one entry of the variant's
  history, all of one run saved together or none (a bad one refuses the run). `KEY = VALUE` as
  three words is taken too, so a line of `get` can be pasted back. Values are stored in one
  spelling (`+0.50` is recorded as `0.5`). `edit FILE remove MODULE[:INSTANCE]...`: takes an
  instance out (a module that runs once goes back to its defaults).
- `edit FILE undo [N]` and `redo [N]`: undo moves back along the history without losing it
  (redo brings the changes back; a new change drops what is left to redo). A change made to the
  sidecar by hand is recorded first and is the first one undone. The report says how many
  changes are left to undo and to redo; asking for more than there is changes nothing (exit 1).
- `bayerz get FILE [KEY...] [--variant NAME]`: every parameter of the edit, defaults included,
  one `key = value` line each in pipeline order (modules that run once always, each instance of
  a repeatable one); KEY narrows to a parameter or an instance, in the order given. Aligned in
  columns, a blank line between instances, only when stdout is a terminal. `#` lines tell an
  instance's mask and opacity. `--json`: instances with typed values.
- `bayerz modules [--schema]`: the modules in pipeline order with section, repeatable, masks;
  `--schema` adds each parameter's type, range or choices, unit, default and doc. `--json` is
  always the full schema, generated from the module declarations (the base for the MCP server
  and the GUI's panels).
- Sidecar schema 3: `.undone = N` per variant (written only when not 0) and `.remove` history
  entries. Schemas 1 and 2 still read; files are written back as 3.
- `bz_pipe.param.write`/`writeFloat` (values spelled as they are read), `Edit.normalize`,
  `Edit.remove`, `Edit.writeKey`; `Variant.undo`/`redo`/`undoable`/`redoable`/`inEffect`.
- Tests: edit then render gives the same file as `render --set`, and undone gives the plain one;
  `get` output fed back to `edit set` gives the same edit; out of memory at every allocation of
  `edit` and `get` (reported, the sidecar left whole); a fuzz target for `KEY=VALUE` (what is
  accepted is spelled one way, which is accepted again by both `normalize` and `set`).

### Changed
- `cli.run` takes a `Setup` (`decoder`, `terminal`) instead of the decoder alone.
- `variant list` counts the changes in effect and says how many are undone (`"undone"` in JSON).

### Fixed
- The count of `replace` entries when folding the history was the sum of two 1-bit values: a
  hand edit followed by a `replace` change would have overflowed it (no caller did that yet).

## [0.5.3] - 2026-11-24

Variants: several named edits of one picture in its sidecar.

### Added
- Sidecar schema 2: `.current` and `.variants`, each variant named (`"natural"`, `"punchy"`)
  with its own edit, base and history. Schema 1 files still read, as the one variant `default`,
  and are written back as schema 2. `Sidecar.create` (a copy of another variant, history
  included: a snapshot of it, made current), `select`, `delete` (never the last); at most 32
  variants; names as instance names. `Sidecar.serialize` refuses a sidecar over 16 MiB, so
  nothing is written that could not be read back.
- `bayerz variant FILE [list | create NAME [--from VARIANT] | switch NAME | delete NAME]`: the
  first command that writes a sidecar, created when needed and replaced only once complete
  (atomic). The picture must exist; a sidecar that cannot be read is reported and left as it is.
  `--json` for all of it.
- `bayerz render --variant NAME`: develops that variant instead of the current one. The output
  line and the JSON name the variant used.

### Changed
- `bz_edit`: what was `Sidecar` (an edit and its history) is now `Variant`; the sidecar's
  reading and writing moved to `src/cli/sidecar.zig` for the commands that share them.

## [0.5.2] - 2026-11-24

Sidecars: the edit of a picture kept next to it, as plain text.

### Added
- `bz_edit` (`src/edit/`, built with safety checks in every mode, like the RAW parsers).
  `Sidecar`: the edit, its history and the base the history starts from, in ZON (`IMG.ORF.bz`),
  with a schema version (1). Writing is canonical: one field order, every parameter written
  (defaults included, so a default changed later cannot change an old edit), numbers as the
  shortest decimal that reads back to the same `f32` (exponent form when that would be long),
  so a `git diff` of two sidecars shows only what changed. History: one entry per change, with
  its time (`.at = "2026-11-24T10:12:00Z"`) and the change itself (`.set = "exposure.ev=0.7"`, a
  mask given to an instance, a named mask, or `.replace` with a whole edit); replaying it on the
  base gives the edit. A change made outside Bayerz (the file edited by hand) enters the
  history as a `replace` before the next change, so nothing is lost; past 1 000 entries or 16
  replaces the oldest fold into the base. `apply` changes nothing on error; `replay(n)` gives the
  edit after n changes (for undo, later).
- Reading treats a sidecar as untrusted: at most 16 MiB; our own reader of the ZON subset used
  (fields, lists, plain ASCII strings without escapes, decimals, `.tags`, `true`/`false`, `//`
  comments; nesting at most 16 deep; names, strings and numbers bounded); every field known and
  given once (missing ones take their defaults), every value checked, the history replayed. A
  newer schema is refused as such. Errors carry the offset: `render` reports `FILE:LINE:COLUMN:
  reason`, at the instance or value at fault. Allocation-failure tests; fuzz target that also
  checks that whatever is accepted is written back canonically (write, read, write: same bytes).
- `bayerz render` uses the sidecar next to FILE (`FILE.bz`) when there is one; `--edit SIDECAR`
  uses another, `--no-sidecar` none; `--set` and `--ev` change the edit for that render only. The
  output line ends with `, edit from PATH`, the JSON gains `"sidecar"`. A sidecar that cannot be
  used stops the render (exit 3, or 4 for a newer format or a mask, which the chain cannot apply
  yet).
- `Edit.clone`.

### Changed
- README: the wordmark and the four charts are single SVGs whose colours follow the viewer's
  theme from inside the file (`prefers-color-scheme`), instead of light and dark pairs switched
  by `#gh-*-mode-only` fragments, which GitHub's mobile app shows neither of.

## [0.5.1] - 2026-11-23

Phase 5 begins: edits as data. The module interface and the edit that uses it.

### Added
- `bz_pipe` (`src/pipe/`): what a module is. A module declares `name`, `doc`, `section`, `masks`,
  `repeatable` and a `Params` struct whose `meta` gives each field its range, unit and doc;
  `pipe.info` checks all of it at compile time, and `pipe.param` derives from it parsing a value
  (plain decimals only: no `nan`, `inf`, hex or `_`; range checked; `-0` stored as 0), checking,
  clamping, a canonical hash (field names with values, enums by tag) and the field list.
  `pipe.mask`: masks as data, ahead of their kernels: parametric ranges (a trapezoid on luminance,
  R, G, B, hue (circular, may run past 360) or chroma, with invert), a linear gradient, an ellipse,
  and references to named masks, combined in order by add, intersect or subtract; `check` refuses
  malformed ones.
- `bz_modules` (`src/modules/`): `demosaic`, `exposure` and `agx` declared on the interface, in
  pipeline order, with the `Id` enum and the `Params` union generated from the list. `Edit`: a list
  of instances kept in pipeline order (a repeatable module, exposure, may appear several times,
  each instance named, in the user's order) and named masks owned by the edit. Keys
  `module[:instance].field`; `set`, `setInstanceMask`, `setMask` change nothing on error; `check`
  for edits from elsewhere; `hash` covers what changes the picture, a named mask counted in each
  instance that uses it (unused masks and their order change nothing). Limits: 128 instances, 64
  named masks, 32 components a mask. Fuzz target and allocation-failure tests on `key=value` lines.
  `modules.plan` turns an edit into the fixed chain's options: exposures without a mask add up
  (opacity blends their factor), one with a mask is refused until the mask kernels exist.
- `bayerz render --set KEY=VALUE` (repeatable): `exposure.ev=0.7`, `exposure:sky.ev=-0.5`.
  `--ev STOPS` is now `--set exposure.ev=STOPS`; the same edit gives the same bytes either way.
- `zig build gpu-diff -- FILE [--region X,Y,W,H] [--worst N] [--device N] [--ev STOPS]`
  (`tools/gpu_diff.zig`): runs the developing chain on one RAW file on the CPU and on the GPU, stage
  by stage, and reports for each stage the largest absolute and relative difference, how many values
  differ by more than 1e-6 ... 1e-1, the NaNs and infinities on each side, and the worst positions
  with both values and the input the stage was given; then the 8-bit samples: the CPU's
  quantisation of both float pictures, and of the GPU's own quantisation kernel. `--region` cuts the
  picture down to save memory on a small machine. Made to find where the two backends part ways on
  another vendor's device (see the bug log).
- `bz_gpu.Pipeline.developUpTo(gpa, image, options, stage)` runs the chain as far as a stage
  (`normalize`, `white_balance`, `demosaic`, `input_color`, `agx`) and returns what it left
  (`Output`: the mosaic, or the picture).

### Changed
- Planned with the author: module instances, named masks, hue and chroma ranges, explicit
  combining operations and image-guided edges for masks; gradient and ellipse moved forward to
  0.5.9 (roadmap, architecture).

## [0.5.0] - 2026-11-23

Phase 4 closed: the GPU backend, from the SPIR-V toolchain to `bayerz render` on the device. An
independent review of the phase's code (the GPU module, the entry points, the SPIR-V build, the
generator, the backend code of `render`) found no defect in the arithmetic, the barriers, the
demosaic's passes, the quantisation, the Vulkan usage or the error paths of the memory manager
(all read against the CPU kernels and run under the validation layer), and these points, all
fixed here with a test:

### Fixed
- Pictures over 2^26 pixels (a 100 MP medium-format file is valid; the limit is 200 MP) came
  out wrong from the GPU with no error: the entry points' buffers are declared with 2^26 pixels,
  and nothing refused a larger crop. First wrong pixel: index 67 108 864. Now
  `kernels.gpu_max_pixels` is the one number the buffers and the check share; a bigger crop is
  refused with `TooLarge` before anything is made on the device, and `render --backend auto`
  develops it on the CPU. The workgroup requirement (2^20) now says what it is for.
- A submit that failed (out of device memory, device lost) freed the command buffer twice:
  `submit` gives the recording back itself and the caller's `errdefer` did too. `Recording.deinit`
  now does nothing on a recording already given back.
- Buffers over `maxStorageBufferRange` or `maxMemoryAllocationSize` were made anyway (a device
  with the minimum 128 MiB would have run with an invalid descriptor): `Buffer.init` refuses
  them with `TooLarge`, which `auto` also answers with the CPU. The context reads both limits
  (the second from Vulkan 1.1's properties).
- The memory manager gave back an empty shared block when the only other block of its type was a
  dedicated one, so the next small buffer allocated again. It keeps it.
- A CLI test asserted the fallback reason `NoDevice` on machines with no Vulkan at all; it now
  asserts it only where there is a GPU.

### Added
- Tests: a recording given back twice and after a submit (the layer sees no double free); a
  crop over the limit refused by `develop` and by `render`, nothing reserved on the device;
  buffers over the device's limits refused; the memory manager keeping its shared block; what
  `render` takes for an image problem and what for a GPU failure.

## [0.4.6] - 2026-11-23

`bayerz render` develops on the GPU.

### Added
- `--backend auto|gpu|cpu` (auto by default) and `--device N`. `gpu` uses the device or fails
  (exit 1); `cpu` never touches Vulkan; `auto` uses the GPU when a suitable one exists and the
  CPU otherwise, and also when the GPU fails on the way: then a warning goes to stderr (none
  when the machine simply has no Vulkan or no device that suits). A file that cannot be
  developed (no colour matrix, linear raw, not Bayer) is refused the same way on every backend.
- The result line says where the picture was developed (`... bytes (gpu: AMD Radeon RX 6650 XT
  (RADV NAVI23))`), and `--json` adds `backend`, `device` and `fallback` (the name of the error
  that sent `auto` to the CPU, or null).
- Tests: the backend flag's errors; `cpu` named; a device that does not exist (`gpu` refuses,
  `auto` develops on the CPU and says why); the GPU render (skipped without a GPU) and `auto`
  choosing it; the same refusals on the three backends.
- On the OM-1 file, GPU and CPU pictures: ΔE 2000 mean, median and 95th percentile 0.00; no
  pixel differs by more than 0.5 %.

### Changed
- The golden tests ask for `--backend cpu`: the GPU's files are within a step, not the same
  bytes.
- `bz_cli` links libc (it opens Vulkan with `dlopen`).
- The README's render chart shows the GPU and the CPU.

## [0.4.5] - 2026-11-23

The whole Phase 3 chain on the GPU, each stage tested against the CPU kernel it replaces.

### Added
- GPU entry points (`src/kernels/gpu/`): `normalize` (u16 samples, black pattern with
  deltas, crop), `white_balance`, `demosaic` (RCD in six passes over whole planes, with the
  CPU's formulas term for term, the borders read through a mirrored coordinate), `input_color`,
  `agx` and `quantize` (8 or 16 bit, RGB or luma, turned upright, packed in words). Their push
  constant structures and shared pixel functions live next to the CPU kernels
  (`prepare.site`, `agx.toSrgb`, `Mat3.Kernel.apply`, `core.quantize`).
- `bz_gpu.Pipeline`: `init(context)` makes the six kernels once; `develop` gives the picture as
  a `core.Image`, `render` gives quantised `Raster.Owned` samples, only they come back. 
- `core.Orientation.unmap` (the inverse of `map`), `core.quantize` (the arithmetic `Raster`
  shares with the device).
- Tests, all with the validation layer on and no error: normalisation equal to the CPU's bit for
  bit (with and without black levels, with deltas, cropped); white balance bit for bit in the four
  Bayer orders; input colour within 2e-6 relative; AgX within 5.3e-6 of the CPU (the stated
  error of the pixel form is 2e-5); demosaic within 4.8e-7 over four patterns and five sizes
  (2 × 2 and 3 × 17 included); quantisation within one step in at most 0.5 % of the samples,
  all eight orientations; the whole chain within 1.2e-6 and, as samples, within one 8-bit or
  sixteen 16-bit steps. `spirv-val` accepts all seven blobs.
- Bench cases `kernel.develop_20mp` (the chain on the CPU) and `gpu.render_20mp` (the same to
  8-bit RGB on the device, upload and download included).
- A device must allow 2^20 workgroups in one dimension (the specification promises 65 535).

### Changed
- `agx.formImage` indexes its polynomial instead of slicing it (a slice cannot be made on
  the GPU); same result.

## [0.4.4] - 2026-11-23

GPU memory: pictures live on the device and stay there between kernels.

### Added
- `bz_gpu.Memory`: device memory in blocks of 128 MiB per memory type, cut by a best-fit
  allocator that merges freed ranges (`block_allocator.zig`, tested against 4000 random
  allocations for overlap, alignment and full recovery, and against a failing allocator);
  requests over 32 MiB get a block of their own, returned when freed. Buffers bind to
  offsets in a shared block, so 200 buffers cost one `vkAllocateMemory`.
- `Buffer.init(c, size, usage, location)` with `host` (mapped, for writing), `readback`
  (mapped, cached, for reading back) and `device` (the card's own memory, not host-visible
  when the card has such memory). `Context.upload` and `download` move bytes to and from a
  device buffer through a 32 MiB staging buffer, in as many pieces as needed.
- `bz_gpu.Image`: a `core.Image`'s pixels in a device buffer, `upload` and `download`.
- `bz_gpu.Recording` (`ctx.record()`): `dispatch`, `copy` and `fill` in order, a barrier after
  each, one `submit` that waits. A kernel can have several descriptor sets
  (`Description.sets`, `bind(c, set, buffers)`), so one kernel runs twice on different
  buffers in one recording. `Kernel.dispatch` is a recording of one command.
- Bench cases `gpu.upload_20mp`, `gpu.download_20mp`, `gpu.exposure_20mp` (skipped, as
  "unsupported", on a machine with no GPU); the baseline holds them.
- Tests (with the validation layer: 0 errors, 0 warnings): memory sharing and release;
  upload and download of 2 × staging + 12 345 random bytes, whole and a piece from the
  middle; a 211 × 97 picture through the exposure kernel equal bit for bit to the CPU
  `exposure.apply`, then three runs in one recording; fill and copy between device buffers.

### Fixed
- Reading memory back from the staging buffer took 1 040 ms for a 20 MP picture: host-visible
  coherent memory is uncached on this card. Downloads now come through a cached `readback`
  buffer: 81 ms.

## [0.4.3] - 2026-11-23

The first kernel runs on the GPU: headless compute through our own bindings. The exposure kernel,
built by `zig build` to SPIR-V, gives on the device the same bits as the CPU function.

### Added
- `bz_gpu.Context`: a Vulkan 1.2 instance (with `VK_LAYER_KHRONOS_validation` and the debug
  messenger when asked, by default in debug builds, and when the layer is installed; a layer
  that cannot be loaded is dropped with the error logged), the best device (discrete before
  integrated before virtual, one that has 64-bit integers and buffer addresses, which the
  kernels' SPIR-V declares; `device_index` to force one), one compute queue and a command pool.
  Validation errors and warnings are counted (`validationErrors()`), and logged as errors.
- `bz_gpu.Buffer`: a host-visible, coherent, mapped buffer. `bz_gpu.Kernel`: shader module,
  set layout, pipeline layout, compute pipeline and a descriptor set from a SPIR-V blob and
  its shape (buffers, push constant bytes); `bind`, and `dispatch` (record, submit, fence,
  wait; a barrier makes the writes visible to the host).
- Tests: a context and its memory types; a buffer; the exposure kernel over 1000 pixels (not a
  multiple of the workgroup, so the guard runs) equal bit for bit to `exposure.pixel`, with zero
  validation errors and warnings; wrong push size and wrong buffer count refused.
- `tools/spirv_fix.zig`, run by `build.zig` on every blob (see Fixed).
- The generator makes every pointer to an array optional in commands too (a count of zero).

### Fixed
- The SPIR-V from 0.4.1 was not valid: Zig writes version 1.0 and uses the `StorageBuffer`
  class, which 1.0 allows only with an extension the module does not declare. `spirv-val` and
  the Khronos validation layer refused it, RADV did not notice. The build now raises the
  version word to 1.3 (nothing else changes) and the module validates for Vulkan 1.2. The
  blob test checks the version.

## [0.4.2] - 2026-11-23

Vulkan bindings of our own, and the loader opened at run time. Nothing is linked: a machine with
no Vulkan still runs (on the CPU).

### Added
- `tools/vk_gen.zig` (`zig build vk-gen -- vk.xml src/gpu/vk.zig [--c-check OUT.c]`) reads the
  Khronos registry and writes `src/gpu/vk.zig`: the 66 commands the renderer will use (list in
  the generator) and every type they reach: structures with their `sType` filled in and zero
  or null defaults, handles (`enum(usize)` and `enum(u64)`, `null_handle`), enumerations
  (`i32`, open), flags (`packed struct(u32)` of bools, so `.{ .storage_buffer = true }`),
  function pointers, and the failure codes of `VkResult` as an error set with `check`.
  Same registry in, same file out. A small XML reader (`tools/vk_xml.zig`) does the parsing.
- `bz_gpu` (`src/gpu`): `Loader.open()` loads `libvulkan.so.1` with `dlopen`, `createInstance`
  and `createDevice` fill a table of commands each (extension commands are optional fields).
- Tests: the size and every member offset of all 60 generated structures against what the C
  compiler lays out from the official headers (the table is `src/gpu/tests/layout.zon`);
  `check`; flags as integers; the loader making a real instance and listing the devices
  (skipped without a Vulkan loader).

## [0.4.1] - 2026-11-23

The SPIR-V toolchain: `zig build` compiles the GPU entry points to SPIR-V with Zig's own
backend and embeds them; nothing external. Exposure goes first, as the proof.

### Added
- `src/kernels/gpu/NAME.zig`: a GPU entry point, one invocation per pixel, calling the same
  function (`exposure.pixel`) as the CPU driver. `build.zig` builds each one for
  `spirv64-vulkan` from the same kernel modules, copies the blobs next to a generated root and
  hands them to `bz_kernels` as `spirv.NAME` (aligned bytes, ready for `vkCreateShaderModule`).
  To add a kernel: write its entry point and add its name to `gpu_kernels` in `build.zig`.
- A test reads the exposure blob as SPIR-V (magic, version, `Shader` capability and not
  `Kernel`, one `GLCompute` entry named `main`, local size 64×1×1, descriptor set 0 binding 0).
- Checked outside the repo: RADV (RX 6650 XT) builds a compute pipeline from the blob, with and
  without the `bufferDeviceAddress` feature enabled.

### Changed
- `exposure.apply` calls `exposure.pixel`; the output is bit for bit the same (golden tests).
- The SPIR-V objects are built in Debug: Zig 0.17.1's SPIR-V backend crashes in every release
  mode, even on an empty kernel (see `docs/buglog.md`).

### Changed (earlier, unreleased)
- The Python scripts that draw the README's charts and the logo (`tools/make_charts.py`,
  `tools/make_logo.py`) are no longer tracked: they stay on the author's machine. The SVGs they
  produce, `assets/chart-*.svg` and `assets/logo.svg`, are in the repository.

### Added
- The first mark of the project, `assets/logo.svg` (drawn by `tools/make_logo.py`, paths only, no
  font): a B in a rounded square in orange outline, open at the top right, with a small z
  stepping out of the opening. One transparent file, orange reads on light and dark pages.
  Shown above the wordmark in the README. To be revisited.

## [0.4.0] - 2026-11-22

Phase 3 closed: from a RAW file to a PNG, TIFF or JPEG on the CPU. An independent review of the
phase's code (`kernels`, `codec`, `core`, `render`, the orientation path) found no defect in the
deflate, PNG, TIFF, JPEG, demosaic and colour code (huffman limits checked on 200 000 random
tables at three limits; 64 adversarial JPEGs and 3001 × 1201 PNG/TIFF round trips through
libjpeg-turbo, zlib, ImageMagick and libtiff) and these points, all fixed here:

### Fixed
- JPEG: an ICC profile over 255 × 65 519 bytes (the most APP2 segments can number) panicked in
  safe builds and wrote a wrong segment count in fast builds. It is now refused
  (`InvalidProfile`); the longest one that fits is written and read back (tests for both).
- PNG: an ICC profile name with a space at either end or two in a row (the PNG rules forbid
  all three) is refused.
- TIFF: the three tags TIFF 6.0 lists as required for RGB and grey pictures, XResolution,
  YResolution (72/1) and ResolutionUnit (inch), are written. libtiff now shows
  `Resolution: 72, 72 pixels/inch`; the pixels read back identical, and the golden TIFF
  changed with it.
- Input colour: a neutral that gives a white balance multiplier outside 1/1024 to 1024 (a
  corrupt file: 1e-30 gave infinite multipliers and a black or garbage picture) is refused with
  `Singular`; a tungsten shot (blue multiplier near 6) is still accepted.
- A comment in the deflate block sizing said the invented symbols were not counted; for the
  literals they are (a few bits too many in the estimate, never in the output).

### Explained
- The 64-byte leak the JPEG fuzz target reported with two threads is, by the standard library's
  source, a race in `std.Io.Threaded`: a group's task signals that the group is done and only then
  frees its own memory, so a test (or the leak check at exit) can run in between. It is not the
  codec. The fuzz target keeps one thread. See `docs/buglog.md`.


## [0.3.8] - 2026-11-22

### Added
- `core.Orientation`: the eight values of the EXIF / DNG orientation tag, with the size of the
  turned picture and where each pixel lands; tested on a 3 × 2 picture for all eight and for
  one-to-one placement on a larger one.
- `SensorImage.orientation`, set by the ORF and DNG loaders from the file's tag (upright when it
  has none or a value outside 1 to 8), carried by the helper protocol (an orientation outside
  1 to 8 in a reply is refused; the layout hash changed with the new field).
- `bayerz render` writes the picture upright: `Raster.quantize` takes the orientation and writes
  each sample at its turned place, a pixel column at a time for quarter turns so the writes stay
  together; no second image in memory. The OM-1 test shot (Orientation 8) comes out 3888 × 5184
  and its ΔE against the camera JPEG is as before (median 1.82), without `-auto-orient`.
- Golden tests: the render of a fixed DNG with orientations 1, 3, 6 and 8, same bytes in debug,
  safe and fast builds; the unturned one equals the 0.3.7 golden file.

### Fixed
- The intermittent `isolation_test` (descriptor count) is explained and fixed: the test's helper
  is a thread of the test process, which closes its copies of the file and of the payload after
  it has sent its reply, so counts taken right after a reply moved by two. The baseline is now
  taken when the count stops changing and the final count is awaited (up to 2 s; a real leak
  does not settle); a failure prints what each new or missing descriptor points to. 0 failures
  in 192 runs under load, against 11 to 27 before.

### Changed
- Render time of the OM-1 file (20 MP, to JPEG): 831 ms, 45 ms of it the turn (784 ms at 0.3.7).


### Added
- `tools/make_charts.py`: draws the README's three charts (a RAW to a JPEG against darktable-cli,
  reading RAW data against LibRaw and exiv2, writing a 20 MP picture) as SVG
  in a light and a dark variant, from the measured numbers of `docs/benchmarks.md`.
- Roadmap: 0.3.8 Orientation (the render of a rotated shot comes out sideways).

### Changed
- README: the logo and the charts switch between light and dark with GitHub's
  `#gh-light-mode-only` / `#gh-dark-mode-only` image fragments instead of a `<picture>` element,
  which GitHub's mobile app does not show; the README is cut to the salient points (the numbers table is gone: it lives in
  `docs/benchmarks.md`; only the latest "What's new" stays, the rest is here).

## [0.3.7] - 2026-11-22

### Added
- `bayerz render FILE -o OUT [--format png|tiff|jpeg] [--depth 8|16] [--quality 1-100]
  [--ev STOPS]`: the first command that develops a photo. The camera's crop, white balance as
  shot, demosaic, camera colour to linear Rec.2020, AgX to sRGB, then PNG (8 or 16 bits, marked
  sRGB), TIFF (16-bit by default) or JPEG; the format follows the extension. The RAW file is
  decoded in the sandbox like every other command; OUT appears only once complete and never
  over FILE. `--json` reports format, size, bits and bytes. Files with no colour matrix, linear
  raw and non-Bayer patterns are refused with exit code 4 and a reason.
- `kernels.develop`: that chain as one function on one decoded image (the CPU reference every
  backend will be compared with); the exposure change is folded into the colour matrix, so it
  costs no pass.
- Golden tests: the PNG, TIFF and JPEG of a fixed synthetic DNG must match their stored CRC-32,
  and do so identically in debug, safe and fast builds. `zig build golden` runs them.
- `zig build delta-e -- A.ppm B.ppm`: ΔE 2000 (mean, median, 95th percentile) and the mean L*
  difference between two pictures.
- Corpus gate: every Bayer file with a colour calibration goes through `develop` as well and
  every value must come out in [0, 1] (1029 files).
- memcheck: a developable DNG fixture and the cases `render` to PNG and JPEG; a suppression
  for the thread state glibc allocates for the parked workers of `std.Io.Threaded` (the one
  exact path, `tests/valgrind.supp`), and valgrind's own messages go to a log file.

### Measured
- OM-1 ORF, 20 MP, whole process: 784 ms to JPEG, 894 ms to PNG, 1.02 s to 16-bit TIFF
  (`dump` of the sensor alone: 272 ms). darktable-cli 5.6 with its default settings: 3.60 s
  to a JPEG (a different pipeline and area: not like for like, see `docs/benchmarks.md`).
- Against the camera's own JPEG of the same shot (reduced to 1296 × 972): ΔE 2000 mean 3.9,
  median 1.8, 95th percentile 17; the render is 3.5 L* darker on average. The camera applies
  its own look; the 95th percentile is the clipped highlights.

## [0.3.6] - 2026-11-22

### Added
- `codec.Raster`: a finished picture, grey or RGB, 8 or 16 bits, which every encoder takes in
  every combination (no partial writers); `Raster.quantize` rounds an image of encoded values
  (what `agx` gives) to whole samples, clamping out-of-range values and NaN.
- `codec.png`: PNG writer. All five row filters, scored, the best kept per row (vectorised:
  encoding reads only raw rows); the image is cut into bands that are filtered and compressed
  on different threads and become their own IDAT chunks with their own CRCs, so the file
  does not depend on the number of threads. `Color`: untagged, sRGB (sRGB + gAMA + cHRM) or
  an ICC profile (iCCP).
- `codec.deflate`: our own deflate: hash chains over 4 bytes, greedy (`fast`) or lazy
  (`default`, `best`) parsing, blocks stored, fixed or dynamic by size, Huffman codes limited
  to 15 bits (`codec.huffman`, shared with JPEG), segments that match into the bytes before
  them and join into one stream (the property that lets bands run in parallel at no cost in
  ratio), a run of positions without a match skipped faster and faster (grain does not
  repeat; under 0.02 % in size on photographs, 2.5× in time). Tested against the standard
  library's inflate at every level on text, runs, noise and generated data (a fuzz target
  too); PNG streams also checked with Python's zlib.
- `codec.tiff`: little-endian TIFF, grey or RGB, 8 or 16 bits, in strips stored raw or
  compressed as independent zlib streams with the horizontal predictor ("Adobe Deflate"), in
  parallel; ICC profile in tag 34675. Read back by libtiff, ImageMagick and our own test reader.
- `codec.jpeg`: baseline JPEG, grey or YCbCr, 4:4:4 or 4:2:0, quality 1 to 100 as libjpeg
  reads it, Huffman tables of the standard or counted on the image (default; two passes over
  each band, the first only counting), JFIF header, ICC profile in APP2 pieces. The image is
  cut into bands, one restart interval each, coded on different threads: the file does not
  depend on the number of threads. Float AAN DCT on vectors with the quantization folded in
  (`codec.jpeg_dct`, tested against the DCT's definition). 16-bit rasters are scaled to 8 bits.
  Decoded by libjpeg-turbo (djpeg), ImageMagick and our own test decoder.
- `codec.pnm.writeRaster`: 8-bit and 16-bit Netpbm from a `Raster`.
- `core.parallel.forWorkers`: runs a function once per worker index, for work that pulls its
  pieces from a shared counter with per-worker scratch memory.
- `zig build encode-eval -- IN.ppm OUTDIR`: the encoders' size and median time on a real
  picture, files written for other tools to open.
- Benchmarks: `codec.deflate_default_16mib`, `codec.png_rgb16_20mp`, `codec.png_rgb8_20mp`,
  `codec.tiff_rgb16_20mp`, `codec.jpeg_rgb8_20mp` (+ `_1t`).
- Fuzz targets: any samples through each encoder must read back (PNG, TIFF: exactly; JPEG:
  a valid scan of the right size) and any data must inflate back to itself. (The JPEG target
  runs on one thread: with two, the fuzzer reported a 64-byte leak not seen in any plain
  test; cause not found, noted in the project rules.)

## [0.3.5] - 2026-11-22

### Added
- `kernels.agx`: AgX tone mapping and the output transform to sRGB, in the analytic form
  (constants in THIRD_PARTY.md): scene-referred linear Rec.2020 in, sRGB-encoded values in
  [0, 1] out. `formImage` insets the primaries (so bright saturated lights go toward white),
  takes the light to a log scale over 16.5 stops around an 18 % grey (10 below, 6.5 above),
  shapes it with a polynomial sigmoid and puts the primaries back out; `display` undoes the
  2.2 gamma, goes to sRGB primaries (what does not fit is clipped) and applies sRGB's curve;
  `toSrgb` is both; `apply` runs it on an image in place. Alpha is kept. Default look only.
- `agx.exact`: the same chain in f64, the reference the tests measure the pixel form against:
  largest difference 1.5e-5 in the sRGB-encoded value (stated 2e-5; an 8-bit step is 3.9e-3)
  over 200 000 inputs, neutrals from 2^-18 to 2^12 and saturated colours, in gamut or not.
- Tests of what can be checked of the constants (the exposure range is log2(0.18) − 10 to
  + 6.5, both matrices keep white white, the sigmoid runs from 0 to 1) and of behaviour (a
  grey stays grey and rises with the light, 18 % grey lands near the middle, bright saturated
  light goes toward white, negative, huge and zero inputs stay finite and in range).
- Corpus gate: every Bayer file with a calibration goes through input colour and AgX; every
  value must be in [0, 1]. `demosaic-eval --crop` also writes a tone mapped crop.
- Benchmarks: `kernel.agx_srgb_20mp` (+ `_mt`).

## [0.3.4] - 2026-11-22

### Added
- `kernels.input_color.derive`: from a shot's colour data to the matrix that takes the
  white-balanced camera RGB to linear working-space RGB (Rec.2020 by default), after the DNG
  model. With two calibration illuminants the matrices are blended by the inverse of the
  colour temperature of the shot's white, which is found from the neutral by iterating (the
  matrix depends on the white, the white on the matrix); each matrix is used alone beyond its
  own illuminant, and the order of the calibrations does not matter. The analog balance and a
  unit's camera calibration are part of the camera. The file's forward matrices are used when
  every calibration has one (balanced camera to XYZ under D50, then adapted to the working
  white); else the colour matrices, adapting the shot's white directly. CAT16 or Bradford.
- The white balance multipliers come out of it too, so a file that gives only a white point
  (`as_shot_white_xy`) gets them from its matrices. The matrix is scaled so that a
  white-balanced neutral of 1 comes out as 1: a grey the sensor records at level v comes out
  as v, whatever the matrix's own scale. Nothing is clipped.
- `Input.withExposure(ev)`, `input_color.apply` (the matrix on an image, in place) and
  `kernels.exposure` (linear light times 2^EV).
- `core.color.correlatedTemperature` (McCamy), `core.color.xyOf`, `Mat3.scale`.
- Corpus gate: every file with a calibration must give an input colour, and every value
  developed with it must be finite; reports how many files go through forward matrices or a
  white point alone. `demosaic-eval --crop` now writes sRGB colour crops.
- Benchmark: `kernel.input_color_20mp_mt`.

## [0.3.3] - 2026-11-22

### Added
- `kernels.demosaic.rcd` / `rcdInto`: Bayer demosaic in the manner of ratio corrected
  demosaicing (Sanz Rodríguez), written from the published description: a low-pass of the
  mosaic corrects, by a ratio, the green each neighbour offers a red or blue site; four
  estimates are weighted by their gradients and blended between vertical and horizontal by a
  direction statistic; red and blue follow as colour differences from green, each neighbour
  counting as much as its green resembles the site's. The direction statistic and the
  weights are Bayerz's own, so the output is not that program's bit for bit. All four Bayer
  phases; tiles of 64 × 64 with a 6-pixel halo (mirrored at the edges, keeping the phase), so
  the work stays in cache; a tile's size does not change a pixel (tested bit for bit).
- `kernels.demosaic.superpixel`: half-size RGB for thumbnails (each 2 × 2 cell a pixel).
- `kernels.demosaic.bilinear`: the floor every quality check is measured against.
- `tools/demosaic_eval.zig` (`zig build demosaic-eval -- [--crop PREFIX] FILES`): demosaic
  quality on real photographs, against a half-size superpixel truth mosaiced again: PSNR of
  sRGB and mean ΔE 2000, over all pixels and over the detail ones; `--crop` writes a crop of
  both results to look at.
- Corpus gate: every Bayer file is demosaiced, every value must be finite.
- Benchmarks: `kernel.demosaic_rcd_20mp` (+ `_mt`), `kernel.demosaic_bilinear_20mp_mt`,
  `kernel.superpixel_20mp_mt`.

## [0.3.2] - 2026-11-22

### Added
- `bz_kernels`, the module for pixel math written once as plain functions, with a CPU driver
  (bands of rows) that is the reference for other backends.
- `kernels.normalize` / `normalizeInto` (raw prepare): the sensor's u16 samples of the active
  area (or a part of it) become f32, 0 at the black level and 1 at the white level. The black
  pattern, its row and column deltas and the white level are honoured; the pattern counts from
  the active area's corner whatever part is asked for. Nothing is clipped: below black stays
  negative, above white stays above 1, for highlight reconstruction to find. `normalizeInto`
  writes into a buffer kept from frame to frame. Linear raw (no colour filter array) is
  refused as `NotMosaic` for now.
- `kernels.Multipliers` (white balance): `asShot` makes the as-shot neutral grey come out
  grey (green is 1; null when the file gives only a white point, which needs the colour
  matrices); `apply` multiplies each site by its colour's multiplier, whatever the pattern's
  phase; colours other than red, green and blue are left alone.
- `SensorImage.Cfa.shifted`: the pattern as seen from a cut-out's corner.
- Corpus gate: every Bayer file is normalised and balanced, every value must be finite;
  reports how many files give multipliers and the time (1029 Bayer files of the author's
  archive, all with multipliers).
- Benchmarks: `kernel.prepare_normalize_20mp` (+ `_mt`, `_fresh_..._mt`) and
  `kernel.white_balance_20mp_mt`.

## [0.3.1] - 2026-11-22

### Added
- `core.Mat3`: 3×3 f64 matrices (multiply, inverse that refuses singular or non-finite
  ones, transpose), usable at compile time, and `Mat3.Kernel`, the same matrix as three
  column vectors applying to a pixel in three fused multiply-adds (A left alone).
- `core.fastmath`: `log2`, `exp2` and `pow` on f32 vectors of any length, in SIMD
  registers (arithmetic, bit casts and selects only). Measured against the exact f64
  function over every binade of the domain: `log2` within 1.003 ulp (stated 1.1), `exp2`
  relative 7.0e-8 (stated 1.2e-7). The tests keep the measured errors under the stated ones.
- `core.transfer`: sRGB, BT.709/2020 and power curves, both ways, with an exact f64
  reference each; measured worst error 2.4e-7 on [0, 1] (stated 3e-7). Negative values keep
  their sign, alpha is untouched.
- `core.color`: chromaticities, standard illuminants (D50, D65, E), RGB primaries (sRGB,
  Rec.2020, Display P3, Adobe RGB, ProPhoto) and the RGB↔XYZ matrices derived from them
  (null for degenerate primaries), chromatic adaptation with CAT16 and Bradford and a degree
  of adaptation, `rgbToRgb`, CIE Lab, and CIEDE2000. Tests against the standards' matrices
  (IEC 61966-2-1, BT.2020, Display P3, BT.2407 for Rec.709→Rec.2020, Lindbloom's Bradford)
  and 17 of the published ΔE 2000 test pairs.
- Benchmarks: `kernel.matrix_fastlog_20mp`, `kernel.matrix_srgb_20mp` (+ `_mt`).

### Changed
- Benchmark baseline replaced (new cases; `raw.bits_msb_12bit_20mp` reads 16.2 ms against
  15.07 since 0.3.0 with unchanged code: code layout, see `docs/benchmarks.md`).

## [0.3.0] - 2026-11-22

Closes Phase 2: an independent review of the isolation code, every finding fixed with a test.

### Fixed
- A descriptor received from the helper was closed twice when its reply was refused (a failure
  status or a header out of limits with a payload attached): with several threads the second
  close could hit another thread's descriptor. It now has one owner, and a close that fails
  with `EBADF` is a bug that stops the process (the hostile-helper tests catch the old code).
- A helper that closed its channel (or sent an empty packet) but stayed alive made the pool
  wait for it forever, past the timeout; so did stopping a pool whose helper ignored its
  channel closing. The pool now kills it (the status of one already dead is kept), and
  `Pool.stop` gives a helper `stop_grace_ms` (2 s) to exit by itself first.
- A helper killed while idle (the OOM killer, say) made the next, unrelated file fail as
  "the decoder died reading it": it is now replaced before the request.
- A helper that cannot enter its sandbox (exit code 3) was reported as a crash on the file;
  it is now `HelperUnavailable`: "helper cannot enter its sandbox".
- A sealed region that cannot be mapped for a reason other than lack of memory (a huge-page
  file) is the helper's fault, not `OutOfMemory`.
- `WireDiagnostic.toDiagnostic` refused what `from` writes for an empty reason with values.
- `check` and `Text` let through characters that reorder or break displayed text:
  bidirectional marks and overrides (U+061C, U+200E/F, U+202A-202E, U+2066-2069) and the line
  and paragraph separators (U+2028/9), also as JSON `\u` escapes.

### Added
- The CLI warns on stderr when the helper did not exit cleanly (a leak in a build with safety
  checks, or a kill).
- Tests: fake helper modes `CLOSE`, `EMPTY`, `DEAF!`, `NOBOX`; a helper killed while idle;
  allocation failures while describing.

## [0.2.4] - 2026-11-22

### Added
- `bz_describe`: what a file says about itself as text and JSON (the summary and the IFD
  tree of `bayerz info`, moved out of the CLI), and `check`, which a document from a helper
  must pass before it is shown: at most 32 MiB of UTF-8, no control character but newlines,
  for JSON one valid value whose escapes encode no control character. `withFile`, `fileRow`
  add the file's name, which the helper never sees. Fuzz target and allocation-failure test.
- Protocol: requests `describe` (structure, json) and `preview`, with replies
  `DescribeReply` (a document in a sealed memfd) and `PreviewReply` (offset, length, size:
  no bytes). `Isolation.describe` / `.preview`, `Pool.describe` / `.preview`.
- CLI: `reading.zig`, the one place commands read files through (helper or, in tests, in
  process) and turn failures into exit codes.
- Tests: hostile helpers sending documents with escapes (plain or hidden in JSON `\u`),
  invalid JSON, lengths out of limits or not matching their memory, replies of another
  kind, previews outside the file; descriptions and previews through the real sandboxed
  process equal to those written in process.
- Corpus gate: every TIFF-like file is described by the helper in all four forms and its
  preview found there, each byte for byte the one written in process.

### Changed
- `bayerz info` and `bayerz dump --preview` parse the file in the sandboxed helper: Bayerz no
  longer parses RAW files itself. `bayerz info` takes 2.1 ms (0.81 ms in process), exiv2
  9.4 ms. The preview's bytes are copied from the file after checking its range and its JPEG
  marker.
- "not supported yet" is the one wording for an unsupported file (`info` said "not a format
  Bayerz reads yet").
- `Pool.init` copies `argv` (it kept the caller's slice: a temporary array crashed nothing
  but made every helper fail to start).
- Benchmark baseline replaced: the one saved at 0.2.3 came from a disturbed run (a 15 ms
  case stored as 39.5 ms). The new one is a clean run checked against a second and against
  history; see the note in `docs/benchmarks.md`.

## [0.2.3] - 2026-11-22

### Added
- `isolate.Pool`: warm `bayerz-decode --serve` helpers, started when first needed up to a
  size, shared by threads. A request has a timeout (default 60 s); a helper that times out is
  killed, one that dies (`HelperCrashed`, with "killed by its sandbox" when seccomp did) or
  breaks the protocol is reaped and replaced on the next request; the failure is that
  request's only. `Pool.stop` reports whether every helper exited cleanly (no leak).
- `bayerz dump` decodes sensor data through the pool: `bayerz-decode` is looked for next to
  `bayerz`. A file that kills the decoder is reported as invalid input ("the decoder died
  reading it"), never a crash of `bayerz`.
- `raw.loadInto` / `fromMetadataInto` / `dng.decodeInto`: the samples from their own
  allocator; `SensorImage.deinitTables`.
- `Channel.receiveWithin` (timeout), `Isolation.timeout_ms`, `Isolation.Report` (the reason
  of a failure, its text owned by the caller: safe with several threads).
- Tests: the pool keeps one warm helper, six threads share three helpers, and a fake helper
  that crashes (killed by its sandbox), hangs or answers garbage costs that request only,
  the next file decoding on a new helper; a helper that cannot start is reported.

### Changed
- The helper decodes the samples straight into the payload's memory file (no copy, no
  buffer of its own) and prepares the next file as soon as it replies, a thread populating
  its pages while it waits or decodes. A 20 MP ORF through the pool: 166.2 ms, against
  167.7 ms in process (was +27 % at 0.2.1).
- `Isolation` errors: `HelperGone` (channel closed) and `TimedOut` apart from `HelperFailed`.
- The corpus gate decodes through the pool; memcheck runs the executables side by side, as
  installed, so `bayerz dump` finds its helper.
- Benchmark `isolate.helper_om1_20mp` (a helper thread, which shares the address space and
  so its locks) replaced by `isolate.pool_om1_20mp` (the real, sandboxed process).

### Fixed
- `Isolation` kept the last reason text in the instance: two threads sharing it could see
  each other's; it now lives in the caller's `Report`.

## [0.2.2] - 2026-11-22

### Added
- The helper's sandbox (`isolate.sandbox`), entered by `bayerz-decode --serve` before any
  thread starts: inherited descriptors closed (but the channel and stderr); limits on
  address space, file size and open files, no core dumps; `no_new_privs`; landlock with
  every right of the kernel's ABI handled and none granted (no filesystem, no TCP, no
  signals or abstract sockets outside); seccomp allowlist of the calls the helper makes,
  measured with strace on real files, any other killing the process. Arguments checked:
  channel calls on descriptor 0 only, `write` on stderr only, `clone` for threads only,
  never executable memory, `fcntl` only to seal, no call that takes a path. A helper that
  cannot enter its sandbox does not serve (exit code 3).
- `bayerz-decode --check NAME`: enters the sandbox and tries a forbidden action (open or stat
  a file, open a socket, exec, fork, executable memory, write to the channel, signal another
  process); tests require each one to be killed with SIGSYS, landlock and the limits to hold
  alone, and threads and sealed payloads to work.
- `raw.PagedFile.initSized`, for a file whose length the caller knows (the helper seeks).

### Changed
- `bz_raw` and `bz_isolate` keep runtime safety checks in `fast` and `small` builds (they are
  compiled `safe`). Measured cost: +7 % on a whole 20 MP ORF load, +8-10 % in the hot
  decoders; benchmark baseline saved with it.
- Corpus gate: the second decode of every file goes through the sandboxed helper process
  (not a thread); the helper must exit 0 at the end (no leak, never killed).
- Tests: the real-process test now runs sandboxed, including a tiled lossless JPEG DNG that
  decodes on several threads.

## [0.2.1] - 2026-11-22

### Added
- `bz_isolate`, the isolation module: how Bayerz reads a RAW file through a helper and takes
  back only checked results.
  - `wire`: fixed-layout encoding of plain Zig types (little-endian, field order, no
    padding); a type's size and a hash of its layout are computed at compile time.
  - `protocol`: the `Request` (id, kind, the file's descriptor) and `Reply` (id, status,
    diagnostic, image header) messages; each is a magic plus the layout hash, so a helper from
    another build is told apart (`WrongVersion`) with no version number to maintain. The
    image's samples and black tables travel as a payload in sealed shared memory.
  - `SharedMemory`: memfd payloads sealed against shrinking, growing and writing before they
    are sent; the receiver refuses any descriptor without those seals or of another size, and
    maps it copy-on-write, without a copy.
  - `Channel`: a `SOCK_SEQPACKET` socket pair carrying one descriptor per packet; oversized
    packets, extra descriptors or other control data are refused, their descriptors closed.
  - `helper.handle` / `helper.serve`: the helper's side; every failure is a reply with its
    status and reason.
  - `Isolation`: Bayerz's side, backends `helper` (a channel) and `in_process` (same messages,
    payload on the heap). A helper that is gone or breaks the protocol is `HelperFailed`,
    with the reason; file failures keep their kind (`Unsupported`, `InvalidData`, ...) and
    the helper's diagnostic, its text checked to be printable ASCII.
- `bayerz-decode --serve`: answers requests on its standard input (a socket), exits 0 when
  the other end closes. Not sandboxed yet (0.2.2).
- `SensorImage.validate`: the one definition of a valid image (sizes, table lengths, areas,
  level and colour ranges); `raw.load` checks its results with it, the receiver of a reply too.
- `core.limits.max_samples` (was a `max_pixels * 3` in the DNG reader).
- Tests: protocol round trips and every check on receipt; a hostile helper (wrong id or
  layout, garbage, payload missing or unsealed or of another size or not memory, an image
  that breaks a promise, control codes in a reason) refused without a descriptor leak; the
  real `bayerz-decode --serve` process; allocation failure through the whole in-process path;
  fuzz targets for `wire` and for replies with their payloads.
- Corpus gate: every decoded file is decoded again through a helper on a socket pair: samples
  and every value identical.
- Benchmarks: `raw.load_om1_20mp_file` and `isolate.helper_om1_20mp` (the same file, directly
  and through a helper).

### Fixed
- Found while writing the protocol's tests: an image header with hostile dimensions
  (2^32 × 2^32 × 255) overflowed the payload size computation; dimensions are bounded first.

## [0.2.0] - 2026-11-21

Phase 1 (reading RAW files) complete, after an independent review of all its code.

### Fixed
- An IFD tree with many pointer tags (a crafted maker note: 189 IFDs of 6 tags × 64 offsets)
  overflowed the 16-bit counters of `Tiff.walk` and crashed `bayerz info --structure`. The
  anomaly counters are 32-bit and saturate, as are the totals in `info` and the corpus tool.
- Sizes stored as 64-bit integers (LONG8, accepted in classic TIFF too) overflowed a product
  computed only for the error message (DNG and ORF sensor size: `bayerz dump` crashed on
  2^40 × 2^40) and the DNG CFA pattern size check (2^33 × 2^33). Products are saturated, the
  pattern sides checked one by one first.
- `bayerz dump --preview`: a read error while looking for previews could drop the largest
  and write a smaller one with success; it is now a read error.
- DNG lossless JPEG tiles overhanging the image by almost a tile each way could ask for up to
  4 images' worth of scratch memory; fewer tiles decode at once then, so scratch never
  exceeds the image (or one tile).
- `bayerz --json dump`: an output path that is not UTF-8 came out as an array of numbers; it
  is a string, invalid bytes as U+FFFD (the sanitising `Text` of `info` now lives in the CLI
  root, shared).
- `PagedFile` takes its region from the caller's allocator, like every other allocation
  (it used the page allocator directly); memory use unchanged.

### Changed
- `SensorImage.cfa` documents its origin: the whole raw area's corner, as DNG defines
  CFAPattern (black levels count from the active area's). Tested with an odd active area.

## [0.1.8] - 2026-11-21

### Added
- `bayerz dump FILE -o OUT`: the sensor's samples as recorded, whole sensor, as a 16-bit PGM
  (PPM for linear raw); full scale is the smallest 2^k - 1 holding every sample. `--preview`:
  the largest embedded JPEG, byte for byte. The output is written to a temporary file that
  replaces OUT once complete, so a failure leaves nothing behind; OUT may not be the input.
  OM-1: 0.2 s for 20 MP, samples identical to LibRaw's.
- `raw.previews`: the embedded JPEGs of a file, largest first: JPEGInterchangeFormat pairs
  and single JPEG strips in any IFD (CR2, NEF, ARW, SRW, DNG previews), the Olympus maker
  note's preview. Each must be a baseline or progressive JPEG (lossless JPEG is sensor data,
  as in CR2), measured from its frame header; only those few bytes are read. On the author's
  archive the largest one of every such file is byte for byte exiftool's.
- `bz_codec`, the encoders module: `pnm` (16-bit PGM and PPM).
- `bayerz info` lists every embedded preview (text) or `previews` (JSON); replaces the
  Olympus-only `preview_jpeg`.
- Corpus gate: every ORF must have a preview; previews found on demand must match.
- Memcheck runs `dump` (sensor, preview, refused input) on synthetic files.

### Changed
- `src/raw`: test files moved to `src/raw/tests/`; each module still pulls its tests in.
- CLI tests share their helpers in `src/cli/testing.zig`.

## [0.1.7] - 2026-11-21

### Added
- `raw.PagedFile`: a file read on demand. Its bytes live in a region as large as the file,
  reserved but untouched (no RAM until used); the 64 KiB blocks a slice covers are read with
  positional reads the first time, consecutive missing blocks in one read. Slices stay
  zero-copy and valid, so parsers and decoders are unchanged. A short read (I/O error, file
  truncated meanwhile) is an error, flagged so callers tell it from damage; never SIGBUS.
- `ByteSource`: an optional pager; `contains` (bounds without reading); `sub` reads nothing
  until sliced; `Error.ReadFailed`.
- `Tiff.Ifd.prefix`: the first bytes of an entry, reading no more.
- Corpus gate: every TIFF-like file is read a second time on demand; metadata and the whole
  IFD tree must be identical to the whole-file reading; bytes needed are reported.

### Changed
- `bayerz info` reads only what it shows: one 64 KiB block of a 17 MB OM-1 ORF (256 KiB with
  `--structure`, which shows at most 8 values or 48 characters of an entry and reads no
  more). 0.81 ms per file, whole process, against 17.2 ms before and exiv2's 9.5 ms. Its
  output is kept until every read succeeded: a read error never leaves half an answer or
  two JSON documents.
- `raw.tiff_walk_10k` 24.1 → 15.7 ms: the pager branch of `ByteSource.slice` is marked
  unlikely (without the hint, the new branch cost +15 % on this case).
- `Exif.MakerNote` is a sub-source (`src`) instead of bytes: the OM-1 maker note holds the
  1.7 MB preview, no longer read to get at its IFDs. The preview's bounds are checked
  without reading it.

## [0.1.6] - 2026-11-21

### Added
- `raw.load`: from a RAW file to a complete `SensorImage`. The file's own values first,
  the camera database only for what the file does not state; everything checked before the
  samples are allocated (a black level at or over white is refused).
  - ORF: CFA pattern from EXIF, black levels from the maker note (listed by colour, placed
    by pattern position), white from the maker note's valid bits, image area, as-shot
    white balance.
  - DNG: CFA, black levels (pattern and deltas), white, active area, default crop (rounded
    to whole sites), and colour: up to two calibrations (illuminant, colour and forward
    matrices, camera calibration), analog balance, as-shot neutral or white xy, baseline
    exposure. Implausible values are dropped (non-finite, out of range, singular matrices).
- `SensorImage`: `cfa`, `black` (owned tables), `white`, `active_area`, `crop`, `color`.
- `raw.CameraDb`: per-model data in `src/raw/cameras.zon`, embedded and validated at
  compile time (no duplicates, plausible invertible matrices). The OM-1 entry: colour
  matrices for standard A and D65, from Adobe DNG Converter 19.0 (the camera's own matrix
  changes with the white balance set on the camera: a rendering, not a calibration).
- `zig build camera-entry -- FILE.dng`: prints the database entry of the camera that took a
  DNG: colour matrices only (no forward matrices, part of the converter's profile; no
  camera calibration, which belongs to one unit).
- `THIRD_PARTY.md`: the third-party data in Bayerz, its origin and terms.
- Verified: the OM-1 reference file converted by Adobe DNG Converter decodes, through
  `raw.dng`, to exactly the samples of `raw.orf` and LibRaw; its levels, areas, pattern and
  white balance match what `raw.load` reads from the ORF, except white (Adobe: 4000; the
  file's valid bits: 4095, where the sensor's values do clip; noted for 0.7.1).
- `Exif.cfa_pattern` (either byte order of its sizes), Olympus `valid_bits`.
- Corpus gate: files go through `raw.load`; every ORF must yield pattern, levels, image area
  and white balance; a "colour" column counts files with a calibration.

### Changed
- README: a wordmark (Bayer + a Zig-orange superscript z, light and dark variants in
  `assets/`); the "Made in Italy" badge removed; the name explained in two lines under
  "Why Bayerz".

## [0.1.5] - 2026-11-21

### Added
- `raw.dng`: DNG sensor data. Finds the main raw image (IFD0 or a SubIFD, CFA or linear raw,
  full resolution, the largest); reads uncompressed data at 8 and 16 bits and packed at any
  depth from 1 to 15, and lossless JPEG; strips and tiles (tiles may overhang the image),
  decoded in parallel; the linearization table applied. CFA pattern, black levels (repeat
  pattern and per-row/column deltas), white levels, active area and default crop read as the
  file states them, bad values replaced by the DNG defaults. Everything is checked before
  anything is allocated, including a size plausible for each strip or tile.
- `raw.ljpeg`: lossless JPEG (SOF3), 2 to 16 bits, 1 to 4 components, predictors 1 to 7,
  point transform, restart intervals; strict: data that ends early is an error.
- Verified: all 6 DNG files of the author's archive (Leica M8 8-bit with linearization,
  Samsung GX20 12-bit packed, DJI 16-bit 48 MP, Leica M240 lossless JPEG, a Canon 350D
  conversion in lossless JPEG tiles, a Samsung phone's linear raw in three components)
  decode to exactly LibRaw 0.22.3's samples; 2.8 to 18 times faster than LibRaw on them.
  The lossless JPEG decoder matches libjpeg-turbo 3.1.4's djpeg on its own cjpeg output for
  every predictor, restarts, point transform, 8 to 16 bits, grey and RGB (one-off check).
- `raw.testing.losslessJpeg` and `dngFile`: an encoder and a DNG writer independent of the
  decoders, for round trips, the ported tests of the author's earlier C++ implementation,
  mutations, allocation failure, fuzzing and the benchmark.
- `SensorImage.channels` (3 for linear raw).
- Corpus gate: DNG files decode (or are reported as not supported yet); fingerprints and
  decode time per file. `tools/references/` (not tracked): the LibRaw programs used for the
  comparisons.
- Benchmark `raw.dng_ljpeg_24mp`.

### Changed
- `Huffman.decodeDiff`: code and extra bits resolved in one lookup when they fit in 11 bits;
  `raw.huffman_diff_20mp` 96 → 64-79 ms (the case is sensitive to the code layout of the
  benchmark binary: adding an unrelated case moved it from 64 to 79 ms).


## [0.1.4] - 2026-11-21

### Added
- `raw.orf`: the Olympus compressed sensor data of the OM-1 (and the E-M series that share
  the format), 12-bit, pixel-exact: all 1 024 OM-1 files of the author's archive decode to
  exactly LibRaw 0.22.3's samples (FNV-1a fingerprint of every sample). 148 ms median per
  20 MP file, LibRaw 370 ms on the same machine.
- `raw.SensorImage`: the decoded samples (width, height, row access, fingerprint).
- Before allocating, the decoder checks the size against the limits and the data against the
  fewest bits a sample can take (6): a small file cannot ask for 200 MP.
- `raw.testing.olympusCompress`: an Olympus encoder written apart from the decoder, for round
  trips (smooth, random and extreme values, sizes from 1×1 to 131×7), truncations, garbage, fuzzing
  and the benchmark; `compressedOrf`, `sensorPattern`.
- Corpus gate: every ORF must decode; `-Dcorpus-fingerprints=true` prints each sensor's
  fingerprint for comparison with a reference decoder; median decode time reported.
- Benchmark `raw.orf_decompress_20mp`.

### Changed
- Roadmap: new step 0.1.7 "On-demand reading" (`pread`, target: `bayerz info` faster than
  exiv2); dump and previews become 0.1.8. Colour math: fast approximations tested against
  exact references with a stated error. Encoders: complete for every pixel format written.
  `compare`: result shape, ignore regions, benchmark against odiff. Batch export:
  interruptible, unfinished files listed. Phase 2: parsers keep runtime safety in release
  builds, as the architecture requires.
- Roadmap 0.1.4: only the compressed layout is decoded, the only one the OM-1 writes;
  uncompressed and packed ORF layouts wait for sample files (refused as unsupported).

## [0.1.3] - 2026-11-21

### Added
- `bayerz info FILE [--json]`: camera, lens, capture settings, orientation and, for Olympus /
  OM System files, serial numbers, as-shot white balance, black levels, colour matrix, image
  area and the JPEG preview's location. Coded values come with their names.
- `bayerz info --structure [--json]`: every IFD of the file and of the maker note, each entry
  with its tag name, type, count, value and offset, and the anomalies found (IFDs reached
  twice, invalid links, limits).
- `raw.Exif`: the EXIF fields of IFD0 and the EXIF IFD, kept as stored (fractions, codes);
  texts are views of the file. EXIF tag constants.
- `raw.olympus`: Olympus / OM System maker notes in all three layouts ("OM SYSTEM",
  "OLYMPUS", old "OLYMP"), their sub-IFDs and a summary of the values Bayerz uses.
- `raw.Metadata`: container, EXIF and maker note in one read.
- `Tiff`: `Ifd.text`, `Ifd.fraction`, `tagName` (names derived from the tag constants),
  `typeName`; `walk` takes the child tags to follow and tells each IFD where it was found.
- `raw.testing.omSystemOrf`: a synthetic ORF with the values of a real OM-1 file, used by
  the tests, the fuzzer, the benchmark and the memcheck step (generated at build time).
- Memcheck: `bayerz info` (summary, structure, JSON, errors) under valgrind.
- Corpus gate: metadata and maker notes read on every file; every ORF must have a complete
  Olympus maker note.
- Benchmark `raw.om1_metadata_10k`.

### Changed
- Fuzz inputs are at most 1 KiB: the full fuzz run no longer takes most of an hour.
- Text from a file is printed as valid UTF-8 without control characters, so a crafted file
  cannot send escape sequences to the terminal or break the JSON output.
- The CLI context carries the `std.Io` instance.

### Verified
- `bayerz info --json` against exiftool 13.57 on the author's archive: 27 049 values on
  1 057 files identical. Not read yet: values a Panasonic RW2 keeps only in its embedded
  JPEG (software, ISO, white balance mode).

## [0.1.2] - 2026-11-21

### Added
- `raw.Tiff`: the TIFF container shared by every TIFF-based format. Classic TIFF and
  BigTIFF, Intel and Motorola byte order; ORF ("IIRO", "IIRS", "MMOR") and RW2 ("IIU\0")
  headers only when asked (`raw_magics`); headless containers for maker notes. Zero copy, no
  allocation: IFDs and values are views of the file.
- IFD reading with limits: 1 to 4096 entries, entries and values range-checked, a source
  cut right after the entries ends the chain (small EXIF blocks); inline values detected
  without overflow, in both layouts.
- `Tiff.chain`: the main IFD chain into a caller's buffer, at most 64 IFDs, with loop
  detection and the reason it stopped. `Tiff.walk`: the whole IFD tree (chains, SubIFDs,
  EXIF, GPS, interoperability), each IFD visited once, within limits of 256 IFDs and depth 4;
  anomalies counted and the first one described in a `core.Diagnostic`.
- Typed reads returning nothing on any mismatch: `ints`/`int` (unsigned, signed only when not
  negative), `reals`/`real` (integers, RATIONAL, SRATIONAL with a zero denominator read as 0,
  FLOAT, DOUBLE), `bytes`; all with a maximum count. Tag constants for TIFF, EXIF pointers
  and DNG, each number defined once (checked at compile time).
- `raw.testing.TiffBuilder`: synthetic TIFF/BigTIFF/ORF/RW2 files for tests, malformed
  entries included.
- Tests: every value type in both layouts and byte orders, header and IFD limits, overflowing
  counts, chains and trees with loops and broken links, maker notes, RW2; every byte of the
  sample files set to 0xFF and every truncation; allocation failure; fuzz target.
- Limits `max_ifd_entries`, `max_ifd_chain`, `max_ifd_tree`, `max_ifd_depth` in `core.limits`.
- Corpus gate: every file that starts like a TIFF container must yield a valid IFD; its whole
  tree is walked and every entry read; other containers (RAF, X3F, ...) are counted.
- Benchmark `raw.tiff_walk_10k`.

### Changed
- Source comments are shorter and no longer point to design documents.
- README: the "zero external libraries" note moved under "Why Bayerz"; new section on the
  name (Bayer filter + Zig).
- Roadmap: 0.10.5 becomes a minimal file opener; new Phase 11 "Image browser" (0.12.0,
  RAW/DNG only) before 1.0.

## [0.1.1] - 2026-11-21

### Added
- `raw.ByteSource`: bounded random access to a file's bytes with overflow-free u64 offsets,
  sub-sources and a sequential `Cursor` (runtime byte order, as TIFF needs).
- `raw.bit_reader.BitReader(options)`: one bit reader for every compressed format,
  specialised at compile time (MSB/LSB order, JPEG byte stuffing with marker detection);
  8-byte refill fast path; reading past the end yields zeros and `overrun()` reports it.
- `raw.Huffman`: JPEG canonical Huffman tables validated on load, 11-bit direct lookup plus
  the T.81 per-length search; `decodeDiff`/`extend` for lossless JPEG differences.
- Tests against T.81 table K.3, round trips over 200 random tables with an independent
  encoder, invalid tables and codes; fuzz targets for all three.
- Benchmarks `raw.bits_msb_12bit_20mp` and `raw.huffman_diff_20mp`.

### Changed
- `CLAUDE.md` is no longer tracked (kept on the author's machine).
- Roadmap: the darkroom file browser (0.10.5) shows RAW and DNG files only.
- README: roadmap table removed (linked instead); prominent "zero external libraries, pure
  Zig" note, colour science included; batch export listed.
- Architecture §7b: batch export with controlled, hardware-sized parallelism.
- Roadmap: new step 0.5.6 Batch export; `bayerz mcp` becomes 0.5.7.

## [0.1.0] - 2026-11-21

Phase 0 (foundations) complete, after an independent review of all its code.

### Added
- `README.md`: project presentation, status, measured performance, security, roadmap, build.
- `tests/leak_probe.zig`, run by `zig build memcheck`: proves a leak exits with code 70.
- `reserved_exit_codes` (70) listed in `bayerz help` and `help --json`; compile-time checks
  that exit codes ascend and never reuse a reserved code.

### Fixed
- `--json` errors were not valid strings (an array of numbers) when an argument was not
  UTF-8 or a long message was cut inside a character; invalid bytes now become U+FFFD.
- `Image.View.copyFrom` panicked (safe) or was undefined behaviour (fast) on overlapping
  views; it now moves rows in a safe order.
- `Roi.fit` returned a Roi with scale 0 for a zero-sized target; it now fails with
  `error.EmptyTarget`.
- `Image.View.subView` of an empty rectangle far outside the image produced a pointer outside
  the allocation; it now returns an empty view at the origin.
- Leak checking was off in `-Doptimize=safe` builds; it now covers debug and safe.
- `parallel.suggestGrain` could return 0; it now takes the CPU count as a parameter (no
  syscall per call) and is at least 1.
- `bayerz --version COMMAND` silently ignored `--version`; it is now a usage error.
- A closed stdout made `bayerz` print a stack trace on stderr; it now exits with code 1.
- The corpus run stopped at the first unreadable directory; it now reports and continues.
- `zig build bench -- --tolerance nan` silently disabled the regression gate; rejected now.
- `-Dcorpus-limit` was only declared together with `-Dcorpus`.
- `core.Diagnostic` JSON: integers beyond 2^53 are written as strings.

### Changed
- CLI: global options declared once (each names the flag it sets); arguments copied to an
  exactly-sized allocation (no 4096-argument limit); help builds option text at compile time.
- `bayerz-decode` uses `core.ProcessAllocator` and its own named exit codes.
- Doc comments on every public declaration; `build.zig.zon` lists `tools`, `bench`, `tests`.

## [0.0.4] - 2026-11-21

### Added
- CLI command table (`cli/commands.zig`): commands declared once; dispatch and help derived.
- `bayerz help [COMMAND]` generated from the table, global options and exit codes;
  `bayerz help --json` describes the whole CLI for programs and AI agents.
- `bayerz version` (`--json` adds the Zig version).
- Global `--json`: one JSON document on stdout, errors as `{"error":{"code","message"}}`.
- Stable exit codes 0–4 with documented meanings; `--` ends option parsing.
- "Did you mean" suggestions for mistyped commands (edit distance with transpositions).
- Memcheck covers `--json help`, `version --json` and a mistyped command.

### Changed
- `bayerz` with no arguments prints the help and exits with 0.
- Architecture §10: the CLI contract.

## [0.0.3] - 2026-11-21

### Added
- `core.Image`: owned RGBA f32 image, 64-byte aligned, size checked against `core.limits`;
  `Image.View` for non-owning, bounds-checked windows (`subView`, `fill`, `copyFrom`).
- `core.Rect` (overflow-free geometry: `intersect`, `contains`, `area`) and `core.Roi`
  (region + scale, `fit`, `validate`).
- `core.Diagnostic`: allocation-free error details (reason, offset, value, expected) with a
  one-line text form and JSON output.
- `core.limits`: the single source of size limits (65 535 px per side, 200 MP).
- `core.simd`: `Pixel` (`@Vector(4, f32)`), `splat`, `dot3`, `clamp`, `lerp`, `withAlpha`.
- `core.parallel.forRange` / `suggestGrain`: data parallelism on `std.Io` tasks (no thread
  pool of our own).
- Benchmarks: per-pixel cases generated from one generic; new multi-threaded and
  arithmetic-bound (`matrix_log`) cases.
- `docs/benchmarks.md`: benchmark rules, reference machine, history from 0.0.2,
  plan for comparisons with darktable, LightCraft, RawTherapee, ansel and RapidRAW.

### Changed
- `build.zig`: the library module graph is described once (`engineModules`) and instantiated
  per optimize mode; `bench` links `bz_core` built with `-Doptimize=fast`.
- Architecture §7: CPU stages are memory-bound; fuse cheap operations and process tiles.
- Roadmap: `info --structure` (0.1.3); canonical sidecar serialisation, snapshots/variants,
  `compare`, and `bayerz mcp` before 1.0 (phase 5); new phase 6 "Distribution" (signed
  releases, `bayerz update`, `install.sh`, build from source); later phases renumbered;
  GUI update button (0.10.7).

## [0.0.2] - 2026-11-21

### Added
- `core.testing`: `expectAllocationFailureSafe` (fails each allocation in turn; no leak, and
  out-of-memory must be reported as such) and `fuzzParser` (byte-level fuzz target for any
  parser; parse errors accepted, panics and leaks fail).
- `core.ProcessAllocator`: executables in Debug exit with code 70 on any leak.
- `raw.file_extensions` / `raw.hasRawExtension`: the single list of known RAW extensions.
- `zig build corpus -Dcorpus=PATH [-Dcorpus-limit=N]`: runs the reading code on every RAW
  file under PATH with a leak-checking allocator, with a per-format report.
- `zig build memcheck`: the executables under valgrind, with expected exit codes and stderr.
- `zig build bench`: benchmark harness with per-machine baselines in `bench/baselines/`,
  median of up to 31 runs, fails on regressions over 5 %; first cases: memory-bandwidth
  calibration and a 20 MP RGBA f32 per-pixel kernel.

### Changed
- `cli.run` takes an allocator.
- Architecture §12: gate commands updated to Zig 0.17 optimize modes (`-Doptimize=safe`);
  fuzzing requires the LLVM backend.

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
- Project idea (`docs/idea.md`).
- Architecture (`docs/architecture.md`): principles, module layout, RAW reading layers,
  process isolation, pixel pipeline, comptime-derived parameters, CLI, memory discipline,
  quality gates, versioning.
- Roadmap (`docs/roadmap.md`) from 0.0.1 to 1.0.0.
- License: AGPL-3.0-or-later.
