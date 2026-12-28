# How fast it is

How long Bayerz takes to read a RAW file and to develop it, measured against other programs, the
cases where it is slower included.

All the numbers come from one computer: a Ryzen 7 5700G processor (8 cores), a Radeon RX 6650 XT
graphics card, 16 GB of memory. On yours they will differ; the proportions should be similar.

## From RAW to JPEG

One 20 MP photo of an OM-1, from the file to a finished JPEG, the program's start included:

| Program | Time |
|---|---|
| Bayerz 0.4.6, on the graphics card | 0.44 s |
| Bayerz 0.4.6, on the processor alone | 0.82 s |
| darktable-cli 5.6, with its defaults | 3.6 s |

The work is not the same: darktable has more modules and its own look, and writes the whole
sensor area. Read it as an order of magnitude, not as a race.

## Reading the RAW data

The first step of developing is to unpack the numbers the camera wrote. Bayerz does it with
decoders of its own; other editors share a few libraries.

![Bars of the time four decoders take on seven files. Bayerz is the fastest on five; rawspeed is a little faster on the GH5 II, rawler on the DJI. The table below has every number.](../images/decoding.svg)

The same numbers, in milliseconds (shorter is faster):

| File | Bayerz 0.12.2 | rawspeed (darktable) | rawler (RapidRAW) | LibRaw |
|---|---|---|---|---|
| OM-1, 20 MP | **165** | 221 | 308 | 416 |
| OM-1 High Res, 80 MP | **647** | 897 | 1132 | 1569 |
| Panasonic GH7, 25 MP | **90** | 146 | 209 | 151 |
| Panasonic GH5 II, 20 MP | 16.1 | **14.0** | 39.1 | 90.2 |
| Leica M240, 24 MP | **120** | 133 | 213 | 508 |
| DJI FC3170, 48 MP | 10.5 | 57.8 | **9.7** | 173 |
| Samsung GX20, 15 MP | **3.8** | 11.3 | 4.1 | 136 |

## How it is measured

- Each time is the median of several runs, never the best one.
- Every decoder uses all its threads: rawspeed git 74821c0, rawler 0.8.0, LibRaw 0.22.3.
- The numbers are from December 2026 and name the version of Bayerz they were taken with.
- The full record, slower cases included, is in
  [docs/benchmarks.md](https://github.com/pankaspe/bayerz/blob/main/docs/benchmarks.md).
