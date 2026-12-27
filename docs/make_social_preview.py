#!/usr/bin/env python3
"""Draw the repository's social preview, docs/social_preview.png: 1280 x 640, dark.

usage: python docs/make_social_preview.py [OUT.png]

GitHub shows this picture wherever the repository is linked (Settings, General, Social preview:
it is uploaded there by hand, GitHub has no other way to set it).  It asks for 1280 x 640 and
under 1 MB.

Everything in it is the chip's own picture:

  the backdrop     one frame of the chip's own show, a starburst, worked out by the model
                   (model/prismania.py) and shown at two screen pixels for each of the chip's.
                   The frame is one whose light is on the right, so the title has the left.
  the title        in a pixel font drawn here, each of its pixels five of the chip's, over
                   a stack of the spectrum's colors in the chip's 64-color palette
  four lines       what the chip is, two lines of its numbers, and the author and the shuttle
  the thumbnails   the seven programs from the flash, from the screenshots in docs/

The text is white on a dark veil, so it is read by brightness; the colors are decoration.

Needs numpy and Pillow (what the model runs in).  The two lines under the title use fonts of
macOS (Avenir Next, Menlo) and fall back to Pillow's own font elsewhere.
"""
import pathlib
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

DOCS = pathlib.Path(__file__).resolve().parent
ROOT = DOCS.parent
sys.path.insert(0, str(ROOT / "model"))
import prismania

WIDTH, HEIGHT = 1280, 640       # what GitHub asks for
MARGIN        = 56              # nothing that matters is nearer an edge than this
VEIL          = (9, 11, 17)     # the dark that the text and the thumbnails sit on

# ---- the backdrop ---------------------------------------------------------------------------------
# A starburst of the chip's own show whose light is on the right of the screen: the one that
# begins at frame 6,262, with its center at x = 506, y = 115.  Twenty frames in, its rays reach
# the edges.  The card shows 640 x 320 of the frame's 640 x 480, from row BACKDROP_TOP down.
BACKDROP_FRAME = 6262 + 20
BACKDROP_TOP   = 0

# ---- the title ------------------------------------------------------------------------------------
# A pixel font seven rows tall with stems two pixels wide, only the letters the title needs.
# '#' is a lit pixel.
GLYPHS = {
    "F": ["######", "##....", "##....", "#####.", "##....", "##....", "##...."],
    "L": ["##....", "##....", "##....", "##....", "##....", "##....", "######"],
    "Y": ["##..##", "##..##", "##..##", ".####.", "..##..", "..##..", "..##.."],
    "I": ["####", ".##.", ".##.", ".##.", ".##.", ".##.", "####"],
    "N": ["##...##", "###..##", "####.##", "##.####", "##..###", "##...##", "##...##"],
    "G": [".####.", "##..##", "##....", "##.###", "##..##", "##..##", ".####."],
    "P": ["#####.", "##..##", "##..##", "#####.", "##....", "##....", "##...."],
    "R": ["#####.", "##..##", "##..##", "#####.", "##.##.", "##..##", "##..##"],
    "S": [".#####", "##....", "##....", ".####.", "....##", "....##", "#####."],
    "M": ["##...##", "###.###", "#######", "##.#.##", "##...##", "##...##", "##...##"],
    "A": [".####.", "##..##", "##..##", "######", "##..##", "##..##", "##..##"],
}
TITLE        = ["FLYING", "PRISMANIA"]
TITLE_SCALE  = 10               # screen pixels for a pixel of the font: five of the chip's pixels
TITLE_TOP    = 64
TITLE_GAP    = 3                # font pixels between the title's two lines
# The stack under the title, nearest the letters first: the spectrum in the chip's palette (each
# of red, green and blue is 0, 85, 170 or 255).  Each layer is STACK_STEP screen pixels further
# down and to the right than the one before.
SPECTRUM     = [(255, 0, 85), (255, 170, 0), (255, 255, 0), (0, 255, 85), (0, 170, 255), (170, 85, 255)]
STACK_STEP   = 3
TITLE_COLOR  = (255, 255, 255)

# ---- the thumbnails -------------------------------------------------------------------------------
# Programs 1 to 7, in order (the backdrop is program 0).
THUMBNAILS = ["screenshot_pyramids.png", "screenshot_fireworks.png", "screenshot_tunnel.png", "screenshot_tunnel_logo.png",
              "screenshot_bodies.png", "screenshot_flock.png", "screenshot_galaxy.png"]
THUMB_WIDTH, THUMB_HEIGHT = 160, 120   # a quarter of the screen; seven and their gaps span the margins
THUMB_GAP    = 8
THUMB_EDGE   = (120, 128, 150)  # the thin frame around each


