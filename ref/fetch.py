#!/usr/bin/env python3
"""Pull reference data from the page through the headless harness.

  fetch.py frames 2.0 2.6 9.3     -> frames/t<time>.png (RGB222, dithered) and frames/t<time>_rgb.png
  fetch.py sky                    -> sky.png (the baked nebula, 24-bit)
"""
import base64, subprocess, sys, pathlib
import numpy as np
from PIL import Image
here = pathlib.Path(__file__).parent

def dump(query):
    out = subprocess.run([str(here / "dump.sh"), query], capture_output=True, text=True).stdout
    return [base64.b64decode(line) for line in out.split("\n") if line.strip()]

def rgb222_to_image(index_bytes):
    q = np.frombuffer(index_bytes, np.uint8).reshape(480, 640)
    return Image.fromarray(np.dstack([(q >> 4) * 85, ((q >> 2) & 3) * 85, (q & 3) * 85]).astype(np.uint8))

if __name__ == "__main__":
    what = sys.argv[1]
    if what == "sky":
        Image.frombytes("RGB", (640, 480), dump("mode=sky")[0]).save(here / "sky.png")
    elif what == "frames":
        times = sys.argv[2:]
        (here / "frames").mkdir(exist_ok=True)
        for t, raw in zip(times, dump("mode=frame&t=" + ",".join(times))):
            rgb222_to_image(raw).save(here / "frames" / f"t{t}.png")
        for t, raw in zip(times, dump("mode=rgb&t=" + ",".join(times))):
            Image.frombytes("RGB", (640, 480), raw).save(here / "frames" / f"t{t}_rgb.png")
