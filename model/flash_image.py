#!/usr/bin/env python3
"""The flash image a player chip reads: what goes into the QSPI Pmod's flash.

    flash_image.py OUT.bin [OUT.hex]      (the .hex, a byte per line, is for the benches' flash model)

Layout (src/fp_flash.v, src/fp_player.v):

    000000h   MAGIC, the eight bytes the chip looks for to know the flash is one of ours and to
              find its read latency
    p00000h   program p (1..7): 2 KB of memory contents, 512 words of 32 bits, most significant
              byte first; then, from p00800h, the program's stream

Program 1 is a picture: the memory's first 16 words are its colors, and the stream is 480 rows
of 640 nibbles, one per pixel, the first pixel of each pair in the high half of the byte.  The
picture is the pyramids at dusk (pyramids(), below): the flock's prisms fly over them.

Program 3 is a flight down a tunnel: the memory holds 16 colors and the tunnel's wall, and a
script like program 2's moves the tunnel's axis and directs the light at its far end.

Program 4 is the same flight with a wall of twice the detail in four colors: the Tiny Tapeout logo.

Program 5 gives the birds bodies of its own between the prisms' wings: the memory holds four of
them, in the fifteen colors of the PICO-8 palette (sprites/bodies.txt: pigs, and the Tiny Tapeout logo).  Its script leaves the
events' light out and sends a shower of shooting stars; there is no stream.

Program 2 is a directed show: a script of eight bytes for each of 4,096 frames at p30000h, which
the sequencer follows in place of its dice (fireworks(), below), and up to four pictures, at
p00800h, p40800h, p80800h and pC0800h.  Its memory holds up to 32 sets of 16 colors; the script
says, frame by frame, which picture and which set.  That is how it changes scene and fades.

Program 6 is a second flock with bodies (sprites/bodies6.txt), over a picture in the bodies'
fixed colors (sprites/backdrop6.png).

Program 7 is a galaxy: the tunnel's lookup with a wall that winds, 16 zones of colors by distance
(galaxy_colors()), and a script that slides and turns it and tilts the view
(tunnel_show(galaxy=True)).  Its megabyte holds four galaxies, each in a quarter of it (memory at
p00000h, p40000h, p80000h and pC0000h; each one's script 30000h after its memory), and two pins,
read at reset, choose which one plays: see GALAXY_NAMES.
"""
import functools
import pathlib
import sys
import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import prismania

MAGIC = bytes([0x5A, 0xA5, 0x3C, 0xC3, 0x0F, 0xF0, 0x69, 0x96])
W, H = 640, 480


