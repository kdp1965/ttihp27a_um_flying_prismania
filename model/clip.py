#!/usr/bin/env python3
"""Render a clip from the model as an animated GIF.

  clip.py OUT.gif FIRST_FRAME LAST_FRAME [STEP]

STEP 2 (default) with 30 ms per image plays about 10% faster than the chip's 60 Hz
(GIF timing is in 10 ms units).  All 64 colors are exact.
"""
import sys
from multiprocessing import Pool
import numpy as np
from PIL import Image
import prismania

def one(frame):
    levels = prismania.render(frame)
    return ((levels[..., 0] << 4) | (levels[..., 1] << 2) | levels[..., 2]).astype(np.uint8)

if __name__ == "__main__":
    out, first, last = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
    step = int(sys.argv[4]) if len(sys.argv) > 4 else 2
    with Pool(8) as pool:
        indexed = pool.map(one, range(first, last + 1, step))
    palette = [((i >> s) & 3) * 85 for i in range(64) for s in (4, 2, 0)]
    images = []
    for q in indexed:
        im = Image.fromarray(q, "P"); im.putpalette(palette); images.append(im)
    images[0].save(out, save_all=True, append_images=images[1:], duration=30, loop=0, optimize=False)
    print(out, len(images), "images")
