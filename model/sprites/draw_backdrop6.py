#!/usr/bin/env python3
"""Draw the picture that goes behind program 6's birds: dusk over a line of hills, Jupiter close by.

    draw_backdrop6.py OUT.png [--replace]

The picture is 640 x 480 pixels in the bodies' fifteen fixed colors (prismania.SPRITE_PALETTE; in
the chip, body_color in fp_frame.v), a nibble a pixel on the flash.  Color number 0 is "nothing
here": the chip's own sky, with its nebula and its stars, shows through.  From the top:

    the chip's sky                     see-through, thinning out into the picture below
    Jupiter                            large in the upper left: its belts and zones, the Great Red
                                       Spot, lit from the lower right where the sun is, its far
                                       limb darker; two moons beside it, one's shadow on it
    the afterglow                      bands, dark above to bright at the horizon, their edges
                                       broken into thin lines as on an old poster
    the sun                            half set, with dark bars across its lower part
    three lines of hills               each darker than the one behind it; the nearest is black,
                                       with fir trees and a house with lit windows

It is written as an indexed-color PNG whose palette is bodies.gpl's (the colors as the screen
shows them), see-through where the sky is to show.  That file, backdrop6.png, is then the thing
to edit, in a drawing program with the same palette: this script will not write over it unless
told to (--replace).  model/flash_image.py reads the PNG (backdrop_sheet).
"""
import pathlib, sys
import numpy as np
from PIL import Image

here = pathlib.Path(__file__).resolve().parent
W, H = 640, 480
NOTHING, DARK_BLUE, DARK_PURPLE, DARK_GREEN, BROWN, BLACK, LIGHT_GRAY, WHITE = range(8)
RED, ORANGE, YELLOW, GREEN, BLUE, LAVENDER, PINK, PEACH = range(8, 16)

yy, xx = np.mgrid[0:H, 0:W]
picture = np.zeros((H, W), dtype=np.uint8)


def lines(top, rows, above, below):
    """A soft edge between two bands, 'rows' high from row 'top': thin lines of the lower band's
    color among the upper band's, more of them the farther down.  Eight steps of two-line pairs."""
    step = rows / 8.0
    for row in range(top, top + rows):
        share = int((row - top) / step)                 # 0..7: how many rows in eight are the lower color
        picture[row, :] = below if (row * 3) % 8 < share else above


# ---- the afterglow: the bands and their edges
HORIZON = 352
bands = [(196, NOTHING), (236, DARK_BLUE), (272, DARK_PURPLE), (300, RED), (322, ORANGE), (340, YELLOW)]
for (top, color), (next_top, _) in zip(bands, bands[1:] + [(HORIZON + 40, None)]):
    picture[top:next_top, :] = color
for (top, color), (_, above) in zip(bands[1:], bands):
    lines(top - 24, 24, above, color)
# Where the chip's sky thins out into the dark blue, the lines run a little longer.
lines(172, 64, NOTHING, DARK_BLUE)

