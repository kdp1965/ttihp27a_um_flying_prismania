#!/usr/bin/env python3
"""The flash image a player chip reads: what goes into the QSPI Pmod's flash.

    flash_image.py OUT.bin [OUT.hex]      (the .hex, a byte per line, is for the benches' flash model)

Layout (src/fp_flash.v, src/fp_player.v):

    000000h   MAGIC, the eight bytes the chip looks for to know the flash is one of ours and to
              find its read latency
    p00000h   program p (1..7): 2 KB of memory contents, 512 words of 32 bits, most significant
              byte first; then, from p00800h, the program's stream

Program 1 is a picture: the memory's first 16 words are its colors, and the stream is 480 rows
of 640 nibbles, one per pixel, the first pixel of each pair in the high half of the byte.

Program 3 is a flight down a tunnel: the memory holds 16 colors and the tunnel's wall, and a
script like program 2's moves the tunnel's axis and directs the light at its far end.

Program 2 is a directed show: a script of eight bytes for each of 4,096 frames at p30000h, which
the sequencer follows in place of its dice (fireworks(), below), and up to four pictures, at
p00800h, p40800h, p80800h and pC0800h.  Its memory holds up to 32 sets of 16 colors; the script
says, frame by frame, which picture and which set.  That is how it changes scene and fades.
"""
import pathlib
import sys
import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import fancy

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


FADE = [1.0, 0.82, 0.66, 0.50, 0.36, 0.22, 0.10, 0.0]      # a scene's eight sets of colors, full to black


def scenes():
    """Program 2's pictures and its memory: for each scene eight sets of its 16 colors, from full
    brightness to black.  Sets 0..7 are the city's, 8..15 Paris's."""
    city, city_palette = skyline()
    tower, tower_palette = paris()
    sets = [np.floor(palette * f + 0.5).astype(np.int32) for palette in (city_palette, tower_palette) for f in FADE]
    return [city, tower], sets


def scene_colors(picture, colors):
    """A scene as the chip shows it: picture 'picture' in the set of colors 'colors'."""
    pictures, sets = scenes()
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


