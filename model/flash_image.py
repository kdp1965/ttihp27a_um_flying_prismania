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
"""
import pathlib
import sys
import numpy as np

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


def program_picture(indices, palette):
    """Program 1's megabyte: the colors in the memory, the picture as the stream."""
    memory = bytearray(2048)
    for i, (r, g, b) in enumerate(palette):
        word = (int(r) << 12) | (int(g) << 6) | int(b)
        memory[4 * i:4 * i + 4] = word.to_bytes(4, "big")
    flat = indices.reshape(-1).astype(np.uint8)
    stream = ((flat[0::2] << 4) | flat[1::2]).tobytes()
    return bytes(memory) + stream


def image():
    """The whole flash image, and for the checks what program 1's picture is as colors."""
    indices, palette = skyline()
    data = bytearray(MAGIC)
    data += bytes(0x100000 - len(data))
    data += program_picture(indices, palette)
    return bytes(data), palette[indices]


if __name__ == "__main__":
    data, _ = image()
    pathlib.Path(sys.argv[1]).write_bytes(data)
    if len(sys.argv) > 2:
        pathlib.Path(sys.argv[2]).write_text("".join(f"{b:02x}\n" for b in data))
    print(f"{sys.argv[1]}: {len(data)} bytes")
