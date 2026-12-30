# How fast it is

How long Bayerz takes to read and develop a RAW file, compared with other programs, including the
cases where it is slower.

All these numbers come from the same computer: a Ryzen 7 5700G processor (8 cores), a Radeon RX 6650
XT graphics card and 16 GB of memory. Yours will give different ones, but the proportions should be
similar.

## From RAW to JPEG

One 20 MP photo of an OM-1, from the file to a finished JPEG, the program's start included:

| Program | Time |
|---|---|
| Bayerz 0.4.6, on the graphics card | 0.44 s |
| Bayerz 0.4.6, on the processor alone | 0.82 s |
| darktable-cli 5.6, with its defaults | 3.6 s |

The programs don't do exactly the same work: darktable has more modules, its own look, and writes
the whole sensor area. Take the table as an order of magnitude rather than a race.

## Reading the RAW data

Developing starts by unpacking the numbers the camera wrote. Bayerz has its own decoders for this,
while most other editors share a few libraries.

![Bars of the time four decoders take on seven files. Bayerz is the fastest on five; rawspeed is a little faster on the GH5 II, rawler on the DJI. The table below has every number.](../images/decoding.svg)

Here are the same numbers in milliseconds (lower is faster):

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