def scene_at(k):
    """The fireworks show's scene in the frame after script frame k: (picture, set of colors).

    Each fade steps through a scene's eight sets, three frames a step: down to black, the other
    picture, and up again."""
    def fade(start):                                        # 0..15 across a fade that begins at 'start': 7 and 8 are black
        return min(max((k - start) // 3, 0), 15)
    to_paris, to_city = fade(300), fade(3700)
    if to_city >= 8:
        return 0, 15 - to_city                              # the city, coming up
    if to_city > 0:
        return 1, 8 + to_city                               # Paris, going down
    if to_paris >= 8:
        return 1, 8 + 15 - to_paris                         # Paris, coming up
    return 0, to_paris                                      # the city, going down from frame 300


def fireworks():
    """Program 2's script: fireworks over the city.

    The sequencer makes every choice from one 16-bit number a frame, and in a directed show the
    script supplies that number.  This runs the model's sequencer and, frame by frame, looks at
    what it is about to decide and hands it the number that decides it our way:

      - every event is a starburst (the very first cannot be: the sequencer never opens with one);
      - its ray comes up from below, like a rocket's trail, a little to one side or the other;
      - the light is centered on a spot in the sky that the script names, not on a prism;
      - a shooting star crosses on an upward path a little after each burst;
      - the prisms are left out of the picture;
      - the scene changes: the city for five seconds, a fade to black, Paris, and near the end of
        the script a fade back to the city, which is where the script starts again;
      - over Paris there are no fireworks but a shower of shooting stars: the events' light is
        left out (the sequencer still runs them, unseen), and the script sends a star in once
        a second, now and then two close together, falling to the left or to the right.

    Returns the script as (number, flags, x, y, scene) per frame, and the sequencer's setup for every
    frame of a run that follows it, which is what the chip must draw."""
    spots = [(160, 140), (430, 110), (300, 190), (520, 205), (110, 215), (365, 95), (235, 130), (470, 165)]
    machine = fancy.Sequencer()
    state = 0x51F15E
    def rand(n):
        nonlocal state
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF
        return (state >> 12) % n
    blocks, setups, event = [], [], -1
    for k in range(SCRIPT_FRAMES):
        s = machine.s
        setups.append(fancy.sequencer_outputs(s, k % fancy.STAR_PERIOD))
        number = 0xFC00 | rand(1024)                    # bits 15..10 not all zero: no shooting star
        if s["phase"] == machine.CHOOSE_A:
            event += 1
            number = ((1 + rand(63)) << 10) | (rand(128) << 3)          # the seed; its low three bits zero ask for a starburst
        elif s["phase"] == machine.CHOOSE_B:
            angle = 192 + rand(29) - 14                                 # 192 is straight up from below
            number = 0x8000 | (rand(64) << 9) | (rand(2) << 8) | angle  # the spray's bend, its side, the ray's angle
        elif s["phase"] == machine.CHOOSE_C:
            number = ((1 + rand(63)) << 10) | (rand(4) << 8) | (rand(8) << 5) | (rand(4) << 3) | rand(8)
        elif s["phase"] == machine.RUN and s["age"] == 12:
            number = 0x100 | 0x040 | (rand(16) << 2) | rand(4)          # a fast shooting star on an upward path
        x, y = spots[max(event, 0) % len(spots)]
        picture, colors = scene_at(k)
        flags = 3                                                       # center from the script, prisms out
        if picture == 1:
            # Paris: no light from the events, so what they choose does not matter and the number
            # is free for the shower.  Bits 15..10 zero send a star in on the path in bits 8..0:
            # the slower kind at half speed (12 pixels a frame), leftward or rightward, always falling, from the
            # upper half of the screen.  One a second, and every fourth second a second one close behind.
            flags |= 4 | 8                                              # no light from the events; stars at half speed
            number = 0xFC00 | rand(1024)
            if k % 60 == 0 or k % 240 == 10:
                number = (rand(2) << 7) | (rand(8) << 2) | rand(4)
        blocks.append((number, flags, x, y, (colors << 7) | (picture << 5)))
        machine.tick(k % fancy.PERIOD, script=(number, (x, y), bool(flags & 8)))
    return blocks, setups


def script_bytes(blocks):
    """A script as the flash holds it: eight bytes a frame.

        nibbles 0..3     the number the sequencer uses in place of its random one
        nibble  4        flags: bit 0 the light's center is the script's, bit 1 the prisms are left out,
                         bit 2 the events' light is left out, bit 3 the shooting stars fly at half speed
        nibbles 5..9     the center: x in ten bits, y in nine, a spare bit
        nibbles 10..12   program 3: the tunnel's turn, in 4096ths of a turn
                         program 2: the set of colors in the top five bits, the picture in the next two
        nibbles 13..15   program 3: a pair of bolts fired down the tunnel (bit 11 there, bits 10..4 how
                         far they have got, bits 3..0 how far to either side of straight down)"""
    data = bytearray()
    for number, flags, x, y, field, *more in blocks:
        center, bolt = (x << 10) | (y << 1), (more[0] if more else 0)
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


def tunnel_memory():
    """Program 3's memory: 16 colors, and the tunnel's wall, 32 rows along by 64 texels around.

    The wall is panels eight texels square between bright seams, with a light let into some of
    them and one strip of warning color running the length of the tunnel."""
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
    words = [0] * 512
    for i, (r, g, b) in enumerate(palette):
        words[i] = (r << 12) | (g << 6) | b
    for row in range(32):
        for k in range(8):
            words[256 + row * 8 + k] = int(sum(int(wall[row, k * 8 + n]) << (28 - 4 * n) for n in range(8)))
    return words


def tunnel_show():
    """Program 3's script: the tunnel's axis wanders slowly about the middle of the screen, the
    tunnel turns one way and then back (up to a third of a turn a second), and the sequencer's
    events play at its far end; one in three is a starburst.  No prisms.  Every two and a
    half seconds a pair of bolts is fired down the tunnel.

    Returns the script, and the setup for every frame of a run that follows it."""
    machine = fancy.Sequencer()
    state = 0x70AA31
    def rand(n):
        nonlocal state
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF
        return (state >> 12) % n
    blocks, setups, event, turn = [], [], -1, 0
    for k in range(SCRIPT_FRAMES):
        s = machine.s
        setups.append(fancy.sequencer_outputs(s, k % fancy.STAR_PERIOD))
        number = 0xFC00 | rand(1024)
        if s["phase"] == machine.CHOOSE_A:
            event += 1
            number = ((1 + rand(63)) << 10) | (rand(128) << 3) | (0 if event % 3 == 2 else 1 + rand(7))
        elif s["phase"] == machine.CHOOSE_B:
            number = 0x8000 | rand(0x8000)
        elif s["phase"] == machine.CHOOSE_C:
            number = ((1 + rand(63)) << 10) | rand(1024)
        # A slow figure of eight: both parts repeat within the script's 4,096 frames.
        x = 320 + int(round(70 * np.sin(2 * np.pi * k / 1024)))
        y = 240 + int(round(45 * np.sin(2 * np.pi * k / 512)))
        # The turn: its speed swings between 22 angle units a frame one way and 22 the other, over
        # 1,024 frames, so the angle comes back to where it began and the script can repeat.
        turn = (turn + int(round(22 * np.sin(2 * np.pi * k / 1024)))) & 4095
        # The bolts: a pair leaves every 150 frames, 50 degrees either side of straight down (out
        # of the screen's lower corners), and flies inward a sixteenth of an octave a frame for
        # two seconds, by which time it has shrunk to nothing at the far end.
        since = k % 150
        bolt = (1 << 11) | ((78 - since // 2) << 4) | 9 if since < 124 else 0
        blocks.append((number, 3, x, y, turn, bolt))
        machine.tick(k % fancy.PERIOD, script=(number, (x, y)))
    return blocks, setups


def program_tunnel(words, blocks):
    """Program 3's megabyte: the memory (colors and wall), no stream, and the script."""
    data = bytearray(b"".join(int(w).to_bytes(4, "big") for w in words))
    data += bytes(SCRIPT_AT - len(data))
    return bytes(data) + script_bytes(blocks)


def image():
    """The whole flash image, and for the checks what the programs' picture is as colors."""
    indices, palette = skyline()
    data = bytearray(MAGIC)
    data += bytes(0x100000 - len(data))
    data += program_picture(indices, palette)
    data += bytes(0x200000 - len(data))
    data += program_directed(*scenes(), fireworks()[0])
    data += bytes(0x300000 - len(data))
    data += program_tunnel(tunnel_memory(), tunnel_show()[0])
    return bytes(data), palette[indices]


if __name__ == "__main__":
    data, _ = image()
    pathlib.Path(sys.argv[1]).write_bytes(data)
    if len(sys.argv) > 2:
        pathlib.Path(sys.argv[2]).write_text("".join(f"{b:02x}\n" for b in data))
    print(f"{sys.argv[1]}: {len(data)} bytes")
