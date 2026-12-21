#!/usr/bin/env python3
"""The web model (fp_model.c) against the RTL itself, for what the Python model does not say.

usage: check_rtl.py

model/prismania.py says what a frame of a program looks like, and web/check_web.py holds the
web model to it.  It does not say how the chip gets from frame to frame around a reset, a
frozen frame or a change of program: that is src/fp_player.v and src/project.v.  So here the
web model's frames are compared, pixel for pixel, with the pins of the RTL in Verilator (the
benches rtl/Makefile builds, with the flash model on the wrapper's pins), run the same way:

  the first frames   frames 0 to 3 of every program from reset: frame 0 is the chip's own show
                     while the memory loads, and the program plays from frame 1
  freeze             the freeze pin held over a few frames of a scripted program.  The player
                     reads the script's row in every blanking, frozen or not, so the first
                     frozen frame shows what the next row names (the turn, the bolts, the set
                     of colors) while the frame number holds
  the starburst pin  pressed early in a scripted program; and in program 7, where it is not a button
  cycling            from program 5 through 6, 7, 0 and 1, eight frames each (the bench's chip
                     is built with CYCLE_BITS = 3), every frame of the run; and with the freeze
                     pin held across a change, which waits for it
"""
import os
import pathlib
import subprocess
import sys
import numpy as np

here = pathlib.Path(__file__).resolve().parent
rtl = here.parent / "rtl" / "build"
build = here / "build"
W, H = 640, 480

image = build / "flash.bin"
hex_file = build / "flash.hex"
hex_file.write_text("".join(f"{byte:02x}\n" for byte in image.read_bytes()))


def frames_of(raw, count):
    return np.fromfile(raw, np.uint8).reshape(count, H, W).astype(np.int32)


def chip(bench, program, frames, galaxy=0, cycle=False, buttons=()):
    """The RTL's pins for those frames (ascending), from reset."""
    raw = build / "rtl.raw"
    env = dict(os.environ, FP_PROGRAM=str(program), FP_GALAXY=str(galaxy), FP_CYCLE=str(int(cycle)),
               FP_FLASH=str(hex_file), FP_DELAY="1")
    run = subprocess.run([str(rtl / bench / "Vfp_player_tb"), str(raw)] + list(buttons) + [str(f) for f in frames],
                         env=env, capture_output=True, text=True)
    if run.returncode:
        print("   the RTL bench says:", run.stdout.strip())
    return frames_of(raw, len(frames))


def web(program, frames, galaxy=0, cycle=0, buttons=()):
    """The web model's picture of the same frames."""
    raw = build / "web.raw"
    options = [f"flash={image}", f"program={program}", f"galaxy={galaxy}"] + list(buttons)
    options += ["cycle=1", f"cycle_frames={cycle}"] if cycle else []
    subprocess.run([str(build / "fp_native")] + options + [str(raw)] + [str(f) for f in frames], check=True)
    return frames_of(raw, len(frames))


bad = 0


def compare(label, bench, program, frames, galaxy=0, cycle=0, buttons=()):
    """Compare a run frame by frame; one line for the run, and one for each frame that differs."""
    global bad
    got = web(program, frames, galaxy, cycle, buttons)
    want = chip(bench, program, frames, galaxy, bool(cycle), buttons)
    wrong = [(frame, int((a != b).sum())) for frame, a, b in zip(frames, got, want) if (a != b).any()]
    print(f"{label}: {len(frames)} frames, {len(wrong)} of them differing")
    for frame, count in wrong:
        print(f"   frame {frame}: {count} mismatching pixels")
    bad += len(wrong)
    return got


# The first frames of every program.
for program in range(1, 8):
    compare(f"program {program}, frames 0 to 3 from reset", "obj_player", program, [0, 1, 2, 3])
for galaxy in (1, 2, 3):
    compare(f"program 7, galaxy {galaxy}, frames 0 to 3 from reset", "obj_player", 7, [0, 1, 2, 3], galaxy=galaxy)

# Freeze in scripted programs: frames before, through and after it.
got = compare("program 3, freeze held during frames 40 to 43", "obj_player", 3, list(range(38, 48)), buttons=["freeze=40:44"])
moved = int((got[2] != got[3]).sum())           # frames 40 and 41: the same frame number, the next row's turn
print(f"   (the first frozen frame differs from the frame before it in {moved} pixels: the next row's turn)")
compare("program 2, freeze held during frames 6 to 9, in the fade", "obj_player", 2, list(range(4, 14)), buttons=["freeze=6:10"])
compare("program 5, freeze held during frames 50 to 52", "obj_player", 5, list(range(48, 56)), buttons=["freeze=50:53"])
compare("program 7, freeze held during frames 30 to 32", "obj_player", 7, list(range(28, 36)), buttons=["freeze=30:33"])

# The starburst pin.  Held down from reset it is the button all the same.
compare("program 3, the starburst pin down during frame 5", "obj_player", 3, [40, 60, 80], buttons=["burst=5:6"])
compare("program 3, the starburst pin held down from reset", "obj_player", 3, [40, 60, 80], buttons=["burst=-1:100"])
compare("program 1, the starburst pin down during frame 5", "obj_player", 1, [34, 50, 70], buttons=["burst=5:6"])
compare("program 7, the starburst pin down during frame 5 (not a button there)", "obj_player", 7, [60, 100], buttons=["burst=5:6"])

# Cycling: eight frames a program, every frame; and a change that the freeze pin holds back.
compare("cycling from program 5, eight frames each", "obj_cycle", 5, list(range(42)), cycle=8)
compare("cycling from program 5, freeze held during frames 6 to 10", "obj_cycle", 5, list(range(24)), cycle=8, buttons=["freeze=6:11"])
compare("cycling from program 2 with galaxy 3 on its pins", "obj_cycle", 2, list(range(50)), galaxy=3, cycle=8)

# The clock.  The chip takes it for the slow one for program 0 alone, whatever the galaxy's pins
# say, and the bench gives it one clock a pixel then; cycling from program 0 is the fast one.
compare("program 0 alone: the slow clock, pins 7 and 6 high, the starburst pin held down from reset", "obj_player", 0,
        [0, 1, 50, 70], galaxy=3, buttons=["burst=-1:100"])
compare("cycling from program 0, eight frames each", "obj_cycle", 0, list(range(12)), cycle=8)

print("PASS: the web model shows what the RTL's pins show in every one of those frames" if bad == 0 else f"FAIL: {bad} frames differ")
sys.exit(bad != 0)
