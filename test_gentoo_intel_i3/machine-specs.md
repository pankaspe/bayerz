# Laptop specs (test machine)

Recorded 2026-12-06, during round 7 (`v0.11.4-1-g1235e1d`). Read-only checks.

| What | Value |
|---|---|
| Model | HP Pavilion Laptop 14-ce1xxx, BIOS F.23 |
| CPU | Intel Core i3-8145U @ 2.10 GHz (max 3.9 GHz, min 0.4 GHz), 2 cores / 4 threads, microcode 0xf6 |
| Cache | L2 512 KiB (2 instances), L3 4 MiB |
| CPU governor | `powersave` (power: AC, battery "Full") |
| RAM | 3.7 GiB (shared with the GPU); swapfile 4 GiB at `/swapfile` |
| Disk | LITEON CV8-8E128-HP SSD, 119.2 GB (`sda`, non-rotational) |
| GPU | Intel UHD Graphics 620 (WhiskeyLake-U GT2), Mesa ANV, Vulkan: "Intel(R) UHD Graphics 620 (WHL GT2)" |
| Wi-Fi | Realtek RTL8821CE (driver `rtw88`) |
| OS | Gentoo, OpenRC, profile `default/linux/amd64/23.0/desktop` |
| Kernel | 6.18.63-gentoo-dist-bin (x86_64) |
| Mesa | media-libs/mesa 26.1.8-r1, mesa_clc 26.1.8 |
| Vulkan loader | 1.4.357.0 |
| Desktop | Wayland, niri 26.04 (8ed0da4), screen scale 1.25 |
| Zig | 0.17.1 |
| Python | 3.14.10 (with PIL, used to compare images) |
| git | 2.56.1 |

Missing tools: `hyperfine`, ImageMagick (`magick`), valgrind, `/usr/bin/time`, `equery`.
Build time of Bayerz (`-Doptimize=fast`): about 2 min.
