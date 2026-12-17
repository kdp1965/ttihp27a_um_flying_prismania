"""Turn the photo of a felt pig into one of program 5's bodies: 32 x 32 texels in the fixed palette.

    pig_from_photo.py PHOTO OUT.txt [PREVIEW.png]

The body is written as 32 rows of 32 characters: '.' nothing, and a hexadecimal digit 1..f for a
color of the palette (prismania.SPRITE_PALETTE: the PICO-8 colors, but for 5, which is black).

A photo's colors alone do not part the pig from the finger it stands on and the room behind it,
so where the pig is, and where its snout, legs and tail are, is read off the picture as ellipses.
They belong to this one photo (900 x 620).  What comes from the photo is the outline inside those
bounds, and where the pig is lit and where it is deeper in color.  (Its shaded side is left the
body's color: the palette's next warm tone down from peach is a strong pink, and the shade came
out looking like a bib.)
"""
import sys
import numpy as np
from PIL import Image

SIDE = 32
PEACH, PINK, WHITE, DARK_PURPLE, DARK_BLUE = 15, 14, 7, 2, 1

im = np.array(Image.open(sys.argv[1]).convert("RGB")).astype(np.int32)
r, g, b = im[..., 0], im[..., 1], im[..., 2]
rows, columns = np.mgrid[0:im.shape[0], 0:im.shape[1]]


def ellipse(cx, cy, rx, ry):
    return ((columns - cx) / rx) ** 2 + ((rows - cy) / ry) ** 2 <= 1


def grow(mask, seeds):
    """The part of a mask joined to the seeds (four-connected)."""
    reached = np.zeros_like(mask)
    stack = [s for s in seeds if mask[s]]
    for s in stack:
        reached[s] = True
    while stack:
        y, x = stack.pop()
        for ny, nx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
            if 0 <= ny < mask.shape[0] and 0 <= nx < mask.shape[1] and mask[ny, nx] and not reached[ny, nx]:
                reached[ny, nx] = True
                stack.append((ny, nx))
    return reached


def shrink(mask, times):
    for _ in range(times):
        mask = mask & np.roll(mask, 1, 0) & np.roll(mask, -1, 0) & np.roll(mask, 1, 1) & np.roll(mask, -1, 1)
    return mask


def swell(mask, times):
    for _ in range(times):
        mask = mask | np.roll(mask, 1, 0) | np.roll(mask, -1, 0) | np.roll(mask, 1, 1) | np.roll(mask, -1, 1)
    return mask


# Where the pig is, roughly: body, head, ears.
about = ellipse(455, 315, 300, 200) | ellipse(330, 250, 205, 200) | ellipse(205, 90, 75, 80) | ellipse(512, 135, 85, 90)
# Inside that it is pinker than the room (red well above green) and paler than the finger.
pig = about & (((r - g > 20) & (r > 140)) | (r < 95)) & ((rows < 455) | (g > 160))
pig = shrink(swell(pig, 5), 5)                                                    # close small gaps
pig = grow(pig, [(300, 450)])                                                     # the piece the body's middle is in
edge = [(y, x) for y in range(pig.shape[0]) for x in (0, pig.shape[1] - 1)] + [(y, x) for x in range(pig.shape[1]) for y in (0, pig.shape[0] - 1)]
pig = ~grow(~pig, edge)                                                           # the eyes are inside it
# The legs and the tail stand against the finger and the window, where the colors do not tell.
pig = pig | ellipse(772, 285, 40, 40) | ellipse(250, 495, 42, 50) | ellipse(415, 540, 45, 48) | ellipse(615, 520, 50, 48)

snout = ellipse(232, 318, 74, 62) & pig
nostrils = (ellipse(205, 322, 13, 17) | ellipse(258, 330, 13, 17)) & pig
eyes = (r < 95) & pig & ~snout
inner_ear = (r - g > 62) & (rows < 250) & pig
# Where the light falls, from the photo's brightness against the pig's own middle value.
brightness = (r + g + b) / 3.0
middle = np.median(brightness[pig & ~eyes & ~snout])
lit = pig & (brightness > middle + 14) & (rows < 330)

ys, xs = np.nonzero(pig)
top, bottom, left, right = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
scale = max(right - left, bottom - top) / (SIDE - 2.0)                            # a texel's size in photo pixels: a texel of margin
wide, tall = int(round((right - left) / scale)), int(round((bottom - top) / scale))
x0, y0 = (SIDE - wide) // 2, (SIDE - tall) // 2
sheet = np.zeros((SIDE, SIDE), dtype=np.int64)
for ty in range(tall):
    for tx in range(wide):
        a, c = top + int(ty * scale), top + int((ty + 1) * scale)
        e, f = left + int(tx * scale), left + int((tx + 1) * scale)
        if pig[a:c, e:f].mean() < 0.5:
            continue
        share = lambda mask: mask[a:c, e:f].mean()
        if share(eyes) > 0.3:
            color = DARK_BLUE
        elif share(nostrils) > 0.3:
            color = DARK_PURPLE
        elif share(snout) > 0.5 or share(inner_ear) > 0.45:
            color = PINK
        elif share(lit) > 0.6:
            color = WHITE
        else:
            color = PEACH
        sheet[y0 + ty, x0 + tx] = color
text = "\n".join("".join(".123456789abcdef"[v] for v in row) for row in sheet) + "\n"
open(sys.argv[2], "w").write(text)
print(text)
if len(sys.argv) > 3:
    sys.path.insert(0, __import__("pathlib").Path(__file__).resolve().parent.parent.as_posix())
    import prismania
    shown = (prismania.SPRITE_PALETTE * 255 // 63).astype(np.uint8)
    shown[0] = (40, 30, 80)
    Image.fromarray(shown[sheet]).resize((SIDE * 10, SIDE * 10), Image.NEAREST).save(sys.argv[3])
