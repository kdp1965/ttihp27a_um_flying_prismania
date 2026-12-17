"""Put together the four bodies the birds wear in program 5, each 32 x 32 texels, as text.

    '.' nothing, and a hexadecimal digit 1..f for a color of the palette (prismania.SPRITE_PALETTE: PICO-8's,
    but for 5, which is black here):
    1 dark blue   2 dark purple   3 dark green   4 brown    5 black       6 light gray   7 white   8 red
    9 orange      a yellow        b green        c blue     d lavender    e pink         f peach

A body goes between a prism's own wings, which are a mirrored pair seen from the front.  A texel
is four bird-space pixels; the body's middle is the bird's.  The birds wear them by number: a
bird's body is its number's low two bits.

    0   the felt pig of the photo (felt_pig.txt, made by pig_from_photo.py)
    1   the Tiny Tapeout logo, in its own colors
    2   the felt pig, facing the other way
    3   a pig drawn here, seen head-on

    draw_bodies.py OUT.txt [PREVIEW.png]

This made the bodies bodies.txt began with.  bodies.txt has been edited by hand since and is the
thing to edit now (see bodies_tool.py): this script will not write over it, and what it writes
has none of that file's comments.  Give it another name to see what it draws.
"""
import pathlib, sys
import numpy as np

here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent))
import prismania

SIDE = 32
DARK_BLUE, DARK_PURPLE, WHITE, RED, BLUE, PINK, PEACH = 1, 2, 7, 8, 12, 14, 15
y, x = np.mgrid[0:SIDE, 0:SIDE]


def rim_of(shape):
    """The texels of a shape that touch its outside."""
    return shape & ~(np.roll(shape, 1, 0) & np.roll(shape, -1, 0) & np.roll(shape, 1, 1) & np.roll(shape, -1, 1))


def felt_pig():
    rows = (here / "felt_pig.txt").read_text().split()
    pig = np.array([[".123456789abcdef".index(c) for c in row] for row in rows], dtype=np.int64)
    assert not pig[:, -1].any()
    return np.roll(pig, 1, axis=1)                                      # its tail makes it sit left of the middle: a texel right


def front_pig():
    """A pig seen head-on: peach, with a pink snout and ears, and a dark purple outline."""
    sheet = np.zeros((SIDE, SIDE), dtype=np.int64)
    body = (x - 15.5) ** 2 + (y - 17.0) ** 2 <= 10.6 ** 2
    for ear_x in (7.5, 23.5):                                           # the ears, behind the head
        ear = (np.abs(x - ear_x) <= (y - 3.5) * 0.7 + 0.5) & (y >= 4) & (y <= 10)
        sheet[ear] = DARK_PURPLE
        sheet[ear & (np.abs(x - ear_x) <= (y - 5.5) * 0.5) & (y <= 9)] = PINK
    for foot_x in (10, 19):                                             # two trotters hanging below
        sheet[27:30, foot_x:foot_x + 3] = DARK_PURPLE
    sheet[body] = PEACH
    sheet[rim_of(body)] = DARK_PURPLE
    snout = ((x - 15.5) / 4.6) ** 2 + ((y - 19.5) / 3.2) ** 2 <= 1
    sheet[snout] = PINK
    sheet[rim_of(snout)] = DARK_PURPLE
    sheet[19:21, 13:15] = DARK_PURPLE                                   # nostrils
    sheet[19:21, 17:19] = DARK_PURPLE
    for eye_x in (10, 19):                                              # eyes: white, with dark pupils
        sheet[12:15, eye_x:eye_x + 3] = WHITE
        sheet[13:15, eye_x + 1] = DARK_BLUE
    sheet[24, 13:19] = DARK_PURPLE                                      # a smile under the snout
    sheet[22:24, 7:9] = PINK                                            # cheeks
    sheet[22:24, 23:25] = PINK
    return sheet


def logo():
    """The Tiny Tapeout logo, from the 64 x 64 one program 4 has on its wall: each texel here is the
    kind most of its four are.  White, with its two shadows in blue and in red."""
    import flash_image
    big = np.array([list(row) for row in flash_image.LOGO_TEXELS])
    sheet = np.zeros((SIDE, SIDE), dtype=np.int64)
    for row in range(SIDE):
        for column in range(SIDE):
            four = list(big[2 * row:2 * row + 2, 2 * column:2 * column + 2].reshape(-1))
            kind = max("#co.", key=lambda k: (four.count(k), k != "."))
            sheet[row, column] = {"#": WHITE, "c": BLUE, "o": RED, ".": 0}[kind if four.count(kind) >= 2 else "."]
    return sheet


assert pathlib.Path(sys.argv[1]).resolve() != (here / "bodies.txt").resolve(), "bodies.txt is edited by hand now: write to another file"
bodies = [felt_pig(), logo(), felt_pig()[:, ::-1], front_pig()]
assert all(body.shape == (SIDE, SIDE) for body in bodies)
text = "\n\n".join("\n".join("".join(".123456789abcdef"[v] for v in row) for row in body) for body in bodies) + "\n"
open(sys.argv[1], "w").write(text)
if len(sys.argv) > 2:
    from PIL import Image
    shown = (prismania.SPRITE_PALETTE * 255 // 63).astype(np.uint8)
    shown[0] = (40, 30, 80)
    picture = np.zeros((SIDE, 4 * SIDE + 6, 3), np.uint8) + 20
    for n, body in enumerate(bodies):
        picture[:, n * (SIDE + 2):n * (SIDE + 2) + SIDE] = shown[body]
    Image.fromarray(picture).resize((picture.shape[1] * 5, picture.shape[0] * 5), Image.NEAREST).save(sys.argv[2])
print("four bodies written to", sys.argv[1])
