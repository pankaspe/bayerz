#!/usr/bin/env python3
"""Draws the Bayerz mark (assets/logo.svg): a rounded square in orange outline, open at the
top right, a B inside and a small z that steps out of the opening. Paths only, no font, no
background: orange reads on light and dark pages alike. Standard library only.

Usage: python3 tools/make_logo.py
"""

ORANGE = "#F7A41D"

# A geometric B in a 60 x 90 box (two counters, cut out with the even-odd rule).
B_PATH = ("M0 0 H28 C47 0 56 11 56 24 C56 34 51 41 43 44 C53 47 60 55 60 66 C60 82 47 90 28 90 H0 Z "
          "M16 14 V38 H27 C36 38 41 33 41 26 C41 19 36 14 27 14 Z "
          "M16 52 V76 H29 C40 76 45 71 45 64 C45 57 40 52 29 52 Z")

# The square, open between the top edge and the right edge.
SQUARE = "M232 112 V184 A48 48 0 0 1 184 232 H72 A48 48 0 0 1 24 184 V72 A48 48 0 0 1 72 24 H132"

# The z: two bars and the diagonal, 1.5 times a 26 x 32 box.
Z = "M172 34 H211 L172 82 H214"

svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256" role="img" aria-label="Bayerz">
<path d="{SQUARE}" fill="none" stroke="{ORANGE}" stroke-width="10" stroke-linecap="round"/>
<path transform="translate(66 72) scale(1.3)" d="{B_PATH}" fill="{ORANGE}" fill-rule="evenodd"/>
<path d="{Z}" fill="none" stroke="{ORANGE}" stroke-width="11" stroke-linejoin="miter" stroke-linecap="butt"/>
</svg>
'''
open("assets/logo.svg", "w").write(svg)
print("assets/logo.svg")
