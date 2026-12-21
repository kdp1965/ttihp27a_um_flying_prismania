#!/usr/bin/env python3
"""Cycling through the programs (ui_in[5]): after its time one program gives way to the next, and
the next plays exactly as it does from reset.

The bench's chip is built with CYCLE_BITS = 3, so a program plays for 8 frames, not 2,048.  It
starts on program 5 and is followed through 6, 7, 0 and 1, which is every kind of change: bodies
to bodies, bodies to a directed show, a show to the chip's own, and that to a picture.  Frame 2
of each (the first is the chip's own show while the memory loads) and frame 6 are compared with
the model's frames 2 and 6 of that program from reset.

A second run starts on program 0 and is followed into program 1.  From reset that is the one
start where only the cycle pin tells the chip it has the fast clock (src/project.v).

The bench also checks both sync pulses on every clock against a scan that never stops, which is
what shows that a change of program does not disturb the monitor.
"""
import os
import pathlib
import subprocess
import sys
import numpy as np

here = pathlib.Path(__file__).resolve().parent
import player_expected
from player_expected import prismania, flash_image

build = here / "build"
data, _ = flash_image.image()
(build / "flash.hex").write_text("".join(f"{b:02x}\n" for b in data))

LENGTH, WITHIN = 8, (2, 6)
bad = 0
for START, COUNT in ((5, 5), (0, 2)):
    programs = [(START + n) % 8 for n in range(COUNT)]
    frames = [n * LENGTH + f for n in range(len(programs)) for f in WITHIN]
    raw = build / f"cycle_{START}.raw"
    env = dict(os.environ, FP_PROGRAM=str(START), FP_CYCLE="1", FP_FLASH=str(build / "flash.hex"), FP_DELAY="1")
    run = subprocess.run([str(build / "obj_cycle" / "Vfp_player_tb"), str(raw)] + [str(f) for f in frames], env=env, capture_output=True, text=True)
    print(f"cycling from program {START}, {LENGTH} frames each: {run.stdout.strip()}")
    bad += run.returncode != 0
    got = np.fromfile(raw, np.uint8).reshape(len(frames), prismania.H, prismania.W).astype(np.int32)
    for i, at in enumerate(frames):
        bad += player_expected.compare(got[i], programs[at // LENGTH], at % LENGTH, label=f"frame {at} of the run: ")
print("PASS: each program follows the last and plays as it does from reset, and the sync pulses never move" if not bad else "FAIL")
sys.exit(bad != 0)
