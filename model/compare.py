#!/usr/bin/env python3
"""Side by side: the page (left) and the hardware-shaped model (right), both RGB222.

  compare.py 2.00 2.60 9.35        -> out/compare_t<time>.png for each page time (seconds)
  compare.py --crop X Y W H 2.00   -> the same, cropped and enlarged 2x

Reference frames come from ref/frames (fetched on demand through the headless harness).
"""
import pathlib, subprocess, sys
import numpy as np
from PIL import Image
import prismania

root = prismania.ROOT
args, crop = sys.argv[1:], None
if args[0] == "--crop":
    crop, args = [int(v) for v in args[1:5]], args[5:]
missing = [t for t in args if not (root / "ref" / "frames" / f"t{t}.png").exists()]
if missing:
    subprocess.run([sys.executable, str(root / "ref" / "fetch.py"), "frames", *missing], check=True)
(root / "out").mkdir(exist_ok=True)
for t in args:
    reference = Image.open(root / "ref" / "frames" / f"t{t}.png").convert("RGB")
    frame = int(round(float(t) * prismania.SECOND))
    model = prismania.to_image(prismania.render(frame, prismania.page_setup(frame)))      # the page's events, for a like-for-like picture
    if crop:
        x, y, w, h = crop
        reference, model = [im.crop((x, y, x + w, y + h)).resize((2 * w, 2 * h), Image.NEAREST) for im in (reference, model)]
    sheet = Image.new("RGB", (reference.width * 2 + 8, reference.height), (90, 90, 90))
    sheet.paste(reference, (0, 0)); sheet.paste(model, (reference.width + 8, 0))
    name = root / "out" / (f"compare_t{t}" + ("_crop" if crop else "") + ".png")
    sheet.save(name); print(name)