def smooth(low, high, value):
    """0 at or below 'low', 1 at or above 'high', and a smooth S between (works on arrays)."""
    t = np.clip((value - low) / (high - low), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def font(candidates, size):
    """The first of the fonts that this machine has; Pillow's own if it has none of them."""
    for path, index in candidates:
        try:
            return ImageFont.truetype(path, size, index=index)
        except OSError:
            pass
    return ImageFont.load_default()


def backdrop():
    """The chip's frame, two screen pixels for each of its own, 640 x 320 of it."""
    levels = np.asarray(prismania.render(BACKDROP_FRAME))               # (480, 640, 3), each 0 to 3
    rgb = (levels[BACKDROP_TOP:BACKDROP_TOP + HEIGHT // 2] * 85).astype(np.uint8)
    return Image.fromarray(rgb).resize((WIDTH, HEIGHT), Image.NEAREST)


def veil():
    """The dark over the backdrop: solid at the left, where the title is, thinning out toward the
    light; and along the bottom, where the thumbnails are."""
    x = np.arange(WIDTH)[None, :]
    y = np.arange(HEIGHT)[:, None]
    left = 0.93 * (1 - smooth(470, 900, x))
    bottom = 0.90 * smooth(400, 560, y)
    alpha = 1 - (1 - left) * (1 - bottom)                               # the two together
    layer = np.zeros((HEIGHT, WIDTH, 4), np.uint8)
    layer[..., :3] = VEIL
    layer[..., 3] = np.round(alpha * 255)
    return Image.fromarray(layer)


def text_width(text):
    """A line of the title in font pixels: its glyphs with one pixel between them."""
    return sum(len(GLYPHS[letter][0]) for letter in text) + len(text) - 1


def draw_pixels(draw, text, left, top, color):
    """A line of the title at 'left', 'top' (screen pixels), in one color."""
    for letter in text:
        glyph = GLYPHS[letter]
        for row, line in enumerate(glyph):
            for column, lit in enumerate(line):
                if lit == "#":
                    x = left + column * TITLE_SCALE
                    y = top + row * TITLE_SCALE
                    draw.rectangle([x, y, x + TITLE_SCALE - 1, y + TITLE_SCALE - 1], fill=color)
        left += (len(glyph[0]) + 1) * TITLE_SCALE


def draw_title(card):
    """The title's two lines: the spectrum's stack first, farthest layer first, then the letters.
    Returns the screen row under it."""
    draw = ImageDraw.Draw(card)
    top = TITLE_TOP
    for line in TITLE:
        for layer in range(len(SPECTRUM), 0, -1):
            offset = layer * STACK_STEP
            draw_pixels(draw, line, MARGIN + offset, top + offset, SPECTRUM[layer - 1])
        draw_pixels(draw, line, MARGIN, top, TITLE_COLOR)
        top += (7 + TITLE_GAP) * TITLE_SCALE
    return top - TITLE_GAP * TITLE_SCALE + len(SPECTRUM) * STACK_STEP


def draw_lines(card, top):
    """What the chip is, whose it is and which shuttle it is on, in four lines under the title.
    Each line is pieces of text on one baseline, so that it can mix fonts.  Each has a soft dark
    shadow, so that it reads where the veil has thinned and the light's rays are behind it."""
    sans = [("/System/Library/Fonts/Avenir Next.ttc", 2), ("/System/Library/Fonts/HelveticaNeue.ttc", 1)]
    mono = [("/System/Library/Fonts/Menlo.ttc", 0), ("/System/Library/Fonts/SFNSMono.ttf", 0)]
    bold = [("/System/Library/Fonts/Menlo.ttc", 1), ("/System/Library/Fonts/SFNSMono.ttf", 0)]
    bright, quiet = (240, 242, 248), (184, 190, 206)
    what, facts = font(sans, 34), font(mono, 22)
    # (the baseline's row, the pieces: text, font, color)
    lines = [(top + 56,  [("A Tiny Tapeout VGA screen saver, and a player", what, bright)]),
             (top + 98,  [("640 x 480 at 60 Hz  \u00b7  64 colors  \u00b7  no frame buffer", facts, quiet)]),
             (top + 130, [("8 programs: 1 on the chip, 7 from a QSPI flash", facts, quiet)]),
             (top + 180, [("Ken Pettit", font(sans, 28), bright), ("  \u00b7  ", facts, quiet), ("ttihp27a", font(bold, 24), bright)])]

    def draw_all(draw, color=None, dx=0, dy=0):
        for baseline, pieces in lines:
            x = MARGIN
            for words, face, fill in pieces:
                draw.text((x + dx, baseline + dy), words, font=face, fill=color or fill, anchor="ls")
                x += draw.textlength(words, font=face)

    shadow = Image.new("RGBA", card.size, (0, 0, 0, 0))
    shadow_draw = ImageDraw.Draw(shadow)
    for dx, dy in ((0, 0), (0, 2), (2, 0), (-2, 0), (0, -2)):                # a little wider than the letters
        draw_all(shadow_draw, VEIL + (255,), dx, dy)
    shadow = shadow.filter(ImageFilter.GaussianBlur(5))
    card.paste(Image.alpha_composite(card.convert("RGBA"), shadow).convert("RGB"))
    draw_all(ImageDraw.Draw(card))


def draw_thumbnails(card):
    """The seven programs from the flash, in a row along the bottom."""
    draw = ImageDraw.Draw(card)
    top = HEIGHT - MARGIN - THUMB_HEIGHT
    left = MARGIN
    for name in THUMBNAILS:
        picture = Image.open(DOCS / name).convert("RGB").resize((THUMB_WIDTH, THUMB_HEIGHT), Image.LANCZOS)
        card.paste(picture, (left, top))
        draw.rectangle([left - 1, top - 1, left + THUMB_WIDTH, top + THUMB_HEIGHT], outline=THUMB_EDGE, width=1)
        left += THUMB_WIDTH + THUMB_GAP


def main():
    out = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else DOCS / "social_preview.png"
    card = Image.alpha_composite(backdrop().convert("RGBA"), veil()).convert("RGB")
    under_title = draw_title(card)
    draw_lines(card, under_title)
    draw_thumbnails(card)
    card.save(out, optimize=True)
    print(f"{out}: {card.width} x {card.height}, {out.stat().st_size:,} bytes (GitHub takes up to 1,000,000)")


main()
