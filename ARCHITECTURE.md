# How Bayerz is built

A map of the code for people who want to change something, or are just curious. It takes about ten
minutes to read. To see what happens to a photo from a photographer's point of view, start from
[the pipeline](wiki/how-it-works/pipeline.md) in the wiki instead.

Bayerz is written in Zig 0.17.1 and uses no third-party code, only Zig's standard library and what the
operating system offers.

## The idea in one drawing

```
 photo.ORF                                          photo.ORF.bz  (your edit, a text file)
     │                                                    │
     ▼                                                    ▼
 bayerz-decode ──── sensor data, checked ────►  bayerz: develops the photo
 (separate program,                                       │
  no files, no network)                     graphics card, or processor
                                                          │
                                            ┌─────────────┴─────────────┐
                                            ▼                           ▼
                                        the window               JPEG, WebP, TIFF, PNG
```

There are two programs, and they must stay in the same folder.

- **`bayerz`** is the one you start. It holds the window, the command line and everything that turns
  sensor data into a picture.
- **`bayerz-decode`** reads RAW files and finished pictures, and nothing else. `bayerz` starts it when it
  needs it.

The window and the command line share the same engine, so a photo comes out the same whichever you use.

## Why reading is a separate program

A RAW file may come from anywhere, and the code that reads it is where a malicious file would strike.
So `bayerz` opens the file but never looks inside. It hands the open file to `bayerz-decode`, which has
already locked itself up: on Linux, Landlock and seccomp leave it no access to other files, the network
or other programs. The pixels come back in shared memory that the helper can no longer change, and
`bayerz` checks every value before using it. If a file crashes the helper, that photo can't be opened and
everything else goes on.

The code is in `src/isolate/`. What depends on the system is behind `system.zig`, with one folder per
system. Where there is no sandbox yet (Windows and macOS), RAW files are refused.

## From the RAW to the screen

1. **Read.** `src/raw/load.zig` recognises the format, calls its decoder and returns a `SensorImage`:
   the samples, the colour pattern, the black and white levels, the crop and the colours. What the file
   says comes first. What it doesn't say comes from the camera database, `src/raw/cameras.zon`.
2. **Plan.** `src/modules/plan.zig` turns your edit into the list of steps to run.
3. **Develop.** The steps always run in the same order, on linear light in 32-bit floating point (after
   the demosaic, in Rec. 2020). `src/gpu/Pipeline.zig` runs them on the graphics card, and
   `src/kernels/develop.zig` on the processor.
4. **Show or write.** The result goes straight to the window, or to an encoder in `src/codec/`.

Everything up to the demosaic, the lens and the resize is kept in memory. Moving a slider that comes
later only runs the rest again, which is why it feels immediate.

### One formula, two processors

The maths of each step is an ordinary Zig function in `src/kernels/`. The same function is compiled for the
processor and, through a small file in `src/kernels/gpu/`, for the graphics card. There are no shaders in
another language. The processor's result is the reference, and tests compare the card with it.

## Where things are

Each folder in `src/` is a module, and `build.zig` lists which others it may use.

| Folder | What it holds |
| --- | --- |
| `core` | What everything else uses: colour maths, running on several cores, limits, paths |
| `raw` | The RAW decoders, the camera database, the readers of JPEG, PNG, TIFF and WebP |
| `describe` | What a file says about itself, for `bayerz info` and the Library |
| `isolate` | The separate program, its sandbox and the messages between the two |
| `kernels` | The maths on pixels; in `gpu/`, the entry points for the graphics card |
| `gpu` | Vulkan: memory, commands and the developing chain on the card |
| `pipe`, `modules` | What a module is, and one file for each: exposure, AgX, denoise… |
| `edit` | Your edits: sidecars, history, variants, presets |
| `codec`, `export` | The writers of JPEG, WebP, TIFF and PNG, colour profiles, export presets |
| `analysis` | Measurements on pictures, for `bayerz analyze` and `bayerz compare` |
| `library` | The index of your photos, folders, filters, galleries |
| `platform` | The window and the input: Wayland, and a first version for Windows |
| `font`, `render`, `ui` | Text, drawing and widgets, and every word of the interface |
| `present` | Frames from the graphics card into the window |
| `darkroom` | The program you see: Library, viewer, darkroom, and the background work |
| `cli` | The command line and the MCP server |
| `dist` | Updates, signatures, the entry in the applications menu |

Most files begin with a comment that says what they do. A module's tests are in its `tests/` folder.

## Common changes

### A camera whose format we already read

Often only its colours are missing. Convert one of its photos to DNG with Adobe's converter, then:

```sh
zig build camera-entry -- photo.dng
```

This prints the entry to add to `src/raw/cameras.zon`. Before trusting its white level, develop a photo
with burnt highlights: if they turn pink, the sensor stops lower than the converter says.

### A new RAW format

Add a file to `src/raw/`, call it from `load.zig`, and follow `samsung.zig` or `pentax.zig`, which are among
the smaller ones. The decoder reads through `ByteSource`, which checks every access, and must cope with any
file, however damaged. It needs a test on a made-up file (`src/raw/testing.zig` builds them) and a fuzz
test. We compare the samples with LibRaw's on real files.

### A new module

Please open an issue first, because we keep the list short on purpose.

1. Describe it in `src/modules/NAME.zig`: name, parameters, limits, defaults. Add it to the list in
   `root.zig`, at its place in the order. The sidecar and the command line follow by themselves.
2. Write its maths in `src/kernels/NAME.zig`, run it from `develop.zig` and ask for it in `plan.zig`.
3. Add its entry point in `src/kernels/gpu/`, its name in `build.zig` and its step in `Pipeline.zig`, with a
   test that compares the card with the processor.
4. Give it its words and its place in the sidebar. The build stops until every parameter has a
   name in each language.
5. Write its page in `wiki/modules/`.

`vignette` is a good example to copy, because it's short and goes through all of these.

### A word of the interface

English is in `src/ui/strings.zig` and Italian in `src/ui/strings_it.zig`. A missing word stops the build.

## The window never waits

The window runs on one thread, and anything slow goes elsewhere: reading, developing, thumbnails,
exports and copies each have a *lane* (`src/darkroom/Lane.zig`), a thread that does one task at a time and
wakes the window when it's done. A task may only touch what it was given.

The interface is described again from scratch at every frame, so there are no widgets to keep in step
with the photo. `src/darkroom/app.zig` puts everything together. It's by far the largest file and the
hardest place to start from.

## Checking your work

```sh
zig build test-module -Dmodule=raw   # one module, while you work
zig build test                       # everything
zig build golden                     # fixed inputs still develop to the same bytes
zig build fmt-check                  # formatting
zig build check-ports                # it still builds for macOS and Windows
```

To see a change, run `zig build -Doptimize=fast` and then `./zig-out/bin/bayerz darkroom photo.ORF`. Edits are
written beside the photo, so work on a copy. `bayerz render photo.ORF -o out.png --backend cpu` and the same with
`--backend gpu` show both versions of the same picture.

How to propose a change is in [CONTRIBUTING.md](CONTRIBUTING.md), our measurements are in
[`docs/benchmarks.md`](docs/benchmarks.md), and what we know doesn't work yet is in
[`docs/buglog.md`](docs/buglog.md).
