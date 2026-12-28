#!/usr/bin/env python3
"""Hardware-shaped model of the prismania Flying Prisms.

Every pixel is computed from (x, y, frame) alone, the way a chip without a frame buffer
has to do it, using only what synthesizes to modest logic: integer adds, compares and
shifts, small multiplies, small constant tables (ROMs), bit-mixing hashes and one
rectangular-to-polar converter (CORDIC).  numpy evaluates the same integer expression
for all pixels at once; nothing reads a neighbouring pixel or a previous frame.

Not modeled as logic yet (plain Python here, a small sequencer in the chip):
  * frame_setup(): the per-frame scalars (fades, lengths, logs), computed once per frame;
  * the event schedule, which is taken from the reference page so frames line up.

Time base: the page loops every 36 s and the prisms' motion every 2048 frames, so every phase
is a shift of the frame counter and frame f corresponds to page time f*36/2048 s.  One thing
takes longer: the planes' scroll down is a quarter faster than the page's, so the flock as a
whole is back where it was only every 8192 frames (LOOP).

Usage:  prismania.py OUTDIR FRAME [FRAME ...]      writes OUTDIR/f<frame>.png (RGB222, dithered)
"""
import json, os, pathlib, sys
import numpy as np
from PIL import Image

ROOT   = pathlib.Path(__file__).resolve().parent.parent
W, H   = 640, 480
PERIOD = 2048                       # frames per loop of everything about the prisms but the scroll down
LOOP   = 8192                       # frames until the scroll down closes too: the whole flock's loop
# The chip's frame counter runs sixteen times longer than PERIOD.  The prisms use its low 11 bits
# (their motion repeats every PERIOD frames) and, for the scroll down alone, its low 13 (LOOP
# frames); the star field uses all 15, because it drifts so slowly that it needs this long to go
# once around its 1024-pixel world and meet itself again.
STAR_PERIOD = 32768
SECOND = PERIOD / 36.0              # frames per page-second
X, Y   = np.meshgrid(np.arange(W, dtype=np.int32), np.arange(H, dtype=np.int32))

def c6(hex_color):
    """'#rrggbb' -> 6-bit-per-channel integer triple."""
    v = int(hex_color[1:7], 16)
    return np.array([round(((v >> s) & 255) * 63 / 255) for s in (16, 8, 0)], dtype=np.int32)

SPECTRUM = np.array([c6(c) for c in
    ['#ff254b', '#ff8423', '#ffe633', '#4dff7b', '#19eaff', '#356aff', '#984bff', '#ff55e9']])
WHITE = np.array([63, 63, 63], dtype=np.int32)

# ---------------------------------------------------------------- small tables (ROMs)
SIN  = np.round(64 * np.sin(2 * np.pi * np.arange(256) / 256)).astype(np.int32)   # 256 steps per turn, +-64
MANT = np.round(32 * np.log2(1 + np.arange(32) / 32)).astype(np.int32)            # log2 mantissa, 1/32 octave

def sin8(index):
    return SIN[np.asarray(index) & 255]

def log32(value):
    """32*log2(value) for value >= 1 (0 for value < 1): leading-one position plus a 32-entry table."""
    v = np.maximum(np.asarray(value, dtype=np.int64), 1)
    msb = np.floor(np.log2(v)).astype(np.int64)                 # priority encoder
    mant = np.where(msb >= 5, v >> np.maximum(msb - 5, 0), v << np.maximum(5 - msb, 0)) & 31
    return (32 * msb + MANT[mant]).astype(np.int32)

MANT_FINE = np.round(128 * np.log2(1 + (np.arange(128) + .5) / 128)).astype(np.int32)   # 1/128 octave

def log128(value):
    """128*log2(value) for a 10-bit value >= 1: leading-one position plus a 128-entry table.
    Fine enough to draw thin rings by radius ratio; the radius's 1/32-octave log is this >> 2."""
    v = np.maximum(np.asarray(value, dtype=np.int64), 1)
    msb = np.floor(np.log2(v)).astype(np.int64)
    mant = np.where(msb >= 7, v >> np.maximum(msb - 7, 0), v << np.maximum(7 - msb, 0)) & 127
    return (128 * msb + MANT_FINE[mant]).astype(np.int32)

def hash_round(x, a, b, c):
    """One mixing round on 16 bits: x ^ (x rotated a AND x rotated b) ^ x rotated c.  Gates only."""
    rot = lambda n: ((x << n) | (x >> (16 - n))) & 0xFFFF
    return x ^ (rot(a) & rot(b)) ^ rot(c)

def hash16(value, salt):
    """16-bit mixing hash without adders: three AND-XOR rounds."""
    x = np.asarray(value, dtype=np.int64)
    x = ((x ^ (x << 8)) & 0xFFFF) ^ salt
    for a, b, c in ((1, 8, 2), (3, 5, 7), (6, 11, 13)):
        x = hash_round(x, a, b, c)
    return x.astype(np.int32)

# ---------------------------------------------------------------- rectangular to polar
CORDIC_STEPS, CORDIC_X_STEPS = 11, 6
ATAN = [round(np.arctan(2.0 ** -i) * 16384 / (2 * np.pi)) for i in range(CORDIC_STEPS)]    # 16384 per turn

def cordic(dx, dy):
    """(dx, dy) -> (radius in pixels, angle in 4096ths of a turn, clockwise on screen).
    Eleven steps; the length stops changing visibly after six, so x is frozen from there."""
    flip = dx < 0
    x = np.where(flip, -dx, dx).astype(np.int64) << 2
    y = np.where(flip, -dy, dy).astype(np.int64) << 2
    z = np.where(flip, 8192, 0).astype(np.int64)
    for i in range(CORDIC_STEPS):
        up = y > 0
        x_next = np.where(up, x + (y >> i), x - (y >> i)) if i < CORDIC_X_STEPS else x
        y = np.where(up, y - (x >> i), y + (x >> i))
        z = np.where(up, z + ATAN[i], z - ATAN[i])
        x = x_next
    radius = (x >> 3) + (x >> 5) - (x >> 8)                    # undo the CORDIC gain and the <<2: about x * 0.152
    return radius.astype(np.int32), ((z >> 2) & 4095).astype(np.int32)

def angle_diff(theta, reference):
    """Signed difference of two 12-bit angles, -2048..2047."""
    return ((theta - reference + 2048) & 4095) - 2048

LOG_UNITS_PER_PIXEL = int(round(32 * np.log2(4096 / (2 * np.pi))))   # log of (angle units per radian)

# ---------------------------------------------------------------- output dither
BAYER = np.array([0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5], dtype=np.int32).reshape(4, 4)

