#!/usr/bin/env python3
"""The web model (fp_model.c) against the Python model, pixel for pixel.

usage: check_web.py [FRAME ...]

Runs build/fp_native from reset and compares what it says the pins show with model/prismania.py
for each frame asked for (by default a spread that has a plain hit, the first starburst, shooting
stars, the wrap of the prisms' 2,048-frame loop and the wrap of the frame counter).  Then the
two buttons, as rtl/check_buttons.py checks them on the RTL:

  freeze:    held down over ten frames, the picture must stand still and then carry on from
             where it stopped;
  starburst: pressed for one frame early on, the next hit must be a starburst, pixel for pixel
             as the model draws it with the same press.
"""
import pathlib
import subprocess
import sys
import numpy as np

here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / "model"))
import prismania

bench = here / "build" / "fp_native"


def pins(options, frames):
    """The web model's picture of each frame (ascending), with the buttons as 'options' say."""
    raw = here / "build" / "check.raw"
    subprocess.run([str(bench), str(raw)] + options + [str(frame) for frame in frames], check=True)
    return np.fromfile(raw, np.uint8).reshape(len(frames), prismania.H, prismania.W).astype(np.int32)


def packed(levels):
    """The model's picture as the pins' six bits."""
    return (levels[..., 0] << 4) | (levels[..., 1] << 2) | levels[..., 2]


def compare(got, want, label):
    """Count the pixels that differ and say where the first one is."""
    wrong = got != want
    count = int(wrong.sum())
    print(f"{label}: {count} mismatching pixels")
    if count:
        y, x = np.argwhere(wrong)[0]
        print(f"   first at x={x} y={y}: the web model has {got[y, x]:06b}, the Python model {want[y, x]:06b}")
    return count


DEFAULT = ([0, 1, 2, 3, 4, 5, 10, 20, 28, 30, 31, 32, 33, 36, 40, 45, 50, 60, 68, 80, 100, 130, 131, 160, 200, 250, 300, 340,
            350, 360, 370, 376, 380, 385, 390, 395, 400, 410, 420, 430, 450, 480, 520, 600, 700, 900, 1200, 1600, 2047, 2048, 2049,
            3000, 5000, 9000, 16000, 32767, 32768, 32769, 33000])
frames = sorted(set(int(arg) for arg in sys.argv[1:])) or DEFAULT

bad = 0
for picture, frame in zip(pins([], frames), frames):
    setup = prismania.sequence_setup(frame)
    stars = (setup["star_a_age"] != prismania.STAR_IDLE) + (setup["star_b_age"] != prismania.STAR_IDLE)
    what = f"light age {setup['age']}" + (", starburst" if setup["particles_on"] else "") + (f", {stars} shooting stars" if stars else "")
    bad += compare(picture, packed(prismania.render(frame)), f"frame {frame} ({what})")

if len(sys.argv) == 1:
    # Freeze during frames 40..49: frames 40..50 all show the animation's frame 40, frame 51 its frame 41.
    shown = [39, 40, 45, 50, 51, 60]
    for picture, raster, animation in zip(pins(["freeze=40:50"], shown), shown, [39, 40, 40, 40, 41, 50]):
        bad += compare(picture, packed(prismania.render(animation)), f"freeze: frame {raster} shows the animation's frame {animation}")

    # Starburst button down during frame 5: the model, given the same press, says what follows.
    machine, setups = prismania.Sequencer(), []
    for n in range(400):
        setups.append(prismania.sequencer_outputs(machine.s, n))
        machine.tick(n, int(n == 5))
    hit = next(n for n in range(1, 260) if setups[n]["particles_on"] and setups[n]["spark_on"] and not setups[n - 1]["spark_on"])
    after = [hit - 10, hit, hit + 2, hit + 8, hit + 15, hit + 25, hit + 40, hit + 70, hit + 100]
    for picture, n in zip(pins(["burst=5:6"], after), after):
        bad += compare(picture, packed(prismania.render(n, setups[n])), f"starburst button: frame {n} ({n - hit} frames after the asked-for starburst hits)")

print("PASS: the web model matches the Python model on every pixel" if bad == 0 else f"FAIL: {bad} mismatching pixels")
sys.exit(bad != 0)
