# compare

See how an edit changes a photo, compared with the original or between two variants.

```console
bayerz compare FILE [VARIANT [VARIANT]] [--set KEY=VALUE]... [--threshold DE] [--ignore X,Y,W,H]... [-o DIFF.png]
```

Bayerz develops the photo twice and compares the two pictures pixel by pixel. If you don't name a
variant, it compares the original, without edits, with the current variant. If you name one, it
compares the original with that one. If you name two, it compares the first with the second.

```console
bayerz compare photo.ORF
photo.ORF: original → default, 3888 × 5184
differ: 51.0 % of pixels by more than ΔE 2, within x 0-3887, y 0-5162
ΔE 2000:    mean 2.23, median 2.46, 95 % under 5.80, largest 6.45
lightness:  2.8 L* brighter on average
```

The colour difference is CIE ΔE 2000. A difference of about 1 is just noticeable, and at 2 you can
see it with the pictures side by side.

| Option | What it does |
| --- | --- |
| `--set KEY=VALUE` | Changes the second picture for this run only: try a change before making it. |
| `--threshold DE` | The difference that counts, 2 by default. `match` is true when no pixel is over it. |
| `--ignore X,Y,W,H` | Leaves a rectangle out (in the upright picture’s pixels); may repeat. |
| `-o DIFF.png` | A picture of the difference: dim grey where the two agree, yellow to red where they differ. |
| `--backend auto\|gpu\|cpu` | Where the picture is developed: the graphics card, the processor, or `auto` (the default). |
| `--device N` | The N-th graphics device Vulkan lists, instead of the best one. |
