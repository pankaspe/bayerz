#!/usr/bin/env python3
"""Draws the README's charts as SVG, in a light and a dark variant each (assets/chart-*.svg).
The numbers are the measured ones of design_doc/benchmarks.md (reference machine, Ryzen 7 5700G,
16 threads); change them there first, then here. Standard library only.

Usage: python3 tools/make_charts.py
"""
import html
import pathlib

THEMES = {
    "light": {"text": "#1f2328", "muted": "#656d76", "other": "#9aa4af", "track": "#eaeef2"},
    "dark": {"text": "#f0f6fc", "muted": "#9198a1", "other": "#6e7681", "track": "#21262d"},
}
BRAND = "#F7A41D"
WIDTH = 800
LEFT = 24
BAR_X = 292
BAR_W = 380  # the longest bar of a chart
FONT = "system-ui, -apple-system, 'Segoe UI', Helvetica, Arial, sans-serif"


def esc(s):
    return html.escape(s, quote=True)


def chart(name, title, subtitle, groups, footer):
    """groups: [(group title or None, [(label, value, text, ours)])]. Within a group the
    longest bar is full length: bars compare rows of the same group."""
    for theme, c in THEMES.items():
        y = 24
        out = []
        out.append(f'<text x="{LEFT}" y="{y + 14}" font-size="20" font-weight="700" fill="{c["text"]}">{esc(title)}</text>')
        y += 30
        out.append(f'<text x="{LEFT}" y="{y + 12}" font-size="13" fill="{c["muted"]}">{esc(subtitle)}</text>')
        y += 30
        for gtitle, rows in groups:
            if gtitle:
                out.append(f'<text x="{LEFT}" y="{y + 12}" font-size="14" font-weight="600" fill="{c["text"]}">{esc(gtitle)}</text>')
                y += 24
            top = max(v for _, v, _, _ in rows)
            for label, value, text, ours in rows:
                w = max(3.0, BAR_W * value / top)
                fill = BRAND if ours else c["other"]
                out.append(f'<text x="{LEFT}" y="{y + 16}" font-size="14" fill="{c["text"]}">{esc(label)}</text>')
                out.append(f'<rect x="{BAR_X}" y="{y}" width="{BAR_W}" height="22" rx="4" fill="{c["track"]}"/>')
                out.append(f'<rect x="{BAR_X}" y="{y}" width="{w:.1f}" height="22" rx="4" fill="{fill}"/>')
                out.append(f'<text x="{BAR_X + BAR_W + 12}" y="{y + 16}" font-size="14" font-weight="{"700" if ours else "400"}" fill="{c["text"]}">{esc(text)}</text>')
                y += 34
            y += 10
        for line in footer:
            out.append(f'<text x="{LEFT}" y="{y + 12}" font-size="12" fill="{c["muted"]}">{esc(line)}</text>')
            y += 18
        height = y + 14
        svg = (
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{height}" viewBox="0 0 {WIDTH} {height}" '
            f'role="img" aria-label="{esc(title)}" font-family="{FONT}">\n<title>{esc(title)}</title>\n'
            + "\n".join(out)
            + "\n</svg>\n"
        )
        path = pathlib.Path("assets") / f"chart-{name}-{theme}.svg"
        path.write_text(svg, encoding="utf-8")
        print(path)


chart(
    "render",
    "A 20 MP RAW, developed to a JPEG",
    "Whole process, cold start, same OM-1 file. Shorter is faster.",
    [(None, [
        ("Bayerz 0.3.7", 0.784, "0.78 s", True),
        ("darktable-cli 5.6 (defaults)", 3.60, "3.6 s", False),
    ])],
    [
        "Not the same pipeline: darktable has more modules and its own look, and writes the whole",
        "sensor area. Bayerz is CPU only here. Ryzen 7 5700G, 16 threads.",
    ],
)

chart(
    "decode",
    "Reading the RAW data",
    "Same files, same machine, pixel-identical to LibRaw. Shorter is faster.",
    [
        ("OM-1 ORF, 20 MP, Olympus compressed (one core)", [
            ("Bayerz", 148, "148 ms", True),
            ("LibRaw 0.22", 370, "370 ms", False),
        ]),
        ("The same shot as an Adobe DNG, tiled (one core)", [
            ("Bayerz", 16.9, "16.9 ms", True),
            ("LibRaw 0.22", 435, "435 ms", False),
        ]),
        ("Metadata of a 17 MB ORF, whole process", [
            ("bayerz info", 2.1, "2.1 ms", True),
            ("exiv2", 9.4, "9.4 ms", False),
        ]),
    ],
    ["Bars compare the two rows of each group. DNG from 4 makers: 2.8x to 18x faster than LibRaw."],
)

chart(
    "export",
    "Writing a 20 MP picture",
    "All 16 cores, into memory. The file is the same bytes on one core or sixteen.",
    [(None, [
        ("JPEG, quality 90", 21.6, "22 ms", True),
        ("TIFF, 16-bit, Deflate", 81, "81 ms", True),
        ("PNG, 16-bit", 107, "107 ms", True),
        ("PNG, 8-bit", 176, "176 ms", True),
    ])],
    [
        "Our own encoders. For scale: ImageMagick (libpng, one core) wrote the same 8-bit photo",
        "in 5.2 s, whole process, to a file 2 % smaller. Decoded by libjpeg-turbo and ImageMagick.",
    ],
)

chart(
    "stages",
    "Where 20 MP spends its time",
    "Each stage measured alone, 16 threads, CPU reference. Shorter is faster.",
    [(None, [
        ("Read the RAW (in the sandbox)", 168, "168 ms", True),
        ("Black and white levels", 6.5, "6.5 ms", True),
        ("Demosaic", 66, "66 ms", True),
        ("Camera colour to Rec.2020", 27, "27 ms", True),
        ("AgX tone mapping to sRGB", 138, "138 ms", True),
        ("Write the JPEG", 22, "22 ms", True),
    ])],
    [
        "The whole command takes 784 ms: it also pays for memory and conversions the stages",
        "do not. AgX is arithmetic, a job for the GPU (Phase 4).",
    ],
)