def dither_rgb222(color):
    """6-bit channels -> 2-bit channels with the page's reduced-amplitude 4x4 ordered dither.
    In hardware: three constant thresholds per Bayer cell."""
    bias = (BAYER[Y & 3, X & 3] * 312 - 2340)[..., None]
    return np.clip((np.clip(color, 0, 63) * 405 + bias + 4250) // 8500, 0, 3)

# ---------------------------------------------------------------- sky and stars
SKY_GAIN = float(os.environ.get("FP_SKY_GAIN", 1.25))      # the nebula's brightness against the page's (1 = the same)

def load_sky_rom():
    """The nebula as a 41 x 31 grid, one entry per 16 pixels, of red (3 bits) and blue (5 bits),
    each half the 6-bit channel value: from the page's baked sky.  Green is not stored."""
    sky = np.asarray(Image.open(ROOT / "ref" / "sky.png")).astype(float) * 63 / 255
    pad = np.pad(sky, ((8, 8), (8, 8), (0, 0)), mode="edge")
    rom = np.zeros((31, 41, 2), dtype=np.int32)
    for j in range(31):
        for i in range(41):
            red, _, blue = pad[j*16:j*16+16, i*16:i*16+16].mean((0, 1)) * SKY_GAIN
            rom[j, i] = min(7, round(red / 2)), min(31, round(blue / 2))
    return rom
SKY_ROM = load_sky_rom()

def sky():
    """Bilinear blend of the four surrounding grid entries, in sixteenths of a cell.  Green is
    half of red, which keeps the cloud's purple and leaves its brightest patch a little less pale."""
    cx, cy, fx, fy = X >> 4, Y >> 4, (X & 15)[..., None], (Y & 15)[..., None]
    top    = SKY_ROM[cy, cx] * (16 - fx) + SKY_ROM[cy, cx + 1] * fx
    bottom = SKY_ROM[cy + 1, cx] * (16 - fx) + SKY_ROM[cy + 1, cx + 1] * fx
    blend  = (top * (16 - fy) + bottom * fy) >> 7               # 256 times an entry, which is half a channel value
    red, blue = blend[..., 0], blend[..., 1]
    return np.stack([red, red >> 1, blue], axis=-1)

STAR_TINT   = np.array([c6(c) for c in ['#94b6ff', '#bca7ff', '#ffe4c4', '#a3e9ff']])
STAR_HALO   = np.array([5, 9, 18])
STAR_DIM    = np.array([2, 3, 4, 3])        # brightness level of a faint star through its twinkle
STAR_BRIGHT = np.array([0, 0, 1, 0])
STAR_ARM    = np.array([1, 2, 4, 2])        # arm length of a glinting star through its twinkle

def stars(frame):
    """One lattice of 16-pixel cells drifting slowly left and down; a hash of the cell decides
    whether it holds a faint star, a brighter one with a small halo, or a rare glinting one.

    'frame' is the chip's whole frame counter (STAR_PERIOD frames long).  The drift is one pixel
    across every 16 frames and one down every 32, taken modulo the lattice's 1024-pixel world, so
    it comes back to where it started exactly when the counter wraps: no jump."""
    frame %= STAR_PERIOD
    wx, wy = (X + (frame >> 4)) & 1023, (Y - (frame >> 5)) & 1023
    h = hash16(((wx >> 4) << 6) | (wy >> 4), 0x3A71)
    kind = h >> 8
    faint, haloed, glinting = kind < 150, (kind >= 150) & (kind < 158), (kind >= 158) & (kind < 160)
    # The brighter kinds stay four pixels inside their cell so their halo and arms fit in it.
    px = np.where(faint, h & 15, 4 + (h & 7))
    py = np.where(faint, (h >> 4) & 15, 4 + ((h >> 3) & 7))
    dx, dy = (wx & 15) - px, (wy & 15) - py
    ax, ay = np.abs(dx), np.abs(dy)
    twinkle = (((frame >> 3) + (h & 63)) >> 4) & 3
    tint = STAR_TINT[(h >> 6) & 3]
    center = (dx == 0) & (dy == 0)
    cross = ((dy == 0) & (ax <= STAR_ARM[twinkle])) | ((dx == 0) & (ay <= STAR_ARM[twinkle] + 1))
    level = np.where(faint & center, STAR_DIM[twinkle],
            np.where(haloed & center, STAR_BRIGHT[twinkle],
            np.where(glinting & cross, 0, OFF)))
    halo = (haloed & (ax + ay == 1)) | (glinting & ~cross & (ax + ay <= 4))
    return at_level(tint, level) + np.where(halo[..., None], STAR_HALO, 0)

# ---------------------------------------------------------------- birds
INFO   = json.load(open(ROOT / "ref" / "info.json"))
WINGS        = np.load(ROOT / "art" / "wings.npy").astype(np.int32)       # (pose, row, column) 2-bit palette index, 2-pixel texels
WINGS_FAR    = np.load(ROOT / "art" / "wings_far.npy").astype(np.int32)   # the same at 4-pixel texels, for the far plane
WING_PALETTE = np.load(ROOT / "art" / "wing_palette.npy").astype(np.int32)
WING_X0, WING_Y0 = 8, -64

# The near plane's wing is one picture of the wing lying flat along +x from its shoulder, at full
# resolution in seven shades, turned about the shoulder per pixel: sixteen angles through a beat.
WING_FLAT         = np.load(ROOT / "art" / "wing_flat.npy").astype(np.int32)           # (row, column) 3-bit palette index
WING_FLAT_PALETTE = np.load(ROOT / "art" / "wing_flat_palette.npy").astype(np.int32)
SHOULDER_X, SHOULDER_Y = 20, 3                    # where a wing joins the body, in bird space
FLAT_X0, FLAT_Y0 = 8 - SHOULDER_X, -19 - SHOULDER_Y      # the picture's corner, measured from the shoulder
assert WING_FLAT.shape == (50, 80)
WING_ANGLE = [-.27 - .66 * np.sin(2 * np.pi * k / 16) for k in range(16)]              # radians; negative lifts the tip
WING_COS = np.array([int(round(32 * np.cos(a))) for a in WING_ANGLE], dtype=np.int32)  # 5 fraction bits
WING_SIN = np.array([int(round(32 * np.sin(a))) for a in WING_ANGLE], dtype=np.int32)

# Five poses, wings-down to wings-up, played forward and back over the eight steps of a wing beat.
FORWARD_AND_BACK = np.array([2, 3, 4, 3, 2, 1, 0, 1])

# Per-plane constants.  A bird's 1/size is a 5-bit number times a power of two fixed by its plane;
# sways are triangle waves shifted down by a per-plane amount.
PLANES = {1: dict(inverse_shift=4, sway_x=5, sway_flap=6, sway_y=5, wing_shift=2, edge_reach=1),
          2: dict(inverse_shift=3, sway_x=4, sway_flap=6, sway_y=4, wing_shift=1, edge_reach=1),
          3: dict(inverse_shift=2, sway_x=4, sway_flap=5, sway_y=3, wing_shift=1, edge_reach=0, wing_turns=True)}

def bird_constants(p):
    """Per-bird constants: what the chip holds in a small constant table."""
    size, turn, plane = p["size"], 2 * np.pi, PLANES[p["speed"]]
    inverse = int(round(64 / size / (1 << plane["inverse_shift"])))      # 1/size = inverse << inverse_shift, 6 fraction bits
    real_size = 64 / (inverse << plane["inverse_shift"])
    # The box a bird can reach around its center: wings (88 wide, 64 up, 40 down at size 1), the
    # tilt's shear, and the plane's sway.
    sway_x = (64 >> plane["sway_x"]) + 2
    sway_y = (64 >> plane["sway_flap"]) + (64 >> plane["sway_y"]) + 2
    return dict(speed=p["speed"], x0=int(round(p["x"])), y0=int(round(p["y"])), inverse=inverse,
                left=int(np.ceil(96 * real_size)) + sway_x, right=int(np.ceil(96 * real_size)) + sway_x,
                top=int(np.ceil(74 * real_size)) + sway_y, bottom=int(np.ceil(52 * real_size)) + sway_y,
                phase=int(round(p["phase"] / turn * 256)) & 255, spin=int(round(p["spin"] / turn * 256)) & 255,
                beat=int(np.clip(round((p["beats"] - 32) / 4), -1, 2)) + 1,   # wing beats per loop: 28, 32, 36 or 40
                turn=p["turns"] - 4)                                          # rocks of the pyramid per loop: 4..7
BIRDS = [bird_constants(p) for p in INFO["flock"]]

def separate_boxes(birds):
    """A pixel is given to one bird of its plane by a box test, so two boxes of a plane must not
    overlap or one bird's empty corner hides the other's wing.  Where two do, pull the facing
    edges back to a line between the birds, along the axis on which they are farther apart."""
    def gap(a, b):
        ddx = (b["x0"] - a["x0"] + W // 2) % W - W // 2
        ddy = (b["y0"] - a["y0"] + H // 2) % H - H // 2
        ex = ("right", "left") if ddx >= 0 else ("left", "right")      # the facing edges of a and b
        ey = ("bottom", "top") if ddy >= 0 else ("top", "bottom")
        return (ex, a[ex[0]] + b[ex[1]] - abs(ddx) + 1), (ey, a[ey[0]] + b[ey[1]] - abs(ddy) + 1), abs(ddx), abs(ddy)
    changed = True
    while changed:
        changed = False
        for i, a in enumerate(birds):
            for b in birds[i + 1:]:
                if a["speed"] != b["speed"]:
                    continue
                (ex, over_x), (ey, over_y), far_x, far_y = gap(a, b)
                if over_x <= 0 or over_y <= 0:
                    continue
                # Normalize each distance by the room the two birds want on that axis.
                along_x = far_x * (a[ey[0]] + b[ey[1]]) >= far_y * (a[ex[0]] + b[ex[1]])
                edges, over = (ex, over_x) if along_x else (ey, over_y)
                share = (over * a[edges[0]] + a[edges[0]] + b[edges[1]] - 1) // (a[edges[0]] + b[edges[1]])
                a[edges[0]] -= share
                b[edges[1]] -= over - share
                changed = True
separate_boxes(BIRDS)

def body_squares(birds):
    """Where a player's bodies are worn (planes 2 and 3), each bird has a second box: the square its
    body can reach around its resting place.  A body is 64 bird-space pixels each way from the
    bird's center, more than a prism's box allows below it, and more than a box cut back toward a
    close neighbor allows at all.  A pixel in a body square is that bird's whatever the boxes say
    (bird_space), so a body is whole wherever no other body square is in its way.

    The square is 64 times the bird's size each way, the plane's sway, and what the tilt's shear
    can add at the square's edge (3/16 of the reach).  Two squares of a plane must not overlap any
    more than two boxes may: they are pulled back to a line between the birds in the same way."""
    squares = []
    for b in birds:
        plane = PLANES[b["speed"]]
        size = 64 / (b["inverse"] << plane["inverse_shift"])
        sway_x = (64 >> plane["sway_x"]) + 2
        sway_y = (64 >> plane["sway_flap"]) + (64 >> plane["sway_y"]) + 2
        tilt = int(np.ceil(64 * size * 3 / 16))
        half_x, half_y = int(np.ceil(64 * size)) + sway_x + tilt, int(np.ceil(64 * size)) + sway_y + tilt
        squares.append(dict(b, left=half_x, right=half_x, top=half_y, bottom=half_y))
    separate_boxes(squares)
    return squares
BODY_SQUARES = body_squares(BIRDS)

def scroll(speed, frame):
    """How far a plane's world has moved by 'frame' (0 .. LOOP - 1): pixels left and lines down.
    Left it is 5/16 pixel a frame times the plane's speed, a whole number of worlds every PERIOD
    frames.  Down it is 75/256 line a frame times the speed: 600 lines every PERIOD frames, a
    world and a quarter, so the planes are all back where they were after four of them (LOOP)."""
    return ((5 * speed * frame) >> 4) % W, ((75 * speed * frame) >> 8) % H

def triangle(phase):
    """A triangle wave, 256 steps per cycle, -64..64: the cheap stand-in for a sine."""
    phase = np.asarray(phase) & 255
    size = np.where(phase & 64, 64 - (phase & 63), phase & 63)
    return np.where(phase & 128, -size, size)

def pulse(phase, center, width):
    """A short triangular bump around 'center' of an 8-bit phase: width at the center, 0 beyond +-width."""
    distance = np.abs(((np.asarray(phase) - center + 128) & 255) - 128)
    return np.maximum(width - distance, 0)

def bird_motion(b, frame, plane):
    """Sway offsets and animation phases of bird b (dict of constants, scalars or arrays)."""
    flap = (4 * frame + (((b["beat"] - 1) * frame) >> 1) + b["phase"]) & 255
    spin = ((frame >> 1) + ((b["turn"] * frame) >> 3) + b["spin"]) & 255
    sway_x = triangle((frame >> 1) + b["phase"]) >> plane["sway_x"]
    sway_y = (triangle(flap - 37) >> plane["sway_flap"]) + (triangle(frame - (frame >> 3) + b["spin"]) >> plane["sway_y"])
    return flap, spin, sway_x, sway_y

def bird_center(index, frame):
    """Screen position of a bird's center this frame (used to aim the light)."""
    b = BIRDS[index]
    sx, sy = scroll(b["speed"], frame)
    _, _, sway_x, sway_y = bird_motion(b, frame, PLANES[b["speed"]])
    return (b["x0"] - sx + int(sway_x)) % W, (b["y0"] + sy + int(sway_y)) % H

def crystal_table():
    """Vertex positions and edge slopes (6 fraction bits) of the rocking pyramid for 32 spin steps, in bird space."""
    rows = []
    for k in range(32):
        ang = .8 + .43 * np.sin(2 * np.pi * k / 32)
        a, b = 42.78 * np.cos(ang), 42.78 * np.sin(ang)
        lx, ly = -(a + b) * .707 * .8, (15 + (b - a) * .24) * 1.03
        mx, my = (a - b) * .707 * .8, (15 + (a + b) * .24) * 1.03
        rx, ry = -lx, 30 * 1.03 - ly
        rows.append([round(lx), round(ly), round(mx), round(my), round(rx), round(ry),
                     round(64 * lx / (ly + 35)), round(64 * mx / (my + 35)), round(64 * rx / (ry + 35)),
                     round(64 * (my - ly) / (mx - lx)), round(64 * (ry - my) / (rx - mx)),
                     int(mx - lx >= 36)])
    return np.array(rows, dtype=np.int32)
CRYSTAL = crystal_table()
TIP_Y = -35
TILT = np.array([(-23 + int(round(25 * np.sin(2 * np.pi * (k * 16 + 8) / 256)))) >> 4 for k in range(16)], dtype=np.int32)  # -3..0
LEFT_GRADIENT  = np.array([c6(c) for c in ['#e9ffff', '#b4f0ff', '#8ad8ff', '#6cbcf0', '#5aa0e0', '#5088d8', '#5070d0', '#7868e0']])
RIGHT_GRADIENT = np.array([c6(c) for c in ['#84ddff', '#6a9ae0', '#5058c0', '#4038a8', '#4030a0', '#6038c0', '#9050e0', '#ff94ea']])
INK, EDGE_CYAN, EDGE_PINK = c6('#0a0925'), c6('#ceffff'), c6('#ffe1ff')

def plus(du, dv, arm):
    """A small four-point glint: horizontal arm 'arm', vertical arm a little longer."""
    return ((dv == 0) & (np.abs(du) <= arm)) | ((du == 0) & (np.abs(dv) <= arm + (arm >> 2) + 1))

def bird_space(speed, frame, bodies=False):
    """The first stage of a depth plane: for every pixel, whether one of the plane's birds has it
    in its box (hit), where the pixel is in that bird's space (u, v), where the bird is in its
    wing beat and in its pyramid's rocking (flap, spin), the bird's constants (sel), and its
    number in the flock (which: -1 where there is none).

    With bodies (a player's sprites between the wings) a pixel goes first to the bird whose body
    square covers it, and only then to the bird whose box does: body squares first."""
    plane = PLANES[speed]
    sx, sy = scroll(speed, frame)
    wx, wy = (X + sx) % W, (Y - sy) % H
    which = np.full((H, W), -1, dtype=np.int32)
    for boxes in ((BIRDS, BODY_SQUARES) if bodies else (BIRDS,)):       # the later test has the pixel
        for index, b in enumerate(boxes):                               # box comparators on constants
            if b["speed"] != speed:
                continue
            ddx = (wx - b["x0"] + W // 2) % W - W // 2
            ddy = (wy - b["y0"] + H // 2) % H - H // 2
            which = np.where((ddx >= -b["left"]) & (ddx <= b["right"]) & (ddy >= -b["top"]) & (ddy <= b["bottom"]), index, which)
    hit = which >= 0
    first = next(i for i, b in enumerate(BIRDS) if b["speed"] == speed)
    sel = {k: np.array([b[k] for b in BIRDS], dtype=np.int32)[np.where(hit, which, first)] for k in BIRDS[0]}
    flap, spin, sway_x, sway_y = bird_motion(sel, frame, plane)
    dx = (wx - sel["x0"] + W // 2) % W - W // 2 - sway_x
    dy = (wy - sel["y0"] + H // 2) % H - H // 2 - sway_y
    # Divide by the bird's size; keep three fraction bits.
    fine_u = ((dx * sel["inverse"]) << plane["inverse_shift"]) >> 3
    fine_v = ((dy * sel["inverse"]) << plane["inverse_shift"]) >> 3
    # The body rocks a few degrees with the spin: a small-angle rotation done as two shears.
    tilt = TILT[((spin + 16) >> 4) & 15]
    u = (fine_u + ((tilt * fine_v) >> 4) + 4) >> 3                      # bird space, about +-120
    v = (fine_v - ((tilt * fine_u) >> 4) + 4) >> 3

    return hit, u, v, flap, spin, sel, which


def bird_plane(speed, frame, wings_only=False):
    """One depth plane (all birds of one speed): (opaque, paint, additive light saturated at 63).
    This is what rtl/fp_bird_plane.v computes, operation for operation.

    With wings_only the pyramid and its glints are left out: the plane paints its wings alone,
    for a player's sprite to be the body between them (composite_sprites), and a pixel goes to
    the bird whose body square covers it before the bird whose box does."""
    plane = PLANES[speed]
    hit, u, v, flap, spin, sel, _ = bird_space(speed, frame, bodies=wings_only)

    # Wings, mirrored about the bird's center line.
    if plane.get("wing_turns"):
        # One flat picture, turned about the shoulder: rotate the pixel back into the picture.
        angle = ((flap + 8) >> 4) & 15
        from_shoulder_x, from_shoulder_y = np.abs(u) - SHOULDER_X, v - SHOULDER_Y
        along = (WING_COS[angle] * from_shoulder_x + WING_SIN[angle] * from_shoulder_y) >> 5
        down  = (WING_COS[angle] * from_shoulder_y - WING_SIN[angle] * from_shoulder_x) >> 5
        tx, ty = along - FLAT_X0, down - FLAT_Y0
        rows, columns = WING_FLAT.shape
        in_rom = hit & (tx >= 0) & (tx < columns) & (ty >= 0) & (ty < rows)
        texel = np.where(in_rom, WING_FLAT[np.clip(ty, 0, rows - 1), np.clip(tx, 0, columns - 1)], 0)
        paint = WING_FLAT_PALETTE[texel]
    else:
        # Five pictures of the whole wing, played forward and back.
        rom = WINGS_FAR if plane["wing_shift"] == 2 else WINGS
        poses, rows, columns = rom.shape
        pose = FORWARD_AND_BACK[((flap + 16) >> 5) & 7]
        tx, ty = (np.abs(u) - WING_X0) >> plane["wing_shift"], (v - WING_Y0) >> plane["wing_shift"]
        in_rom = hit & (tx >= 0) & (tx < columns) & (ty >= 0) & (ty < rows)
        texel = np.where(in_rom, rom[pose, np.clip(ty, 0, rows - 1), np.clip(tx, 0, columns - 1)], 0)
        paint = WING_PALETTE[texel]
    opaque = texel > 0
    if wings_only:
        return opaque, np.where(opaque[..., None], paint, 0), np.zeros((H, W, 3), dtype=np.int32)

    # Crystal: two faces bounded by four edges whose slopes come from the spin table.
    lx, ly, mx, my, rx, ry, s_tl, s_tf, s_tr, s_bl, s_br, wide = np.moveaxis(CRYSTAL[spin >> 3], -1, 0)
    below_tip = v - TIP_Y
    rows_down = np.clip(below_tip, 0, 127)                              # 7 bits into the multipliers
    x_tl, x_tf, x_tr = (s_tl * rows_down) >> 6, (s_tf * rows_down) >> 6, (s_tr * rows_down) >> 6
    left_of_front = u < mx
    along = np.clip(np.where(left_of_front, u - lx, u - mx), 0, 127)    # along the bottom edge under this pixel
    y_bottom = np.where(left_of_front, ly, my) + ((np.where(left_of_front, s_bl, s_br) * along) >> 6)
    on_left_side = u < x_tf
    def hull(margin):
        return hit & (below_tip >= -margin) & (u >= x_tl - margin) & (u <= x_tr + margin) & (v <= y_bottom + margin)
    inside, outline = hull(0), hull(2)
    left_face, right_face = inside & on_left_side, inside & ~on_left_side
    from_left = np.clip(u - lx, 0, 127)
    left_shade  = LEFT_GRADIENT[np.minimum(np.where(wide == 1, (from_left * 3) >> 4, from_left >> 2), 7)]
    right_shade = RIGHT_GRADIENT[np.clip((u - mx + v + 14) >> 3, 0, 7)]
    rim = v > y_bottom - 4                                              # bright lower rim
    left_shade  = np.where(rim[..., None], c6('#39d8f4'), left_shade)
    left_shade  = np.where(((u - x_tl <= 4) & (v < -12))[..., None], c6('#d0f6ff'), left_shade)
    right_shade = np.where(rim[..., None], c6('#e884f0'), right_shade)
    right_shade = np.where(((x_tr - u <= 4) & (v < -6))[..., None], c6('#c9a0ee'), right_shade)
    # Light inside: the white ray in from the left, the spectrum out to the right.
    left_of_tip = np.clip(-u, 0, 127)
    ray_y = -2 + ((left_of_tip * 5) >> 4)
    ray = left_face & (u <= 0) & (np.abs(v - ray_y) <= 1)
    rise = (v + 2) * 16
    band = sum((rise >= m * u).astype(np.int32) for m in range(-3, 6)) - 1
    rainbow = right_face & (u > 0) & (band >= 0) & (band <= 7)
    left_shade  = np.where(ray[..., None], np.where((v == ray_y)[..., None], WHITE, c6('#8eecff')), left_shade)
    right_shade = np.where(rainbow[..., None], SPECTRUM[np.clip(band, 0, 7)], right_shade)
    crystal = np.where(on_left_side[..., None], left_shade, right_shade)
    # Bright edge lines over the faces, dark ink around them.
    reach = plane["edge_reach"]
    near_edge = (np.abs(u - x_tl) <= reach) | (np.abs(u - x_tf) <= reach) | (np.abs(u - x_tr) <= reach) | (np.abs(v - y_bottom) <= reach)
    crystal = np.where((inside & near_edge)[..., None], np.where(on_left_side[..., None], EDGE_CYAN, EDGE_PINK), crystal)
    paint  = np.where(outline[..., None], np.where(inside[..., None], crystal, INK), paint)
    opaque = opaque | outline
    paint = np.where(opaque[..., None], paint, 0)

    # Two glints, additive, which may spill outside the crystal: a sparkle on the tip that
    # flares now and then, and a small steady one where the ray meets the spectrum.
    tip_arm = 2 + (pulse(3 * frame + sel["phase"], 64, 24) >> 2)
    glint = hit & (plus(u, v - TIP_Y, tip_arm) | plus(u, v + 2, 2))
    light = np.where(glint[..., None], WHITE, 0)
    return opaque, paint, np.minimum(light, 63)

def composite(speed, frame, color):
    """Lay one plane over the picture so far; the far plane is three-quarters opaque."""
    opaque, paint, light = bird_plane(speed, frame)
    blended = (color >> 2) + paint - (paint >> 2) if speed == 1 else paint
    color[...] = np.minimum(np.where(opaque[..., None], blended, color) + light, 63)

# The colors of a player's bodies (programs 5 and 6): the PICO-8 palette, a set made for small
# sprites that drawing programs know, with one change.  As in PICO-8, color 0 is "nothing here",
# which leaves PICO-8 no black to paint with; here color 5, its dark gray (#5f574f), is black.
SPRITE_PALETTE = np.array([[0, 0, 0]] + [list(c6(c)) for c in
    ['#1d2b53', '#7e2553', '#008751', '#ab5236', '#000000', '#c2c3c7', '#fff1e8',     #  1 dark blue, 2 dark purple, 3 dark green, 4 brown, 5 black, 6 light gray, 7 white
     '#ff004d', '#ffa300', '#ffec27', '#00e436', '#29adff', '#83769c', '#ff77a8', '#ffccaa']],   #  8 red, 9 orange, 10 yellow, 11 green, 12 blue, 13 lavender, 14 pink, 15 peach
    dtype=np.int32)


def sprite_texels(speed, frame, memory):
    """A player's bodies on one plane (program 5): the texel, 0..15, at every pixel.

    The memory holds four bodies, each 32 texels square, four bits a texel (0: nothing here),
    eight to a word, the first in the top nibble: word {body, row, the column's top two bits}.
    A body covers bird space from -64 to 63 across and down, four bird-space pixels to a texel.
    A bird wears the body its number's low two bits name.

    The chip keeps nine bits of u and v, sign included, which is all a bird's box can hold."""
    hit, u, v, _, _, _, which = bird_space(speed, frame, bodies=True)
    u, v = ((u + 256) & 511) - 256, ((v + 256) & 511) - 256
    there = hit & (u >= -64) & (u < 64) & (v >= -64) & (v < 64)
    column, row = ((u + 64) >> 2) & 31, ((v + 64) >> 2) & 31
    word = (which & 3) * 128 + row * 4 + (column >> 3)
    words = np.asarray(memory, dtype=np.int64)
    texel = (words[word] >> (28 - 4 * (column & 7))) & 15
    return np.where(there, texel, 0)


def composite_sprites(frame, color, memory):
    """Lay a player's birds over the picture so far: the middle plane's, then the near one's.
    Each is the plane's own wings with a body from the memory over them, where the pyramid was.
    No far plane: the memory has two reads a pixel, one for each of these.  The lookups take a
    pixel clock more than the wings' painting does, so a body stands one pixel to the right of
    where its wings have it, and the picture's first column has none."""
    for speed in (2, 3):
        opaque, paint, _ = bird_plane(speed, frame, wings_only=True)
        color[...] = np.where(opaque[..., None], paint, color)
        texel = np.zeros((H, W), dtype=np.int64)
        texel[:, 1:] = sprite_texels(speed, frame, memory)[:, :-1]
        color[...] = np.where((texel > 0)[..., None], SPRITE_PALETTE[texel], color)


# ---------------------------------------------------------------- light: beams, spray, starburst
def smooth(v):
    v = min(1.0, max(0.0, v))
    return v * v * (3 - 2 * v)

def to_angle(radians):
    return int(round(radians * 4096 / (2 * np.pi))) & 4095

ODDS = np.array([round(32 * np.log2(max(i, .5) / (64 - max(i, .5)))) for i in range(64)], dtype=np.int32)  # log of frac/(1-frac)

# Brightness is carried as a "level": 0 is full, every step is about 0.71 times dimmer (half a stop),
# 12 and above is off.  Multiplying two brightnesses is then adding two 4-bit levels.
OFF = 15

def to_level(amount):
    """A brightness 0..1 as a level."""
    return OFF if amount <= 1 / 90 else int(min(OFF, max(0, round(-2 * np.log2(amount)))))

def add_levels(*levels):
    total = sum(np.asarray(l, dtype=np.int32) for l in levels)
    return np.minimum(total, OFF)

def at_level(tint, level):
    """tint dimmed to a level: optionally three quarters, then a right shift.  No multiplier."""
    tint = np.asarray(tint, dtype=np.int32)
    level = np.asarray(level, dtype=np.int32)[..., None]
    three_quarters = np.where(level & 1 == 1, tint - (tint >> 2), tint)
    return np.where(level >= 12, 0, three_quarters >> (level >> 1))

GLOW_LEVEL = np.array([to_level(np.interp(2.0 ** (-(i * 4 + 2) / 32.0), [0, .09, .23, .45, .72, 1], [1, .8, .44, .18, .047, 0]))
                       for i in range(48)], dtype=np.int32)
FAN_LEVEL  = np.array([to_level(np.interp(2.0 ** (-(i * 2 + 1) / 32.0), [0, .25, .5, .75, 1], [1, .97, .73, .45, 0]))
                       for i in range(32)], dtype=np.int32)
SPOKE_FALL_LEVEL  = np.array([OFF] + [to_level(i / 16) for i in range(1, 16)], dtype=np.int32)
SPOKE_ALPHA_LEVEL = np.array([to_level(min(1, (3 + i) / 8)) for i in range(8)], dtype=np.int32)
SPOKE_HALF        = np.array([3 + ((i ** 3) >> 3) for i in range(8)], dtype=np.int32)       # mostly thin, a few wide
RAY_HALO_LEVEL    = np.array([OFF] + [to_level(i / 16) for i in range(1, 6)] + [OFF, OFF], dtype=np.int32)
PARTICLE_FADE     = np.array([to_level(min(1, 2 * i / 16)) for i in range(32)], dtype=np.int32)   # by distance from either end of life
PARTICLE_DELAY    = np.array([(i * i) >> 3 for i in range(16)], dtype=np.int32)
PARTICLE_WIDTH    = np.array([i * i - 16 for i in range(8)], dtype=np.int32)
BURST_RADIUS = 800
BURST_GLOW_LOG  = int(log128(int(BURST_RADIUS * .51))) >> 2      # one glow: pale blue in its inner half, pink outside
BURST_WHITE_LOG = int(log128(116)) >> 2
IMPACT_GLOW_TINTS = ['#477cff', '#ffbef7']
RAY_TAPER = np.array([0, 13, 32, 64])

# How many interleaved sets of spokes (64 each) and particles (256 each) the starburst draws; the
# RTL has matching parameters.  FP_SPOKE_SETS / FP_PARTICLE_SETS in the environment try other counts.
import os
SPOKE_SETS    = int(os.environ.get("FP_SPOKE_SETS", 1))
PARTICLE_SETS = int(os.environ.get("FP_PARTICLE_SETS", 1))

def log_across_axis(log_r, from_axis):
    """Log of the distance from a radial axis, given the angle offset from it."""
    return np.where(from_axis == 0, -64, log_r + log32(np.abs(from_axis)) - LOG_UNITS_PER_PIXEL)

def glow_level(log_r, log_radius, level):
    d = log_radius - log_r
    return np.where(d <= 0, OFF, add_levels(GLOW_LEVEL[np.clip(d >> 2, 0, 47)], level))

def tilted(dy):
    """A vertical distance as the polar converter takes it when the script tilts the view: doubled,
    in the converter's eleven bits (so it wraps beyond 511 lines, which only the blanking has)."""
    return ((2 * np.asarray(dy, dtype=np.int32) + 1024) & 2047) - 1024

def impact_pixels(s, tilt=False):
    """All light centered on the struck prism, per pixel, from the setup integers.  Returns the
    additive color, saturated at 63.  This is what rtl/fp_impact.v computes, operation for operation.
    With 'tilt' (a player's script asks for it) the polar converter is given twice the vertical
    distance, so everything that goes by radius and angle is half as tall as it is wide; the
    flares, which go by dx and dy themselves, are not."""
    dx, dy = X - s["center_x"], Y - s["center_y"]
    r, theta = cordic(dx, tilted(dy) if tilt else dy)
    log_fine = log128(r)
    log_r = log_fine >> 2
    seed, age = s["seed"], s["age"]
    light = np.zeros((H, W, 3), dtype=np.int32)
    white = np.full((H, W), OFF, dtype=np.int32)             # all white light: the brightest source wins

    # --- incoming ray: before the hit a tapered streak running in, afterwards a fading line.
    off = angle_diff(theta, s["ray_angle"])
    log_perp = np.where(r == 0, -64, log_across_axis(log_r, off))
    along, length = r - s["ray_head"], s["ray_length"]
    quarter = (along >= (length >> 2)).astype(np.int32) + (along >= (length >> 1)) + (along >= (length >> 1) + (length >> 2))
    taper = RAY_TAPER[quarter]
    on_ray = (along >= 0) & (along < length) & (np.abs(off) < 1024)
    core = on_ray & (log_perp < -8 - taper)
    mid  = on_ray & (log_perp < 26 - taper)
    halo = on_ray & (log_perp < 80)
    halo_level = RAY_HALO_LEVEL[np.clip((84 - log_perp) >> 3, 0, 5)]
    white = np.minimum(white, np.where(core, s["ray_level"], OFF))
    light += at_level(np.where(mid[..., None], c6('#a4d6ff'), c6('#619bff')),
                      np.where(mid, add_levels(s["ray_level"], 1), np.where(halo, add_levels(halo_level, s["ray_level"]), OFF)))

    # --- the spray: eight spectral bands in a wedge, with brighter hashed streaks along it.
    phi = angle_diff(theta, s["fan_angle"]) * (-1 if s["fan_mirror"] else 1)
    half, log_length = s["fan_half"], s["fan_log_length"]
    position = (((phi + half) & 511) * s["fan_inverse"] >> 9) & 63        # 0..63 across the wedge
    in_wedge = (np.abs(phi) < half) & (log_r < log_length)
    back = log_length - log_r
    h = hash16(position, seed)
    tail, span = (h & 31) * 3, 12 + ((h >> 5) & 63)
    blink = ((h >> 13) & 1 == 1) & ((s["frame"] >> 2) & 1 == 1)
    streak_on = ((h >> 11) & 3 != 0) & (back >= tail) & (back < tail + span) & ~blink
    level = add_levels(FAN_LEVEL[np.clip(back >> 1, 0, 31)], s["fan_level"], np.where(streak_on, 0, 1))
    light += at_level(SPECTRUM[position >> 3], np.where(in_wedge, level, OFF))

    # --- glows and the four-point flares.
    for i, tint in enumerate(IMPACT_GLOW_TINTS):
        light += at_level(c6(tint), glow_level(log_r, s[f"glow{i}_log"], s[f"glow{i}_level"]))
    inner = BURST_GLOW_LOG - log_r > 32                                    # the inner half of the starburst's glow
    light += at_level(np.where(inner[..., None], c6('#7ecaff'), c6('#f281cb')), glow_level(log_r, BURST_GLOW_LOG, s["burst_glow_level"]))
    white = np.minimum(white, glow_level(log_r, s["white_glow_log"], s["white_glow_level"]))
    white = np.minimum(white, glow_level(log_r, BURST_WHITE_LOG, s["burst_white_level"]))
    ax, ay = np.abs(dx), np.abs(dy)
    px, py = np.abs(dx + dy), np.abs(dx - dy)
    wide, tall = ax + ay * 7, ay + ax * 9
    slash, backslash = px + py * 7, py + px * 7
    flare1 = (wide < s["flare_a"]) | (tall < s["flare_tall"]) | (slash < s["flare_b"]) | (backslash < s["flare_b"])
    flare2 = (wide < s["flare2_a"]) | (tall < s["flare2_tall"]) | (slash < s["flare2_b"]) | (backslash < s["flare2_b"])
    white = np.minimum(white, np.where(flare1, s["flare_level"], OFF))
    white = np.minimum(white, np.where(flare2, s["burst_level"], OFF))

    # --- sparks: one hashed spark per angle bin, flying outward and slowing.
    bin_ = theta >> 5                                                      # 128 bins
    h = hash16(bin_, seed ^ 0x0051)
    life = h & 3                                                           # 32, 43, 64 or 85 frames
    frac = np.choose(life, [age * 4, age * 3, age * 2, age + (age >> 1)])  # 0..127 over the spark's life
    speed = (h >> 6) & 3
    reach = s["spark_travel"]
    travel = np.choose(speed, [reach >> 3, (reach >> 3) + (reach >> 4), reach >> 2, (reach >> 2) + (reach >> 3)])
    log_across = log_across_axis(log_r, (theta & 31) - 16)
    alive = (s["spark_on"] == 1) & (frac < 128) & ((h >> 9) & 1 == 1)
    dot = alive & (r <= travel) & (r > travel - 4 - speed) & (log_across < 24)
    core = dot & (r > travel - 2) & (log_across < 0)
    fade = (frac >> 4) & 7
    light += at_level(SPECTRUM[bin_ & 7], np.where(dot, fade, OFF))
    white = np.minimum(white, np.where(core, fade, OFF))

    # --- starburst: SPOKE_SETS sets of 64 spokes (interleaved when there are two), turning slowly.
    turned = (theta - s["spoke_turn"]) & 4095
    for which in range(SPOKE_SETS):
        t = (turned + which * 32) & 4095
        bin_ = t >> 6
        h = hash16(bin_, seed ^ (0x1234 + 77 * which))
        off = np.abs((t & 63) - 32)                                        # angle units from the spoke's axis
        back = s["spoke_log_grow"] + (((h >> 3) & 31) * 2) - 62 - log_r     # length factor 0.26..1.0
        fall = SPOKE_FALL_LEVEL[np.clip(back >> 1, 0, 15)]                 # fades toward the tip
        lit = (off < SPOKE_HALF[h & 7]) & (back > 0)
        level = add_levels(fall, SPOKE_ALPHA_LEVEL[(h >> 8) & 7], s["burst_level"])
        light += at_level(SPECTRUM[(bin_ >> 1) & 7], np.where(lit, level, OFF))
        white = np.minimum(white, np.where(lit & (off < 2) & ((h >> 11) & 3 == 0), add_levels(fall, s["burst_level"]), OFF))
    # --- eight expanding rings, spaced by a fixed ratio of radius: in logs, eight units apart.
    beyond = log_fine - s["ring_log"]                                     # 1/128 octave past the innermost ring
    ring_in = (beyond >= 0) & (beyond < 64) & (beyond & 7 < 2)
    light += at_level(SPECTRUM[(beyond >> 3) & 7], np.where(ring_in, add_levels(s["burst_level"], 3), OFF))
    # --- particles: one per angle bin and set; perspective motion done in the log domain.
    for which in range(PARTICLE_SETS):
        t = (theta + which * 8 + (seed >> 3)) & 4095
        bin_ = t >> 4                                                      # 256 bins
        h = hash16(bin_, seed ^ (0x0777 + 911 * which))
        h2 = ((h << 5) | (h >> 11)) & 0xFFFF                                # the same bits in another order
        since = age - PARTICLE_DELAY[h & 15]                               # starts 0..28 frames late
        life = (h >> 4) & 3                                                # 64, 43, 85 or 102 frames
        frac = np.choose(life, [since, since + (since >> 1), since - (since >> 2), (since >> 1) + (since >> 3)])
        alive = (s["particles_on"] == 1) & (since > 0) & (frac < 64)
        f = frac & 63
        back = 107 + ((h >> 7) & 127) + ODDS[f] - log_r                     # base 10..138 px, times frac/(1-frac)
        tail = 3 + (h2 & 15) + np.where(f >= 32, (h2 >> 1) & 7, 0)         # streak length in log units
        log_width = PARTICLE_WIDTH[(h2 >> 4) & 7] + (f >> 1) + 8           # half width .8 .. 12 px, growing
        log_across = log_across_axis(log_r, (t & 15) - 8)
        fade = PARTICLE_FADE[np.minimum(f, 63 - f)]
        body = alive & (back >= 0) & (back < tail) & (log_across < log_width)
        light += at_level(SPECTRUM[(bin_ + (h2 >> 8)) & 7], np.where(body, fade, OFF))
        white = np.minimum(white, np.where(body & (back < (tail >> 1)) & (log_across < log_width - 48), fade, OFF))
    light += at_level(WHITE, white)
    return np.minimum(light, 63)

STREAK_CORE = np.array([3, 2, 1, 0])        # half width of the white core by quarter of the tail, quarter pixels
STREAK_MID  = np.array([8, 6, 4, 2])
STREAK_GLOW_LEVEL = np.array([to_level((6 - i) / 16) for i in range(6)] + [OFF, OFF], dtype=np.int32)
STREAK_HEAD_LEVEL = np.array([OFF] + [to_level(i / 16) for i in range(1, 15)] + [OFF], dtype=np.int32)

STAR_IDLE, STAR_LENGTH = 63, 192          # the age of a star that is not flying; the length of its tail

def star_pixels(age, path, half_step=0):
    """One shooting star's light, saturated at 63.  rtl/fp_shooting_star.v computes exactly this.

    A star flies along one of a small family of lines, which is what makes it cheap: nothing
    but shifts and adds of x and y.  'path' is nine bits:
      [8]    fast (32 pixels a frame) or slow (24)
      [7]    flying leftward, [6] flying upward: the picture is mirrored, the arithmetic is not
      [5:2]  the height at which it enters, in steps of 8 pixels
      [1:0]  how steeply it descends: 1/8 .. 4/8
    'age' counts frames since it entered; 'half_step' (half-speed flight) puts it half a frame's
    travel further on."""
    if age == STAR_IDLE:
        return np.zeros((H, W, 3), dtype=np.int32)
    forward = np.where((path >> 7) & 1, 639 - X, X)                 # pixels along its direction of flight
    downward = np.where((path >> 6) & 1, 479 - Y, Y)
    slope = 1 + (path & 3)
    line = (36 + 8 * ((path >> 2) & 15)) * 8 + forward * slope      # the path's height here, in eighths of a pixel
    head = (age + 1) * (32 if (path >> 8) & 1 else 24) + ((16 if (path >> 8) & 1 else 12) if half_step else 0)
    along = forward - head                                          # positive ahead of the head
    across = np.abs(line - downward * 8) >> 1                       # quarter pixels to either side of the path
    behind = -along
    quarter = (behind >= STAR_LENGTH // 4).astype(np.int32) + (behind >= STAR_LENGTH // 2) + (behind >= 3 * STAR_LENGTH // 4)
    tail = (behind >= 0) & (behind < STAR_LENGTH)
    core = tail & (across <= STREAK_CORE[quarter])
    mid  = tail & (across <= STREAK_MID[quarter])
    glow = (behind > -8) & (behind < 90) & (across < 24)
    # The head: a small diamond of glow and a four-point glint lying along the path.
    nearness = np.clip(14 - np.abs(along) - (across >> 2), 0, 15)
    glint = ((np.abs(along) <= 4) & (across < 4)) | ((along == 0) & (across < 24))
    light  = at_level(WHITE, np.where(core | glint, 0, OFF))
    light += at_level(np.where(mid[..., None], c6('#88bdff'), c6('#367eff')),
                      np.where(mid, 2, np.where(glow, STREAK_GLOW_LEVEL[np.clip(across >> 2, 0, 7)], OFF)))
    light += at_level(c6('#8ecfff'), STREAK_HEAD_LEVEL[nearness])
    return np.minimum(light, 63)

# ---------------------------------------------------------------- the event sequencer
# Everything the picture needs beyond (x, y, frame) comes from here, once per frame, from a
# little state: which prism is struck, from where, how long ago, and up to two shooting stars.
# No multipliers: every curve over time is a table indexed by the frames since the hit.

APPROACH = 26                               # frames the ray takes to arrive
def curve(function):
    """A table over the frames since the hit, 0..127 (127 and later: everything has died away)."""
    return np.array([function(a / SECOND) for a in range(128)], dtype=np.int32)
def _decay(t):  return 1 - smooth(t / .86)
def _quick(t):  return 1 - smooth(t / .43)
def _hot(t):    return .72 * (1 - smooth(t / .87))
def _power(t):  return smooth(t / .19) * (1 - smooth((t - .32) / .86))
T_RAY_LEVEL   = curve(lambda t: to_level(1 - smooth(t / .56)))
T_FAN_LEVEL   = curve(lambda t: to_level(1 - smooth((t - .25) / 1.02)))
T_FAN_LOG     = curve(lambda t: int(log32(max(1, int(1600 * t)))))                # the spray's length, growing
T_GLOW0_LEVEL = curve(lambda t: to_level(max(_decay(t), _hot(t))))
T_GLOW1_LEVEL = curve(lambda t: to_level(_quick(t)))
T_WHITE_LEVEL = curve(lambda t: to_level(_hot(t)))
T_FLARE_A     = curve(lambda t: int(26 * _quick(t) + 10 * _decay(t)))
T_FLARE_TALL  = curve(lambda t: int((26 * _quick(t) + 10 * _decay(t)) * 4 / 3))
T_FLARE_B     = curve(lambda t: int((19 * _quick(t) + 7 * _decay(t)) * 1.414))
T_FLARE_LEVEL = curve(lambda t: to_level(_decay(t)))
T_BURST_LEVEL = curve(lambda t: to_level(_power(t)))
T_FLARE2_A    = curve(lambda t: int(126 * _power(t)))
T_FLARE2_TALL = curve(lambda t: int(126 * _power(t) * 4 / 3))
T_FLARE2_B    = curve(lambda t: int(86 * _power(t) * 1.414))
T_SPOKE_GROW  = curve(lambda t: int(log32(max(1, int(BURST_RADIUS * smooth(t / .46))))))
T_RING_LOG    = curve(lambda t: int(log128(min(1023, max(1, int(t * t * BURST_RADIUS * .82))))))
GLOW0_LOG, GLOW1_LOG = int(log128(86)) >> 2, int(log128(34)) >> 2
# The spray's half angle: six widths, each opening through four steps in the first 12 frames;
# with each, 16384 / half angle.
FAN_HALF    = np.array([[(104 + 16 * c) * (5 + s) // 8 for s in range(4)] for c in range(6)], dtype=np.int32)
FAN_INVERSE = (4 << 12) // FAN_HALF
FAN_REACH   = np.array([int(log32(v)) for v in (384, 512, 640, 768)], dtype=np.int32)     # log of how far the spray gets
WHITE_GLOW_LOG = np.array([int(log128(max(1, int(20 * 64 / (b["inverse"] << PLANES[b["speed"]]["inverse_shift"]))))) >> 2 for b in BIRDS])
LFSR_RESET = 0xC0DE                          # chosen so the first starburst comes about six seconds after reset

def lfsr_frame(value):
    """Sixteen steps of a 16-bit shift register (taps 16, 14, 13, 11): sixteen fresh bits a frame."""
    for _ in range(16):
        bit = (value ^ (value >> 2) ^ (value >> 3) ^ (value >> 5)) & 1
        value = (value >> 1) | (bit << 15)
    return value

def spark_step(age):
    """How far the sparks' common distance scale advances in the frame at 'age': fast, then slowing."""
    return max(1, 8 - (age >> 4) - (age >> 5))

def watched(s):
    """The prism the sequencer is following: the one being struck, or, while it searches for the
    next, the one it is considering."""
    return s["candidate"] if s["phase"] == Sequencer.SEARCH else s["target"]

def sequencer_outputs(s, frame):
    """The per-frame setup of the picture from the sequencer's state (a dict of small integers).
    rtl/fp_sequencer.v computes exactly this, combinationally, from its registers."""
    age = s["age"]
    hit, table = age >= 0, min(max(age, 0), 127)
    burst = hit and s["burst"] == 1
    out = (s["angle"] << 4) + (-s["bend"] if s["bend_sign"] else s["bend"])
    step = min(table >> 2, 3)
    burst_level = int(T_BURST_LEVEL[table]) if burst else OFF
    o = dict(center_x=s["center_x"], center_y=s["center_y"], watch=watched(s), seed=s["seed"], frame=frame % STAR_PERIOD, age=min(max(age, 0), 255),
             ray_angle=((s["angle"] << 4) + 2048) & 4095,
             ray_head=s["head"] if not hit else 0,
             ray_length=160 + 32 * s["ray_length"] if not hit else 320,
             ray_level=int(T_RAY_LEVEL[table]) if hit else 0,
             fan_angle=out & 4095, fan_mirror=((out >> 11) ^ (out >> 10)) & 1,
             fan_half=int(FAN_HALF[s["spread"], step]), fan_inverse=int(FAN_INVERSE[s["spread"], step]),
             fan_log_length=min(int(T_FAN_LOG[table]), int(FAN_REACH[s["reach"]])),
             fan_level=int(T_FAN_LEVEL[table]) if hit else OFF,
             glow0_log=GLOW0_LOG, glow0_level=int(T_GLOW0_LEVEL[table]) if hit else OFF,
             glow1_log=GLOW1_LOG, glow1_level=int(T_GLOW1_LEVEL[table]) if hit else OFF,
             white_glow_log=int(WHITE_GLOW_LOG[s["target"]]), white_glow_level=int(T_WHITE_LEVEL[table]) if hit else OFF,
             flare_a=int(T_FLARE_A[table]) if hit else 0, flare_tall=int(T_FLARE_TALL[table]) if hit else 0,
             flare_b=int(T_FLARE_B[table]) if hit else 0, flare_level=int(T_FLARE_LEVEL[table]) if hit else OFF,
             spark_on=int(hit), spark_travel=s["travel"],
             burst_level=burst_level, burst_white_level=min(burst_level + 1, OFF), burst_glow_level=min(burst_level + 1, OFF),
             spoke_turn=(((table * 21) >> 3) + s["seed"]) & 4095, spoke_log_grow=int(T_SPOKE_GROW[table]),
             flare2_a=int(T_FLARE2_A[table]) if burst else 0, flare2_tall=int(T_FLARE2_TALL[table]) if burst else 0,
             flare2_b=int(T_FLARE2_B[table]) if burst else 0,
             ring_log=int(T_RING_LOG[table]) if burst else 2047, particles_on=int(burst))
    o.update(star_a_age=s["star_a_age"], star_a_path=s["star_a_path"], star_b_age=s["star_b_age"], star_b_path=s["star_b_path"],
             star_half_step=s["star_half"] & s["star_turn"])
    return o

class Sequencer:
    """The state machine, one tick() per frame.  Phases of an event: three frames to draw its
    random choices, a search for a prism away from the screen's edge, then the ray's approach
    (age -26..-1), the hit (age 0) and its aftermath until the next event's turn."""
    CHOOSE_A, CHOOSE_B, CHOOSE_C, SEARCH, RUN = range(5)

    def __init__(self):
        self.s = dict(lfsr=LFSR_RESET, phase=self.CHOOSE_A, first=1, burst_pending=0, age=255, period=0, candidate=0, target=0,
                      seed=0, burst=0, angle=0, bend_sign=0, bend=192, speed=0, ray_length=0, spread=0, reach=0,
                      head=0, travel=0, center_x=0, center_y=0,
                      star_gap=0, star_a_age=STAR_IDLE, star_a_path=0, star_b_age=STAR_IDLE, star_b_path=0,
                      star_turn=0, star_half=0)

    def tick(self, frame, request=0, script=None):
        """Advance from the frame just shown ('frame') to the next.  'request': the starburst
        button was down during that frame, which makes the next hit a starburst.  'script': a
        player program directs the show; (number, center or None, half) takes the place of the
        random number for this step and, if a center is given, of the watched prism's position;
        'half' (optional) makes the shooting stars fly at half speed."""
        s = self.s
        # Where the watched prism was in the frame just shown.  The chip does not work this out:
        # the prism's own plane flags the pixel at its center as the scan passes, and the scan
        # position is noted.  So the light is centered where the prism was one frame ago.
        seen_x, seen_y = bird_center(watched(s), frame)
        s["center_x"], s["center_y"] = script[1] if script and script[1] else (seen_x, seen_y)
        pending = s["burst_pending"] | request
        s["burst_pending"] = pending
        r = s["lfsr"] = script[0] if script else lfsr_frame(s["lfsr"])
        age_now = s["age"]
        s["age"] = min(age_now + 1, 255)
        if age_now < 0:
            s["head"] -= 16 + s["speed"]
        else:
            s["travel"] = min(s["travel"] + spark_step(min(age_now, 127)), 2047)
        if s["phase"] == self.CHOOSE_A:
            s["seed"] = r
            s["burst"] = int(((r & 7) == 0 and not s["first"]) or pending)
            s["burst_pending"] = request
            s["phase"] = self.CHOOSE_B
        elif s["phase"] == self.CHOOSE_B:
            s["angle"], s["bend_sign"] = r & 255, (r >> 8) & 1
            six = (r >> 9) & 63
            s["bend"] = 192 + six * 5                              # 0.29 .. 0.78 rad between ray and spray
            s["phase"] = self.CHOOSE_C
        elif s["phase"] == self.CHOOSE_C:
            s["speed"], s["ray_length"], s["reach"] = r & 7, (r >> 3) & 3, (r >> 8) & 3
            spread = (r >> 5) & 7
            s["spread"] = spread - 4 if spread >= 6 else spread
            six = (r >> 10) & 63
            s["period"] = 104 + six - (six >> 2) + (32 if s["burst"] else 0)
            candidate = ((r >> 10) ^ r) & 31
            s["candidate"] = candidate - 14 if candidate >= 18 else candidate
            s["phase"] = self.SEARCH
        elif s["phase"] == self.SEARCH:
            if 64 <= seen_x < 576 and 64 <= seen_y < 416:
                s["target"], s["age"], s["travel"], s["first"] = s["candidate"], -APPROACH, 0, 0
                s["head"] = APPROACH * (16 + s["speed"])
                s["phase"] = self.RUN
            else:
                s["candidate"] = 0 if s["candidate"] == 17 else s["candidate"] + 1
        elif age_now == s["period"]:
            # The event's turn is over.  Its age jumps to "long ago" so that nothing of it is
            # still drawn while the next event's choices replace its own.
            s["phase"] = self.CHOOSE_A
            s["age"] = 255
        # Shooting stars: two can fly at once.  On about one frame in 64 a new one is proposed,
        # and takes a free slot if there is one (eight frames must pass between launches).
        a_flying, b_flying = s["star_a_age"] != STAR_IDLE, s["star_b_age"] != STAR_IDLE
        path = r & 511
        if (a_flying and path == s["star_a_path"]) or (b_flying and path == s["star_b_path"]):
            path ^= 0x080                                          # never two on the same line: send it the other way
        launch = s["star_gap"] == 0 and (r >> 10) == 0 and not (a_flying and b_flying)
        # Half-speed flight: a star ages only on every other frame, and in the frames between is
        # drawn half a step further on.  'star_turn' flips every frame.
        half = int(bool(script and len(script) > 2 and script[2]))
        moves = not half or s["star_turn"]
        s["star_gap"] = 8 if launch else max(s["star_gap"] - 1, 0)
        for slot, flying, takes in (("star_a", a_flying, launch and not a_flying), ("star_b", b_flying, launch and a_flying)):
            if takes:
                s[slot + "_age"], s[slot + "_path"] = 0, path
            elif flying and moves:
                last = 25 if (s[slot + "_path"] >> 8) & 1 else 34   # a fast one has left the screen sooner
                s[slot + "_age"] = STAR_IDLE if s[slot + "_age"] == last else s[slot + "_age"] + 1
        s["star_half"] = half
        s["star_turn"] ^= 1

_run = dict(machine=Sequencer(), setups=[])
def sequence_setup(n):
    """The setup of frame n counted from reset (frame 0 is the first one shown)."""
    while len(_run["setups"]) <= n:
        k = len(_run["setups"])
        _run["setups"].append(sequencer_outputs(_run["machine"].s, k % STAR_PERIOD))
        _run["machine"].tick(k % LOOP)
    return _run["setups"][n]

# The reference page's own schedule, pushed through the same output function, so that a frame
# can be laid beside the page's with the same prism struck at the same moment.
def edge_distance(x, y, a):
    u, v = np.cos(a), np.sin(a)
    return min((W - x if u > 0 else -x) / u if u else 1e9, (H - y if v > 0 else -y) / (v or 1e-10))

EVENTS = []
for e in INFO["events"]:
    e = dict(e, frame=int(round((e["time"] % 36) * SECOND)))
    e["reach"] = edge_distance(e["x"], e["y"], e["out"])
    EVENTS.append(e)

def loop_age(frame, event):
    return (frame - event["frame"] + PERIOD // 2) % PERIOD - PERIOD // 2

def page_setup(frame):
    """The setup the sequencer would give if it were in the middle of the page's events at 'frame'."""
    loop_frame = frame % LOOP           # where the prisms are goes by the flock's whole loop,
    frame %= PERIOD                     # the page's events by the page's own 36 seconds
    s = Sequencer().s
    hits = [e for e in EVENTS if e["kind"] and -APPROACH <= loop_age(frame, e) < 2.4 * SECOND]
    if hits:
        e = min(hits, key=lambda e: loop_age(frame, e))                   # the newest one wins the engine
        age = loop_age(frame, e)
        bend = int(round(((e["out"] - e["angle"] + np.pi) % (2 * np.pi) - np.pi) * 4096 / (2 * np.pi)))
        speed = int(np.clip(round(e["velocity"] / SECOND) - 16, 0, 7))
        seen_x, seen_y = bird_center(e["who"], (loop_frame - 1) % LOOP)
        s.update(center_x=seen_x, center_y=seen_y)
        s.update(age=age, target=e["who"], seed=e["seed"] & 0xFFFF, burst=int(e["kind"] == 2),
                 angle=int(round(e["angle"] * 256 / (2 * np.pi))) & 255, bend_sign=int(bend < 0), bend=int(np.clip(abs(bend), 192, 507)),
                 speed=speed, ray_length=int(np.clip(round((e["length"] - 160) / 32), 0, 3)),
                 spread=int(np.clip(round((e["spread"] * 1.13 / 2 * 4096 / (2 * np.pi) - 104) / 16), 0, 5)),
                 reach=int(np.argmin([abs(v - (e["reach"] * 1.55 + 90)) for v in (384, 512, 640, 768)])),
                 head=max(0, -age) * (16 + speed), travel=min(2047, sum(spark_step(min(a, 127)) for a in range(max(age, 0)))))
    # The page's passing stars, each put on the nearest of the chip's paths.
    strays = sorted((e for e in EVENTS if not e["kind"]), key=lambda e: abs(loop_age(frame, e)))[:2]
    for slot, e in zip(("star_a", "star_b"), strays):
        leftward, upward = bool(np.cos(e["angle"]) < 0), bool(np.sin(e["angle"]) < 0)
        fast = bool(e["velocity"] / SECOND >= 28)
        slope = int(np.clip(round(abs(np.tan(e["angle"])) * 8), 1, 4))
        forward, downward = (639 - e["x"] if leftward else e["x"]), (479 - e["y"] if upward else e["y"])
        entry = int(np.clip(round((downward - forward * slope / 8 - 36) / 8), 0, 15))
        age = int(round(forward / (32 if fast else 24))) - 1 + loop_age(frame, e)
        if 0 <= age <= (25 if fast else 34):
            s[slot + "_age"], s[slot + "_path"] = age, (fast << 8) | (leftward << 7) | (upward << 6) | (entry << 2) | (slope - 1)
    return sequencer_outputs(s, frame)

# ---------------------------------------------------------------- the player's tunnel
BOLT_LENGTH = 160                   # a bolt's length, in log units (128 to the octave)
BOLT_CORE, BOLT_EDGE = 14, 40       # its white core and its colored edge: angle units to either side

def tunnel_backdrop(frame, setup, before, memory, turn=0, bolt=0, fine=False, galaxy=False, tilt=False):
    """Program 3's backdrop (and with 'fine' program 4's): a flight down a tunnel, textured from the player's memory.

    The light engine already knows, for every pixel, its angle around the light's center and the
    logarithm of its distance from it.  Around a tunnel's axis those are the two coordinates of
    its wall: the angle is the way around, and the log of the distance is the way along (each
    octave nearer the middle of the screen is the same stretch of wall further off).

      memory words 0..15      the 16 colors
      memory words 256..511   the wall: 32 rows along by 64 texels around, 4 bits each, eight to
                              a word, the first in the top nibble

    Program 4 ('fine') spends the same 256 words on detail in place of colors: four colors (words
    0..3), and a wall of 64 rows along by 64 texels around, 2 bits each, sixteen to a word, the
    first in the top two bits.  Its texel is half the size both ways (16 angle units by 4 log
    units, where program 3's is 32 by 8), so its 64 texels around are a quarter turn and its 64
    rows two octaves.

    The wall slides outward with the frame number (the flight) and is turned by 'turn', an angle
    in 4096ths of a turn that the script gives for each frame.  Further off is dimmer: one brightness level for every half octave inside a radius of 256.

    The chip takes the angle and distance as they come out of the light engine and needs two
    clocks more to look up the texel and its color, so the tunnel at a pixel is the one worked
    out for the raster position two clocks before: two pixels to the left, or for a line's first
    two pixels the last two positions of the line above.  ('before' is the previous frame's
    setup: the very first pixel is worked out before the sequencer has stepped.)

    'bolt' is the script's twelve bits for a pair of bolts fired down the tunnel, as from two guns
    either side of the viewer: bit 11 they are there, bits 10..4 how far they have got (the
    log-distance of their heads from the axis, in sixteenths: it shrinks as they fly away), bits
    3..0 how far to either side of straight down they are, in steps of 64 angle units.  A bolt
    is a narrow range of angle and a stretch of log-distance behind its head, so it gets shorter
    and thinner on the screen as it recedes, with no arithmetic for it.  It is a light, so it is
    not dimmed with distance as the wall is: it shrinks to nothing at the end of the tunnel.

    Program 7 ('galaxy') is the same lookup with three things changed, and a wall whose rows are
    each the row before moved around is then a spiral:

      the slide   the wall does not slide with the frame number: the script's last eleven bits
                  (bits 10..0 of 'bolt') say where it has slid to, so the script decides which
                  way and how fast.
      the format  a galaxy has no bolts, and bit 11 of 'bolt' chooses its wall's format instead:
                  clear, the 16-color wall; set, the finer one in four colors.  The caller
                  passes that bit as 'fine'.  (On the finer wall a zone has four colors, in the
                  first four of its sixteen words.)
      the colors  each half octave of distance has its own 16 colors: zone z, log distances
                  64 z to 64 z + 63, has memory words 16 z to 16 z + 15.  (Sixteen zones: out to
                  a radius of 256.)
      brightness  the colors say how bright each zone is.  The chip only dims the outer half
                  of every zone (the outer quarter octave) by one level, to three quarters, so
                  the steps are half as far apart as the zones; and from a radius of 256 there
                  is nothing at all.

    And the sky shows through: a pixel of the galaxy that comes out faint (red, green and blue
    all under 8 of 63) is not drawn, unless it is within a radius of 16 (log distance 512) of
    the middle.  So for a galaxy this returns two things: the colors, and where a faint pixel
    lets the sky show.

    'tilt' is the script's spare bit: the vertical distance is doubled on its way into the polar
    converter (tilted()), so a circle about the axis is an ellipse half as tall as it is wide."""
    raster_x = np.where(X >= 2, X - 2, X + 798)
    raster_y = np.where(X >= 2, Y, np.where(Y >= 1, Y - 1, 524 & 511))      # the light engine sees 9 bits of the line
    old = (Y == 0) & (X == 0)
    center_x = np.where(old, before["center_x"], setup["center_x"])
    center_y = np.where(old, before["center_y"], setup["center_y"])
    down = raster_y - center_y
    r, theta = cordic(raster_x - center_x, tilted(down) if tilt else down)
    log = log128(r)
    turned = (theta + turn) & 4095
    flown = (log - ((bolt & 2047) if galaxy else ((frame << 1) & 2047))) & 2047
    words = np.asarray(memory, dtype=np.int64)
    if fine:
        around, along = (turned >> 4) & 63, (flown >> 2) & 63
        texel = (words[256 + along * 4 + (around >> 4)] >> (30 - 2 * (around & 15))) & 3
    else:
        around, along = (turned >> 5) & 63, (flown >> 3) & 31
        texel = (words[256 + along * 8 + (around >> 3)] >> (28 - 4 * (around & 7))) & 15
    packed = words[((((log >> 6) & 15) << 4) if galaxy else 0) | texel] & 0x3FFFF
    color = np.stack([(packed >> 12) & 63, (packed >> 6) & 63, packed & 63], axis=-1)
    if galaxy:
        level = np.where(log >= 1024, 15, (log >> 5) & 1)
    else:
        level = np.where(log >= 1024, 0, np.minimum((1024 - log) >> 6, 15))
    shaded = at_level(color, level)
    if bolt >> 11 and not galaxy:
        head, aside = ((bolt >> 4) & 127) << 4, (bolt & 15) << 6
        along_it = (log >= head) & (log < head + BOLT_LENGTH)
        off = np.minimum(np.abs(angle_diff(theta, 1024 - aside)), np.abs(angle_diff(theta, 1024 + aside)))
        shaded = np.where((along_it & (off < BOLT_EDGE))[..., None], c6('#ff5a1e'), shaded)
        shaded = np.where((along_it & (off < BOLT_CORE))[..., None], WHITE, shaded)
    if galaxy:
        return shaded, log >= 512
    return shaded


# ---------------------------------------------------------------- one frame
BACKDROP_FAINT = 8                  # a galaxy's pixel is not drawn if red, green and blue are all under this
def render(frame, setup=None, backdrop=None, planes_off=False, light_off=False, sprites=None, backdrop_texels=None,
           backdrop_open=None, tilt=False):
    """The whole picture of frame 'frame' counted from reset, as RGB222 levels: what the chip puts
    out, pixel for pixel.  Pass a setup (page_setup) to draw other events over the same birds.
    Pass a backdrop (H x W x 3, six bits a channel) for a player program whose own picture takes
    the place of the sky and the stars.  Pass sprites (the memory's 512 words) for a program that
    flies its own picture in place of the prisms; such a program can have a picture behind its
    birds too, in the bodies' fixed colors: pass that as backdrop_texels (H x W, each 0..15,
    where 0 lets the sky and the stars show).  A galaxy's backdrop comes with backdrop_open
    (H x W): where that is set, a faint pixel of the backdrop is the sky and the stars.  'tilt'
    is the script's tilt, for the events' light."""
    setup = setup or sequence_setup(frame)
    star_frame = frame % STAR_PERIOD
    frame %= LOOP
    own_sky = np.minimum(sky() + stars(star_frame), 63)
    color = own_sky if backdrop is None else np.array(backdrop, dtype=np.int32)
    if backdrop_open is not None:
        color = np.where((np.asarray(backdrop_open) & (color.max(axis=-1) < BACKDROP_FAINT))[..., None], own_sky, color)
    if backdrop_texels is not None:
        texels = np.asarray(backdrop_texels, dtype=np.int64)
        color = np.where((texels > 0)[..., None], SPRITE_PALETTE[texels], color)
    if sprites is not None:
        composite_sprites(frame, color, sprites)
    else:
        for speed in (() if planes_off else (1, 2, 3)):
            composite(speed, frame, color)
    color = np.minimum(color + (0 if light_off else impact_pixels(setup, tilt)) + star_pixels(setup["star_a_age"], setup["star_a_path"], setup["star_half_step"])
                       + star_pixels(setup["star_b_age"], setup["star_b_path"], setup["star_half_step"]), 63)
    return dither_rgb222(color)

def to_image(levels):
    return Image.fromarray((levels * 85).astype(np.uint8))

if __name__ == "__main__":
    out = pathlib.Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
    for f in sys.argv[2:]:
        to_image(render(int(f))).save(out / f"f{int(f):04d}.png")
        print("frame", f)