# ---- the sun: a disc half below the horizon, bars of the sky's color across its lower part
SUN_X, SUN_Y, SUN_R = 404, HORIZON - 14, 78
disc = (xx - SUN_X) ** 2 + (yy - SUN_Y) ** 2 <= SUN_R ** 2
sun = np.where(yy < SUN_Y - 22, YELLOW, np.where(yy < SUN_Y + 14, ORANGE, RED))
below_middle = np.clip(yy - (SUN_Y - 34), 0, None)
bar = (below_middle > 0) & ((below_middle % 12) >= 11 - below_middle // 12)     # bars that widen toward the horizon
picture[disc & ~bar] = sun[disc & ~bar]


# ---- Jupiter, a near neighbor in the upper left
#
# A disc of belts (dark) and zones (light) across it, a little tilted, their edges wavy.  It is a
# ball lit from the front and the lower right: toward its upper left limb, where the light falls
# slanting, the colors are a step darker, and the last sliver is night, dark blue.  The disc
# stays whole and round, and hides the sky behind it: no star shows through its night side.
JUPITER_X, JUPITER_Y, JUPITER_R = 128, 104, 84
TILT = np.radians(-14)
u, v = (xx - JUPITER_X) / JUPITER_R, (yy - JUPITER_Y) / JUPITER_R       # -1..1 across and down the disc
on_disc = u * u + v * v <= 1.0
across = u * np.cos(TILT) + v * np.sin(TILT)                            # along the belts
down = -u * np.sin(TILT) + v * np.cos(TILT)                             # from the north pole (-1) to the south (1)
# Each belt or zone from the latitude where it begins, north to south.
BELTS = [(-1.00, BROWN), (-0.80, PEACH), (-0.64, ORANGE), (-0.55, WHITE), (-0.40, BROWN), (-0.20, PEACH),
         (-0.08, WHITE), (0.06, PEACH), (0.14, BROWN), (0.32, PEACH), (0.50, ORANGE), (0.60, WHITE), (0.74, BROWN)]
planet = np.zeros((H, W), dtype=np.uint8)
for n, (begins, color) in enumerate(BELTS):
    wavy = begins + 0.016 * np.sin(across * (9 + 2 * (n % 3)) + n) + 0.008 * np.sin(across * 23 + 2 * n)
    planet[down >= wavy] = color
# The Great Red Spot, in the south, with a pale collar around it.
spot = ((across - 0.30) / 0.21) ** 2 + ((down - 0.33) / 0.115) ** 2
planet[spot <= 1.45] = WHITE
planet[spot <= 1.0] = RED
planet[spot <= 0.30] = ORANGE
# The light: the ball's surface faces (u, v, out of the screen); the sun is to the lower right.
out_of_screen = np.sqrt(np.clip(1.0 - u * u - v * v, 0.0, 1.0))
LIGHT = np.array([0.42, 0.30, 0.86])
lit = (u * LIGHT[0] + v * LIGHT[1] + out_of_screen * LIGHT[2]) / np.linalg.norm(LIGHT)
DARKER = np.arange(16, dtype=np.uint8)                                  # a color a step darker, for slanting light
DARKER[[WHITE, PEACH, ORANGE, BROWN, RED]] = [LAVENDER, BROWN, BROWN, DARK_PURPLE, DARK_PURPLE]
planet = np.where(lit < 0.10, DARK_BLUE, np.where(lit < 0.30, DARKER[planet], planet))
# One moon's shadow on the planet, a small black dot north of the equator.
planet[((u + 0.18) / 0.050) ** 2 + ((v + 0.34) / 0.046) ** 2 <= 1.0] = BLACK
picture[on_disc] = planet[on_disc]
# Two moons to the right of it: small discs, the nearer one larger.
for moon_x, moon_y, moon_r, color in ((246, 78, 5, PEACH), (300, 132, 3, LIGHT_GRAY)):
    picture[(xx - moon_x) ** 2 + (yy - moon_y) ** 2 <= moon_r * moon_r] = color


# ---- the hills: sums of a few sines, each line darker and nearer
def ridge(base, waves):
    """The row of a hill line's top at every column."""
    x = np.arange(W)
    return base + sum(height * np.sin(2 * np.pi * (x / length + start)) for height, length, start in waves)


far = ridge(HORIZON - 6, [(13, 420.0, 0.10), (6, 170.0, 0.55), (3, 71.0, 0.20)])
middle = ridge(HORIZON + 26, [(17, 520.0, 0.62), (8, 210.0, 0.05), (3, 87.0, 0.70)])
near = ridge(HORIZON + 74, [(22, 700.0, 0.30), (9, 260.0, 0.80), (2, 61.0, 0.40)])
picture[yy >= far[None, :]] = LAVENDER
picture[yy >= middle[None, :]] = DARK_PURPLE
picture[yy >= near[None, :]] = BLACK
# A rim of light along the top of the far hills, on the side toward the sun.
rim = (yy >= far[None, :]) & (yy < far[None, :] + 2) & (np.abs(xx - SUN_X) < 190)
picture[rim] = PEACH


def fir(x, height):
    """A fir tree standing on the near hill at column x: three tiers and a trunk, black."""
    foot = int(near[x])
    for tier in range(3):
        top = foot - height + tier * height // 4
        tall = height // 2
        for row in range(top, top + tall):
            half = 1 + (row - top) * (height // 5 + tier * 2) // tall
            picture[row, max(x - half, 0):min(x + half + 1, W)] = BLACK
    picture[foot - height // 4:foot + 2, max(x - 1, 0):x + 2] = BLACK


for x, height in [(38, 46), (66, 62), (92, 40), (250, 34), (276, 52), (540, 58), (566, 38), (596, 50), (622, 30)]:
    fir(x, height)

# A house on the near hill, between the trees: black, with a roof, a chimney and two lit windows.
HOUSE_X = 164
foot = int(near[HOUSE_X])
picture[foot - 26:foot + 2, HOUSE_X - 22:HOUSE_X + 23] = BLACK
for row in range(18):                                                    # the roof
    picture[foot - 44 + row, HOUSE_X - 4 - row * 26 // 18:HOUSE_X + 5 + row * 26 // 18] = BLACK
picture[foot - 50:foot - 30, HOUSE_X + 10:HOUSE_X + 16] = BLACK          # the chimney
for wx in (HOUSE_X - 14, HOUSE_X + 5):
    picture[foot - 19:foot - 9, wx:wx + 9] = YELLOW
    picture[foot - 19:foot - 9, wx + 4] = BLACK                          # the window's bars
    picture[foot - 14, wx:wx + 9] = BLACK


# ---- write it: indexed color with bodies.gpl's palette, index 0 see-through
def palette():
    """The sixteen entries of bodies.gpl, red green blue each."""
    entries = []
    for line in (here / "bodies.gpl").read_text().splitlines():
        parts = line.split()
        if len(parts) >= 3 and all(p.isdigit() for p in parts[:3]):
            entries.append([int(p) for p in parts[:3]])
    assert len(entries) == 16, "bodies.gpl: sixteen colors"
    return entries


if __name__ == "__main__":
    out = pathlib.Path(sys.argv[1])
    assert not out.exists() or "--replace" in sys.argv, f"{out} is there already: it is edited as a picture (--replace to draw it afresh)"
    image = Image.fromarray(picture)
    image.putpalette([channel for entry in palette() for channel in entry])
    image.save(out, transparency=0, optimize=True)
    used = sorted(set(picture.reshape(-1).tolist()))
    print(f"{out}: {W} x {H}, colors {' '.join('.123456789abcdef'[c] for c in used)}; "
          f"{int((picture == 0).sum()) * 100 // picture.size}% see-through")
