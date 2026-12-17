#!/usr/bin/env python3
"""Run the sequencer alone from reset and compare its outputs with the model, frame by frame.

  check_seq.py [FRAMES]        default 4200 (about 70 seconds: 26 events, several starbursts)
"""
import pathlib, subprocess, sys
import numpy as np
here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / "model"))
import prismania

frames = int(sys.argv[1]) if len(sys.argv) > 1 else 4200

# Where every prism is in every frame: the bench flags the watched one's center, as the picture would.
centers = here / "build" / "centers.bin"
np.array([[prismania.bird_center(i, n % prismania.PERIOD) for i in range(len(prismania.BIRDS))] for n in range(frames)], dtype="<u2").tofile(centers)

def run(requests):
    """Compare a run in which the starburst button is down during the given (from, to) frame ranges."""
    text = subprocess.run([str(here / "build" / "obj_seq" / "Vfp_sequencer"), str(frames), str(centers)] + [f"{a}:{b}" for a, b in requests],
                          capture_output=True, text=True, check=True).stdout
    machine = prismania.Sequencer()
    bad, seen = 0, dict(hits=0, starbursts=0, stars=0, pairs=0)
    previous = None
    for n, line in enumerate(text.strip().split("\n")):
        got = {k: int(v) for k, v in (item.split("=") for item in line.split())}
        want = prismania.sequencer_outputs(machine.s, n % prismania.STAR_PERIOD); want.pop("frame")
        machine.tick(n % prismania.PERIOD, int(any(a <= n < b for a, b in requests)))
        wrong = [k for k in want if got[k] != want[k]]
        if wrong and bad < 5:
            print(f"frame {n}: " + ", ".join(f"{k} rtl={got[k]} model={want[k]}" for k in wrong[:6]))
        bad += bool(wrong)
        if previous:
            seen["hits"] += previous["spark_on"] == 0 and want["spark_on"] == 1
            seen["starbursts"] += previous["spark_on"] == 0 and want["spark_on"] == 1 and want["particles_on"] == 1
            seen["stars"] += sum(previous[k] == 63 and want[k] == 0 for k in ("star_a_age", "star_b_age"))
            seen["pairs"] += (want["star_a_age"] != 63 and want["star_b_age"] != 63) and not (previous["star_a_age"] != 63 and previous["star_b_age"] != 63)
        previous = want
    label = "button down in frames " + ", ".join(f"{a}..{b - 1}" for a, b in requests) if requests else "button never pressed"
    print(f"{label}: {frames} frames, {seen['hits']} hits, {seen['starbursts']} of them starbursts, {seen['stars']} shooting stars ({seen['pairs']} times two at once), {bad} frames differ")
    return bad

bad = run([]) + run([(200, 203), (900, 1500)])
print("PASS: the sequencer matches the model on every frame" if bad == 0 else f"FAIL: {bad} frames differ")
sys.exit(bad != 0)
