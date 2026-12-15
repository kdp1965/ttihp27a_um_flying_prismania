"""Draw the bodies the birds wear in program 5: eight of them, each 32 x 32 texels, as text.

    '.' nothing     'p' pink     'd' dark pink     'w' white

A body goes between a prism's own wings, which are a mirrored pair seen from the front, so each
is something seen head-on.  A texel is four bird-space pixels; the body's middle is the bird's.
The birds wear them by number: a bird's body is its number's low three bits.

    0, 4       a pig                         2       the same pig, winking
    6          the same pig, eyes shut       1, 3, 5, 7   the Tiny Tapeout logo

    draw_bodies.py OUT.txt [PREVIEW.png]
"""
import pathlib, sys
import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
SIDE = 32
y, x = np.mgrid[0:SIDE, 0:SIDE]


def rim_of(shape):
    """The texels of a shape that touch its outside."""
    return shape & ~(np.roll(shape, 1, 0) & np.roll(shape, -1, 0) & np.roll(shape, 1, 1) & np.roll(shape, -1, 1))


def pig(left_eye="open", right_eye="open"):
    """A pig seen head-on."""
    sheet = np.full((SIDE, SIDE), ".", dtype="<U1")
    body = (x - 15.5) ** 2 + (y - 17.0) ** 2 <= 10.6 ** 2
    for ear_x in (7.5, 23.5):                                           # the ears, behind the head
        ear = (np.abs(x - ear_x) <= (y - 3.5) * 0.7 + 0.5) & (y >= 4) & (y <= 10)
        sheet[ear] = "d"
        sheet[ear & (np.abs(x - ear_x) <= (y - 5.5) * 0.5) & (y <= 9)] = "p"
    for foot_x in (10, 19):                                             # two trotters hanging below
        sheet[27:30, foot_x:foot_x + 3] = "d"
    sheet[body] = "p"
    sheet[rim_of(body)] = "d"
    snout = ((x - 15.5) / 4.6) ** 2 + ((y - 19.5) / 3.2) ** 2 <= 1
    sheet[rim_of(snout)] = "d"
    sheet[19:21, 13:15] = "d"                                           # nostrils
    sheet[19:21, 17:19] = "d"
    for eye_x, eye in ((10, left_eye), (19, right_eye)):
        if eye == "open":                                               # white, with a pupil the sky shows through
            sheet[12:15, eye_x:eye_x + 3] = "w"
            sheet[13:15, eye_x + 1] = "."
        else:                                                           # shut: a dark line
            sheet[14, eye_x:eye_x + 3] = "d"
    sheet[24, 13:19] = "d"                                              # a smile under the snout
    return sheet


def logo():
    """The Tiny Tapeout logo, from the 64 x 64 one program 4 has on its wall: each texel here is the
    kind most of its four are.  Its white stays white; its two shadows become pink and dark pink."""
    import flash_image
    big = np.array([list(row) for row in flash_image.LOGO_TEXELS])
    sheet = np.full((SIDE, SIDE), ".", dtype="<U1")
    for row in range(SIDE):
        for column in range(SIDE):
            four = list(big[2 * row:2 * row + 2, 2 * column:2 * column + 2].reshape(-1))
            kind = max("#co.", key=lambda k: (four.count(k), k != "."))
            sheet[row, column] = {"#": "w", "c": "p", "o": "d", ".": "."}[kind if four.count(kind) >= 2 else "."]
    return sheet


bodies = [pig(), logo(), pig(right_eye="shut"), logo(), pig(), logo(), pig("shut", "shut"), logo()]
assert all(body.shape == (SIDE, SIDE) for body in bodies)
assert (bodies[7][31, 16:] == ".").all(), "the last body's last sixteen texels are where the colors go"
text = "\n\n".join("\n".join("".join(row) for row in body) for body in bodies) + "\n"
open(sys.argv[1], "w").write(text)
if len(sys.argv) > 2:
    from PIL import Image
    colors = {".": (40, 30, 80), "p": (255, 150, 180), "d": (150, 40, 75), "w": (255, 255, 255)}
    picture = np.zeros((2 * SIDE + 2, 4 * SIDE + 6, 3), np.uint8) + 20
    for n, body in enumerate(bodies):
        oy, ox = (n // 4) * (SIDE + 2), (n % 4) * (SIDE + 2)
        for key, color in colors.items():
            picture[oy:oy + SIDE, ox:ox + SIDE][body == key] = color
    Image.fromarray(picture).resize((picture.shape[1] * 5, picture.shape[0] * 5), Image.NEAREST).save(sys.argv[2])
print("eight bodies written to", sys.argv[1])
