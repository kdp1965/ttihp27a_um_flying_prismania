"""Draw the flying pig's sheet: four poses of 64 x 32 texels, as text.

    '.' nothing     'p' pink (the body)     'd' dark pink (outline, snout, ear, legs, tail)     'w' white (the wings)

The pig faces left, the way the flock flies.  It keeps inside columns 9..55 and rows 2..28, which is
what every bird's box shows of the sheet.

    draw_pig.py OUT.txt [PREVIEW.png]
"""
import sys
import numpy as np

COLUMNS, ROWS = 64, 32
y, x = np.mgrid[0:ROWS, 0:COLUMNS]


def inside(polygon):
    """Texels whose centers are inside a convex polygon given clockwise or counterclockwise."""
    sides = []
    for (x0, y0), (x1, y1) in zip(polygon, polygon[1:] + polygon[:1]):
        sides.append((x1 - x0) * (y - y0) - (y1 - y0) * (x - x0))
    return np.all([s >= 0 for s in sides], axis=0) | np.all([s <= 0 for s in sides], axis=0)


def pose(n):
    sheet = np.full((ROWS, COLUMNS), ".", dtype="<U1")
    body = ((x - 35) / 15.0) ** 2 + ((y - 16) / 8.3) ** 2 <= 1
    head = (x - 20) ** 2 + (y - 15) ** 2 <= 7.2 ** 2
    flesh = body | head

    # The legs trot: the front pair and the hind pair swing opposite ways through the four poses.
    swing = (-2, -1, 1, 2)[n]
    for foot_x, way in ((25, 1), (30, -1), (41, 1), (46, -1)):
        for step, row in enumerate(range(22, 28)):
            lean = (way * swing * step) // 5
            sheet[row, foot_x + lean:foot_x + lean + 3] = "d"

    # The tail: a small curl behind.
    for tx, ty in ((50, 13), (51, 12), (52, 11), (53, 12), (53, 13), (52, 14)):
        sheet[ty, tx] = "d"

    # The ear, behind the head's top.
    sheet[inside([(21, 9), (26, 9), (25, 3)])] = "d"

    # Body and head: pink, with a dark rim one texel wide.
    rim = flesh & ~(np.roll(flesh, 1, 0) & np.roll(flesh, -1, 0) & np.roll(flesh, 1, 1) & np.roll(flesh, -1, 1))
    sheet[flesh] = "p"
    sheet[rim] = "d"

    # The snout, with two nostrils; the eye is a hole the sky shows through.
    snout = ((x - 11.5) / 2.6) ** 2 + ((y - 16.5) / 3.2) ** 2 <= 1
    sheet[snout] = "d"
    sheet[15, 11] = sheet[18, 11] = "p"
    sheet[12, 17] = sheet[13, 17] = "."
    sheet[12, 18] = "."

    # All of that a row lower, to leave the wing room above.
    sheet, flesh = np.roll(sheet, 1, axis=0), np.roll(flesh, 1, axis=0)

    # The wing, from the shoulder: a feather shape swept back, that swings from up, through half
    # up and level, to down across the body.  Along its length it swells and tapers to a point;
    # its trailing edge (the lower side) is cut into feathers.
    angle = np.radians((40, 20, -2, -30)[n])                # from straight back, counterclockwise
    length = 16.0
    back_x, back_y = np.cos(angle), -np.sin(angle)          # the wing's axis (rows grow downward)
    from_x, from_y = x - 31.0, y - 12.0                     # from the shoulder
    along = from_x * back_x + from_y * back_y
    across = from_x * back_y - from_y * back_x              # positive on the upper (leading) side
    reach = np.clip(along / length, 0, 1)
    half_width = 5.6 * np.sin(np.pi * reach ** 0.55)
    feather = 1.4 * (np.floor(along / 4.0) % 2)             # the trailing edge steps in and out
    wing = (along >= 0) & (along <= length) & (across <= 0.8 * half_width) & (across >= -(half_width - feather))
    rim = wing & ~(np.roll(wing, 1, 0) & np.roll(wing, -1, 0) & np.roll(wing, 1, 1) & np.roll(wing, -1, 1))
    sheet[wing] = "w"
    sheet[rim & flesh] = "d"                                # over the body the wing gets a rim, to stand off it
    return sheet


sheets = [pose(n) for n in range(4)]
for sheet in sheets:
    used = np.argwhere(sheet != ".")
    assert used[:, 0].min() >= 2 and used[:, 0].max() <= 28 and used[:, 1].min() >= 9 and used[:, 1].max() <= 55, (used.min(axis=0), used.max(axis=0))
text = "\n\n".join("\n".join("".join(row) for row in sheet) for sheet in sheets) + "\n"
open(sys.argv[1], "w").write(text)
if len(sys.argv) > 2:
    from PIL import Image
    colors = {".": (40, 30, 80), "p": (255, 150, 180), "d": (170, 60, 100), "w": (255, 255, 255)}
    picture = np.zeros((2 * ROWS + 2, 2 * COLUMNS + 2, 3), np.uint8) + 20
    for n, sheet in enumerate(sheets):
        oy, ox = (n // 2) * (ROWS + 2), (n % 2) * (COLUMNS + 2)
        for key, color in colors.items():
            picture[oy:oy + ROWS, ox:ox + COLUMNS][sheet == key] = color
    Image.fromarray(picture).resize((picture.shape[1] * 6, picture.shape[0] * 6), Image.NEAREST).save(sys.argv[2])
print(text.split("\n\n")[0])