def skyline():
    """A city at dusk, drawn here: (indices H x W in 0..15, palette of 16 colors, 6 bits a channel).

    Colors 0..7 are the sky from the horizon's glow up to night, 8..10 hills and far and near
    buildings, 11..13 window lights, 14 the moon, 15 its halo."""
    palette = np.array([
        [58, 34, 22], [50, 26, 26], [40, 20, 30], [30, 15, 32], [21, 11, 31], [13, 8, 27], [7, 5, 20], [3, 3, 12],
        [9, 6, 16], [5, 4, 11], [2, 2, 6], [63, 52, 24], [56, 40, 18], [34, 46, 60], [62, 60, 50], [24, 20, 36]],
        dtype=np.int32)
    y, x = np.mgrid[0:H, 0:W]
    # The sky: eight bands, with an ordered pattern mixing each into the next.
    height = (360 - y) / 360.0
    level = np.clip(height * 7.5, 0, 7.49)
    pattern = ((x % 4) * 4 + (y % 4) * 9 + ((x // 4 + y // 4) % 2) * 7) % 16 / 16.0
    picture = np.clip(np.floor(level + pattern * 0.9), 0, 7).astype(np.int32)
    # The moon and its halo.
    away = (x - 470) ** 2 + (y - 92) ** 2
    picture[away < 46 ** 2] = np.where(picture[away < 46 ** 2] >= 5, 15, picture[away < 46 ** 2])
    picture[away < 30 ** 2] = 14
    picture[(x - 458) ** 2 + (y - 84) ** 2 < 26 ** 2] = np.where(away[(x - 458) ** 2 + (y - 84) ** 2 < 26 ** 2] < 30 ** 2, 15, picture[(x - 458) ** 2 + (y - 84) ** 2 < 26 ** 2])
    # Hills, then two rows of buildings from a little generator, so the picture is the same every time.
    hill = 330 + 18 * np.sin(x / 71.0) + 9 * np.sin(x / 23.0 + 1.3)
    picture[y > hill] = 8
    state = 0x2F6E2B1
    def rand(n):
        nonlocal state
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF
        return (state >> 12) % n
    for color, top_from, top_span, width_from, width_span, lit in ((9, 250, 90, 18, 30, 12), (10, 300, 110, 26, 44, 11)):
        left = -rand(20)
        while left < W:
            width = width_from + rand(width_span)
            top = top_from + rand(top_span)
            x0, x1 = max(left, 0), min(left + width, W)
            picture[top:H, x0:x1] = color
            for wy in range(top + 6, H - 8, 11):
                for wx in range(left + 4, left + width - 5, 9):
                    if rand(5) < 2 and 0 <= wx < W - 4:
                        picture[wy:wy + 5, wx:wx + 4] = lit if rand(4) else 13
            left += width + rand(7)
    return picture, palette


def paris():
    """Paris at night, drawn here: (indices H x W in 0..15, palette of 16 colors).

    Colors 0..4 are the sky from the glow over the roofs up to black, 5 the stars, 6..7 the roofs
    and house fronts, 8..9 window lights, 10..12 the tower's iron in shadow, lit and floodlit,
    13 its beacon, 14 the river and 15 the lights on it."""
    palette = np.array([
        [26, 16, 30], [16, 11, 28], [9, 7, 22], [5, 4, 15], [2, 2, 8], [52, 54, 63], [6, 6, 13], [11, 10, 20],
        [63, 50, 22], [50, 36, 16], [22, 14, 8], [48, 34, 12], [63, 54, 24], [63, 63, 56], [4, 6, 16], [40, 34, 26]],
        dtype=np.int32)
    y, x = np.mgrid[0:H, 0:W]
    height = (400 - y) / 400.0
    pattern = ((x % 4) * 4 + (y % 4) * 9 + ((x // 4 + y // 4) % 2) * 7) % 16 / 16.0
    picture = np.clip(np.floor(np.clip(height * 4.6, 0, 4.49) + pattern * 0.9), 0, 4).astype(np.int32)
    state = 0x9A215
    def rand(n):
        nonlocal state
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF
        return (state >> 12) % n
    for _ in range(150):                                    # stars, thinning toward the glow
        sx, sy = rand(W), rand(300)
        if rand(300) > sy:
            picture[sy, sx] = 5
    # The tower: its outline widens downward in a curve from the spire to the feet, with three
    # platforms; the iron is drawn as a lattice, lit from below.
    center, top, foot = 250, 60, 404
    for row in range(top, foot):
        t = (row - top) / (foot - top)
        half = 2 + 3 * t + 78 * t ** 3.2
        if row < top + 26:
            half = 1                                        # the spire
        left, right = int(round(center - half)), int(round(center + half))
        span = picture[row, left:right + 1]
        lattice = ((np.arange(left, right + 1) + row) % 4 == 0) | ((np.arange(left, right + 1) - row) % 4 == 0)
        edge = (np.arange(left, right + 1) - left < 2) | (right - np.arange(left, right + 1) < 2)
        lit = 12 if t < 0.35 else 11
        span[:] = np.where(edge, lit, np.where(lattice, 11 if (row % 3) else 10, span if half > 14 and t > 0.62 else 10))
        if t > 0.66:                                        # the arch between the feet
            arch = (center - np.arange(left, right + 1)) ** 2 / (half * 0.62) ** 2 + (foot - row) ** 2 / ((foot - top) * 0.30) ** 2 < 1
            span[arch] = picture[row, left - 6] if left > 6 else 2
    for platform, reach in ((top + 96, 12), (top + 190, 22), (top + 262, 40)):
        picture[platform:platform + 5, center - reach:center + reach + 1] = 12
        picture[platform + 5:platform + 8, center - reach + 2:center + reach - 1] = 10
    picture[top - 6:top + 2, center - 1:center + 2] = 13   # the beacon
    # Roofs and house fronts, low, either side and in front of the tower's feet.
    left = -rand(12)
    while left < W:
        width = 30 + rand(40)
        top_of = 352 + rand(34)
        x0, x1 = max(left, 0), min(left + width, W)
        picture[top_of:430, x0:x1] = 7
        picture[top_of - 9:top_of, x0 + 2:max(x1 - 2, x0 + 2)] = 6                  # the mansard roof
        for wy in range(top_of + 5, 424, 10):
            for wx in range(left + 4, left + width - 5, 8):
                if rand(3) == 0 and 0 <= wx < W - 4:
                    picture[wy:wy + 5, wx:wx + 3] = 8 if rand(3) else 9
        left += width + rand(4)
    # The river, with lights on it.
    picture[430:H, :] = 14
    for _ in range(260):
        ry, rx = 432 + rand(46), rand(W - 6)
        picture[ry, rx:rx + 2 + rand(5)] = 15 if rand(3) else 9
    return picture, palette


# For pyramids(): a camel walking to the right, and the one who leads the caravan, as rows of
# their silhouettes ('#' is drawn).
CAMEL = (
    "......................##....",
    ".....................#####..",
    ".....................##.###.",
    "....................###.....",
    "..........##........###.....",
    ".........####......###......",
    "........######....####......",
    "....#################.......",
    "..###################.......",
    ".####################.......",
    ".###################........",
    ".##.###############.........",
    ".#..####.......####.........",
    "....##.##......##.##........",
    "....##..#......##..#........",
    "....#...#......#...#........",
    "....#...#......#...#........",
    "....#...##.....#...##.......",
)
LEADER = (
    "..##.",
    "..##.",
    ".###.",
    "####.",
    "####.",
    ".####",
    ".###.",
    ".###.",
    ".###.",
    ".#.#.",
    ".#.#.",
    ".#.#.",
    ".#.##",
)


def pyramids():
    """The pyramids of Giza at dusk, drawn here: (indices H x W in 0..15, palette of 16 colors, 6 bits a channel).

    Colors 0..6 are the sky from the afterglow on the horizon up to night, 7 the stars, 8 the moon,
    9 a pyramid's face toward the glow, 10 its face in shadow, 11 the smooth casing left at the
    top of the middle one, 12 and 13 the sand far and near, 14 what stands black in front (dunes,
    palms, a caravan) and 15 the caravan's lamp and a fire.

    The stone and the sand are chosen by what the chip's output makes of them, two bits a channel
    with a small ordered pattern (prismania.dither_rgb222): a channel at 17..25 of 63 comes out
    as level 1 everywhere and at 38..46 as level 2, and in between as a mix of the two.  The lit
    face (38, 20, 8) is level 2 of red over level 1 of green nearly everywhere, a brown; with
    red lower and green as it is, the mix turns olive."""
    palette = np.array([
        [61, 38, 18], [54, 28, 20], [42, 20, 26], [30, 15, 30], [19, 11, 28], [11, 8, 22], [4, 4, 13], [58, 58, 63],
        [63, 61, 50], [38, 20, 8], [11, 4, 4], [52, 32, 12], [25, 11, 3], [14, 5, 3], [3, 2, 4], [63, 50, 22]],
        dtype=np.int32)
    y, x = np.mgrid[0:H, 0:W]
    # The ordered pattern that mixes one band of color into the next (the city's and Paris's too).
    pattern = ((x % 4) * 4 + (y % 4) * 9 + ((x // 4 + y // 4) % 2) * 7) % 16 / 16.0
    # A little generator for the stars, so that the picture is the same every time.
    state = 0x51A7E5
    def rand(n):
        nonlocal state
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF
        return (state >> 12) % n

    # The sky: seven bands from the glow on the horizon up to night, an ordered pattern mixing each
    # into the next.  The glow is kept low: half the way up it is night already.
    horizon = 338
    height = np.clip((horizon - y) / float(horizon), 0, 1)
    picture = np.clip(np.floor(np.clip((1 - (1 - height) ** 1.7) * 6.6, 0, 6.49) + pattern * 0.9), 0, 6).astype(np.int32)

    # Stars, thinning toward the glow, a few of them larger; and a crescent moon.
    for _ in range(320):
        sx, sy = rand(W), rand(270)
        if rand(270) > sy and picture[sy, sx] >= 3:
            picture[sy, sx] = 7
            if rand(9) == 0 and 0 < sx < W - 1 and 0 < sy:
                picture[sy - 1, sx] = picture[sy + 1, sx] = picture[sy, sx - 1] = picture[sy, sx + 1] = 7
    moon = (x - 536) ** 2 + (y - 78) ** 2 < 25 ** 2
    bite = (x - 548) ** 2 + (y - 70) ** 2 < 23 ** 2
    picture[moon & ~bite] = 8

    # The sand of the plateau the pyramids stand on.
    plateau = horizon + 3 * np.sin(x / 83.0 + 0.6)
    picture[y >= plateau] = 12

    def side_of_edge(from_point, to_point):
        """For every pixel, which side of the line through the two points it is on (the sign)."""
        return (x - to_point[0]) * (from_point[1] - to_point[1]) - (from_point[0] - to_point[0]) * (y - to_point[1])

    def triangle(a, b, c):
        """The pixels inside the triangle a, b, c: those on the same side of all three edges."""
        side_ab, side_bc, side_ca = side_of_edge(a, b), side_of_edge(b, c), side_of_edge(c, a)
        any_negative = (side_ab < 0) | (side_bc < 0) | (side_ca < 0)
        any_positive = (side_ab > 0) | (side_bc > 0) | (side_ca > 0)
        return ~(any_negative & any_positive)

    def pyramid(apex, left, right, corner, base, drop, cap=0.0, course=7):
        """A pyramid seen across one of its corners: the face left of the corner is toward the
        glow, the one right of it in shadow.

        apex         (x, y) of the top
        left, right  x of the two corners at the sides, both on row 'base'
        corner       x of the corner toward the viewer, where the edge between the faces comes down
        drop         rows by which that corner is lower (nearer) than the two at the sides
        cap          the share of the height, from the top, that still has its smooth casing
        course       rows from one course of stone to the next"""
        near_corner = (corner, base + drop)
        lit = triangle(apex, (left, base), near_corner)
        shadow = triangle(apex, near_corner, (right, base))
        rows = y - apex[1]
        picture[lit] = 9
        picture[shadow] = 10
        # The courses of stone: thin broken lines across the lit face, in the shadow's color.
        broken = ((x * 7 + (rows // course) * 13) % 11) < 8
        picture[lit & (rows % course == course - 1) & broken & (rows > 10)] = 10
        if cap:
            # The casing: lighter, without courses, and with a ragged lower edge where it broke off.
            cap_rows = cap * (base - apex[1])
            ragged = rows < cap_rows - 4 + 3 * np.sin(x / 5.0)
            picture[lit & (rows < cap_rows) & ragged] = 11

    # Khufu's, the largest and the farthest, at the left; Khafre's in the middle, on higher ground
    # and with its casing; Menkaure's, and the three small ones of his queens, at the right.
    pyramid((150, 168), 8, 300, 196, 342, 10)
    pyramid((338, 120), 178, 506, 388, 346, 14, cap=0.2)
    pyramid((500, 244), 430, 574, 520, 350, 7, course=6)
    for center in (566, 594, 622):
        pyramid((center, 318), center - 16, center + 16, center + 5, 354, 3, course=5)

    # The dunes in front: the near sand, then the black of the nearest one, each with its crest
    # mixed into what is behind it.
    crest = 396 + 10 * np.sin(x / 90.0 + 1.0) + 5 * np.sin(x / 37.0 + 0.4)
    picture[(y >= crest - 12 * pattern)] = 13
    near = 448 + 12 * np.sin(x / 120.0 + 2.2) + 4 * np.sin(x / 29.0)
    picture[(y >= near - 10 * pattern)] = 14

    def stamp(silhouette, left, foot, color=14):
        """Draw a silhouette (rows of text, '#' drawn) with its left edge at x 'left' and its
        last row on row 'foot'."""
        for r, row in enumerate(silhouette):
            for c, mark in enumerate(row):
                if mark == "#":
                    px, py = left + c, foot - len(silhouette) + 1 + r
                    if 0 <= px < W and 0 <= py < H:
                        picture[py, px] = color

    # A caravan along the crest of the middle dune, five camels behind the one who leads them
    # with a lamp held out in front.
    for camel_x in (330, 372, 414, 456, 498):
        stamp(CAMEL, camel_x, int(crest[0, camel_x + 12]) - 2)
    leader_x = 540
    leader_foot = int(crest[0, leader_x]) - 2
    stamp(LEADER, leader_x, leader_foot)
    picture[leader_foot - 9:leader_foot - 6, leader_x + 6:leader_x + 9] = 15

    # Palms at the left, black against the glow, and a fire below them.
    def line(x0, y0, x1, y1, thick):
        """A black stroke 'thick' pixels wide.  What falls outside the picture is left out (the
        check matters: a slice that ends at a negative number would count from the far edge)."""
        steps = int(max(abs(x1 - x0), abs(y1 - y0))) + 1
        for i in range(steps + 1):
            px = int(round(x0 + (x1 - x0) * i / steps))
            py = int(round(y0 + (y1 - y0) * i / steps))
            if px + thick > 0 and py + thick > 0:
                picture[max(py, 0):min(py + thick, H), max(px, 0):min(px + thick, W)] = 14

    def palm(foot_x, foot_y, lean, tall, reach):
        """A palm: its foot, how far its crown leans to the right, how tall it is, and how far
        its fronds reach."""
        crown_x, crown_y = foot_x + lean, foot_y - tall
        previous = (foot_x, foot_y)
        for i in range(1, 13):                                 # the trunk, in a slight curve
            t = i / 12.0
            point = (foot_x + lean * t * t, foot_y - tall * t)
            line(previous[0], previous[1], point[0], point[1], 4 if t < 0.5 else 3)
            previous = point
        for turn in (-1.25, -0.85, -0.45, -0.1, 0.25, 0.6, 0.95, 1.3):    # the fronds, drooping
            previous = (crown_x, crown_y)
            for i in range(1, 11):
                t = i / 10.0
                point = (crown_x + reach * np.sin(turn) * t, crown_y - reach * 0.55 * np.cos(turn) * t + reach * 0.75 * t * t)
                line(previous[0], previous[1], point[0], point[1], 2)
                if i > 2:                                      # leaflets hanging from the frond
                    line(point[0], point[1], point[0] - 2 * np.sin(turn), point[1] + 5, 1)
                previous = point

    palm(46, 470, 14, 176, 46)
    palm(92, 476, -10, 138, 40)
    palm(18, 478, -6, 112, 36)
    picture[452:455, 136:142] = 15                             # the fire
    picture[449:452, 138:141] = 15
    picture[447:449, 139:140] = 15
    return picture, palette


FADE = [1.0, 0.82, 0.66, 0.50, 0.36, 0.22, 0.10, 0.0]      # a scene's eight sets of colors, full to black


def scenes(other=False):
    """Program 2's pictures and its memory: for each scene eight sets of its 16 colors, from full
    brightness to black.  Sets 0..7 are the city's, 8..15 Paris's.

    With 'other' the two pictures are the other way about, so that the one script (fireworks(),
    which names pictures and sets by number) gives fireworks over Paris and then a shower of
    shooting stars over the city.  (No program on the flash is that show now: it was program 7
    before the galaxy.)"""
    city, city_palette = skyline()
    tower, tower_palette = paris()
    pictures = [(tower, tower_palette), (city, city_palette)] if other else [(city, city_palette), (tower, tower_palette)]
    sets = [np.floor(palette * f + 0.5).astype(np.int32) for _, palette in pictures for f in FADE]
    return [picture for picture, _ in pictures], sets


def scene_colors(picture, colors, other=False):
    """A scene as the chip shows it: picture 'picture' in the set of colors 'colors' (of program 2,
    or with 'other' of the same show with its pictures the other way about)."""
    pictures, sets = scenes(other)
    return sets[colors][pictures[picture]]


def memory_bytes(sets):
    """Sets of 16 colors as the memory's 2 KB: a set to every 16 words, a color in a word's low 18 bits."""
    memory = bytearray(2048)
    for n, palette in enumerate(sets):
        for i, (r, g, b) in enumerate(palette):
            word = (int(r) << 12) | (int(g) << 6) | int(b)
            memory[4 * (16 * n + i):4 * (16 * n + i) + 4] = word.to_bytes(4, "big")
    return bytes(memory)


def stream_bytes(indices):
    """A picture as the stream: a nibble a pixel, the first of each pair in the high half of the byte."""
    flat = indices.reshape(-1).astype(np.uint8)
    return ((flat[0::2] << 4) | flat[1::2]).tobytes()


def program_picture(indices, palette):
    """Program 1's megabyte: the colors in the memory, the picture as the stream."""
    memory = bytearray(2048)
    for i, (r, g, b) in enumerate(palette):
        word = (int(r) << 12) | (int(g) << 6) | int(b)
        memory[4 * i:4 * i + 4] = word.to_bytes(4, "big")
    flat = indices.reshape(-1).astype(np.uint8)
    stream = ((flat[0::2] << 4) | flat[1::2]).tobytes()
    return bytes(memory) + stream


SCRIPT_FRAMES = 4096


SCENE_FRAMES = 2048                 # the show's round: the city, then Paris.  The script holds two.
CITY_FRAMES = 1000                  # of each round, the city's part; its fade to black begins here
FADE_FRAMES = 24                    # a fade: a scene's eight sets of colors, three frames each


def in_city(frame):
    """Is this frame in the city's part of the show (fireworks) or in Paris's (the shower)?"""
    return frame % SCENE_FRAMES < CITY_FRAMES


def scene_at(k):
    """The fireworks show's scene in the frame after script frame k: (picture, set of colors).

    A round is 2,048 frames (34 seconds): the city comes up from black, stays until frame 1000 and
    goes down to black; Paris comes up, stays, and is black again as the round ends.  Each fade
    steps through a scene's eight sets of colors (0 full .. 7 black; Paris's are 8 .. 15), three
    frames a step."""
    at = (k + 1) % SCENE_FRAMES
    paris = CITY_FRAMES + FADE_FRAMES                       # the picture changes at the black frame
    if at < FADE_FRAMES:
        return 0, 7 - at // 3                               # the city, coming up
    if at < CITY_FRAMES:
        return 0, 0
    if at < paris:
        return 0, (at - CITY_FRAMES) // 3                   # the city, going down
    if at < paris + FADE_FRAMES:
        return 1, 8 + 7 - (at - paris) // 3                 # Paris, coming up
    if at < SCENE_FRAMES - FADE_FRAMES:
        return 1, 8
    return 1, 8 + (at - (SCENE_FRAMES - FADE_FRAMES)) // 3  # Paris, going down


def over_at(machine, k, number):
    """The frame at which the sequencer is ready for its next event, if 'number' is the event's
    last choice, made at frame k.  (Nothing later in the event depends on a number.)"""
    trial = prismania.Sequencer()
    trial.s = dict(machine.s)
    trial.tick(k % prismania.PERIOD, script=(number, None, False))
    while trial.s["phase"] != trial.CHOOSE_A:
        k += 1
        trial.tick(k % prismania.PERIOD, script=(0xFC00, None, False))
    return k + 1


def can_fill(frames, shortest, longest):
    """Can whole events, each between 'shortest' and 'longest' frames, fill 'frames' exactly?"""
    return frames == 0 or any(n * shortest <= frames <= n * longest for n in range(1, frames // shortest + 1))


def lengths_to(machine, k, rest, change):
    """An event's last choice, made at frame k, sets two things that decide when the event is
    over: its length (bits 15..10: 48 lengths, a frame apart) and the prism the search for a
    target starts at (bits 4..0 XOR bits 14..10), which decides how long the search takes.
    'rest' is the number's other bits.  Returns, for every pair (length bits, starting prism)
    that ends the event by frame 'change', the frame it ends at, and the range of all the pairs'
    lengths in frames."""
    def lasts(six):
        return six - (six >> 2)
    searched = {start: over_at(machine, k, (1 << 10) | rest | (start ^ 1)) - lasts(1) for start in range(32)}
    over = {(six, start): searched[start] + lasts(six) for six in range(1, 64) for start in range(32)}
    return ({pair: at for pair, at in over.items() if at <= change},
            min(over.values()) - k + 2, max(over.values()) - k + 2)


def fireworks():
    """Program 2's script: fireworks over the city, then a shower of shooting stars over Paris.

    The sequencer makes every choice from one 16-bit number a frame, and in a directed show the
    script supplies that number.  This runs the model's sequencer and, frame by frame, looks at
    what it is about to decide and hands it the number that decides it our way:

      - every event is a starburst;
      - its ray comes up from below, like a rocket's trail, a little to one side or the other;
      - the light is centered on a spot in the sky that the script names, not on a prism;
      - a shooting star crosses on an upward path a little after each burst;
      - the prisms are left out of the picture;
      - over Paris there are no fireworks: the events' light is left out (the sequencer still
        runs them, unseen), and the script sends a shooting star in once a second, now and then
        two close together, falling to the left or to the right at half speed.

    The script repeats, and the sequencer does not start again when it does.  So the script has
    to leave the sequencer, at its last frame, as it found it at its first: about to choose an
    event, with no shooting star in flight.  The length of an event is one of the things its
    numbers decide (48 lengths, a frame apart), and the director picks the lengths so that an
    event ends exactly at each change of scene and at the end of the script: none is cut off by
    a fade, and every pass of the script is the same.

    One event cannot be a starburst: the first after reset (the sequencer never opens with one).
    It is asked to be a spray, so that it takes the same time on every pass, and its light is
    left out: the show opens with two seconds of the city coming up before the first rocket.

    Returns the script as (number, flags, x, y, scene) per frame, and the sequencer's setup for every
    frame of a run that follows it, which is what the chip must draw."""
    spots = [(160, 140), (430, 110), (300, 190), (520, 205), (110, 215), (365, 95), (235, 130), (470, 165)]
    machine = prismania.Sequencer()
    state = 0x51F15E
    def rand(n):
        nonlocal state
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF
        return (state >> 12) % n

    blocks, setups, event, hidden, star_due = [], [], -1, True, False
    for k in range(SCRIPT_FRAMES):
        s = machine.s
        setups.append(prismania.sequencer_outputs(s, k % prismania.STAR_PERIOD))
        choosing = s["phase"] in (machine.CHOOSE_A, machine.CHOOSE_B, machine.CHOOSE_C)
        number = 0xFC00 | rand(1024)                    # bits 15..10 not all zero: no shooting star
        if s["phase"] == machine.CHOOSE_A:
            # The event that starts here shows its light only over the city, and not at all if
            # it is the script's first (which after reset cannot be a starburst).
            hidden = k == 0 or not in_city(k)
            event += 0 if hidden else 1
            number = ((1 + rand(63)) << 10) | (rand(128) << 3) | (1 if k == 0 else 0)   # the seed; low three bits zero ask for a starburst
        elif s["phase"] == machine.CHOOSE_B:
            angle = 192 + rand(29) - 14                                 # 192 is straight up from below
            number = 0x8000 | (rand(64) << 9) | (rand(2) << 8) | angle  # the spray's bend, its side, the ray's angle
        elif s["phase"] == machine.CHOOSE_C:
            # This number sets two things that decide when the event is over: its length (bits
            # 15..10: 48 lengths, a frame apart) and the prism the search for a target starts at
            # (bits 4..0 XOR bits 14..10), which decides how long the search takes.  Take a pair
            # that leaves, before the next change of scene (or the script's end), room for a
            # whole number of events: with a margin of eight frames either way, because the
            # events to come may not find their prisms as fast.  (Those are starbursts, which
            # last 32 frames longer than a spray.)
            rest = (rand(4) << 8) | (rand(8) << 5)                      # the spray's reach and spread
            longer = 0 if s["burst"] else 32
            change = min(c for c in (CITY_FRAMES, SCENE_FRAMES, SCENE_FRAMES + CITY_FRAMES, 2 * SCENE_FRAMES) if c > k)
            over, shortest, longest = lengths_to(machine, k, rest, change)
            good = [pair for pair, at in over.items() if can_fill(change - at, shortest + 8 + longer, longest - 8 + longer)]
            assert good, f"no length for the event chosen at frame {k} lands on the change at {change}"
            if k < CITY_FRAMES and hidden:                              # the script's first event, unseen: the shortest there is
                good = [min(good, key=lambda pair: over[pair])]
            six, start = good[rand(len(good))]
            number = (six << 10) | rest | (start ^ (six & 31))
            assert over_at(machine, k, number) == over[(six, start)]
        elif s["phase"] == machine.RUN and s["age"] == 12 and not hidden:
            number = 0x100 | 0x040 | (rand(16) << 2) | rand(4)          # a fast shooting star on an upward path
        # The shower, over Paris.  Bits 15..10 zero send a star in on the path in bits 8..0: the
        # slower kind (at half speed: 12 pixels a frame), leftward or rightward, always falling,
        # from the upper half of the screen.  One a second, and every fourth second a second one
        # close behind; none on a frame in which the sequencer is choosing (the number is taken
        # then: the star waits a frame or two), and none in the last 80 frames of Paris, so that
        # every star has gone when the scene changes.
        since = k % SCENE_FRAMES - (CITY_FRAMES + FADE_FRAMES)          # frames since Paris began to come up
        if 0 <= since < SCENE_FRAMES - CITY_FRAMES - FADE_FRAMES - 80 and (since % 60 == 0 or since % 240 == 10):
            star_due = True
        if star_due and not choosing:
            number, star_due = (rand(2) << 7) | (rand(8) << 2) | rand(4), False
        x, y = spots[max(event, 0) % len(spots)]
        picture, colors = scene_at(k)
        flags = 3                                                       # center from the script, prisms out
        flags |= 4 if hidden else 0                                     # this event's light is left out
        flags |= 0 if in_city(k + 1) else 8                             # Paris: the stars at half speed
        blocks.append((number, flags, x, y, (colors << 7) | (picture << 5)))
        machine.tick(k % prismania.PERIOD, script=(number, (x, y), bool(flags & 8)))
    end = machine.s
    assert end["phase"] == machine.CHOOSE_A and end["age"] == 255, "the script's last event does not end with the script"
    assert end["star_a_age"] == prismania.STAR_IDLE and end["star_b_age"] == prismania.STAR_IDLE, "a shooting star is in flight at the script's end"
    return blocks, setups


def script_bytes(blocks):
    """A script as the flash holds it: eight bytes a frame.

        nibbles 0..3     the number the sequencer uses in place of its random one
        nibble  4        flags: bit 0 the light's center is the script's, bit 1 the prisms are left out,
                         bit 2 the events' light is left out, bit 3 the shooting stars fly at half speed
        nibbles 5..9     the center: x in ten bits, y in nine, and the tilt (the view from a slant: the
                         polar converter is given twice the vertical distance)
        nibbles 10..12   program 3: the tunnel's turn, in 4096ths of a turn
                         program 2: the set of colors in the top five bits, the picture in the next two
        nibbles 13..15   program 3: a pair of bolts fired down the tunnel (bit 11 there, bits 10..4 how
                         far they have got, bits 3..0 how far to either side of straight down)
                         program 7: bits 10..0 where the galaxy's wall has slid to, in log units; bit 11
                         its wall's format (set: the finer wall in four colors)

    A block is (number, flags, x, y, field), then if it has them the last twelve bits, then the tilt."""
    data = bytearray()
    for number, flags, x, y, field, *more in blocks:
        center, bolt = (x << 10) | (y << 1) | (more[1] if len(more) > 1 else 0), (more[0] if more else 0)
        data += number.to_bytes(2, "big")
        data += bytes([(flags << 4) | (center >> 16), (center >> 8) & 255, center & 255,
                       (field >> 4) & 255, ((field & 15) << 4) | (bolt >> 8), bolt & 255])
    return bytes(data)


SCRIPT_AT = 0x30000                 # where a program's script begins in its megabyte
PICTURE_SLOT = 0x40000              # a program's pictures are this far apart, the first at +800h


def program_directed(pictures, sets, blocks):
    """Program 2's megabyte: the sets of colors as its memory, its pictures, and its script."""
    data = bytearray(memory_bytes(sets))
    for n, picture in enumerate(pictures):
        data += bytes(n * PICTURE_SLOT + 0x800 - len(data)) + stream_bytes(picture)
        if n == 0:
            data += bytes(SCRIPT_AT - len(data)) + script_bytes(blocks)
    return bytes(data)


def panel_wall():
    """A wall for the tunnel: (32 rows along by 64 texels around, its 16 colors).

    Panels eight texels square between bright seams, with a light let into some of them and one
    strip of warning color running the length of the tunnel."""
    palette = [(2, 2, 6), (6, 8, 20), (10, 14, 30), (14, 20, 40), (8, 26, 44), (20, 12, 40), (34, 18, 50), (12, 34, 38),
               (40, 52, 63), (63, 63, 63), (63, 44, 12), (58, 22, 30), (22, 50, 58), (30, 30, 52), (50, 58, 63), (4, 4, 12)]
    state = 0x7A11E1
    def rand(n):
        nonlocal state
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF
        return (state >> 12) % n
    wall = np.zeros((32, 64), dtype=np.int64)
    for row in range(0, 32, 8):
        for column in range(0, 64, 8):
            wall[row:row + 8, column:column + 8] = 1 + rand(7)          # the panel
            if rand(3) == 0:
                wall[row + 3:row + 5, column + 2:column + 6] = 12 if rand(2) else 14        # a light in it
    wall[::8, :] = 8                                                    # seams around the tunnel ...
    wall[:, ::8] = 8                                                    # ... and along it
    wall[:, 28:31] = np.where(np.arange(32)[:, None] % 4 < 2, 10, 15)   # the striped strip
    return wall, palette


# The Tiny Tapeout logo as 64 x 64 texels in four colors: '.' the ground, '#' the logo, 'c' and 'o'
# its two shadows (cyan, to the upper left, and red, to the lower right).  It was made from the
# logo's picture (ttlogo_400.png) by leaving out its striped ground and giving each texel the kind
# most of its pixels are.
LOGO_TEXELS = [
    "................................................................",
    "................................................................",
    "................................................................",
    "................................................................",
    "................................................................",
    "................................................................",
    ".............................#########..........................",
    "........................####.############.......................",
    "......................##ccccc..cccc#########....................",
    "....................#####ccccc..cccc##########..................",
    "...................#######cc.........o#########.................",
    "..................#######.o...........oo..######................",
    "................cc#####.................oo.#######..............",
    "...............cccc##....................oooo######.............",
    "................ccc#......................oo.o######............",
    "..............c..##........................oooo#####............",
    ".............ccc.####################.......oooo#####...........",
    "...........occc##.####################.......oooo#####..........",
    "..........o.#ccccc..cccc#########c####........oooo####..........",
    ".........oo###ccccc..cccc#############........oooo#####.........",
    "........ooo####ccccc..cccc############.........ooo.####.........",
    "........oo######ccccc.ccccccc####c####..........oooo####........",
    "........ooc#####cccccc.ccccccc########...........ooo####........",
    ".........oo.oooo.o.......ccccccoooo...............ooo###........",
    ".............oo........c..cc##.....................oo####.......",
    ".........####..........cc..####.....................o####.......",
    ".........####..........ccc.####......................####.......",
    ".........c###........o.cccc.###......................c###.......",
    ".........c###.....o.ooocccc#.####################....c###.......",
    ".........###......oooooccc###.###################.....###.......",
    "..........##.......oooo#cccccc.ccccccc###########.....####o.....",
    "........c#.#........ooocc#ccccc.ccccccc##########.....####.o....",
    "........c##.........oooc###ccccc.ccccc###########.....####..o...",
    ".....oo..###........ooo##c##ccccc..cccc##########......##....o..",
    "......oo.####.......ooo###c##ccccc.ccccc#########....c#.#.......",
    "......oo.####.......ooo#####ccc.....ccccc#oooo....o..c##........",
    "......ooo####........oo######c.....c.cccc#.ooo....o..c###.......",
    "......ooo.###.........o########...ccc..###........oo####........",
    "......oooo####.........########...cccc.###.......ooo####........",
    "......oooo####..........######..o.ccccc.##.......ooo####........",
    ".......oooo####..........oo.....ooccccc#.#.......oo####.........",
    "........ooo#####................ooccccc##.......ooo####.........",
    "........oooo####................oo.cccc###......oo####..........",
    ".........ooo#####...............ooo#ccc###.......#####..........",
    ".........oooo#####..............ooo##cc###......cc###...........",
    "..........o.o#####..............ooo###c###.....ccc###...........",
    "...........ooo######............ooo#######.....ccc##............",
    "...........oooo######...........ooo#######...cc.c##.............",
    "............oooo#######..........oo#######..cccc.#..............",
    "............ooooo#######...........#######ooccc##...............",
    "..............oooo#########.......cc######oo#c##................",
    "...............ooooo##########..ccccc#####oo##..................",
    "................oooooo.########.ccccc#####o.....................",
    ".....................oo..##cccc..ccccc####......................",
    "......................oooo.#cccc..ccccc.........................",
    "......................ooooooo...................................",
    "...........................oo...................................",
    "................................................................",
    "................................................................",
    "................................................................",
    "................................................................",
    "................................................................",
    "................................................................",
    "................................................................",
]


def logo_wall():
    """Program 4's wall: the Tiny Tapeout logo, (64 rows along by 64 texels around, its four colors).

    Program 4's 64 texels around are a quarter turn and its 64 rows two octaves: so there are
    four logos around the tunnel, and the same again every two octaves down it.  The wall's
    columns run clockwise on the screen and its rows outward, so the logo goes in with its
    columns reversed and its top row innermost: on the tunnel's floor it then reads the right
    way round, its top toward the far end.

    The colors: a dark ground, the logo in white (the brightest), and its shadows in cyan
    (bright) and red (medium)."""
    palette = [(5, 6, 16), (63, 63, 60), (8, 60, 58), (63, 10, 30)]
    logo = np.array([[".#co".index(texel) for texel in row] for row in LOGO_TEXELS], dtype=np.int64)
    assert logo.shape == (64, 64)
    return logo[:, ::-1], palette


def tunnel_memory():
    """Program 3's memory: 16 colors, and the tunnel's wall, 32 rows along by 64 texels around,
    four bits a texel, eight to a word, the first in the top nibble."""
    wall, palette = panel_wall()
    words = [0] * 512
    for i, (r, g, b) in enumerate(palette):
        words[i] = (r << 12) | (g << 6) | b
    for row in range(32):
        for k in range(8):
            words[256 + row * 8 + k] = int(sum(int(wall[row, k * 8 + n]) << (28 - 4 * n) for n in range(8)))
    return words


def fine_tunnel_memory():
    """Program 4's memory: four colors, and the tunnel's wall, 64 rows along by 64 texels around,
    two bits a texel, sixteen to a word, the first in the top two bits."""
    wall, palette = logo_wall()
    words = [0] * 512
    for i, (r, g, b) in enumerate(palette):
        words[i] = (r << 12) | (g << 6) | b
    for row in range(64):
        for k in range(4):
            words[256 + row * 4 + k] = int(sum(int(wall[row, k * 16 + n]) << (30 - 2 * n) for n in range(16)))
    return words


# Program 7's megabyte holds four galaxies.  The pins {ui_in[6], ui_in[1]}, read at reset, choose.
GALAXY_NAMES = ["four arms on the finer wall, in four colors",
                "two arms, in 16 colors",
                "four arms, in 16 colors",
                "two arms that thin out into scattered stars, in 16 colors"]
GALAXY_VERSIONS = len(GALAXY_NAMES)
GALAXY_FINE = [True, False, False, False]       # which of them have the finer wall (their scripts name the format too)
GALAXY_QUARTER = 0x40000                        # each has a quarter of the megabyte: its memory first, its script at +30000h


def galaxy_fine_wall():
    """Galaxy 0's wall, in the finer format: 64 rows along by 64 texels around, 2 bits a texel:
    one arm of a spiral.

    A texel is half the size both ways (program 4's format), and has four kinds: 0 nothing, 1
    the arm's skirt, 2 the arm, 3 its ridge.  Each row is the row before moved two texels
    around, 128 texels in the wall's 64 rows, so the wall joins up with itself and the arm goes
    a quarter of a turn around for every octave out, as the 16-color wall's does.  Here the 64
    texels are a quarter of a turn: the galaxy has four arms."""
    across = [0] * 24 + [1] * 9 + [2] * 11 + [3] * 9 + [2] * 3 + [0] * 4 + [1] * 2 + [0] * 2
    assert len(across) == 64
    wall = np.array([np.roll(across, 2 * row) for row in range(64)], dtype=np.int64)
    random = np.random.default_rng(7)
    for _ in range(70):                                         # bright knots along the arm, and gaps in it
        row = int(random.integers(64))
        wall[row, (int(random.integers(28, 54)) + 2 * row) % 64] = random.choice([3, 3, 3, 1])
    return wall


FINE_KINDS = (0, 2, 5, 8)   # the finer wall's four kinds have the colors of these kinds of the 16-color wall


def galaxy_wall():
    """Galaxy 1's wall, 32 rows along by 64 texels around, 4 bits a texel: one arm of a spiral.

    Each row is the row before moved two texels around, 64 texels in the wall's 32 rows, so the
    wall joins up with itself and the arm is a logarithmic spiral: it goes a quarter of a turn
    around for every octave out.  The 64 texels are half a turn, so the galaxy has two arms.

    The texels' numbers are kinds, and what color a kind has depends on how far out it is
    (galaxy_colors()):

        0         nothing: between the arms
        1 to 8    across the arm, from its faint trailing skirt up to its ridge
        9 to 11   young stars: pale blue, blue, dim blue
        13, 14    a glowing cloud, a bright knot
        15        the faintest edge of the skirt"""
    across = [0] * 20 + [15, 1, 1, 2, 2, 3, 3, 3, 4, 4, 4, 5, 5, 5, 6, 6, 6, 7, 7, 7, 8, 8, 8, 7, 6, 5, 3, 0, 0, 0, 3, 2, 1] + [0] * 11
    assert len(across) == 64
    wall = np.array([np.roll(across, 2 * row) for row in range(32)], dtype=np.int64)
    random = np.random.default_rng(7)
    for _ in range(22):                                         # knots and clouds along the arm
        row = int(random.integers(32))
        wall[row, (int(random.integers(30, 46)) + 2 * row) % 64] = random.choice([14, 13, 9, 9, 10, 10])
    for _ in range(10):                                         # stray young stars trailing it
        row = int(random.integers(32))
        wall[row, (int(random.integers(8, 28)) + 2 * row) % 64] = random.choice([11, 10, 2])
    return wall


def galaxy_four_arm_wall():
    """Galaxy 2's wall, in the same format and the same kinds as galaxy 1's: two arms across the
    64 texels, each half as wide (galaxy 1's arm in 32 texels), so the galaxy has four."""
    arm = [0] * 9 + [15, 1, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 7, 5, 0, 0, 3, 1] + [0] * 2
    assert len(arm) == 32
    across = arm + arm
    wall = np.array([np.roll(across, 2 * row) for row in range(32)], dtype=np.int64)
    random = np.random.default_rng(7)
    for _ in range(30):                                         # knots and clouds along the arms
        row = int(random.integers(32))
        wall[row, (int(random.integers(14, 24)) + 32 * int(random.integers(2)) + 2 * row) % 64] = random.choice([14, 13, 9, 9, 10, 10])
    return wall


# Galaxy 3's kinds.  An arm texel has one of three brightnesses and one of four reaches: how far
# out it is still seen.  Further out than its reach a texel is nothing, and the sky shows there.
STAR_REACH = (15, 14, 13, 12)       # the last zone a texel of reach 0, 1, 2, 3 is seen in
#                 reach 0   1     2     3      of the skirt's texels, the arm's and the ridge's
STAR_SHARES = ((.06, .14, .30, .50),
               (.18, .27, .30, .25),
               (.40, .30, .20, .10))


def galaxy_star_wall():
    """Galaxy 3's wall, in galaxy 1's format: one arm across the 64 texels (two arms), made of
    texels that drop out one by one toward the rim, so the arms thin into scattered stars.

        0          nothing: between the arms
        1 to 12    the arm: kind 1 + 3 * reach + brightness.  Brightness 0 is the skirt, 1 the
                   arm, 2 its ridge.  Reach 0 is seen all the way out, reach 1 as far as zone
                   14, reach 2 as far as zone 13, and reach 3 in zones 11 and 12 only
                   (galaxy_star_colors()).
        13         a young star, pale blue: seen all the way out
        14         a bright star, white: seen all the way out
        15         the faintest edge of the skirt: zones 11 and 12 only

    Which reach a texel has is drawn at random, with the odds of STAR_SHARES: half of the skirt
    is gone by zone 13, and two texels in five of the ridge last to the rim.  So in zones 11
    and 12 the arm is whole, and each zone further out has fewer of its texels, the bright ones
    longest; and what is left is drawn more and more as stars (galaxy_star_colors()).  A few
    stars stand alone between the arms."""
    #          the skirt, the arm and the ridge, across the arm
    bright = [None] * 20 + [15, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 0, None, None, None, 0, 0, 0] + [None] * 11
    assert len(bright) == 64
    random = np.random.default_rng(11)
    wall = np.zeros((32, 64), dtype=np.int64)
    for row in range(32):
        for n, level in enumerate(bright):
            if level == 15:
                kind = 15
            elif level is None:
                kind = 0
            else:
                kind = 1 + 3 * int(random.choice(4, p=STAR_SHARES[level])) + level
            wall[row, (n + 2 * row) % 64] = kind
    for _ in range(26):                                         # young stars and bright ones along the arm
        row = int(random.integers(32))
        wall[row, (int(random.integers(27, 46)) + 2 * row) % 64] = random.choice([13, 13, 14])
    for _ in range(18):                                         # and alone, between the arms
        row = int(random.integers(32))
        wall[row, (int(random.integers(54, 82)) + 2 * row) % 64] = random.choice([13, 14, 3, 3])
    return wall


# The 16-color walls' kinds (galaxy_wall()) at their brightest, in zone 11.
ARM_COLORS = [(0, 0, 0), (10, 6, 16), (18, 11, 22), (28, 18, 24), (38, 26, 24), (48, 36, 28), (56, 46, 34), (63, 58, 44),
              (63, 63, 58), (40, 52, 63), (22, 36, 63), (12, 18, 44), (0, 0, 0), (63, 30, 46), (63, 63, 63), (6, 4, 10)]
DISK_BRIGHTNESS = [1.0, .82, .62, .45, .32]      # the disk's zones, 11 to 15, from the bulge outward

# Galaxy 3's kinds at their brightest (galaxy_star_wall()): the skirt, the arm and the ridge, the
# same three for each reach; then the young star, the bright star and the skirt's edge.
STAR_COLORS = [(0, 0, 0)] + [(26, 17, 26), (46, 35, 30), (63, 58, 46)] * 4 + [(40, 52, 63), (63, 63, 63), (10, 6, 14)]
STAR_LAST_ZONE = [15] + [reach for reach in STAR_REACH for _ in range(3)] + [15, 15, 12]
# What is left of an arm further out is stars: each kind's color as a star (a blue one where the
# skirt was, a warm one for the arm, a white one for the ridge), how far toward it each zone of
# the disk has gone, and how bright each zone is (it dims less than the other galaxies' disks).
STAR_AS_STARS = [(0, 0, 0)] + [(34, 42, 63), (63, 54, 38), (63, 63, 60)] * 4 + [(40, 52, 63), (63, 63, 63), (10, 6, 14)]
STAR_SHARE_OF_STAR = [0, 0, .3, .6, .85]
STAR_BRIGHTNESS = [1.0, .90, .80, .76, .72]


def galaxy_colors(arm=ARM_COLORS, between=(0, 12), disk=DISK_BRIGHTNESS, last_zone=None, as_stars=None, star_share=None):
    """A galaxy's colors: 16 zones of 16, zone z for log distances 64 z to 64 z + 63 (half an
    octave each: zone z begins at a radius of 2 ^ (z / 2) pixels).

        zones 0 to 6    radius under 11: black.  The black hole.
        zone 7          11 to 16: white.  The ring of light around it.
        zones 8 to 10   16 to 45: the bulge.  The arm's colors washed toward a warm white, and a
                        glow between the arms that fades outward.
        zones 11 to 15  45 to 256: the disk.  The arm's own colors, dimmer and a little bluer
                        with every zone.

    The chip does not draw a color of the disk that is faint (red, green and blue all under 8):
    the sky and the stars show there.  So between the arms, which is black, and more and more
    of the arm's skirt as the disk dims outward: the arms taper.

    'arm' is each kind's color at its brightest, 'between' the kinds that are nothing, 'disk'
    how bright each zone of the disk is, and 'last_zone', if given, the last zone each kind is
    seen in: further out it is black, so the sky shows (galaxy 3's thinning arms).  With
    'as_stars', a second color for each kind, a zone of the disk mixes each kind's color that
    far toward it as 'star_share' says for the zone."""
    #         washed toward     by   glow between the arms
    bulge = {8:  ((63, 62, 50), .80, (63, 56, 38)),
             9:  ((63, 56, 36), .55, (46, 34, 18)),
             10: ((60, 48, 30), .25, (20, 13, 8))}
    zones = []
    for z in range(16):
        if z < 7:
            zones.append([(0, 0, 0)] * 16)
        elif z == 7:
            zones.append([(63, 63, 63)] * 16)
        elif z in bulge:
            toward, by, glow = bulge[z]
            washed = [tuple(int(round(c + (t - c) * by)) for c, t in zip(color, toward)) for color in arm]
            zones.append([glow if k in between else washed[k] for k in range(16)])
        else:
            out = z - 11
            bright = disk[out]
            here = arm if as_stars is None else [tuple(c + (s - c) * star_share[out] for c, s in zip(color, star)) for color, star in zip(arm, as_stars)]
            zones.append([(0, 0, 0) if k in between or (last_zone is not None and z > last_zone[k]) else
                          (int(round(r * bright * (1 - .06 * out))), int(round(g * bright)), min(63, int(round(b * bright * (1 + .08 * out)))))
                          for k, (r, g, b) in enumerate(here)])
    return zones


def galaxy_star_colors():
    """Galaxy 3's colors: as galaxy_colors(), with its own kinds, each kind black beyond the last
    zone it is seen in, and drawn more as a star with every zone outward."""
    return galaxy_colors(arm=STAR_COLORS, between=(0,), disk=STAR_BRIGHTNESS, last_zone=STAR_LAST_ZONE,
                         as_stars=STAR_AS_STARS, star_share=STAR_SHARE_OF_STAR)


def galaxy_parts(version):
    """One of program 7's galaxies: whether its wall is the finer one, the wall, and its colors."""
    if version == 0:
        return True, galaxy_fine_wall(), galaxy_colors()
    if version == 1:
        return False, galaxy_wall(), galaxy_colors()
    if version == 2:
        return False, galaxy_four_arm_wall(), galaxy_colors()
    return False, galaxy_star_wall(), galaxy_star_colors()


def galaxy_memory(version=0):
    """The memory of one of program 7's galaxies: 16 zones of 16 colors in words 0..255 (zone z's
    color k is word 16 z + k), and the wall in words 256..511, laid out as program 3's is.

    The finer wall is laid out as program 4's is, and a zone has four colors, in its first four
    words (FINE_KINDS says which of the sixteen they are).  The script has to say which format
    the memory holds: galaxy_show() makes it so."""
    fine, wall, zones = galaxy_parts(version)
    words = [0] * 512
    for z, zone in enumerate(zones):
        for k, (r, g, b) in enumerate([zone[kind] for kind in FINE_KINDS] if fine else zone):
            words[16 * z + k] = (r << 12) | (g << 6) | b
    if fine:
        for row in range(64):
            for k in range(4):
                words[256 + row * 4 + k] = int(sum(int(wall[row, k * 16 + n]) << (30 - 2 * n) for n in range(16)))
    else:
        for row in range(32):
            for k in range(8):
                words[256 + row * 8 + k] = int(sum(int(wall[row, k * 8 + n]) << (28 - 4 * n) for n in range(8)))
    return words


SPRITE_KINDS = ".123456789abcdef"    # a body's characters: nothing, and the fifteen colors as hexadecimal digits


def sprite_sheet(name):
    """The birds' bodies from model/sprites/NAME.txt: four of them, each 32 rows of 32 characters,
    with a blank line between bodies; lines that begin with '#' are comments.  Returns the
    texels, 4 x 32 x 32, each 0..15."""
    text = (pathlib.Path(__file__).resolve().parent / "sprites" / f"{name}.txt").read_text()
    rows = [line.rstrip() for line in text.splitlines() if not line.startswith("#")]        # '#' lines are comments
    bodies = [block.split("\n") for block in "\n".join(rows).strip().split("\n\n") if block.strip()]
    assert len(bodies) == 4, f"{name}.txt: four bodies with a blank line between them, not {len(bodies)}"
    for n, body in enumerate(bodies):
        assert len(body) == 32, f"{name}.txt: body {n} has {len(body)} rows, not 32"
        for r, row in enumerate(body):
            assert len(row) == 32, f"{name}.txt: body {n}, row {r} has {len(row)} characters, not 32"
            assert all(c in SPRITE_KINDS for c in row), f"{name}.txt: body {n}, row {r}: only '.' and the digits 1..9, a..f"
    return np.array([[[SPRITE_KINDS.index(texel) for texel in row] for row in body] for body in bodies], dtype=np.int64)


def nearest_body_color(rgb):
    """The number, 1..15, of the bodies' color nearest each pixel of rgb (..., 3) on a screen's
    0..255.  Never 0: "nothing here" is not a color (its black is color 5's)."""
    shown = (prismania.SPRITE_PALETTE[1:] * 255 // 63).astype(np.int32)
    rgb = np.asarray(rgb, dtype=np.int32)
    best = np.zeros(rgb.shape[:-1], dtype=np.int64)
    least = np.full(rgb.shape[:-1], 1 << 30, dtype=np.int64)
    for n, color in enumerate(shown):
        apart = ((rgb - color) ** 2).sum(axis=-1)
        best, least = np.where(apart < least, n + 1, best), np.minimum(apart, least)
    return best


def backdrop_sheet(name):
    """A picture to go behind the birds of a sprite program, from model/sprites/NAME.png: 640 x 480
    pixels, as texels 0..15.  A pixel more than half see-through is 0 (the chip's sky and stars
    show there); any other is the nearest of the bodies' fifteen colors, as in a body that
    bodies_tool.py imports.  The PNG can be RGB with alpha or indexed color (bodies.gpl)."""
    from PIL import Image
    path = pathlib.Path(__file__).resolve().parent / "sprites" / f"{name}.png"
    image = Image.open(path).convert("RGBA")
    assert image.size == (prismania.W, prismania.H), f"{path.name}: {image.size[0]} x {image.size[1]} pixels, not {prismania.W} x {prismania.H}"
    rgba = np.array(image).astype(np.int32)
    return np.where(rgba[..., 3] < 128, 0, nearest_body_color(rgba[..., :3]))


def sprite_memory(sheet):
    """Program 5's memory: the four bodies, four bits a texel, eight to a word, the first in the
    top nibble, word {body, row, the column's top two bits}.  That is all 512 words."""
    words = [0] * 512
    for body in range(4):
        for row in range(32):
            for k in range(4):
                words[body * 128 + row * 4 + k] = int(sum(int(sheet[body, row, k * 8 + n]) << (28 - 4 * n) for n in range(8)))
    return words


def pig_memory():
    """Program 5's memory: pigs, and the Tiny Tapeout logo, to fly between the prisms' wings."""
    return sprite_memory(sprite_sheet("bodies"))


SPRITE_PICTURE_ON = 16              # a sprite program's script field: a picture is behind the birds (bit 4) ...
                                    # ... and which of the megabyte's four it is (bits 6..5), as in program 2


def sprite_backdrop(field, pictures):
    """What a sprite program's script field says is behind the birds: one of the program's
    pictures (texels), or None for the chip's own sky."""
    return pictures[(field >> 5) & 3] if field & SPRITE_PICTURE_ON else None


def second_flock_pictures():
    """Program 6's pictures: the one that goes behind its birds (model/sprites/backdrop6.png)."""
    return [backdrop_sheet("backdrop6")]


def second_flock_memory():
    """Program 6's memory: the second flock's four bodies (model/sprites/bodies6.txt)."""
    return sprite_memory(sprite_sheet("bodies6"))


def tunnel_show(galaxy=False, fine=False):
    """The script of programs 3 and 4: the tunnel's axis wanders slowly about the middle of the screen, the
    tunnel turns one way and then back (up to a tenth of a turn a second), and the sequencer's
    events play at its far end; one in three is a starburst.  No prisms.  Every two and a
    half seconds a pair of bolts is fired down the tunnel.

    The script repeats, and the sequencer does not start again when it does (see fireworks()).
    So the last event ends exactly with the script: each event's length is picked to leave room
    for whole events before the end, and near the end an event is a starburst or a spray as
    the room left requires (a starburst lasts 32 frames longer).  The last pair of bolts is one
    that has time to reach the far end before the script does.

    With 'galaxy' it is program 7's script: the same events, at the middle of a galaxy (see below).
    There the middle is a black hole, and what falls into one does not come out: of every three
    events two are swallowed.  Their ray comes in, and from the frame it arrives the script
    leaves the events' light out (flag 2) until the next event, so there is no fan of colors
    and there are no sparks.  The third is a starburst, and is shown: the black hole flares.
    'fine' is the galaxy's wall format, which every row of its script names (bit 11 of the last
    twelve): it has to be the one the galaxy's memory was made in (galaxy_show()).

    Returns the script, and the setup for every frame of a run that follows it."""
    machine = prismania.Sequencer()
    state = 0x70AA31
    def rand(n):
        nonlocal state
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF
        return (state >> 12) % n
    blocks, setups, event, turn = [], [], -1, 0
    swallowed = False                                   # the galaxy: nothing comes out of the event now playing
    for k in range(SCRIPT_FRAMES):
        s = machine.s
        setups.append(prismania.sequencer_outputs(s, k % prismania.STAR_PERIOD))
        # A row's flags hold through the frame after it, so the row before this one says whether
        # this frame's light is left out: it is if the ray of a swallowed event has arrived
        # (the event's age counts up from 0 at the hit; before it, while the ray flies, it is negative).
        if galaxy and k > 0 and swallowed and s["age"] >= 0:
            before = blocks[k - 1]
            blocks[k - 1] = before[:1] + (before[1] | 4,) + before[2:]
        number = 0xFC00 | rand(1024)
        if s["phase"] == machine.CHOOSE_A:
            # One in three is a starburst (never the first after reset, which cannot be), unless
            # only the other kind can end with the script: a spray takes 144 to 175 frames and
            # a starburst 176 to 207, with eight frames in hand either way.
            event += 1
            left = SCRIPT_FRAMES - k
            burst = event % 3 == 2
            fits = {kind: any(can_fill(left - own, 144, 207) for own in range(176 if kind else 144, (207 if kind else 175) + 1)) for kind in (False, True)}
            if not fits[burst] and fits[not burst] and k > 0:
                burst = not burst
            swallowed = not burst
            number = ((1 + rand(63)) << 10) | (rand(128) << 3) | (0 if burst else 1 + rand(7))
        elif s["phase"] == machine.CHOOSE_B:
            number = 0x8000 | rand(0x8000)
        elif s["phase"] == machine.CHOOSE_C:
            rest = rand(32) << 5                                        # the spray's reach and spread
            over, shortest, longest = lengths_to(machine, k, rest, SCRIPT_FRAMES)
            good = [pair for pair, at in over.items() if can_fill(SCRIPT_FRAMES - at, 144, 207)]
            assert good, f"no length for the event chosen at frame {k} ends with the script"
            six, start = good[rand(len(good))]
            number = (six << 10) | rest | (start ^ (six & 31))
        # A slow figure of eight: both parts repeat within the script's 4,096 frames.
        x = 320 + int(round(70 * np.sin(2 * np.pi * k / 1024)))
        y = 240 + int(round(45 * np.sin(2 * np.pi * k / 512)))
        # The turn: its speed swings between 7 angle units a frame one way and 7 the other, over
        # 1,024 frames, so the angle comes back to where it began and the script can repeat.  (At 22
        # a frame, a third of a turn a second, it was dizzying to watch.)
        turn = (turn + int(round(7 * np.sin(2 * np.pi * k / 1024)))) & 4095
        # The bolts: a pair leaves every 150 frames, 50 degrees either side of straight down (out
        # of the screen's lower corners), and flies inward a sixteenth of an octave a frame for
        # two seconds, by which time it has shrunk to nothing at the far end.
        since = k % 150
        in_time = k - since + 124 <= SCRIPT_FRAMES                      # this pair is gone before the script ends
        bolt = (1 << 11) | ((78 - since // 2) << 4) | 9 if since < 124 and in_time else 0
        if galaxy:
            # The galaxy drifts a little about the middle of the screen, seen from a slant.
            x = 320 + int(round(36 * np.sin(2 * np.pi * k / 2048)))
            y = 240 + int(round(20 * np.sin(2 * np.pi * k / 1024)))
            # Its wall slides inward half a log unit a frame: what is on an arm falls toward the
            # middle, an octave nearer every 256 frames.  On this wall a slide of one log unit
            # is the same as a turn of 8 angle units, so the slide alone would turn the arms 4
            # units a frame one way; the turn of 6 a frame the other way leaves them going
            # around at 2 a frame, a turn in 34 seconds, with their outer ends trailing.  Both
            # come back to where they began in the script's 4,096 frames.
            turn = (6 * k) & 4095
            slid = (-(k >> 1)) & 2047
            blocks.append((number, 3, x, y, turn, slid | (0x800 if fine else 0), 1))
        else:
            blocks.append((number, 3, x, y, turn, bolt))
        machine.tick(k % prismania.PERIOD, script=(number, (x, y)))
    assert machine.s["phase"] == machine.CHOOSE_A and machine.s["age"] == 255, "the script's last event does not end with the script"
    return blocks, setups


@functools.lru_cache(maxsize=None)
def galaxy_script(fine):
    """The galaxies' script, for one wall format or the other, and the setup for every frame."""
    blocks, setups = tunnel_show(galaxy=True, fine=fine)
    return tuple(blocks), tuple(setups)


def galaxy_show(version):
    """The script of one of program 7's galaxies, and the setup for every frame of a run that
    follows it.  The four have the same script, but for the wall format it names."""
    return galaxy_script(GALAXY_FINE[version])


def pig_show(seed=0x0F1E57, half=True, when=(60, 30, 240, 40), fast=False, picture=None):
    """Program 5's script: the birds fly through a shower of shooting stars, and that is all.

    (The arguments make other showers of the same kind, for program 6: another seed for the
    dice, the stars at half speed or at their own, how often they come, whether the fast kind
    of star is sent too, and which of the program's pictures is behind the birds, if any: with
    none it is the chip's own sky.)

    The sequencer aims its light at prisms, and under sprites the far plane's are not in the
    picture: a ray would now and then strike empty sky.  So the events' light is left out for
    the whole script (the sequencer still runs its events, unseen), and the script sends the
    stars in itself, as it does over Paris in program 2: one a second, and every fourth second a
    second one close behind, the slower kind at half speed, falling to the left or to the right
    from the upper half of the screen.

    The script repeats and the sequencer does not start again when it does (see fireworks()),
    so the unseen events are still made to end exactly with the script, as in tunnel_show(): then
    the frames on which the sequencer is choosing (when it takes the script's number for itself,
    and a star has to wait a frame or two) are the same on every pass, and so is the shower.  No
    star is sent in the script's last 80 frames, so none is in flight when it begins again.

    Returns the script, and the setup for every frame of a run that follows it."""
    machine = prismania.Sequencer()
    state = seed
    def rand(n):
        nonlocal state
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF
        return (state >> 12) % n
    flags = 1 | 4 | (8 if half else 0)  # the center is the script's (it is not seen), the light is left out, the stars at half speed
    field = 0 if picture is None else SPRITE_PICTURE_ON | (picture << 5)
    every, at, every_second, second_at = when
    blocks, setups, event, star_due = [], [], -1, False
    for k in range(SCRIPT_FRAMES):
        s = machine.s
        setups.append(prismania.sequencer_outputs(s, k % prismania.STAR_PERIOD))
        choosing = s["phase"] in (machine.CHOOSE_A, machine.CHOOSE_B, machine.CHOOSE_C)
        number = 0xFC00 | rand(1024)                                    # bits 15..10 not all zero: no shooting star
        if s["phase"] == machine.CHOOSE_A:
            # The unseen events: a starburst or a spray as the room left before the script's
            # end requires (see tunnel_show()).
            event += 1
            left = SCRIPT_FRAMES - k
            burst = event % 3 == 2
            fits = {kind: any(can_fill(left - own, 144, 207) for own in range(176 if kind else 144, (207 if kind else 175) + 1)) for kind in (False, True)}
            if not fits[burst] and fits[not burst] and k > 0:
                burst = not burst
            number = ((1 + rand(63)) << 10) | (rand(128) << 3) | (0 if burst else 1 + rand(7))
        elif s["phase"] == machine.CHOOSE_B:
            number = 0x8000 | rand(0x8000)
        elif s["phase"] == machine.CHOOSE_C:
            rest = rand(32) << 5
            over, shortest, longest = lengths_to(machine, k, rest, SCRIPT_FRAMES)
            good = [pair for pair, at in over.items() if can_fill(SCRIPT_FRAMES - at, 144, 207)]
            assert good, f"no length for the event chosen at frame {k} ends with the script"
            six, start = good[rand(len(good))]
            number = (six << 10) | rest | (start ^ (six & 31))
        # The shower.  Bits 15..10 zero send a star in on the path in bits 8..0: leftward or
        # rightward, always falling, from the upper half of the screen.
        if k < SCRIPT_FRAMES - 80 and (k % every == at or k % every_second == second_at):
            star_due = True
        if star_due and not choosing:
            number, star_due = (rand(2) << 7) | (rand(8) << 2) | rand(4), False
            number |= (rand(2) << 8) if fast else 0                     # bit 8: the fast kind of star
        blocks.append((number, flags, 320, 240, field))
        machine.tick(k % prismania.PERIOD, script=(number, (320, 240), half))
    end = machine.s
    assert end["phase"] == machine.CHOOSE_A and end["age"] == 255, "the script's last event does not end with the script"
    assert end["star_a_age"] == prismania.STAR_IDLE and end["star_b_age"] == prismania.STAR_IDLE, "a shooting star is in flight at the script's end"
    return blocks, setups


def second_flock_show():
    """Program 6's script: a livelier shower than program 5's, over a picture.  The stars fly at
    their own speed, slow ones and fast ones, one every three quarters of a second and a second
    one close behind every third second; and the program's picture is behind the birds for the
    whole script."""
    return pig_show(seed=0x6B0D1E, half=False, when=(45, 20, 180, 30), fast=True, picture=0)


def program_tunnel(words, blocks, pictures=()):
    """The megabyte of a program that is memory and script (the tunnels, 3 and 4, and the sprites,
    5 and 6): the memory's 2 KB, and the script.  A sprite program can have pictures to go behind
    its birds as well, up to four, where program 2 has its pictures; each is 640 x 480 texels in
    the bodies' fixed colors, a nibble a pixel."""
    data = bytearray(b"".join(int(w).to_bytes(4, "big") for w in words))
    for n, picture in enumerate(pictures):
        if n == 0:
            data += bytes(0x800 - len(data)) + stream_bytes(picture)
    data += bytes(SCRIPT_AT - len(data)) + script_bytes(blocks)
    for n, picture in enumerate(pictures):
        if n > 0:
            data += bytes(n * PICTURE_SLOT + 0x800 - len(data)) + stream_bytes(picture)
    return bytes(data)


def program_galaxy():
    """Program 7's megabyte: four galaxies, each in a quarter of it, laid out there as a tunnel's
    megabyte is (its memory's 2 KB, and its script 30000h further on).  The chip puts the pins
    {ui_in[6], ui_in[1]}, as they were at reset, into the two address bits that name the quarter."""
    data = bytearray()
    for version in range(GALAXY_VERSIONS):
        data += bytes(version * GALAXY_QUARTER - len(data))
        data += program_tunnel(galaxy_memory(version), galaxy_show(version)[0])
    return bytes(data)


def image():
    """The whole flash image, and for the checks what the programs' picture is as colors."""
    indices, palette = pyramids()
    data = bytearray(MAGIC)
    data += bytes(0x100000 - len(data))
    data += program_picture(indices, palette)
    data += bytes(0x200000 - len(data))
    data += program_directed(*scenes(), fireworks()[0])
    data += bytes(0x300000 - len(data))
    data += program_tunnel(tunnel_memory(), tunnel_show()[0])
    data += bytes(0x400000 - len(data))
    data += program_tunnel(fine_tunnel_memory(), tunnel_show()[0])      # program 4: the same flight, the finer wall
    data += bytes(0x500000 - len(data))
    data += program_tunnel(pig_memory(), pig_show()[0])                 # program 5: sprites, and their script
    data += bytes(0x600000 - len(data))
    data += program_tunnel(second_flock_memory(), second_flock_show()[0], second_flock_pictures())   # program 6: the second flock, over a picture
    data += bytes(0x700000 - len(data))
    data += program_galaxy()                                            # program 7: four galaxies
    return bytes(data), palette[indices]


if __name__ == "__main__":
    data, _ = image()
    pathlib.Path(sys.argv[1]).write_bytes(data)
    if len(sys.argv) > 2:
        pathlib.Path(sys.argv[2]).write_text("".join(f"{b:02x}\n" for b in data))
    print(f"{sys.argv[1]}: {len(data)} bytes")
