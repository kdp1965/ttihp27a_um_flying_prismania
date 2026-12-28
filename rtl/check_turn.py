#!/usr/bin/env python3
"""Cycling at the chip's own length: a program's turn is the 1,024 frames the chip is built with.

check_cycle.py watches the changes of program on a chip built with a turn of 8 frames.  This runs
the player's bench as the chip is (obj_player: CYCLE_BITS as src/project.v has it) with ui_in[5]
high, through the first change of program, and compares the frames on either side of it with the
model: a frame at the turn's start and its last two as the first program's, and frames 2 and 6
after the change as the next program's from reset.

    check_turn.py [--gates] [START]

It starts on program START (2 if none is given: the directed show, whose round on the flash is
one turn long, so that its last frames are Paris going down to black; then the tunnel).

With --gates the same run is made on a hardened netlist (make check_turn_gates NETLIST=...).  A
netlist has no parameter left to set, so this is the one way to see it change programs: the
restart the chip gives itself at the end of a turn is not reached by the other gate-level checks.
It takes a few hours.

The bench also checks both sync pulses on every clock against a scan that never stops, which is
what shows that the change of program does not disturb the monitor.
"""
import os
import pathlib
import re
import subprocess
import sys
import numpy as np

here = pathlib.Path(__file__).resolve().parent
import player_expected
from player_expected import prismania, flash_image

build = here / "build"
gates = "--gates" in sys.argv
numbers = [a for a in sys.argv[1:] if a != "--gates"]
START = int(numbers[0]) if numbers else 2
CYCLE_BITS = int(re.search(r"parameter\s+CYCLE_BITS\s*=\s*(\d+)", (here.parent / "src" / "project.v").read_text()).group(1))
LENGTH = 1 << CYCLE_BITS                                    # a turn, as the chip is built: 1,024 frames
simulation = str(build / ("obj_player_gates" if gates else "obj_player") / "Vfp_player_tb")
raws = build / ("raw_gates" if gates else "raw")           # each kind of run keeps its own frames: the two can run at once
raws.mkdir(parents=True, exist_ok=True)
data, _ = flash_image.image()
flash = build / ("flash_turn_gates.hex" if gates else "flash_turn.hex")    # its own copy: another check may be writing flash.hex
flash.write_text("".join(f"{b:02x}\n" for b in data))

frames = [2, LENGTH - 2, LENGTH - 1, LENGTH + 2, LENGTH + 6]
raw = raws / f"turn_{START}.raw"
env = dict(os.environ, FP_PROGRAM=str(START), FP_CYCLE="1", FP_FLASH=str(flash), FP_DELAY="1")
run = subprocess.run([simulation, str(raw)] + [str(f) for f in frames], env=env, capture_output=True, text=True)
print(f"cycling from program {START}, {LENGTH} frames each: {run.stdout.strip()}")
bad = run.returncode != 0
got = np.fromfile(raw, np.uint8).reshape(len(frames), prismania.H, prismania.W).astype(np.int32)
for i, at in enumerate(frames):
    bad += player_expected.compare(got[i], (START + at // LENGTH) % 8, at % LENGTH, label=f"frame {at} of the run: ")
print(f"PASS: the program changes after {LENGTH:,} frames and plays as it does from reset, and the sync pulses never move" if not bad else "FAIL")
sys.exit(bad != 0)
